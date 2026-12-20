// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as c;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';
import 'db.dart';

class CryptoFail implements Exception {
  final String msg;
  CryptoFail(this.msg);
  @override
  String toString() => msg;
}

/// تنسيق الملفات المشفرة (الإصدار 2):
///   magic(7) | version(1)=2 | iterations(4, big-endian) | salt(16) | nonce(12) | AES-256-GCM(ciphertext || tag16)
/// الترويسة كاملة تدخل في AAD فأي تعديل في بايت واحد (ترويسة أو بيانات) يُرفض قبل فك التشفير.
/// المفتاح: PBKDF2-HMAC-SHA256 بملح عشوائي لكل ملف/شركة وعدد تكرارات محفوظ داخل الملف (قابل للرفع مستقبلًا).
class CryptoBox {
  static const kBackup = 'ASMBAK2';
  static const kSync = 'ASMSYN2';
  static const kSnap = 'ASMSNP2';
  static const iterations = 200000;
  static const _hdr = 7 + 1 + 4 + 16 + 12;

  static final Map<String, Uint8List> _keys = {};

  static Uint8List randomBytes(int n) {
    final r = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
  }

  static Uint8List _pbkdf2(String pass, Uint8List salt, int iters) {
    final kd = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(salt, iters, 32));
    return kd.process(Uint8List.fromList(utf8.encode(pass)));
  }

  static Uint8List _gcm(bool enc, Uint8List key, Uint8List nonce, Uint8List data, Uint8List aad) {
    final g = GCMBlockCipher(AESEngine())..init(enc, AEADParameters(KeyParameter(key), 128, nonce, aad));
    return g.process(data);
  }

  static Future<Uint8List> _key(String pass, Uint8List salt, int iters) async {
    final id = '${c.sha256.convert(utf8.encode(pass))}|${base64Encode(salt)}|$iters';
    final hit = _keys[id];
    if (hit != null) return hit;
    final k = await Isolate.run(() => _pbkdf2(pass, salt, iters));
    if (_keys.length > 8) _keys.clear();
    return _keys[id] = k;
  }

  static bool isV2(Uint8List raw, String kind) => raw.length > _hdr + 16 && utf8.decode(raw.sublist(0, 7), allowMalformed: true) == kind && raw[7] == 2;

  /// الملح المخزن في ترويسة الملف (للانضمام إلى شركة دون معرفة الملح مسبقًا)
  static Uint8List saltOf(Uint8List raw) => Uint8List.fromList(raw.sublist(12, 28));
  static int itersOf(Uint8List raw) => ByteData.sublistView(raw, 8, 12).getUint32(0);

  static Future<Uint8List> seal(Uint8List plain, String pass, {String kind = kBackup, Uint8List? salt, int iters = iterations}) async {
    final s = salt ?? randomBytes(16);
    final nonce = randomBytes(12);
    final h = BytesBuilder()
      ..add(utf8.encode(kind))
      ..addByte(2)
      ..add((ByteData(4)..setUint32(0, iters)).buffer.asUint8List())
      ..add(s)
      ..add(nonce);
    final head = h.toBytes();
    final key = await _key(pass, s, iters);
    final ct = plain.length > 262144 ? await Isolate.run(() => _gcm(true, key, nonce, plain, head)) : _gcm(true, key, nonce, plain, head);
    return (BytesBuilder()..add(head)..add(ct)).toBytes();
  }

  static Future<Uint8List> open(Uint8List raw, String pass, {String kind = kBackup}) async {
    if (!isV2(raw, kind)) throw CryptoFail(t('تنسيق الملف غير معروف|Unknown file format'));
    final head = Uint8List.sublistView(raw, 0, _hdr);
    final iters = itersOf(raw);
    if (iters < 10000 || iters > 5000000) throw CryptoFail(t('ترويسة الملف غير صالحة|Invalid file header'));
    final nonce = Uint8List.sublistView(raw, 28, 40);
    final body = Uint8List.sublistView(raw, _hdr);
    final key = await _key(pass, saltOf(raw), iters);
    try {
      return body.length > 262144 ? await Isolate.run(() => _gcm(false, key, nonce, body, head)) : _gcm(false, key, nonce, body, head);
    } on InvalidCipherTextException {
      throw CryptoFail(t('كلمة المرور خاطئة أو الملف تالف/معدَّل — رُفض قبل الاستعادة.|Wrong password or the file is corrupted/tampered — rejected before restore.'));
    } on ArgumentError {
      throw CryptoFail(t('الملف تالف|The file is corrupted'));
    }
  }

  static String md5Hex(List<int> b) => c.md5.convert(b).toString();
}

/// تخزين الأسرار في Android Keystore (عبر flutter_secure_storage) بدل جدول الإعدادات النصي.
class Vault {
  static const _s = FlutterSecureStorage();
  static const keys = ['backup_pass', 'sync_pass', 'central_token'];
  static final Map<String, String> _c = {};
  static bool failed = false;

  static String get(String k) => _c[k] ?? '';
  static String get token => get('central_token');

  static Future<void> load() async {
    for (final k in keys) {
      try {
        _c[k] = await _s.read(key: k) ?? '';
      } catch (e) {
        failed = true;
        debugPrint('Vault read $k: $e');
      }
    }
    // ترحيل كلمة مرور النسخ من جدول الإعدادات (نص عادي سابقًا) إلى التخزين الآمن، دون فقد أي قيمة
    final old = Cfg.get('backup_pass');
    if (old.isNotEmpty) {
      try {
        if (get('backup_pass').isEmpty) await put('backup_pass', old);
        if (get('backup_pass') == old && !failed) await Cfg.set('backup_pass', '');
      } catch (e) {
        debugPrint('Vault migrate: $e');
      }
    }
  }

  static Future<void> put(String k, String v) async {
    try {
      if (v.isEmpty) {
        await _s.delete(key: k);
      } else {
        await _s.write(key: k, value: v);
      }
      _c[k] = v;
    } catch (e) {
      debugPrint('Vault write $k: $e');
      throw Exception(t('تعذر الحفظ في التخزين الآمن للجهاز.|Could not save to the device secure storage.'));
    }
  }
}
