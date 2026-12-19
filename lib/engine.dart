// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'crypto_box.dart';
import 'db.dart';
import 'sync_hooks.dart';

// ───────────────────────── المحاسبة ─────────────────────────
class L {
  final int acc;
  final double dr, cr;
  final String cur;
  final double fx;
  final int? party;
  final String note;
  L(this.acc, {this.dr = 0, this.cr = 0, this.cur = '', this.fx = 0, this.party, this.note = ''});
}

class Acc {
  static final Map<String, int> _ids = {};
  static void clear() => _ids.clear();

  static Future<int> id(DatabaseExecutor x, String code) async {
    final c = _ids[code];
    if (c != null) return c;
    final r = await x.query('accounts', columns: ['id'], where: 'code=?', whereArgs: [code]);
    if (r.isEmpty) throw Exception('Account $code missing');
    return _ids[code] = r.first['id'] as int;
  }

  static Future<Rw> row(DatabaseExecutor x, int id) async => (await x.query('accounts', where: 'id=?', whereArgs: [id])).first;

  static Future<int> post(DatabaseExecutor x,
      {required String date, required String type, required List<L> lines, String memo = '', String? refType, int? refId, int? project, int? reversedOf, int? branch}) async {
    final lock = Cfg.get('lock_date');
    if (lock.isNotEmpty && date.compareTo(lock) <= 0) {
      throw Exception(t('الفترة المحاسبية مغلقة حتى $lock|Accounting period is closed until $lock'));
    }
    final ls = lines.where((l) => l.dr.abs() > 0.00001 || l.cr.abs() > 0.00001).toList();
    if (ls.length < 2) throw Exception(t('قيد غير صالح|Invalid entry'));
    double d = 0, c = 0;
    for (final l in ls) {
      d += l.dr;
      c += l.cr;
    }
    if ((d - c).abs() > 0.01) throw Exception('${t('القيد غير متوازن|Entry not balanced')} ($d / $c)');
    final no = await DB.nextNo(x, 'je', 'JE');
    final eid = await x.insert('entries', {
      'no': no,
      'date': date,
      'type': type,
      'ref_type': refType,
      'ref_id': refId,
      'memo': memo,
      'branch_id': branch ?? Cfg.num('branch', 1).toInt(),
      'project_id': project,
      'status': 'posted',
      'reversed_of': reversedOf,
      'user': Session.name,
      'created_at': nowStr(),
    });
    for (final l in ls) {
      final cur = l.cur.isEmpty ? Cur.base : l.cur;
      final fx = l.cur.isEmpty ? (l.dr - l.cr) : l.fx;
      await x.insert('lines', {'entry_id': eid, 'account_id': l.acc, 'debit': r4(l.dr), 'credit': r4(l.cr), 'cur': cur, 'fx': r4(fx), 'party_id': l.party, 'note': l.note});
    }
    return eid;
  }

  static Future<int> reverse(DatabaseExecutor x, int entryId, {String? date, String memo = ''}) async {
    final e = (await x.query('entries', where: 'id=?', whereArgs: [entryId])).first;
    final ls = await x.query('lines', where: 'entry_id=?', whereArgs: [entryId]);
    final nid = await post(x,
        date: date ?? today(),
        type: 'reverse',
        memo: memo.isEmpty ? '${t('عكس قيد|Reversal of')} ${e['no']}' : memo,
        reversedOf: entryId,
        branch: e['branch_id'] as int?,
        project: e['project_id'] as int?,
        lines: [
          for (final l in ls) L(l['account_id'] as int, dr: nz(l['credit']), cr: nz(l['debit']), cur: (l['cur'] as String?) ?? Cur.base, fx: -nz(l['fx']), party: l['party_id'] as int?, note: '${l['note'] ?? ''}')
        ]);
    await x.update('entries', {'status': 'reversed'}, where: 'id=?', whereArgs: [entryId]);
    return nid;
  }

  static Future<List<Rw>> trial(DatabaseExecutor x, {String? from, String? to}) {
    final w = <String>[];
    final a = <Object?>[];
    if (from != null) {
      w.add('e.date>=?');
      a.add(from);
    }
    if (to != null) {
      w.add('e.date<=?');
      a.add(to);
    }
    return x.rawQuery(
        'SELECT a.id,a.code,a.name,a.type,a.parent_id,a.kind,a.cur, IFNULL(SUM(s.debit),0) d, IFNULL(SUM(s.credit),0) c, IFNULL(SUM(s.fx),0) fx FROM accounts a LEFT JOIN (SELECT l.account_id,l.debit,l.credit,l.fx FROM lines l JOIN entries e ON e.id=l.entry_id ${w.isEmpty ? '' : 'WHERE ${w.join(' AND ')}'}) s ON s.account_id=a.id GROUP BY a.id ORDER BY a.code',
        a);
  }

  static Future<double> bal(DatabaseExecutor x, int acc, {String? from, String? to}) async {
    final r = await x.rawQuery(
        'SELECT IFNULL(SUM(l.debit-l.credit),0) b FROM lines l JOIN entries e ON e.id=l.entry_id WHERE l.account_id=?${from != null ? ' AND e.date>=?' : ''}${to != null ? ' AND e.date<=?' : ''}',
        [acc, if (from != null) from, if (to != null) to]);
    return nz(r.first['b']);
  }

  static Future<List<Rw>> cashAccounts(DatabaseExecutor x) => x.rawQuery(
      "SELECT a.id,a.code,a.name,a.kind,a.cur, IFNULL(SUM(l.fx),0) fx, IFNULL(SUM(l.debit-l.credit),0) base FROM accounts a LEFT JOIN lines l ON l.account_id=a.id WHERE a.kind IN ('cash','bank') AND a.active=1 GROUP BY a.id ORDER BY a.kind, a.id");

  static Future<double> partyBal(DatabaseExecutor x, int pid) async => nz((await x.rawQuery('SELECT IFNULL(SUM(debit-credit),0) b FROM lines WHERE party_id=?', [pid])).first['b']);

  static Future<List<Rw>> partyBalByCur(DatabaseExecutor x, int pid) => x.rawQuery('SELECT cur, SUM(fx) fx, SUM(debit-credit) base FROM lines WHERE party_id=? GROUP BY cur HAVING ABS(SUM(fx))>0.0001', [pid]);
}

// ───────────────────────── المخزون ─────────────────────────
class Stock {
  static Future<double> qty(DatabaseExecutor x, int pid, {int? wh}) async {
    final r = await x.rawQuery('SELECT IFNULL(SUM(qty),0) q FROM moves WHERE product_id=?${wh != null ? ' AND wh_id=?' : ''}', [pid, if (wh != null) wh]);
    return nz(r.first['q']);
  }

  static Future<void> move(DatabaseExecutor x, {required int pid, required int wh, required double qty, required double cost, required String type, String? refType, int? refId, String note = '', String? date}) async {
    await x.insert('moves', {'date': date ?? today(), 'product_id': pid, 'wh_id': wh, 'qty': qty, 'cost': cost, 'type': type, 'ref_type': refType, 'ref_id': refId, 'note': note});
  }

  /// استلام مع تحديث متوسط التكلفة المرجح
  static Future<void> receive(DatabaseExecutor x, {required int pid, required int wh, required double qty, required double unitCost, required String type, String? refType, int? refId, String? date}) async {
    final cur = await Stock.qty(x, pid);
    final pr = (await x.query('products', where: 'id=?', whereArgs: [pid])).first;
    final oc = nz(pr['cost']);
    final nc = cur <= 0 ? unitCost : (cur * oc + qty * unitCost) / (cur + qty);
    await x.update('products', {'cost': r4(nc)}, where: 'id=?', whereArgs: [pid]);
    await move(x, pid: pid, wh: wh, qty: qty, cost: unitCost, type: type, refType: refType, refId: refId, date: date);
  }

  static Future<void> transfer(int pid, int from, int to, double q) => DB.db.transaction<void>((x) async {
        if (from == to) throw Exception(t('اختر مستودعين مختلفين|Choose different warehouses'));
        if (q <= 0) throw Exception(t('كمية غير صالحة|Invalid quantity'));
        final av = await qty(x, pid, wh: from);
        if (av + 1e-9 < q && !Cfg.on('neg_stock')) throw Exception(t('الكمية غير كافية (المتاح ${fmt(av)})|Insufficient stock (available ${fmt(av)})'));
        final pr = (await x.query('products', where: 'id=?', whereArgs: [pid])).first;
        final c = nz(pr['cost']);
        await move(x, pid: pid, wh: from, qty: -q, cost: c, type: 'transfer_out', refType: 'transfer');
        await move(x, pid: pid, wh: to, qty: q, cost: c, type: 'transfer_in', refType: 'transfer');
        await DB.audit(x, 'transfer', '${pr['name']}', '$q: $from→$to');
      });

