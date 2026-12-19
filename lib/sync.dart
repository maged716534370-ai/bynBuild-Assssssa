// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
//
// مزامنة متعددة الأجهزة عبر Google Drive (appDataFolder) — لا خادم خاص ولا أسرار إدارة داخل التطبيق.
//
// التصميم (مفصَّل في docs/SYNC_DESIGN.md، والمنطق مختبَر في test_sync/sync_model.py):
//  • لكل سجل معرف عالمي gid؛ triggers تُسجّل السجلات المتغيرة (sync_dirty) دون لمس أي كود محاسبي.
//  • الدفع: السجلات المتغيرة → عمليات (Outbox) تحمل {القيم الجديدة، القيم القديمة التي رآها الجهاز} → ملف مشفر AES-GCM
//    باسم ops-<company>-<device>-<from>-<to> (لكل جهاز ملفاته هو فقط → لا تعارض كتابة على Drive).
//  • السحب: ملفات الأجهزة الأخرى بعد المؤشر cursor → تطبيق داخل معاملة واحدة مع سجل Inbox (idempotent).
//  • الدمج على مستوى الحقل بأسلوب compare-and-set: يُطبَّق التعديل فقط إن كانت القيمة المحلية = ما رآه المرسل؛ وإلا تعارض يُحفظ
//    بنسختيه (لا "آخر كتابة تفوز" في البيانات المحاسبية).
//  • حقول مشتقة (المدفوع من الفاتورة) لا تُزامَن بل تُحسب من التخصيصات → لا يختلط مجموع السندات.
//  • الحذف: tombstones تمنع عودة المحذوف. لقطة مشفرة كاملة لانضمام جهاز جديد.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:sqflite/sqflite.dart';
import 'crypto_box.dart';
import 'db.dart';
import 'drive_api.dart';
import 'engine.dart';
import 'google_sync.dart';
import 'sync_hooks.dart';
import 'sync_schema.dart';
import 'ui_kit.dart' show appTick;

class SyncEngine {
  static String get company => Cfg.get('sync_company');
  static String get dev => Cfg.get('sync_dev');
  static bool get enabled => Cfg.on('sync_on') && company.isNotEmpty && dev.isNotEmpty;
  static bool get paused => Cfg.on('sync_pause');

  /// idle | running | offline | error | paused | off
  static String get stateNow => !enabled ? 'off' : (paused ? 'paused' : state.value);
  static final state = ValueNotifier<String>('idle');
  static Timer? _timer;
  static final Map<String, List<String>> _colCache = {};

  static void init() {
    SyncAfterRestore.handler = _afterRestore;
  }

  // ───────────────────────── أدوات مساعدة ─────────────────────────
  static String _hex(int n) => CryptoBox.randomBytes(n).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  static String _pad(int n) => n.toString().padLeft(10, '0');
  static String _ts() => DateTime.now().toUtc().toIso8601String();

  static Future<List<String>> _colsOf(DatabaseExecutor x, String t) async {
    final c = _colCache[t];
    if (c != null && c.isNotEmpty) return c;
    final der = SyncSpec.derived[t] ?? const <String>{};
    final r = [
      for (final e in await x.rawQuery('PRAGMA table_info($t)'))
        if ('${e['name']}' != 'id' && '${e['name']}' != 'gid' && !der.contains('${e['name']}')) '${e['name']}'
    ];
    return _colCache[t] = r;
  }

  static bool _eq(Object? a, Object? b) {
    if (a == null || b == null) return a == b;
    if (a is num && b is num) return (a - b).abs() < 1e-9;
    return a == b;
  }

  static Future<void> _ctl(DatabaseExecutor x, String v) => x.rawUpdate("UPDATE sync_ctl SET v=? WHERE k='applying'", [v]);

  static Future<String?> _gidOf(DatabaseExecutor x, String t, Object? id) async {
    if (id == null) return null;
    final r = await x.rawQuery('SELECT gid FROM $t WHERE id=?', [id]);
    return r.isEmpty ? null : r.first['gid'] as String?;
  }

  static Future<int?> _idOf(DatabaseExecutor x, String t, String? gid) async {
    if (gid == null) return null;
    final r = await x.rawQuery('SELECT id FROM $t WHERE gid=?', [gid]);
    return r.isEmpty ? null : r.first['id'] as int?;
  }

  static String? _refTable(String t, Rw row, String col) {
    final s = SyncSpec.tables[t]![col];
    if (s == '@ref') return SyncSpec.refMap['${row['ref_type']}'];
    return s;
  }

  /// الصف بصيغة قابلة للنقل: المراجع الخارجية تُستبدل بـ gid
  static Future<Rw> _portable(DatabaseExecutor x, String t, Rw row) async {
    final fks = SyncSpec.tables[t]!;
    final out = <String, Object?>{};
    for (final c in await _colsOf(x, t)) {
      var v = row[c];
      if (fks.containsKey(c) && v != null) {
        final rt = _refTable(t, row, c);
        v = rt == null ? null : await _gidOf(x, rt, v);
      }
      out[c] = v;
    }
    return out;
  }

  static Future<Rw?> _base(DatabaseExecutor x, String t, String g) async {
    final r = await x.rawQuery('SELECT j FROM sync_base WHERE tbl=? AND gid=?', [t, g]);
    return r.isEmpty ? null : Map<String, Object?>.from(jsonDecode(r.first['j'] as String) as Map);
  }

