// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// حماية PIN: PBKDF2-HMAC-SHA256 بملح عشوائي لكل مستخدم، مقارنة ثابتة الزمن، قفل مستمر بعد المحاولات الخاطئة
// (يبقى بعد إغلاق التطبيق)، وترقية تلقائية للتجزئة القديمة (SHA-256 بلا ملح) عند أول دخول ناجح.
// نموذج الاختبار: test_sec/test_pin.py
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';
import 'db.dart';

class PinGuard {
  static const iters = 10000; // معتدل لأن PIN منخفض الإنتروبي؛ الدفاع الأساسي هو القفل المستمر
  static const maxDelaySecs = 900;

  static String _hex(List<int> b) => b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
  static Uint8List _unhex(String s) => Uint8List.fromList([for (var i = 0; i + 1 < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);

  static Uint8List _kdf(String pin, Uint8List salt, int n) {
    final kd = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(salt, n, 32));
    return kd.process(Uint8List.fromList(utf8.encode(pin)));
  }

  static String hash(String pin) {
    if (pin.isEmpty) return '';
    final r = Random.secure();
    final salt = Uint8List.fromList(List<int>.generate(16, (_) => r.nextInt(256)));
    return 'p2\$$iters\$${_hex(salt)}\$${_hex(_kdf(pin, salt, iters))}';
  }

  static bool _eq(String a, String b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return d == 0;
  }

  static bool isLegacy(String stored) => stored.isNotEmpty && !stored.startsWith('p2\$');

  static bool verify(String stored, String pin) {
    if (stored.isEmpty) return true; // مستخدم بلا PIN (قرار المالك)
    if (isLegacy(stored)) return _eq(stored, sha256.convert(utf8.encode('asm|$pin')).toString());
    final p = stored.split('\$');
    if (p.length != 4) return false;
    final n = int.tryParse(p[1]);
    if (n == null || n < 1000 || n > 5000000) return false;
    try {
      return _eq(p[3], _hex(_kdf(pin, _unhex(p[2]), n)));
    } on FormatException {
      return false; // تجزئة تالفة = رفض، وليس انهيارًا
    }
  }

  // ───── قفل مستمر لكل مستخدم ─────
  static int delayFor(int fails) => fails < 5 ? 0 : min(maxDelaySecs, 30 * (fails - 4));

  static int lockLeftSecs(int uid) {
    final until = int.tryParse(Cfg.get('pin_lock_$uid', '0')) ?? 0;
    final left = until - DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return left > 0 ? left : 0;
  }

  static Future<int> registerFail(int uid) async {
    final f = (int.tryParse(Cfg.get('pin_fails_$uid', '0')) ?? 0) + 1;
    await Cfg.set('pin_fails_$uid', '$f');
    final d = delayFor(f);
    if (d > 0) await Cfg.set('pin_lock_$uid', '${DateTime.now().millisecondsSinceEpoch ~/ 1000 + d}');
    return f;
  }

  static Future<void> registerOk(int uid) async {
    await Cfg.set('pin_fails_$uid', '0');
    await Cfg.set('pin_lock_$uid', '0');
  }
}