  /// إتلاف مخزون: خروج بالتكلفة وقيد خسارة
  static Future<void> writeOff(int pid, int wh, double q, String reason) => DB.db.transaction<void>((x) async {
        if (q <= 0) throw Exception(t('كمية غير صالحة|Invalid quantity'));
        final av = await qty(x, pid, wh: wh);
        if (av + 1e-9 < q && !Cfg.on('neg_stock')) throw Exception(t('الكمية غير كافية (المتاح ${fmt(av)})|Insufficient stock (available ${fmt(av)})'));
        final pr = (await x.query('products', where: 'id=?', whereArgs: [pid])).first;
        final c = nz(pr['cost']);
        await move(x, pid: pid, wh: wh, qty: -q, cost: c, type: 'damage', refType: 'damage', note: reason);
        final v = r4(q * c);
        if (v > 0) {
          final inv = await Acc.id(x, '1400'), loss = await Acc.id(x, '5970');
          await Acc.post(x, date: today(), type: 'adjust', memo: '${t('إتلاف مخزون|Stock write-off')} ${pr['name']} - $reason', lines: [L(loss, dr: v), L(inv, cr: v)]);
        }
        await DB.audit(x, 'stock_damage', '${pr['name']}', '$q $reason');
      });

  /// جرد: counted = {productId: countedQty}
  static Future<int> count(int wh, Map<int, double> counted) => DB.db.transaction<int>((x) async {
        int n = 0;
        double gain = 0;
        for (final e in counted.entries) {
          final cur = await qty(x, e.key, wh: wh);
          final diff = e.value - cur;
          if (diff.abs() < 1e-9) continue;
          final pr = (await x.query('products', where: 'id=?', whereArgs: [e.key])).first;
          final c = nz(pr['cost']);
          await move(x, pid: e.key, wh: wh, qty: diff, cost: c, type: 'count', refType: 'count', note: '${t('تسوية جرد|Count adjustment')}');
          gain += diff * c;
          n++;
        }
        gain = r4(gain);
        if (gain.abs() > 0.0001) {
          final inv = await Acc.id(x, '1400'), diffA = await Acc.id(x, '5970');
          await Acc.post(x, date: today(), type: 'adjust', memo: t('تسوية جرد المخزون|Stock count adjustment'), lines: [L(inv, dr: gain > 0 ? gain : 0, cr: gain < 0 ? -gain : 0), L(diffA, dr: gain < 0 ? -gain : 0, cr: gain > 0 ? gain : 0)]);
        }
        await DB.audit(x, 'stock_count', 'wh:$wh', '$n items');
        return n;
      });
}

// ───────────────────────── الفواتير والسندات ─────────────────────────
class LineIn {
  int? pid;
  String name, unitName;
  double qty, factor, price, disc;
  int unitIdx;
  bool taxFree;
  LineIn({this.pid, required this.name, this.qty = 1, this.unitIdx = 1, this.factor = 1, this.price = 0, this.disc = 0, this.taxFree = false, this.unitName = ''});
  double get total => qty * price - disc;
}

class PayIn {
  final int acc;
  final double amount;
  final String method;
  PayIn(this.acc, this.amount, this.method);
}

class Pay {
  static Future<void> recalc(DatabaseExecutor x, int invId) async {
    final s = nz((await x.rawQuery('SELECT IFNULL(SUM(amount),0) s FROM allocs WHERE invoice_id=?', [invId])).first['s']);
    await x.update('invoices', {'paid': r4(s)}, where: 'id=?', whereArgs: [invId]);
    var left = s;
    for (final i in await x.query('installments', where: "invoice_id=? AND status!='cancelled'", whereArgs: [invId], orderBy: 'due, id')) {
      final a = nz(i['amount']);
      final pd = left >= a ? a : (left < 0 ? 0.0 : left);
      left = left - pd;
      await x.update('installments', {'paid': r4(pd), 'status': pd >= a - 0.005 ? 'paid' : 'open'}, where: 'id=?', whereArgs: [i['id']]);
    }
  }

  static Future<int> save(DatabaseExecutor x,
      {required String kind, required int partyId, required int accountId, required double amount, double? rate, String? date, int? invoiceId, String method = 'cash', String note = '', int? shiftId}) async {
    if (amount <= 0) throw Exception(t('المبلغ غير صالح|Invalid amount'));
    final acc = await Acc.row(x, accountId);
    final cur = ((acc['cur'] as String?) ?? '').isEmpty ? Cur.base : acc['cur'] as String;
    final rt = rate ?? await Cur.rate(x, cur);
    final party = (await x.query('parties', where: 'id=?', whereArgs: [partyId])).first;
    final d = date ?? today();
    final types = kind == 'in' ? ['sale', 'purchase_return'] : ['purchase', 'sale_return'];
    List<Rw> invs;
    if (invoiceId != null) {
      invs = await x.query('invoices', where: "id=? AND status='posted'", whereArgs: [invoiceId]);
    } else {
      invs = await x.query('invoices',
          where: "party_id=? AND status='posted' AND cur=? AND type IN (${types.map((e) => "'$e'").join(',')}) AND total-paid>0.005", whereArgs: [partyId, cur], orderBy: 'date, id');
    }
    final no = await DB.nextNo(x, 'pay_$kind', kind == 'in' ? 'RC' : 'PV');
    final pid = await x.insert('payments', {
      'no': no, 'date': d, 'kind': kind, 'party_id': partyId, 'account_id': accountId, 'cur': cur, 'rate': rt, 'amount': amount, 'method': method, 'note': note,
      'status': 'posted', 'user': Session.name, 'shift_id': shiftId, 'created_at': nowStr()
    });
    double left = amount, allocBase = 0;
    String partyAcc = '';
    for (final inv in invs) {
      if (left <= 0.00001) break;
      if ((inv['cur'] as String?) != cur) continue;
      final rem = nz(inv['total']) - nz(inv['paid']);
      if (rem <= 0.00001) continue;
      final take = left < rem ? left : rem;
      await x.insert('allocs', {'payment_id': pid, 'invoice_id': inv['id'], 'amount': r4(take)});
      allocBase += take * nz(inv['rate']);
      left -= take;
      if (partyAcc.isEmpty) partyAcc = (inv['type'] == 'sale' || inv['type'] == 'sale_return') ? '1300' : '2100';
      await recalc(x, inv['id'] as int);
    }
    if (partyAcc.isEmpty) {
      final ty = party['type'];
      partyAcc = kind == 'in' ? (ty == 'supplier' ? '2100' : '1300') : (ty == 'customer' ? '1300' : '2100');
    }
    final partyBase = r4(allocBase + left * rt);
    final cashBase = r4(amount * rt);
    final diff = r4(cashBase - partyBase);
    final pa = await Acc.id(x, partyAcc);
    final gain = await Acc.id(x, '4400'), loss = await Acc.id(x, '5950');
    List<L> js;
    if (kind == 'in') {
      js = [
        L(accountId, dr: cashBase, cur: cur, fx: amount),
        L(pa, cr: partyBase, cur: cur, fx: -amount, party: partyId),
        if (diff > 0) L(gain, cr: diff),
        if (diff < 0) L(loss, dr: -diff),
      ];
    } else {
      js = [
        L(accountId, cr: cashBase, cur: cur, fx: -amount),
        L(pa, dr: partyBase, cur: cur, fx: amount, party: partyId),
        if (diff > 0) L(loss, dr: diff),
        if (diff < 0) L(gain, cr: -diff),
      ];
    }
    final eid = await Acc.post(x, date: d, type: kind == 'in' ? 'receipt' : 'payment', memo: '${kind == 'in' ? t('سند قبض|Receipt') : t('سند صرف|Payment')} $no - ${party['name']}', refType: 'payment', refId: pid, lines: js);
    await x.update('payments', {'entry_id': eid}, where: 'id=?', whereArgs: [pid]);
    await DB.audit(x, kind == 'in' ? 'receipt' : 'payment', no, '${fmt(amount)} $cur ${party['name']}');
    return pid;
  }