  static Future<void> _setBase(DatabaseExecutor x, String t, String g, Rw b) => x.rawInsert('INSERT OR REPLACE INTO sync_base(tbl,gid,j) VALUES(?,?,?)', [t, g, jsonEncode(b)]);

  static Future<void> _emit(DatabaseExecutor x, Rw op, {bool force = false}) async {
    final seq = await x.insert('sync_outbox', {'op': '{}', 'at': nowStr()});
    op['id'] = '$dev:$seq';
    op['dv'] = dev;
    op['sq'] = seq;
    op['ts'] = _ts();
    op['u'] = Session.name;
    if (force) op['f'] = 1;
    await x.update('sync_outbox', {'op': jsonEncode(op)}, where: 'seq=?', whereArgs: [seq]);
  }

  // ───────────────────────── الدفع ─────────────────────────
  /// يحوّل السجلات المتغيرة محليًا إلى عمليات في الـOutbox (يعمل دون إنترنت)
  static Future<int> collect() => DB.db.transaction<int>((x) async {
        await _ctl(x, '1');
        var n = 0;
        try {
          for (final d in await x.rawQuery('SELECT tbl,gid,k FROM sync_dirty ORDER BY rowid')) {
            final t = '${d['tbl']}', g = '${d['gid']}';
            if (!SyncSpec.tables.containsKey(t)) {
              await x.rawDelete('DELETE FROM sync_dirty WHERE tbl=? AND gid=?', [t, g]);
              continue;
            }
            if (d['k'] == 'd') {
              final b = await _base(x, t, g);
              if (b != null) {
                await _emit(x, {'t': t, 'g': g, 'k': 'd', 'ob': b});
                await x.rawDelete('DELETE FROM sync_base WHERE tbl=? AND gid=?', [t, g]);
                n++;
              }
            } else {
              final rows = await x.rawQuery('SELECT * FROM $t WHERE gid=?', [g]);
              if (rows.isNotEmpty) {
                final cur = await _portable(x, t, rows.first);
                final b = await _base(x, t, g);
                final patch = <String, Object?>{};
                final olds = <String, Object?>{};
                cur.forEach((c, v) {
                  if (b == null || !_eq(b[c], v)) {
                    patch[c] = v;
                    if (b != null) olds[c] = b[c];
                  }
                });
                if (patch.isNotEmpty || b == null) {
                  await _emit(x, {'t': t, 'g': g, 'k': 'u', 'v': patch, if (b != null) 'o': olds});
                  await _setBase(x, t, g, cur);
                  n++;
                }
              }
            }
            await x.rawDelete('DELETE FROM sync_dirty WHERE tbl=? AND gid=?', [t, g]);
          }
        } finally {
          await _ctl(x, '0');
        }
        return n;
      });

  static Future<Uint8List> _seal(List<int> plain, {String kind = CryptoBox.kSync}) async {
    final pass = Vault.get('sync_pass');
    if (pass.isEmpty) throw Exception(t('كلمة مرور المزامنة غير متوفرة على هذا الجهاز.|Sync password is not available on this device.'));
    final salt = base64Decode(Cfg.get('sync_salt'));
    return CryptoBox.seal(Uint8List.fromList(plain), pass, kind: kind, salt: Uint8List.fromList(salt));
  }

  static Future<Uint8List> _open(Uint8List raw, {String kind = CryptoBox.kSync}) {
    final pass = Vault.get('sync_pass');
    if (pass.isEmpty) throw Exception(t('كلمة مرور المزامنة غير متوفرة على هذا الجهاز.|Sync password is not available on this device.'));
    return CryptoBox.open(raw, pass, kind: kind);
  }

  static Future<int> _push(Set<String> remoteNames) async {
    await collect();
    var total = 0;
    while (true) {
      final rows = await DB.db.query('sync_outbox', where: "state='pending'", orderBy: 'seq', limit: 300);
      if (rows.isEmpty) break;
      final a = rows.first['seq'] as int, b = rows.last['seq'] as int;
      final name = 'ops-$company-$dev-${_pad(a)}-${_pad(b)}';
      try {
        // إن وُجد الملف (انقطع التطبيق بعد الرفع وقبل وسم "sent") فلا نرفعه مرتين
        if (!remoteNames.contains(name)) {
          final plain = utf8.encode(jsonEncode([for (final r in rows) jsonDecode(r['op'] as String)]));
          final sealed = await _seal(plain);
          await DriveApi.upload(name, sealed);
          remoteNames.add(name);
        }
      } catch (e) {
        await DB.db.rawUpdate("UPDATE sync_outbox SET tries=tries+1, err=? WHERE state='pending'", [GoogleSync.explain(e)]);
        rethrow;
      }
      await DB.db.rawUpdate("UPDATE sync_outbox SET state='sent', err=NULL WHERE seq BETWEEN ? AND ?", [a, b]);
      total += rows.length;
    }
    return total;
  }

  // ───────────────────────── السحب والتطبيق ─────────────────────────
  static Future<int> _cursor(DatabaseExecutor x, String d) async {
    final r = await x.rawQuery('SELECT seq FROM sync_cursor WHERE dev=?', [d]);
    return r.isEmpty ? 0 : r.first['seq'] as int;
  }

  static Future<int> _pull(List<DriveFile> files) async {
    final byDev = <String, List<List<Object>>>{};
    for (final f in files) {
      if (!f.name.startsWith('ops-$company-')) continue;
      final p = f.name.split('-');
      if (p.length != 5 || p[2] == dev) continue;
      final a = int.tryParse(p[3]), b = int.tryParse(p[4]);
      if (a == null || b == null) continue;
      byDev.putIfAbsent(p[2], () => []).add([a, b, f]);
    }
    final ops = <Rw>[];
    final maxB = <String, int>{};
    String? partialErr;
    for (final e in byDev.entries) {
      final cur = await _cursor(DB.db, e.key);
      final fs = e.value..sort((x, y) => (x[0] as int).compareTo(y[0] as int));
      for (final it in fs) {
        final b = it[1] as int;
        if (b <= cur) continue;
        try {
          final raw = await DriveApi.download(it[2] as DriveFile);
          final list = jsonDecode(utf8.decode(await _open(raw))) as List;
          for (final o in list) {
            final m = Map<String, Object?>.from(o as Map);
            if ((m['sq'] as int) > cur) ops.add(m);
          }
          if (b > (maxB[e.key] ?? 0)) maxB[e.key] = b;
        } catch (err) {
          if (err is OfflineException) rethrow;
          // ملف تالف/معدَّل أو بكلمة مرور مختلفة: نتوقف عند هذا الجهاز كي لا نتخطى عمليات بترتيب خاطئ
          partialErr = '${e.key}: ${GoogleSync.explain(err)}';
          break;
        }
      }
    }
    var applied = 0;
    if (ops.isNotEmpty || maxB.isNotEmpty) {
      ops.sort((a, b) {
        final c = '${a['ts']}'.compareTo('${b['ts']}');
        if (c != 0) return c;
        final d = '${a['dv']}'.compareTo('${b['dv']}');
        return d != 0 ? d : (a['sq'] as int).compareTo(b['sq'] as int);
      });
      applied = await _applyBatch(ops, maxB);
    }
    if (partialErr != null) throw Exception('${t('ملف مزامنة مرفوض|Sync file rejected')} — $partialErr');
    return applied;
  }

  static Future<int> _applyBatch(List<Rw> ops, Map<String, int> maxB) => DB.db.transaction<int>((x) async {
        await _ctl(x, '1');
        var applied = 0;
        var touchedFin = false;
        try {
          final retry = <Rw>[];
          for (final op in ops) {
            final seen = await x.rawQuery('SELECT 1 FROM sync_inbox WHERE op_id=?', ['${op['id']}']);
            if (seen.isNotEmpty) continue;
            var r = 'ok';
            try {
              r = await _apply(x, op, defer: true);
            } catch (e) {
              await _recordError(x, op, e);
            }
            if (r == 'defer') {
              retry.add(op);
            } else {
              await _mark(x, op);
            }
            if (const {'allocs', 'invoices', 'installments'}.contains(op['t'])) touchedFin = true;
            applied++;
          }
          await _resolveFk(x);
          // إعادة محاولة العمليات المتعارضة بعد تطبيق بقية الدفعة: قد يكون السابق السببي قد وصل في الدفعة نفسها
          for (final op in retry) {
            try {
              await _apply(x, op, defer: false);
            } catch (e) {
              await _recordError(x, op, e);
            }
            await _mark(x, op);
          }
          for (final e in maxB.entries) {
            final cur = await _cursor(x, e.key);
            await x.rawInsert('INSERT OR REPLACE INTO sync_cursor(dev,seq) VALUES(?,?)', [e.key, e.value > cur ? e.value : cur]);
          }
          await _resolveFk(x);
          if (touchedFin) await _recompute(x);
          await x.rawDelete('DELETE FROM sync_inbox WHERE sq<=IFNULL((SELECT seq FROM sync_cursor c WHERE c.dev=sync_inbox.dev),0)');
          await _integrity(x);
        } finally {
          await _ctl(x, '0');
        }
        return applied;
      });

  static Future<void> _mark(DatabaseExecutor x, Rw op) => x.rawInsert('INSERT OR IGNORE INTO sync_inbox(op_id,at,dev,sq) VALUES(?,?,?,?)', ['${op['id']}', nowStr(), '${op['dv']}', op['sq']]);

  static Future<void> _conflict(DatabaseExecutor x, String t, String g, String f, Object? lv, Object? rv, Object? bv, Rw op) => x.insert('sync_conflicts', {
        'tbl': t, 'gid': g, 'field': f, 'local_v': jsonEncode(lv), 'remote_v': jsonEncode(rv), 'base_v': jsonEncode(bv), 'op_id': '${op['id']}', 'dev': '${op['dv']}', 'at': nowStr(),
      });

  static Future<void> _recordError(DatabaseExecutor x, Rw op, Object e) async {
    debugPrint('sync apply error: $e');
    await x.insert('sync_conflicts', {'tbl': '${op['t']}', 'gid': '${op['g']}', 'field': '!error', 'local_v': '$e', 'remote_v': jsonEncode(op), 'op_id': '${op['id']}', 'dev': '${op['dv']}', 'at': nowStr()});
  }