  static Future<void> cancel(DatabaseExecutor x, int payId) async {
    final pm = (await x.query('payments', where: 'id=?', whereArgs: [payId])).first;
    if (pm['status'] == 'cancelled') return;
    final al = await x.query('allocs', where: 'payment_id=?', whereArgs: [payId]);
    if (pm['entry_id'] != null) await Acc.reverse(x, pm['entry_id'] as int);
    await x.delete('allocs', where: 'payment_id=?', whereArgs: [payId]);
    for (final a in al) {
      await recalc(x, a['invoice_id'] as int);
    }
    await x.update('payments', {'status': 'cancelled'}, where: 'id=?', whereArgs: [payId]);
    await DB.audit(x, 'cancel_payment', '${pm['no']}', '${pm['amount']}');
  }
}

class Trade {
  static String warn = '';
  static const docTypes = ['quote', 'sale_order', 'purchase_order'];
  static String pfx(String type) => Cfg.get('pfx_$type', const {'sale': 'S', 'purchase': 'P', 'sale_return': 'SR', 'purchase_return': 'PR', 'quote': 'Q', 'sale_order': 'SO', 'purchase_order': 'PO'}[type] ?? 'X');

  static Future<int> saveInvoice({
    required String type,
    required String date,
    String due = '',
    required int partyId,
    required int whId,
    required String cur,
    required double rate,
    required List<LineIn> lines,
    double discount = 0,
    double taxPct = 0,
    double shipping = 0,
    String note = '',
    List<PayIn> pays = const [],
    bool post = true,
    int? project,
    String coupon = '',
    int? refInv,
    int instCount = 0,
    int instDays = 30,
    int? agentId,
  }) => DB.db.transaction<int>((x) => saveInvoiceTx(x, type: type, date: date, due: due, partyId: partyId, whId: whId, cur: cur, rate: rate, lines: lines, discount: discount, taxPct: taxPct, shipping: shipping, note: note, pays: pays, post: post, project: project, coupon: coupon, refInv: refInv, instCount: instCount, instDays: instDays, agentId: agentId));

  /// يحفظ فاتورة/مستندًا داخل معاملة قائمة (تُستعمل أيضًا في التعديل).
  static Future<int> saveInvoiceTx(
    DatabaseExecutor x, {
    required String type,
    required String date,
    String due = '',
    required int partyId,
    required int whId,
    required String cur,
    required double rate,
    required List<LineIn> lines,
    double discount = 0,
    double taxPct = 0,
    double shipping = 0,
    String note = '',
    List<PayIn> pays = const [],
    bool post = true,
    int? project,
    String coupon = '',
    int? refInv,
    int instCount = 0,
    int instDays = 30,
    int? agentId,
  }) async {
      warn = '';
      final isDoc = docTypes.contains(type);
      final doPost = post && !isDoc;
      if (lines.isEmpty) throw Exception(t('أضف صنفًا واحدًا على الأقل|Add at least one item'));
      if (rate <= 0) throw Exception(t('سعر الصرف غير صالح|Invalid exchange rate'));
      final prods = <int, Rw>{};
      double sub = 0, taxable = 0;
      for (final l in lines) {
        if (l.qty <= 0) throw Exception(t('كمية غير صالحة|Invalid quantity'));
        sub += l.total;
        Rw? pr;
        if (l.pid != null) {
          pr = prods[l.pid!];
          if (pr == null) {
            pr = (await x.query('products', where: 'id=?', whereArgs: [l.pid])).first;
            prods[l.pid!] = pr;
          }
        }
        if (pr == null || nz(pr['tax_free']) == 0) taxable += l.total;
      }
      final net = sub - discount;
      if (net < -0.0001) throw Exception(t('الخصم أكبر من الإجمالي|Discount exceeds subtotal'));
      final ratio = sub == 0 ? 1.0 : net / sub;
      final tax = r4(taxable * ratio * taxPct / 100);
      final total = r4(net + tax + shipping);
      bool isStock(LineIn l) => l.pid != null && prods[l.pid!]!['kind'] != 'service';

      if (doPost && type == 'sale' && !Cfg.on('neg_stock')) {
        final need = <int, double>{};
        for (final l in lines) {
          if (isStock(l)) need[l.pid!] = (need[l.pid!] ?? 0) + l.qty * l.factor;
        }
        for (final e in need.entries) {
          final av = await Stock.qty(x, e.key, wh: whId);
          if (av + 1e-9 < e.value) {
            throw Exception(t('الكمية غير كافية للصنف ${prods[e.key]!['name']} (المتاح ${fmt(av)})|Insufficient stock for ${prods[e.key]!['name']} (available ${fmt(av)})'));
          }
        }
      }
      if (doPost && type == 'sale') {
        final party = (await x.query('parties', where: 'id=?', whereArgs: [partyId])).first;
        final lim = nz(party['credit_limit']);
        if (lim > 0) {
          final paidNow = pays.fold<double>(0, (a, b) => a + b.amount);
          final after = await Acc.partyBal(x, partyId) + (total - paidNow) * rate;
          if (after > lim + 0.01) {
            final m = t('تجاوز الحد الائتماني للعميل (${fmt(after)} > ${fmt(lim)})|Credit limit exceeded (${fmt(after)} > ${fmt(lim)})');
            if (Cfg.on('block_credit')) throw Exception(m);
            warn = m;
          }
        }
      }

      if (doPost && type == 'sale') {
        final low = <String>[];
        for (final l in lines) {
          if (isStock(l)) {
            final c = nz(prods[l.pid!]!['cost']);
            if (c > 0 && (l.price - l.disc / l.qty) / l.factor * rate < c - 0.0001) low.add(l.name);
          }
        }
        if (low.isNotEmpty) warn = '${warn.isEmpty ? '' : '$warn\n'}${t('بيع بأقل من التكلفة: |Selling below cost: ')}${low.join('، ')}';
        final dup = await x.rawQuery("SELECT COUNT(*) n FROM invoices WHERE party_id=? AND type='sale' AND status='posted' AND date=? AND ABS(total-?)<0.005 AND created_at>=?", [partyId, date, total, DateTime.now().subtract(const Duration(minutes: 10)).toString().substring(0, 19)]);
        if (nz(dup.first['n']) > 0) warn = '${warn.isEmpty ? '' : '$warn\n'}${t('تنبيه: فاتورة مشابهة سُجّلت قبل دقائق (قد تكون مكررة)|Similar invoice posted minutes ago (possible duplicate)')}';
      }

      final netL = [for (final l in lines) l.total * ratio];
      double stockNet = 0;
      for (var i = 0; i < lines.length; i++) {
        if (isStock(lines[i])) stockNet += netL[i];
      }
      double costOf(int i) {
        final l = lines[i];
        if (!isStock(l)) return 0;
        final qb = l.qty * l.factor;
        if (type == 'purchase') {
          final sh = stockNet > 0 ? shipping * netL[i] / stockNet : 0.0;
          return r4((netL[i] + sh) * rate / qb);
        }
        return nz(prods[l.pid!]!['cost']);
      }

      final no = await DB.nextNo(x, 'inv_$type', pfx(type));
      final id = await x.insert('invoices', {
        'no': no, 'type': type, 'date': date, 'due': due, 'party_id': partyId, 'wh_id': whId, 'cur': cur, 'rate': rate, 'subtotal': r4(sub), 'discount': discount, 'tax_pct': taxPct,
        'tax': tax, 'shipping': shipping, 'total': total, 'paid': 0, 'status': isDoc ? 'open' : (doPost ? 'posted' : 'draft'), 'note': note,
        'branch_id': Cfg.num('branch', 1).toInt(), 'project_id': project, 'coupon': coupon, 'ref_inv': refInv, 'user': Session.name, 'created_at': nowStr(), 'agent_id': agentId
      });
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        await x.insert('inv_lines', {'invoice_id': id, 'product_id': l.pid, 'name': l.name, 'qty': l.qty, 'unit_idx': l.unitIdx, 'factor': l.factor, 'price': l.price, 'disc': l.disc, 'cost': costOf(i), 'total': r4(l.total)});
      }
      if (!doPost) {
        await DB.audit(x, 'invoice_$type', no, '${fmt(total)} $cur');
        return id;
      }