  /// يطبّق عملية واحدة. يعيد 'defer' إن وُجد تعارض يُعاد فحصه بعد الدفعة، وإلا 'ok'.
  static Future<String> _apply(DatabaseExecutor x, Rw op, {required bool defer}) async {
    final t = '${op['t']}', g = '${op['g']}';
    final fks = SyncSpec.tables[t];
    if (fks == null) return 'ok'; // جدول غير معروف (نسخة تطبيق أحدث) — يُتجاهل بأمان
    final force = op['f'] == 1;
    if (op['k'] == 'd') {
      final rows = await x.rawQuery('SELECT * FROM $t WHERE gid=?', [g]);
      if (rows.isNotEmpty) {
        if (!force && op['ob'] != null) {
          final lp = await _portable(x, t, rows.first);
          final ob = Map<String, Object?>.from(op['ob'] as Map);
          if (!ob.keys.every((k) => _eq(lp[k], ob[k]))) {
            if (defer) return 'defer';
            await _conflict(x, t, g, '*deleted*', 'edited-locally', 'deleted', null, op);
            return 'ok';
          }
        }
        await x.rawDelete('DELETE FROM $t WHERE gid=?', [g]);
      }
      await x.rawDelete('DELETE FROM sync_base WHERE tbl=? AND gid=?', [t, g]);
      await x.rawDelete('DELETE FROM sync_dirty WHERE tbl=? AND gid=?', [t, g]);
      await x.rawInsert('INSERT OR REPLACE INTO sync_tomb(tbl,gid,at) VALUES(?,?,?)', [t, g, nowStr()]);
      await x.rawUpdate('UPDATE sync_conflicts SET resolved=1 WHERE tbl=? AND gid=? AND resolved=0', [t, g]);
      return 'ok';
    }
    if (force) {
      await x.rawDelete('DELETE FROM sync_tomb WHERE tbl=? AND gid=?', [t, g]);
    } else if ((await x.rawQuery('SELECT 1 FROM sync_tomb WHERE tbl=? AND gid=?', [t, g])).isNotEmpty) {
      return 'ok'; // سجل محذوف: لا يعود
    }
    final known = (await _colsOf(x, t)).toSet();
    final patch = <String, Object?>{for (final e in Map<String, Object?>.from(op['v'] as Map).entries) if (known.contains(e.key)) e.key: e.value};
    final olds = op['o'] == null ? null : Map<String, Object?>.from(op['o'] as Map);
    final rows = await x.rawQuery('SELECT * FROM $t WHERE gid=?', [g]);
    if (rows.isEmpty) {
      final scal = <String, Object?>{for (final e in patch.entries) if (!fks.containsKey(e.key)) e.key: e.value};
      await x.insert(t, {'gid': g, ...scal});
      for (final e in patch.entries) {
        if (fks.containsKey(e.key) && e.value != null) await x.rawInsert('INSERT OR REPLACE INTO sync_fkwait(tbl,gid,col,refgid) VALUES(?,?,?,?)', [t, g, e.key, e.value]);
      }
      await _setBase(x, t, g, patch);
      return 'ok';
    }
    final lp = await _portable(x, t, rows.first);
    final b = await _base(x, t, g) ?? <String, Object?>{};
    final nb = Map<String, Object?>.from(b);
    final sets = <String, Object?>{};
    var pending = false;
    for (final e in patch.entries) {
      final c = e.key, rv = e.value, lv = lp[c], ov = olds?[c];
      if (_eq(lv, rv)) {
        nb[c] = rv;
        continue;
      }
      if (force || _eq(lv, ov)) {
        nb[c] = rv;
        if (fks.containsKey(c)) {
          await x.rawInsert('INSERT OR REPLACE INTO sync_fkwait(tbl,gid,col,refgid) VALUES(?,?,?,?)', [t, g, c, rv]);
        } else {
          sets[c] = rv;
        }
        if (force) await x.rawUpdate('UPDATE sync_conflicts SET resolved=1 WHERE tbl=? AND gid=? AND field=? AND resolved=0', [t, g, c]);
      } else {
        if (defer) {
          pending = true;
          continue;
        }
        await _conflict(x, t, g, c, lv, rv, ov, op);
      }
    }
    if (pending) return 'defer';
    if (sets.isNotEmpty) await x.update(t, sets, where: 'gid=?', whereArgs: [g]);
    await _setBase(x, t, g, nb);
    return 'ok';
  }

  /// يربط المراجع الخارجية المؤجلة بعد وصول كل الآباء (إدراج على مرحلتين → لا اعتماد على ترتيب الجداول)
  static Future<void> _resolveFk(DatabaseExecutor x) async {
    for (final w in await x.query('sync_fkwait')) {
      final t = '${w['tbl']}', g = '${w['gid']}', c = '${w['col']}';
      final rg = w['refgid'] as String?;
      Future<void> done() => x.rawDelete('DELETE FROM sync_fkwait WHERE tbl=? AND gid=? AND col=?', [t, g, c]);
      final rows = await x.rawQuery('SELECT * FROM $t WHERE gid=?', [g]);
      if (rows.isEmpty) {
        await done();
        continue;
      }
      if (rg == null) {
        await x.rawUpdate('UPDATE $t SET $c=NULL WHERE gid=?', [g]);
        await done();
        continue;
      }
      final rt = _refTable(t, rows.first, c);
      if (rt == null) {
        await done();
        continue;
      }
      final lid = await _idOf(x, rt, rg);
      if (lid != null) {
        await x.rawUpdate('UPDATE $t SET $c=? WHERE gid=?', [lid, g]);
        await done();
      }
    }
  }

  /// المدفوع في الفاتورة والأقساط مشتقة من التخصيصات — تُعاد من الأصل بعد كل سحب (لا تُزامَن كقيم)
  static Future<void> _recompute(DatabaseExecutor x) async {
    await x.rawUpdate('UPDATE invoices SET paid=IFNULL((SELECT ROUND(SUM(amount),4) FROM allocs WHERE invoice_id=invoices.id),0) WHERE paid>0 OR id IN (SELECT invoice_id FROM allocs)');
    for (final r in await x.rawQuery('SELECT DISTINCT invoice_id FROM installments WHERE invoice_id IS NOT NULL')) {
      await Pay.recalc(x, r['invoice_id'] as int);
    }
  }

  /// فحوص سلامة محاسبية بعد الدمج: قيد غير متوازن، أو عكس مزدوج لقيد واحد من جهازين → تُعرض كتعارض ولا تُصلَح عشوائيًا
  static Future<void> _integrity(DatabaseExecutor x) async {
    for (final r in await x.rawQuery('SELECT e.gid g, SUM(l.debit) d, SUM(l.credit) c FROM entries e JOIN lines l ON l.entry_id=e.id GROUP BY e.id HAVING ABS(SUM(l.debit)-SUM(l.credit))>0.01')) {
      final open = await x.rawQuery("SELECT 1 FROM sync_conflicts WHERE tbl='entries' AND gid=? AND field='!unbalanced' AND resolved=0", [r['g']]);
      if (open.isEmpty) await x.insert('sync_conflicts', {'tbl': 'entries', 'gid': r['g'], 'field': '!unbalanced', 'local_v': '${r['d']}', 'remote_v': '${r['c']}', 'at': nowStr()});
    }
    for (final r in await x.rawQuery('SELECT reversed_of rv, COUNT(*) n FROM entries WHERE reversed_of IS NOT NULL GROUP BY reversed_of HAVING COUNT(*)>1')) {
      final g = await _gidOf(x, 'entries', r['rv']);
      final open = await x.rawQuery("SELECT 1 FROM sync_conflicts WHERE tbl='entries' AND gid=? AND field='!double_reversal' AND resolved=0", [g]);
      if (open.isEmpty) await x.insert('sync_conflicts', {'tbl': 'entries', 'gid': g, 'field': '!double_reversal', 'local_v': '${r['n']}', 'at': nowStr()});
    }
  }

  // ───────────────────────── حل التعارضات ─────────────────────────
  static Future<List<Rw>> conflicts({bool open = true}) => DB.db.query('sync_conflicts', where: open ? 'resolved=0' : null, orderBy: 'id DESC', limit: 300);

  /// choice: mine | theirs (تعارض حقل) — keep | delete (تعارض حذف) — dismiss (فحوص السلامة والأخطاء: تأكيد الاطلاع)
  static Future<void> resolve(int id, String choice) => DB.db.transaction<void>((x) async {
        final c = (await x.query('sync_conflicts', where: 'id=?', whereArgs: [id])).first;
        final t = '${c['tbl']}', g = '${c['gid']}', f = '${c['field']}';
        await _ctl(x, '1');
        try {
          if (f.startsWith('!') || choice == 'dismiss') {
            // لا إجراء تلقائي على القيود: المعالجة بقيد عكسي موثَّق يدويًا
          } else if (f == '*deleted*') {
            if (choice == 'keep') {
              final rows = await x.rawQuery('SELECT * FROM $t WHERE gid=?', [g]);
              if (rows.isNotEmpty) {
                final cur = await _portable(x, t, rows.first);
                await x.rawDelete('DELETE FROM sync_tomb WHERE tbl=? AND gid=?', [t, g]);
                await _setBase(x, t, g, cur);
                await _emit(x, {'t': t, 'g': g, 'k': 'u', 'v': cur}, force: true);
              }
            } else {
              await x.rawDelete('DELETE FROM $t WHERE gid=?', [g]);
              await x.rawDelete('DELETE FROM sync_base WHERE tbl=? AND gid=?', [t, g]);
              await x.rawInsert('INSERT OR REPLACE INTO sync_tomb(tbl,gid,at) VALUES(?,?,?)', [t, g, nowStr()]);
              await _emit(x, {'t': t, 'g': g, 'k': 'd'}, force: true);
            }
          } else {
            final val = jsonDecode((choice == 'mine' ? c['local_v'] : c['remote_v']) as String);
            if (choice == 'theirs') {
              if (SyncSpec.tables[t]!.containsKey(f)) {
                await x.rawInsert('INSERT OR REPLACE INTO sync_fkwait(tbl,gid,col,refgid) VALUES(?,?,?,?)', [t, g, f, val]);
                await _resolveFk(x);
              } else {
                await x.update(t, {f: val}, where: 'gid=?', whereArgs: [g]);
              }
            }
            final b = await _base(x, t, g) ?? <String, Object?>{};
            b[f] = val;
            await _setBase(x, t, g, b);
            await _emit(x, {'t': t, 'g': g, 'k': 'u', 'v': {f: val}}, force: true);
          }
          await x.update('sync_conflicts', {'resolved': 1}, where: 'id=?', whereArgs: [id]);
          await DB.audit(x, 'sync_resolve', '$t/$f', choice);
        } finally {
          await _ctl(x, '0');
        }
      });