      final netB = r4(net * rate), taxB = r4(tax * rate), shipB = r4(shipping * rate);
      final arA = await Acc.id(x, '1300'), apA = await Acc.id(x, '2100'), invA = await Acc.id(x, '1400');
      final vatOut = await Acc.id(x, '2200'), vatIn = await Acc.id(x, '1600'), oth = await Acc.id(x, '4300'), cg = await Acc.id(x, '5100'), gen = await Acc.id(x, '5900'), dif = await Acc.id(x, '5970');
      List<L> js;
      if (type == 'sale' || type == 'sale_return') {
        double cogs = 0;
        for (var i = 0; i < lines.length; i++) {
          final l = lines[i];
          if (!isStock(l)) continue;
          final qb = l.qty * l.factor;
          final c = costOf(i);
          cogs += c * qb;
          await Stock.move(x, pid: l.pid!, wh: whId, qty: type == 'sale' ? -qb : qb, cost: c, type: type, refType: 'invoice', refId: id, date: date);
        }
        cogs = r4(cogs);
        final sales = await Acc.id(x, type == 'sale' ? '4100' : '4200');
        final totB = r4(netB + taxB + shipB);
        if (type == 'sale') {
          js = [
            L(arA, dr: totB, cur: cur, fx: total, party: partyId),
            L(sales, cr: netB, cur: cur, fx: -net),
            L(vatOut, cr: taxB, cur: cur, fx: -tax),
            L(oth, cr: shipB, cur: cur, fx: -shipping),
            L(cg, dr: cogs),
            L(invA, cr: cogs),
          ];
        } else {
          js = [
            L(arA, cr: totB, cur: cur, fx: -total, party: partyId),
            L(sales, dr: netB, cur: cur, fx: net),
            L(vatOut, dr: taxB, cur: cur, fx: tax),
            L(oth, dr: shipB, cur: cur, fx: shipping),
            L(cg, cr: cogs),
            L(invA, dr: cogs),
          ];
        }
      } else if (type == 'purchase') {
        double invB = 0, expB = 0;
        for (var i = 0; i < lines.length; i++) {
          final l = lines[i];
          if (isStock(l)) {
            final sh = stockNet > 0 ? shipping * netL[i] / stockNet : 0.0;
            invB += r4((netL[i] + sh) * rate);
            await Stock.receive(x, pid: l.pid!, wh: whId, qty: l.qty * l.factor, unitCost: costOf(i), type: type, refType: 'invoice', refId: id, date: date);
          } else {
            expB += r4(netL[i] * rate);
          }
        }
        if (stockNet <= 0) expB += shipB;
        invB = r4(invB);
        expB = r4(expB);
        final apB = r4(invB + expB + taxB);
        js = [L(invA, dr: invB), L(gen, dr: expB), L(vatIn, dr: taxB, cur: cur, fx: tax), L(apA, cr: apB, cur: cur, fx: -total, party: partyId)];
      } else {
        double invB = 0, expB = 0;
        for (var i = 0; i < lines.length; i++) {
          final l = lines[i];
          if (isStock(l)) {
            final qb = l.qty * l.factor;
            final c = nz(prods[l.pid!]!['cost']);
            invB += c * qb;
            await Stock.move(x, pid: l.pid!, wh: whId, qty: -qb, cost: c, type: type, refType: 'invoice', refId: id, date: date);
          } else {
            expB += r4(netL[i] * rate);
          }
        }
        invB = r4(invB);
        expB = r4(expB);
        final apB = r4(netB + taxB + shipB);
        final rem = r4(apB - taxB - invB - expB);
        js = [
          L(apA, dr: apB, cur: cur, fx: total, party: partyId),
          L(vatIn, cr: taxB, cur: cur, fx: -tax),
          L(invA, cr: invB),
          L(gen, cr: expB),
          L(dif, cr: rem > 0 ? rem : 0, dr: rem < 0 ? -rem : 0),
        ];
      }
      final eid = await Acc.post(x, date: date, type: type, memo: '${t('فاتورة|Invoice')} $no', refType: 'invoice', refId: id, project: project, lines: js);
      await x.update('invoices', {'entry_id': eid}, where: 'id=?', whereArgs: [id]);

      final isIn = type == 'sale' || type == 'purchase_return';
      for (final pm in pays) {
        if (pm.amount > 0.0001) {
          await Pay.save(x, kind: isIn ? 'in' : 'out', partyId: partyId, accountId: pm.acc, amount: pm.amount, date: date, invoiceId: id, method: pm.method, shiftId: await _openShift(x));
        }
      }
      if (instCount > 0) {
        final paid = nz((await x.query('invoices', columns: ['paid'], where: 'id=?', whereArgs: [id])).first['paid']);
        final rest = r4(total - paid);
        if (rest > 0.005) {
          final each = r4(rest / instCount);
          var dt = DateTime.tryParse(due.isEmpty ? date : due) ?? DateTime.now();
          double given = 0;
          for (var k = 0; k < instCount; k++) {
            final a = k == instCount - 1 ? r4(rest - given) : each;
            given += a;
            await x.insert('installments', {'party_id': partyId, 'invoice_id': id, 'cur': cur, 'due': DateFormat('yyyy-MM-dd', 'en').format(dt), 'amount': a, 'note': '${k + 1}/$instCount'});
            dt = dt.add(Duration(days: instDays));
          }
        }
      }
      await DB.audit(x, 'invoice_$type', no, '${fmt(total)} $cur');
      return id;
  }

  static Future<int?> _openShift(DatabaseExecutor x) async {
    final r = await x.query('shifts', where: "status='open' AND user=?", whereArgs: [Session.name], limit: 1);
    return r.isEmpty ? null : r.first['id'] as int;
  }

  /// تعديل فاتورة: إلغاء القديمة (عكس القيود والمخزون والسندات) وإنشاء الجديدة في معاملة واحدة، فإن فشل التعديل تبقى القديمة كما هي.
  static Future<int> editInvoice(int oldId, {
    required String type,
    required String date,
    String due = '',
    required int partyId,
    required int whId,
    required String cur,
    required double rate,
    required List<LineIn> lines,
    double discount = 0,
    double taxPct = 0,
    double shipping = 0,
    String note = '',
    List<PayIn> pays = const [],
    bool post = true,
    int? project,
    String coupon = '',
    int? refInv,
    int instCount = 0,
    int instDays = 30,
    int? agentId,
  }) => DB.db.transaction<int>((x) async {
        final old = (await x.query('invoices', where: 'id=?', whereArgs: [oldId])).first;
        await cancelTx(x, oldId);
        final id = await saveInvoiceTx(x, type: type, date: date, due: due, partyId: partyId, whId: whId, cur: cur, rate: rate, lines: lines, discount: discount, taxPct: taxPct, shipping: shipping, note: note, pays: pays, post: post, project: project, coupon: coupon, refInv: refInv, instCount: instCount, instDays: instDays, agentId: agentId);
        final nw = (await x.query('invoices', columns: ['no'], where: 'id=?', whereArgs: [id])).first;
        await x.update('invoices', {'note': '${old['note'] ?? ''} [${t('عُدّلت إلى|Edited into')} ${nw['no']}]'}, where: 'id=?', whereArgs: [oldId]);
        await DB.audit(x, 'edit_invoice', '${old['no']}', '→ ${nw['no']}');
        return id;
      });

  static Future<void> cancel(int id) => DB.db.transaction<void>((x) => cancelTx(x, id));

  static Future<void> cancelTx(DatabaseExecutor x, int id) async {
        final inv = (await x.query('invoices', where: 'id=?', whereArgs: [id])).first;
        if (inv['status'] == 'cancelled') return;
        if (inv['status'] == 'posted') {
          for (final r in await x.rawQuery('SELECT DISTINCT payment_id p FROM allocs WHERE invoice_id=?', [id])) {
            await Pay.cancel(x, r['p'] as int);
          }
          if (inv['entry_id'] != null) await Acc.reverse(x, inv['entry_id'] as int);
          final mv = await x.query('moves', where: "ref_type='invoice' AND ref_id=? AND type!='cancel'", whereArgs: [id]);
          for (final m in mv) {
            await Stock.move(x, pid: m['product_id'] as int, wh: m['wh_id'] as int, qty: -nz(m['qty']), cost: nz(m['cost']), type: 'cancel', refType: 'invoice', refId: id);
          }
          await x.update('installments', {'status': 'cancelled'}, where: 'invoice_id=?', whereArgs: [id]);
        }
        await x.update('invoices', {'status': 'cancelled'}, where: 'id=?', whereArgs: [id]);
        await DB.audit(x, 'cancel_invoice', '${inv['no']}', '${inv['total']}');
  }
}