  // ───────────────────────── الأجهزة والإلغاء ─────────────────────────
  static Future<List<Rw>> devices([List<DriveFile>? files]) async {
    files ??= await DriveApi.list(prefix: 'dev-$company-');
    final out = <Rw>[];
    for (final f in files.where((f) => f.name.startsWith('dev-$company-'))) {
      try {
        final j = jsonDecode(utf8.decode(await _open(await DriveApi.download(f)))) as Map<String, dynamic>;
        out.add({...j, 'me': j['dev'] == dev});
      } catch (e) {
        debugPrint('devfile ${f.name}: $e');
      }
    }
    return out;
  }

  static Future<void> _publishDev(List<DriveFile> files) async {
    final last = Cfg.get('sync_dev_pub');
    if (last.isNotEmpty && DateTime.now().difference(DateTime.tryParse(last) ?? DateTime(2000)).inMinutes < 10) return;
    final cur = <String, int>{for (final r in await DB.db.query('sync_cursor')) '${r['dev']}': r['seq'] as int};
    final sent = Sqflite.firstIntValue(await DB.db.rawQuery("SELECT MAX(seq) FROM sync_outbox WHERE state='sent'")) ?? 0;
    final j = {'dev': dev, 'name': Cfg.get('sync_dev_name'), 'seen': nowStr(), 'sent': sent, 'cursors': cur, 'v': 1};
    final name = 'dev-$company-$dev';
    final old = files.where((f) => f.name == name).toList();
    await DriveApi.upload(name, await _seal(utf8.encode(jsonEncode(j)), kind: CryptoBox.kSync), replaceId: old.isEmpty ? null : old.first.id);
    await Cfg.set('sync_dev_pub', DateTime.now().toIso8601String());
  }

  /// إلغاء جهاز: يضع علامة rev تجعله يتوقف عند مزامنته التالية. (للتأمين الكامل غيّر كلمة مرور المزامنة — تدوير المفتاح غير منفّذ بعد)
  static Future<void> revoke(String devId) => Gate.run(t('إلغاء جهاز|Revoke device'), () async {
        if (devId == dev) throw Exception(t('لا يمكن إلغاء هذا الجهاز من نفسه؛ استخدم "إيقاف المزامنة".|Cannot revoke this device from itself; use "Turn sync off".'));
        final files = await DriveApi.list();
        await DriveApi.upload('rev-$company-$devId', await _seal(utf8.encode(jsonEncode({'dev': devId, 'by': dev, 'at': nowStr()}))));
        for (final f in files.where((f) => f.name == 'dev-$company-$devId')) {
          await DriveApi.delete(f.id);
        }
        await DB.audit(DB.db, 'sync_revoke', devId, '');
      });

  static Future<void> _checkRevoked(List<DriveFile> files) async {
    if (files.any((f) => f.name == 'rev-$company-$dev')) {
      await _disableLocal();
      await Cfg.set('sync_note', 'revoked');
      throw Exception(t('أُلغي هذا الجهاز من الحساب — أُوقفت المزامنة عليه.|This device was revoked — sync stopped on it.'));
    }
  }

  static Future<void> _disableLocal() async {
    await Cfg.set('sync_on', '0');
    await Cfg.set('sync_pause', '0');
    state.value = 'idle';
  }

  /// بعد استعادة نسخة احتياطية على جهاز مزامن: الاستعادة "رجوع بالزمن" لهذا الجهاز فقط، فنوقف المزامنة ونغيّر معرف الجهاز
  /// (حتى لا يتكرر ترقيم العمليات فتُتجاهل عمليات جديدة بصمت) ثم يختار المستخدم صراحةً إعادة الانضمام أو تأسيس مزامنة جديدة.
  static Future<void> _afterRestore() async {
    await DB.db.transaction((x) async {
      await _ctl(x, '1');
      for (final t in ['sync_outbox', 'sync_dirty', 'sync_fkwait']) {
        await x.rawDelete('DELETE FROM $t');
      }
      await _ctl(x, '0');
    });
    await Cfg.set('sync_on', '0');
    await Cfg.set('sync_dev', _hex(4));
    await Cfg.set('sync_note', 'restored');
    await DB.audit(DB.db, 'sync_off_after_restore', '', '');
  }

  // ───────────────────────── التفعيل والانضمام واللقطات ─────────────────────────
  static Future<void> _resetLocalState(DatabaseExecutor x, {bool keepInbox = false}) async {
    for (final t in ['sync_outbox', 'sync_dirty', 'sync_fkwait', 'sync_conflicts', 'sync_cursor', if (!keepInbox) 'sync_inbox', 'sync_base', if (!keepInbox) 'sync_tomb']) {
      await x.rawDelete('DELETE FROM $t');
    }
  }

  static Future<void> _initBase(DatabaseExecutor x) async {
    await _ctl(x, '1');
    try {
      await _resetLocalState(x);
      for (final t in SyncSpec.tables.keys) {
        for (final r in await x.rawQuery('SELECT * FROM $t')) {
          final g = r['gid'] as String?;
          if (g != null) await _setBase(x, t, g, await _portable(x, t, r));
        }
      }
    } finally {
      await _ctl(x, '0');
    }
  }