// ───────────────────────── الصندوق والمصروفات والتحويلات ─────────────────────────
class Fin {
  static Future<L> cashL(DatabaseExecutor x, int acc, double base, {required bool debit}) async {
    final a = await Acc.row(x, acc);
    final c = ((a['cur'] as String?) ?? '').isEmpty ? Cur.base : a['cur'] as String;
    final rt = await Cur.rate(x, c);
    final fx = r4(base / rt);
    return debit ? L(acc, dr: base, cur: c, fx: fx) : L(acc, cr: base, cur: c, fx: -fx);
  }

  /// مصروف أو إيراد. المبلغ بعملة حساب الدفع.
  static Future<int> expense({required String kind, required int acc, required int payAcc, required double amount, String? date, String memo = '', int? project}) {
    return DB.db.transaction<int>((x) async {
      if (amount <= 0) throw Exception(t('المبلغ غير صالح|Invalid amount'));
      Trade.warn = '';
      final pa = await Acc.row(x, payAcc);
      final cur = ((pa['cur'] as String?) ?? '').isEmpty ? Cur.base : pa['cur'] as String;
      final rt = await Cur.rate(x, cur);
      final b = r4(amount * rt);
      final d = date ?? today();
      final js = kind == 'expense' ? [L(acc, dr: b), L(payAcc, cr: b, cur: cur, fx: -amount)] : [L(payAcc, dr: b, cur: cur, fx: amount), L(acc, cr: b)];
      final eid = await Acc.post(x, date: d, type: kind, memo: memo, project: project, lines: js);
      if (kind == 'expense') {
        final a = await Acc.row(x, acc);
        final bud = nz(a['budget']);
        if (bud > 0) {
          final ms = '${d.substring(0, 8)}01';
          final spent = await Acc.bal(x, acc, from: ms, to: d);
          if (spent > bud) Trade.warn = t('تجاوز ميزانية ${a['name']} (${fmt(spent)} > ${fmt(bud)})|Budget exceeded for ${a['name']} (${fmt(spent)} > ${fmt(bud)})');
        }
      }
      await DB.audit(x, kind, '$eid', '${fmt(amount)} $cur $memo');
      return eid;
    });
  }

  static Future<int> transfer({required int from, required int to, required double amount, required double amountTo, String? date, String memo = ''}) {
    return DB.db.transaction<int>((x) async {
      if (from == to) throw Exception(t('اختر حسابين مختلفين|Choose different accounts'));
      if (amount <= 0 || amountTo <= 0) throw Exception(t('المبلغ غير صالح|Invalid amount'));
      final fa = await Acc.row(x, from), ta = await Acc.row(x, to);
      final cf = ((fa['cur'] as String?) ?? '').isEmpty ? Cur.base : fa['cur'] as String;
      final ct = ((ta['cur'] as String?) ?? '').isEmpty ? Cur.base : ta['cur'] as String;
      final bf = r4(amount * await Cur.rate(x, cf)), bt = r4(amountTo * await Cur.rate(x, ct));
      final diff = r4(bf - bt);
      final gain = await Acc.id(x, '4400'), loss = await Acc.id(x, '5950');
      final eid = await Acc.post(x, date: date ?? today(), type: 'transfer', memo: memo.isEmpty ? t('تحويل|Transfer') : memo, lines: [
        L(to, dr: bt, cur: ct, fx: amountTo),
        L(from, cr: bf, cur: cf, fx: -amount),
        if (diff > 0) L(loss, dr: diff),
        if (diff < 0) L(gain, cr: -diff),
      ]);
      await DB.audit(x, 'transfer', '$eid', '${fmt(amount)} $cf → ${fmt(amountTo)} $ct');
      return eid;
    });
  }

  static Future<void> openingBalance({required int partyId, required double amount, required String cur, required bool theyOweUs, String? memo}) => DB.db.transaction<void>((x) async {
        final rt = await Cur.rate(x, cur);
        final b = r4(amount * rt);
        final party = (await x.query('parties', where: 'id=?', whereArgs: [partyId])).first;
        final acc = theyOweUs ? await Acc.id(x, '1300') : await Acc.id(x, '2100');
        final ob = await Acc.id(x, '3900');
        await Acc.post(x, date: today(), type: 'opening', memo: memo ?? '${t('رصيد افتتاحي|Opening balance')} - ${party['name']}', lines: [
          theyOweUs ? L(acc, dr: b, cur: cur, fx: amount, party: partyId) : L(acc, cr: b, cur: cur, fx: -amount, party: partyId),
          theyOweUs ? L(ob, cr: b) : L(ob, dr: b),
        ]);
      });

  static Future<void> closeYear(String from, String to) => DB.db.transaction<void>((x) async {
        final tb = await Acc.trial(x, from: from, to: to);
        final ls = <L>[];
        double net = 0;
        for (final r in tb) {
          if (r['type'] == 'revenue' || r['type'] == 'expense') {
            final b = r4(nz(r['d']) - nz(r['c']));
            if (b.abs() < 0.0001) continue;
            ls.add(L(r['id'] as int, dr: b < 0 ? -b : 0, cr: b > 0 ? b : 0));
            net += b;
          }
        }
        if (ls.isNotEmpty) {
          final re = await Acc.id(x, '3200');
          ls.add(L(re, dr: net > 0 ? net : 0, cr: net < 0 ? -net : 0));
          await Acc.post(x, date: to, type: 'closing', memo: '${t('إقفال الفترة|Period closing')} $from → $to', lines: ls);
        }
        await DB.audit(x, 'close_period', to, from);
      });
}

class Loyalty {
  static double perPoint() => Cfg.num('loyalty_per', 0);
  static double pointValue() => Cfg.num('loyalty_value', 0);

  static Future<double> earned(DatabaseExecutor x, int pid) async {
    final per = perPoint();
    if (per <= 0) return 0;
    final s = nz((await x.rawQuery("SELECT IFNULL(SUM(CASE type WHEN 'sale' THEN total*rate ELSE -total*rate END),0) s FROM invoices WHERE party_id=? AND status='posted' AND type IN ('sale','sale_return')", [pid])).first['s']);
    return (s / per).floorToDouble();
  }

  static Future<double> balance(DatabaseExecutor x, int pid) async {
    final u = nz((await x.query('parties', columns: ['points_used'], where: 'id=?', whereArgs: [pid])).first['points_used']);
    final b = await earned(x, pid) - u;
    return b < 0 ? 0 : b;
  }

  /// استبدال نقاط بخصم من رصيد العميل
  static Future<double> redeem(int pid, double points) => DB.db.transaction<double>((x) async {
        if (pointValue() <= 0) throw Exception(t('حدد قيمة النقطة من الإعدادات أولًا|Set the point value in Settings first'));
        final bal = await balance(x, pid);
        if (points <= 0 || points > bal) throw Exception(t('الرصيد المتاح ${fmt(bal, 0)} نقطة|Available ${fmt(bal, 0)} points'));
        final value = r4(points * pointValue());
        final party = (await x.query('parties', where: 'id=?', whereArgs: [pid])).first;
        final ar = await Acc.id(x, '1300'), disc = await Acc.id(x, '4200');
        await Acc.post(x, date: today(), type: 'loyalty', memo: '${t('استبدال نقاط ولاء|Loyalty redemption')} - ${party['name']}', lines: [L(disc, dr: value), L(ar, cr: value, party: pid)]);
        await x.update('parties', {'points_used': nz(party['points_used']) + points}, where: 'id=?', whereArgs: [pid]);
        await DB.audit(x, 'loyalty', '${party['name']}', '${fmt(points, 0)} → ${fmt(value)}');
        return value;
      });
}

class Recur {
  static Future<int> run() async {
    int n = 0;
    final now = DateTime.now();
    final cm = now.year * 12 + now.month;
    for (final r in await DB.db.query('recurring', where: 'active=1')) {
      final last = (r['last_run'] as String?) ?? '';
      int m = cm;
      if (last.length >= 7) {
        final y = int.tryParse(last.substring(0, 4)) ?? now.year;
        final mo = int.tryParse(last.substring(5, 7)) ?? now.month;
        m = y * 12 + mo + 1;
      }
      for (var k = m; k <= cm; k++) {
        final y = (k - 1) ~/ 12, mo = (k - 1) % 12 + 1;
        final day = (r['day'] as int? ?? 1).clamp(1, 28);
        if (k == cm && now.day < day) break;
        final ds = '$y-${mo.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
        try {
          await Fin.expense(kind: r['kind'] as String, acc: r['acc_id'] as int, payAcc: r['pay_id'] as int, amount: nz(r['amount']), date: ds, memo: '${r['memo'] ?? ''} (${t('متكرر|recurring')})');
          await DB.db.update('recurring', {'last_run': ds.substring(0, 7)}, where: 'id=?', whereArgs: [r['id']]);
          n++;
        } catch (e) {
          await DB.audit(DB.db, 'recurring_fail', '${r['id']}', '$e');
          break;
        }
      }
    }
    return n;
  }
}

// ───────────────────────── الورديات ─────────────────────────
class Shifts {
  static Future<Rw?> current() async {
    final r = await DB.db.query('shifts', where: "status='open' AND user=?", whereArgs: [Session.name], limit: 1);
    return r.isEmpty ? null : r.first;
  }

  static Future<int> open(int accId, double opening) => DB.db.insert('shifts', {'user': Session.name, 'account_id': accId, 'opened_at': nowStr(), 'opening': opening, 'status': 'open'});

  static Future<double> expected(Rw sh) async {
    final r = await DB.db.rawQuery("SELECT IFNULL(SUM(CASE kind WHEN 'in' THEN amount ELSE -amount END),0) s FROM payments WHERE shift_id=? AND account_id=? AND status='posted'", [sh['id'], sh['account_id']]);
    return nz(sh['opening']) + nz(r.first['s']);
  }

  static Future<double> close(Rw sh, double counted) => DB.db.transaction<double>((x) async {
        final exp = await expected(sh);
        final diff = r4(counted - exp);
        if (diff.abs() > 0.005) {
          final ov = await Acc.id(x, '5990');
          final cash = await Fin.cashL(x, sh['account_id'] as int, diff.abs(), debit: diff > 0);
          await Acc.post(x, date: today(), type: 'adjust', memo: t('فرق إغلاق الوردية|Shift close difference'), lines: [cash, diff > 0 ? L(ov, cr: diff) : L(ov, dr: -diff)]);
        }
        await x.update('shifts', {'closed_at': nowStr(), 'counted': counted, 'expected': exp, 'diff': diff, 'status': 'closed'}, where: 'id=?', whereArgs: [sh['id']]);
        await DB.audit(x, 'close_shift', '${sh['id']}', 'diff $diff');
        return diff;
      });
}

// ───────────────────────── الموارد البشرية ─────────────────────────
class Hr {
  static Future<int> prepare(String month) async {
    int n = 0;
    for (final e in await DB.db.query('employees', where: 'active=1')) {
      final ex = await DB.db.query('payroll', where: 'month=? AND emp_id=?', whereArgs: [month, e['id']]);
      if (ex.isNotEmpty) continue;
      final sal = nz(e['salary']);
      final att = await DB.db.rawQuery(
          "SELECT SUM(CASE WHEN status='absent' THEN 1 ELSE 0 END) ab, IFNULL(SUM(CASE WHEN status='late' THEN minutes ELSE 0 END),0) lt, IFNULL(SUM(CASE WHEN status='overtime' THEN minutes ELSE 0 END),0) ot FROM attendance WHERE emp_id=? AND date LIKE ?",
          [e['id'], '$month%']);
      final hourMin = sal / 30 / 8 / 60;
      final ded = r4(sal / 30 * nz(att.first['ab']) + hourMin * nz(att.first['lt']));
      final ot = r4(hourMin * nz(att.first['ot']) * 1.5);
      final adv = nz((await DB.db.rawQuery('SELECT IFNULL(SUM(amount-settled),0) s FROM advances WHERE emp_id=?', [e['id']])).first['s']);
      final gross = sal + nz(e['allowance']) + ot;
      final room = gross - ded;
      final take = adv < room ? adv : (room < 0 ? 0.0 : room);
      await DB.db.insert('payroll', {'month': month, 'emp_id': e['id'], 'base': sal, 'allow': nz(e['allowance']), 'overtime': ot, 'deduct': ded, 'advance': take, 'net': r4(gross - ded - take)});
      n++;
    }
    return n;
  }

  static Future<void> updateRow(int id, {double? bonus, double? overtime, double? deduct, double? advance}) async {
    final r = (await DB.db.query('payroll', where: 'id=?', whereArgs: [id])).first;
    final b = bonus ?? nz(r['bonus']), o = overtime ?? nz(r['overtime']), d = deduct ?? nz(r['deduct']), a = advance ?? nz(r['advance']);
    await DB.db.update('payroll', {'bonus': b, 'overtime': o, 'deduct': d, 'advance': a, 'net': r4(nz(r['base']) + nz(r['allow']) + b + o - d - a)}, where: 'id=?', whereArgs: [id]);
  }

  static Future<void> pay(int id, int payAcc) => DB.db.transaction<void>((x) async {
        final r = (await x.query('payroll', where: 'id=?', whereArgs: [id])).first;
        if (r['status'] == 'paid') throw Exception(t('تم الدفع مسبقًا|Already paid'));
        final emp = (await x.query('employees', where: 'id=?', whereArgs: [r['emp_id']])).first;
        final gross = nz(r['base']) + nz(r['allow']) + nz(r['bonus']) + nz(r['overtime']);
        final expense = r4(gross - nz(r['deduct']));
        final adv = nz(r['advance']);
        final net = r4(expense - adv);
        if (net < -0.0001) throw Exception(t('صافي الراتب سالب|Negative net salary'));
        final sal = await Acc.id(x, '5200'), advA = await Acc.id(x, '1700');
        final cash = await Fin.cashL(x, payAcc, net, debit: false);
        final eid = await Acc.post(x, date: today(), type: 'payroll', memo: '${t('راتب|Salary')} ${r['month']} - ${emp['name']}', lines: [L(sal, dr: expense), if (adv > 0) L(advA, cr: adv), cash]);
        var left = adv;
        for (final a in await x.query('advances', where: 'amount-settled>0.0001', orderBy: 'date, id')) {
          if (a['emp_id'] != r['emp_id'] || left <= 0) continue;
          final room = nz(a['amount']) - nz(a['settled']);
          final tk = left < room ? left : room;
          await x.update('advances', {'settled': r4(nz(a['settled']) + tk)}, where: 'id=?', whereArgs: [a['id']]);
          left -= tk;
        }
        await x.update('payroll', {'status': 'paid', 'entry_id': eid}, where: 'id=?', whereArgs: [id]);
        await DB.audit(x, 'payroll_pay', '${emp['name']}', '${r['month']} ${fmt(net)}');
      });

  static Future<void> advance(int empId, double amount, int payAcc, String note) => DB.db.transaction<void>((x) async {
        final advA = await Acc.id(x, '1700');
        final cash = await Fin.cashL(x, payAcc, amount, debit: false);
        final eid = await Acc.post(x, date: today(), type: 'advance', memo: t('سلفة موظف|Employee advance'), lines: [L(advA, dr: amount), cash]);
        await x.insert('advances', {'emp_id': empId, 'date': today(), 'amount': amount, 'entry_id': eid, 'note': note});
      });
}

// ───────────────────────── الأصول ─────────────────────────
class Assets {
  static Future<void> add({required Map<String, Object?> data, required int payAcc}) => DB.db.transaction<void>((x) async {
        final cost = nz(data['cost']);
        if (cost <= 0) throw Exception(t('التكلفة غير صالحة|Invalid cost'));
        final fa = await Acc.id(x, '1500');
        final cash = await Fin.cashL(x, payAcc, cost, debit: false);
        await Acc.post(x, date: (data['buy_date'] as String?) ?? today(), type: 'asset', memo: '${t('شراء أصل|Asset purchase')} ${data['name']}', lines: [L(fa, dr: cost), cash]);
        await x.insert('assets', data);
        await DB.audit(x, 'asset_add', '${data['name']}', fmt(cost));
      });

  static double monthly(Rw a) {
    final life = (a['life_months'] as int?) ?? 0;
    if (life <= 0) return 0;
    final cost = nz(a['cost']), sal = nz(a['salvage']), acc = nz(a['acc_dep']);
    final m = a['method'] == 'db' ? (cost - acc) * 2 / life : (cost - sal) / life;
    final room = cost - sal - acc;
    return r4(m > room ? room : m);
  }