  /// أول جهاز: ينشئ "شركة مزامنة" جديدة ويرفع لقطة مشفرة. بيانات المستخدم لا تتغير.
  static Future<void> createCompany({required String deviceName, required String pass}) => Gate.run(t('تفعيل المزامنة|Enable sync'), () async {
        if (!GoogleSync.linked) throw Exception(t('اربط حساب Google أولًا.|Link a Google account first.'));
        if (pass.length < 8) throw Exception(t('كلمة مرور المزامنة 8 أحرف على الأقل.|Sync password must be at least 8 characters.'));
        final prev = {for (final k in ['sync_company', 'sync_salt', 'sync_dev', 'sync_dev_name', 'sync_on', 'sync_pause']) k: Cfg.get(k)};
        try {
          await Vault.put('sync_pass', pass);
          await Cfg.set('sync_company', _hex(6));
          await Cfg.set('sync_salt', base64Encode(CryptoBox.randomBytes(16)));
          await Cfg.set('sync_dev', _hex(4));
          await Cfg.set('sync_dev_name', deviceName);
          await Cfg.set('sync_pause', '0');
          await Cfg.set('sync_note', '');
          await DB.db.transaction((x) => _initBase(x));
          await Cfg.set('sync_on', '1');
          await _publishSnapshot();
          await DB.audit(DB.db, 'sync_enable', company, deviceName);
        } catch (_) {
          for (final kv in prev.entries) {
            await Cfg.set(kv.key, kv.value);
          }
          rethrow; // لا نترك التفعيل نصف مكتمل
        }
      });

  static Future<DriveFile> _publishSnapshot() async {
    final names = <String>{};
    final files = await DriveApi.list();
    names.addAll(files.map((f) => f.name));
    await _push(names);
    await DB.db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    final dbBytes = await File(DB.path).readAsBytes();
    final cursors = <String, int>{for (final r in await DB.db.query('sync_cursor')) '${r['dev']}': r['seq'] as int};
    cursors[dev] = Sqflite.firstIntValue(await DB.db.rawQuery("SELECT IFNULL(MAX(seq),0) FROM sync_outbox WHERE state='sent'")) ?? 0;
    final hdr = utf8.encode(jsonEncode({'company': company, 'dev': dev, 'at': nowStr(), 'cursors': cursors, 'schema': 5, 'app': 'ASM2026'}));
    final env = BytesBuilder()
      ..add((ByteData(4)..setUint32(0, hdr.length)).buffer.asUint8List())
      ..add(hdr)
      ..add(dbBytes);
    final sealed = await _seal(env.toBytes(), kind: CryptoBox.kSnap);
    final f = await DriveApi.upload('snap-$company-$dev-${DateTime.now().millisecondsSinceEpoch}', sealed);
    await Cfg.set('sync_last_snap', nowStr());
    // نُبقي آخر لقطتين لهذا الجهاز فقط
    final mine = (await DriveApi.list(prefix: 'snap-$company-$dev-'))..sort((a, b) => b.name.compareTo(a.name));
    for (var i = 2; i < mine.length; i++) {
      await DriveApi.delete(mine[i].id);
    }
    return f;
  }

  static Future<void> publishSnapshotNow() => Gate.run(t('رفع لقطة المزامنة|Upload sync snapshot'), () async {
        if (!enabled) throw Exception(t('المزامنة غير مفعّلة|Sync is not enabled'));
        await _publishSnapshot();
      });

  /// اللقطات المتاحة على الحساب (أحدث لقطة لكل شركة مزامنة)
  static Future<List<DriveFile>> snapshots() async {
    final all = await DriveApi.list(prefix: 'snap-');
    final seen = <String>{};
    final out = <DriveFile>[];
    for (final f in all) {
      final p = f.name.split('-');
      if (p.length == 4 && seen.add(p[1])) out.add(f);
    }
    return out;
  }

  /// جهاز جديد: ينزّل لقطة الشركة، يتحقق منها (GCM)، يستبدل قاعدته بأمان، ثم يلتقط ما بعدها بالمزامنة.
  static Future<void> joinFromSnapshot(DriveFile f, {required String pass, required String deviceName}) => Gate.run(t('الانضمام إلى شركة|Join company'), () async {
        final raw = await DriveApi.download(f);
        if (!CryptoBox.isV2(raw, CryptoBox.kSnap)) throw Exception(t('ليست لقطة مزامنة صالحة.|Not a valid sync snapshot.'));
        final plain = await CryptoBox.open(raw, pass, kind: CryptoBox.kSnap);
        final n = ByteData.sublistView(plain, 0, 4).getUint32(0);
        final hdr = jsonDecode(utf8.decode(plain.sublist(4, 4 + n))) as Map<String, dynamic>;
        final dbBytes = Uint8List.sublistView(plain, 4 + n);
        await Backup.restoreBytes(dbBytes, resetSync: false);
        await Vault.put('sync_pass', pass);
        await Cfg.set('sync_company', '${hdr['company']}');
        await Cfg.set('sync_salt', base64Encode(CryptoBox.saltOf(raw)));
        await Cfg.set('sync_dev', _hex(4));
        await Cfg.set('sync_dev_name', deviceName);
        await Cfg.set('sync_pause', '0');
        await Cfg.set('sync_note', '');
        if (GoogleSync.user != null) await Cfg.set('g_email', GoogleSync.user!.email);
        await DB.db.transaction((x) async {
          await _ctl(x, '1');
          for (final t in ['sync_outbox', 'sync_dirty', 'sync_fkwait', 'sync_conflicts', 'sync_cursor']) {
            await x.rawDelete('DELETE FROM $t');
          }
          for (final e in Map<String, dynamic>.from(hdr['cursors'] as Map).entries) {
            await x.rawInsert('INSERT OR REPLACE INTO sync_cursor(dev,seq) VALUES(?,?)', [e.key, e.value]);
          }
          await _ctl(x, '0');
        });
        await Cfg.set('sync_on', '1');
        await DB.audit(DB.db, 'sync_join', '${hdr['company']}', deviceName);
        appTick.value++;
      });