  static Future<int> depreciate(String upToMonth) => DB.db.transaction<int>((x) async {
        int n = 0;
        final dep = await Acc.id(x, '5800'), accA = await Acc.id(x, '1590');
        final assets = await x.query('assets', where: "status='active'");
        final byMonth = <String, double>{};
        final upd = <int, Rw>{};
        for (final a0 in assets) {
          final a = Map<String, Object?>.of(a0);
          var m = (a['last_dep'] as String?) ?? '';
          var y = 0, mo = 0;
          if (m.isEmpty) {
            final bd = (a['buy_date'] as String?) ?? today();
            y = int.parse(bd.substring(0, 4));
            mo = int.parse(bd.substring(5, 7));
          } else {
            y = int.parse(m.substring(0, 4));
            mo = int.parse(m.substring(5, 7)) + 1;
            if (mo > 12) {
              mo = 1;
              y++;
            }
          }
          final tgt = int.parse(upToMonth.substring(0, 4)) * 12 + int.parse(upToMonth.substring(5, 7));
          while (y * 12 + mo <= tgt) {
            final amt = monthly(a);
            final key = '$y-${mo.toString().padLeft(2, '0')}';
            if (amt > 0.0001) {
              byMonth[key] = (byMonth[key] ?? 0) + amt;
              a['acc_dep'] = r4(nz(a['acc_dep']) + amt);
            }
            a['last_dep'] = key;
            mo++;
            if (mo > 12) {
              mo = 1;
              y++;
            }
          }
          upd[a['id'] as int] = a;
        }
        for (final e in byMonth.entries) {
          final last = DateTime(int.parse(e.key.substring(0, 4)), int.parse(e.key.substring(5, 7)) + 1, 0);
          await Acc.post(x, date: DateFormat('yyyy-MM-dd', 'en').format(last), type: 'depreciation', memo: '${t('إهلاك|Depreciation')} ${e.key}', lines: [L(dep, dr: r4(e.value)), L(accA, cr: r4(e.value))]);
          n++;
        }
        for (final a in upd.values) {
          await x.update('assets', {'acc_dep': a['acc_dep'], 'last_dep': a['last_dep']}, where: 'id=?', whereArgs: [a['id']]);
        }
        return n;
      });

  static Future<void> dispose(int id, double proceeds, int? payAcc, String status) => DB.db.transaction<void>((x) async {
        final a = (await x.query('assets', where: 'id=?', whereArgs: [id])).first;
        final cost = nz(a['cost']), accd = nz(a['acc_dep']);
        final gain = r4(proceeds - (cost - accd));
        final fa = await Acc.id(x, '1500'), accA = await Acc.id(x, '1590'), oth = await Acc.id(x, '4300'), gen = await Acc.id(x, '5900');
        final ls = <L>[L(fa, cr: cost), if (accd > 0) L(accA, dr: accd)];
        if (proceeds > 0) {
          if (payAcc == null) throw Exception(t('اختر حساب القبض|Choose receiving account'));
          ls.add(await Fin.cashL(x, payAcc, proceeds, debit: true));
        }
        if (gain > 0) ls.add(L(oth, cr: gain));
        if (gain < 0) ls.add(L(gen, dr: -gain));
        await Acc.post(x, date: today(), type: 'asset', memo: '${status == 'sold' ? t('بيع أصل|Asset sale') : t('إتلاف أصل|Asset disposal')} ${a['name']}', lines: ls);
        await x.update('assets', {'status': status}, where: 'id=?', whereArgs: [id]);
        await DB.audit(x, 'asset_$status', '${a['name']}', 'gain $gain');
      });
}

// ───────────────────────── التصنيع ─────────────────────────
class Mfg {
  static Future<int> produce({required int bomId, required double qty, required int whId, double labor = 0, double overhead = 0, double scrap = 0, int? payAcc}) => DB.db.transaction<int>((x) async {
        final bom = (await x.query('boms', where: 'id=?', whereArgs: [bomId])).first;
        final items = await x.query('bom_items', where: 'bom_id=?', whereArgs: [bomId]);
        if (items.isEmpty) throw Exception(t('قائمة المواد فارغة|BOM is empty'));
        if (qty <= 0 || scrap >= qty) throw Exception(t('كمية غير صالحة|Invalid quantity'));
        final factor = qty / (nz(bom['qty']) <= 0 ? 1 : nz(bom['qty']));
        double mat = 0;
        final no = await DB.nextNo(x, 'prod', 'MO');
        final oid = await x.insert('prod_orders', {'no': no, 'date': today(), 'bom_id': bomId, 'product_id': bom['product_id'], 'qty': qty, 'wh_id': whId, 'labor': labor, 'overhead': overhead, 'scrap': scrap, 'status': 'done'});
        for (final it in items) {
          final need = nz(it['qty']) * factor;
          final pr = (await x.query('products', where: 'id=?', whereArgs: [it['product_id']])).first;
          final av = await Stock.qty(x, it['product_id'] as int, wh: whId);
          if (av + 1e-9 < need && !Cfg.on('neg_stock')) throw Exception(t('مواد غير كافية: ${pr['name']} (المتاح ${fmt(av)})|Not enough material: ${pr['name']} (available ${fmt(av)})'));
          final c = nz(pr['cost']);
          mat += need * c;
          await Stock.move(x, pid: it['product_id'] as int, wh: whId, qty: -need, cost: c, type: 'prod_use', refType: 'prod', refId: oid);
        }
        mat = r4(mat);
        final extra = r4(labor + overhead);
        final total = r4(mat + extra);
        final good = qty - scrap;
        final unit = r4(total / good);
        await Stock.receive(x, pid: bom['product_id'] as int, wh: whId, qty: good, unitCost: unit, type: 'prod_out', refType: 'prod', refId: oid);
        final inv = await Acc.id(x, '1400');
        final ls = <L>[L(inv, dr: total), L(inv, cr: mat)];
        if (extra > 0) {
          if (payAcc == null) throw Exception(t('اختر حساب دفع العمالة والتكاليف|Choose account for labor/overhead'));
          ls.add(await Fin.cashL(x, payAcc, extra, debit: false));
        }
        final eid = await Acc.post(x, date: today(), type: 'production', memo: '${t('أمر إنتاج|Production order')} $no', refType: 'prod', refId: oid, lines: ls);
        await x.update('prod_orders', {'unit_cost': unit, 'entry_id': eid}, where: 'id=?', whereArgs: [oid]);
        await DB.audit(x, 'production', no, 'unit cost $unit');
        return oid;
      });
}

// ───────────────────────── النسخ الاحتياطي ─────────────────────────
class Backup {
  static const _legacyMagic = 'ASMENC1'; // قديم: AES-CBC بلا توثيق — يُقبل للاستعادة فقط (ترحيل بلا فقد بيانات)

  /// كلمة مرور النسخ: من التخزين الآمن (Keystore)، مع الرجوع لقيمة الإعدادات القديمة إن تعذر التخزين الآمن.
  static String get pass => Vault.get('backup_pass').isNotEmpty ? Vault.get('backup_pass') : Cfg.get('backup_pass');

  static Future<Directory> dir() async {
    final d = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'backups'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static bool _isSqlite(Uint8List b) => b.length > 16 && utf8.decode(b.sublist(0, 15), allowMalformed: true) == 'SQLite format 3';

  /// ينشئ نسخة. مع كلمة مرور: AES-256-GCM + PBKDF2 بملح عشوائي (تنسيق v2، موثَّق ضد العبث). بدونها: نسخة SQLite عادية.
  static Future<String> create({String pass = ''}) async {
    try {
      await DB.db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)'); // يضمن دخول WAL في الملف الرئيسي قبل النسخ
    } catch (e) {
      throw Exception('${t('تعذر تثبيت قاعدة البيانات قبل النسخ|Could not checkpoint the database before backup')}: $e');
    }
    final bytes = await File(DB.path).readAsBytes();
    if (!_isSqlite(bytes)) throw Exception(t('ملف قاعدة البيانات غير سليم — أُلغيت النسخة.|Database file is not valid — backup aborted.'));
    final stamp = DateFormat('yyyyMMdd_HHmmss', 'en').format(DateTime.now());
    final d = await dir();
    String path;
    if (pass.isEmpty) {
      path = p.join(d.path, 'asm_$stamp.db');
      await File(path).writeAsBytes(bytes, flush: true);
    } else {
      final sealed = await CryptoBox.seal(bytes, pass, kind: CryptoBox.kBackup);
      path = p.join(d.path, 'asm_$stamp.asmbak');
      final tmp = File('$path.part');
      await tmp.writeAsBytes(sealed, flush: true); // لا يظهر ملف غير مكتمل بالاسم النهائي
      await tmp.rename(path);
    }
    await Cfg.set('last_backup', today());
    return path;
  }

  static Future<List<File>> list() async {
    final d = await dir();
    final fs = d.listSync().whereType<File>().where((f) => f.path.endsWith('.db') || f.path.endsWith('.asmbak')).toList();
    fs.sort((a, b) => b.path.compareTo(a.path));
    return fs;
  }

  static Future<Uint8List> _plain(Uint8List raw, String path, String pass) async {
    if (!path.endsWith('.asmbak')) return raw;
    if (pass.isEmpty) throw Exception(t('أدخل كلمة مرور النسخة|Enter the backup password'));
    if (CryptoBox.isV2(raw, CryptoBox.kBackup)) return CryptoBox.open(raw, pass, kind: CryptoBox.kBackup);
    if (raw.length > _legacyMagic.length + 32 && utf8.decode(raw.sublist(0, _legacyMagic.length), allowMalformed: true) == _legacyMagic) {
      try {
        final key = enc.Key(Uint8List.fromList(sha256.convert(utf8.encode('asm-bk|$pass')).bytes));
        final iv = enc.IV(raw.sublist(_legacyMagic.length, _legacyMagic.length + 16));
        final e = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
        return Uint8List.fromList(e.decryptBytes(enc.Encrypted(raw.sublist(_legacyMagic.length + 16)), iv: iv));
      } catch (_) {
        throw Exception(t('كلمة المرور خاطئة أو النسخة تالفة|Wrong password or corrupted backup'));
      }
    }
    throw Exception(t('تنسيق النسخة غير معروف|Unknown backup format'));
  }

  static Future<bool> verify(String path, {String pass = ''}) async => _isSqlite(await _plain(await File(path).readAsBytes(), path, pass));

  /// فحص قاعدة مؤقتة: ترويسة SQLite + PRAGMA integrity_check + وجود جداول المحاسبة الأساسية
  static Future<void> _checkDbFile(String path) async {
    Database? chk;
    try {
      chk = await openDatabase(path, readOnly: true, singleInstance: false);
      final r = await chk.rawQuery('PRAGMA integrity_check');
      if (r.isEmpty || '${r.first.values.first}' != 'ok') throw Exception('integrity_check');
      final tb = {for (final x in await chk.rawQuery("SELECT name FROM sqlite_master WHERE type='table'")) '${x['name']}'};
      if (!tb.containsAll(['accounts', 'entries', 'lines', 'settings'])) throw Exception('schema');
    } catch (e) {
      throw Exception('${t('قاعدة البيانات في النسخة تالفة أو غير مكتملة — لم تُستبدل بياناتك|The database in the backup is corrupt or incomplete — your data was not replaced')} ($e)');
    } finally {
      await chk?.close();
    }
  }

  static Future<void> restore(String path, {String pass = ''}) async => restoreBytes(await _plain(await File(path).readAsBytes(), path, pass));

  /// استعادة آمنة: ملف مؤقت → فحص سلامة → نسخة أمان للحالية → استبدال بإعادة تسمية → فتح → تراجع تلقائي عند أي فشل.
  /// لا تُحذف قاعدة البيانات الحالية قبل نجاح فتح الجديدة.
  static Future<void> restoreBytes(Uint8List b, {bool resetSync = true}) async {
    if (!_isSqlite(b)) throw Exception(t('ملف النسخة غير صالح|Invalid backup file'));
    final tmp = File('${DB.path}.restore');
    await tmp.writeAsBytes(b, flush: true);
    try {
      await _checkDbFile(tmp.path);
      await create(pass: pass); // نسخة أمان من الوضع الحالي قبل أي استبدال
    } catch (_) {
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
    final hadSync = Cfg.on('sync_on');
    await DB.close();
    final cur = File(DB.path), old = File('${DB.path}.pre_restore');
    try {
      if (await old.exists()) await old.delete();
      if (await cur.exists()) await cur.rename(old.path);
      for (final s in ['-wal', '-shm', '-journal']) {
        final f = File('${DB.path}$s');
        if (await f.exists()) await f.delete();
      }
      await tmp.rename(DB.path);
      await DB.open();
      await Cfg.load();
      await DB.db.rawQuery('SELECT COUNT(*) FROM accounts');
    } catch (e) {
      // تراجع: أعد القاعدة السابقة كما كانت
      try {
        await DB.close();
      } catch (_) {}
      final broken = File(DB.path);
      if (await broken.exists()) await broken.delete();
      if (await old.exists()) await old.rename(DB.path);
      await DB.open();
      await Cfg.load();
      throw Exception('${t('فشلت الاستعادة وأُعيدت بياناتك السابقة|Restore failed; your previous data was put back')}: $e');
    }
    if (await old.exists()) await old.delete(); // لا تُحذف القديمة إلا بعد نجاح الاستعادة والفحص
    Acc.clear();
    lang = Cfg.get('lang', 'ar');
    if (resetSync && hadSync) await SyncAfterRestore.hook();
  }

  static Future<String> exportCsv(String table) async {
    const allowed = ['parties', 'products', 'invoices', 'inv_lines', 'payments', 'entries', 'lines', 'moves', 'accounts', 'employees', 'assets', 'audit'];
    if (!allowed.contains(table)) throw Exception('table');
    final rows = await DB.db.query(table);
    final b = StringBuffer('\uFEFF');
    if (rows.isEmpty) throw Exception(t('الجدول فارغ|Table is empty'));
    final cols = rows.first.keys.toList();
    String q(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
    b.writeln(cols.map(q).join(','));
    for (final r in rows) {
      b.writeln(cols.map((c) => q(r[c])).join(','));
    }
    final f = File(p.join(Directory.systemTemp.path, '$table.csv'));
    await f.writeAsString(b.toString());
    return f.path;
  }

  static Future<void> auto() async {
    if (!Cfg.on('auto_backup', true)) return;
    if (Cfg.get('last_backup') == today()) return;
    await create(pass: pass);
    final fs = await list();
    for (var i = 15; i < fs.length; i++) {
      await fs[i].delete();
    }
  }
}


// ───────────────────────── استيراد من نص CSV (لصق) ─────────────────────────
class Importer {
  static List<List<String>> _rows(String text) => [
        for (final l in text.split('\n'))
          if (l.trim().isNotEmpty) l.split(RegExp(r'[,\t;،]')).map((e) => e.trim()).toList()
      ];

  /// الأعمدة: الاسم، الهاتف، النوع (customer/supplier/both)، التصنيف
  static Future<int> parties(String text, String defType) => DB.db.transaction<int>((x) async {
        int n = 0;
        for (final r in _rows(text)) {
          if (r[0].isEmpty || r[0].toLowerCase() == 'name') continue;
          final ty = r.length > 2 && const ['customer', 'supplier', 'both'].contains(r[2]) ? r[2] : defType;
          await x.insert('parties', {'name': r[0], 'type': ty, 'phone': r.length > 1 ? r[1] : '', 'category': r.length > 3 ? r[3] : '', 'created_at': nowStr()});
          n++;
        }
        await DB.audit(x, 'import_parties', '$n', '');
        return n;
      });

  /// الأعمدة: الاسم، الباركود، الوحدة، سعر البيع، التكلفة، الكمية الافتتاحية
  static Future<int> products(String text) => DB.db.transaction<int>((x) async {
        int n = 0;
        double value = 0;
        final wh = (await x.query('warehouses', where: 'active=1', orderBy: 'id', limit: 1)).first['id'] as int;
        for (final r in _rows(text)) {
          if (r[0].isEmpty || r[0].toLowerCase() == 'name') continue;
          final bc = r.length > 1 ? r[1] : '';
          if (bc.isNotEmpty && (await x.query('products', where: 'barcode=? AND deleted=0', whereArgs: [bc])).isNotEmpty) continue;
          final price = r.length > 3 ? dn(r[3]) : 0.0, cost = r.length > 4 ? dn(r[4]) : 0.0, qty = r.length > 5 ? dn(r[5]) : 0.0;
          final id = await x.insert('products', {'name': r[0], 'barcode': bc, 'unit': r.length > 2 ? r[2] : '', 'price': price, 'cost': cost, 'kind': 'stock', 'created_at': nowStr()});
          if (qty > 0) {
            await Stock.move(x, pid: id, wh: wh, qty: qty, cost: cost, type: 'opening', refType: 'opening');
            value += qty * cost;
          }
          n++;
        }
        value = r4(value);
        if (value > 0) {
          final inv = await Acc.id(x, '1400'), ob = await Acc.id(x, '3900');
          await Acc.post(x, date: today(), type: 'opening', memo: t('مخزون افتتاحي (استيراد)|Opening stock (import)'), lines: [L(inv, dr: value), L(ob, cr: value)]);
        }
        await DB.audit(x, 'import_products', '$n', '');
        return n;
      });
}