  /// إيقاف المزامنة على هذا الجهاز (البيانات المحلية كما هي) — لا يحذف شيئًا من Drive
  static Future<void> turnOff() async {
    await _disableLocal();
    await DB.audit(DB.db, 'sync_disable', company, '');
  }

  static Future<void> setPaused(bool v) async {
    await Cfg.set('sync_pause', v ? '1' : '0');
    state.value = 'idle';
  }

  // ───────────────────────── المزامنة ─────────────────────────
  static Future<void> syncNow({bool silent = false}) async {
    if (!enabled) throw Exception(t('المزامنة غير مفعّلة|Sync is not enabled'));
    if (paused) throw Exception(t('المزامنة موقوفة مؤقتًا.|Sync is paused.'));
    await Gate.run(t('مزامنة|Sync'), () async {
      state.value = 'running';
      try {
        final files = await DriveApi.list();
        final names = files.map((f) => f.name).toSet();
        await _checkRevoked(files);
        await _push(names);
        final n = await _pull(files);
        if (n > 0) {
          await _push(names);
          appTick.value++;
        }
        await _publishDev(files);
        await _compact(files);
        await Cfg.set('sync_last_ok', nowStr());
        await Cfg.set('sync_last_err', '');
        state.value = 'idle';
      } on OfflineException catch (e) {
        state.value = 'offline';
        await Cfg.set('sync_last_err', '$e');
        rethrow;
      } catch (e) {
        state.value = 'error';
        await Cfg.set('sync_last_err', GoogleSync.explain(e));
        rethrow;
      }
    });
  }

  /// ضغط السجل السحابي: يحذف كل جهاز ملفاته القديمة فقط بعد أن يؤكد كل جهاز نشط تطبيقها (وبعمر لا يقل عن 14 يومًا)
  static Future<void> _compact(List<DriveFile> files) async {
    if (Cfg.get('sync_last_compact') == today()) return;
    final infos = await devices(files);
    final others = infos.where((d) => d['me'] != true).toList();
    if (others.isEmpty) return;
    var floor = 1 << 60;
    for (final d in others) {
      final c = (d['cursors'] as Map?)?['$dev'];
      floor = floor < ((c as int?) ?? 0) ? floor : ((c as int?) ?? 0);
    }
    for (final f in files.where((f) => f.name.startsWith('ops-$company-$dev-'))) {
      final p = f.name.split('-');
      if (p.length != 5) continue;
      final b = int.tryParse(p[4]) ?? 1 << 60;
      final age = DateTime.now().toUtc().difference(DateTime.tryParse(f.created) ?? DateTime.now().toUtc()).inDays;
      if (b <= floor && age >= 14) await DriveApi.delete(f.id);
    }
    await Cfg.set('sync_last_compact', today());
  }

  /// مؤقّت المزامنة التلقائية (يُستدعى من الشاشة الرئيسية): كل دقيقة عند وجود تغييرات، وكل 5 دقائق للسحب
  static void startAuto() {
    _timer?.cancel();
    var tick = 0;
    _timer = Timer.periodic(const Duration(seconds: 60), (_) async {
      tick++;
      if (!enabled || paused || Gate.current != null) return;
      final pend = await pendingCount();
      if (pend == 0 && tick % 5 != 0) return;
      try {
        await syncNow(silent: true);
      } catch (e) {
        debugPrint('auto sync: $e'); // الحالة والخطأ محفوظان في sync_last_err ويظهران في الشاشة
      }
    });
  }

  static void stopAuto() => _timer?.cancel();

  static Future<int> pendingCount() async {
    final a = Sqflite.firstIntValue(await DB.db.rawQuery('SELECT COUNT(*) FROM sync_dirty')) ?? 0;
    final b = Sqflite.firstIntValue(await DB.db.rawQuery("SELECT COUNT(*) FROM sync_outbox WHERE state='pending'")) ?? 0;
    return a + b;
  }

  static Future<List<Rw>> failed() => DB.db.query('sync_outbox', where: "state='pending' AND err IS NOT NULL", orderBy: 'seq', limit: 200);

  static Future<int> conflictCount() async => Sqflite.firstIntValue(await DB.db.rawQuery('SELECT COUNT(*) FROM sync_conflicts WHERE resolved=0')) ?? 0;
}
