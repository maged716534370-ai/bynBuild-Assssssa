// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// تسجيل الدخول بـ Google + النسخ الاحتياطي المشفر على Drive (appDataFolder). المزامنة بين الأجهزة في sync.dart.
import 'dart:io';
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path/path.dart' as p;
import 'crypto_box.dart';
import 'db.dart';
import 'drive_api.dart';
import 'engine.dart';

/// حزمة التطبيق وبصمة مفتاح التوقيع المضمَّن (SHA-1) — تُسجَّل في Google Cloud كعميل OAuth لأندرويد.
/// إن وقّعت النسخة بمفتاحك الخاص (انظر docs/RELEASE_SIGNING.md) فاستخدم بصمته هو.
const kPackageName = 'com.asm.accountant.asm_accountant';
const kSha1 = 'FD:3B:62:44:07:FA:43:26:9A:01:5B:DC:80:40:19:66:D3:2D:77:9F';

class GoogleSync {
  /// معرّف عميل Web يضعه المطوّر وقت البناء ليصدر id_token يتحقق منه الخادم المركزي. ليس سرًّا؛ لا يوجد secret للخادم في التطبيق.
  static const _serverClientId = String.fromEnvironment('ASM_GOOGLE_SERVER_CLIENT_ID');
  static final GoogleSignIn _gsi = GoogleSignIn(scopes: ['email', 'https://www.googleapis.com/auth/drive.appdata'], serverClientId: _serverClientId.isEmpty ? null : _serverClientId);

  /// رمز هوية Google للحساب الحالي (للخادم المركزي)، أو null إن لم يُضبط serverClientId.
  static Future<String?> idToken() async {
    final a = user ?? _gsi.currentUser;
    if (a == null) return null;
    return (await a.authentication).idToken;
  }
  static GoogleSignInAccount? user;

  static String explain(Object e) {
    if (e is PlatformException) {
      final m = '${e.code} ${e.message}';
      if (m.contains('ApiException: 10') || m.contains('DEVELOPER_ERROR') || m.contains('sign_in_failed')) {
        return t('تعذر تسجيل الدخول بـ Google الآن، فالخدمة قيد التهيئة من المطوّر. تابع العمل محليًا وجرّب لاحقًا أو تواصل مع الدعم.|Google sign-in is unavailable right now (the developer is still configuring it). Keep working locally, try later, or contact support.');
      }
      if (m.contains('12501') || m.contains('sign_in_canceled')) return t('أُلغي تسجيل الدخول.|Sign-in cancelled.');
      if (m.contains('network')) return t('لا يوجد اتصال بالإنترنت.|No internet connection.');
      return m;
    }
    return e.toString().replaceFirst('Exception: ', '');
  }

  static bool get linked => Cfg.get('g_email').isNotEmpty;

  /// هل أُكمل إعداد OAuth؟ لا يمكن للتطبيق معرفة ذلك قبل المحاولة، لذا نُظهر الحالة من آخر نتيجة فعلية.
  static String get oauthState => Cfg.get('g_oauth_ok') == '1' ? 'ok' : (Cfg.get('g_oauth_err').isNotEmpty ? 'error' : 'unknown');

  static Future<GoogleSignInAccount> signInRaw() async {
    try {
      final a = await _gsi.signIn();
      if (a == null) throw Exception(t('أُلغي تسجيل الدخول|Sign-in cancelled'));
      user = a;
      await Cfg.set('g_oauth_ok', '1');
      await Cfg.set('g_oauth_err', '');
      return a;
    } on PlatformException catch (e) {
      await Cfg.set('g_oauth_ok', '');
      await Cfg.set('g_oauth_err', explain(e));
      rethrow;
    }
  }

  static Future<GoogleSignInAccount> link() async {
    final a = await signInRaw();
    await Cfg.set('g_email', a.email);
    await Cfg.set('g_name', a.displayName ?? '');
    await DB.audit(DB.db, 'google_link', a.email, '');
    return a;
  }

  static Future<void> unlink() async {
    try {
      await _gsi.signOut();
    } catch (e) {
      // لا نُخفي الخطأ: يُسجَّل في سجل التدقيق ثم نُكمل فك الربط المحلي
      await DB.audit(DB.db, 'google_signout_error', '$e', '');
    }
    user = null;
    await Cfg.set('g_email', '');
    await Cfg.set('g_name', '');
    await Cfg.set('g_auto', '0');
  }

  /// رمز الوصول؛ refresh=true يمسح الرمز المخزن (بعد 401 مثلًا) ويطلب رمزًا جديدًا.
  static Future<String> token({bool refresh = false}) async {
    var a = user ?? _gsi.currentUser;
    a ??= await _gsi.signInSilently();
    if (a == null) throw Exception(t('انتهت الجلسة — سجّل الدخول بحساب Google مجددًا.|Session ended — sign in with Google again.'));
    user = a;
    if (refresh) {
      try {
        await a.clearAuthCache();
      } catch (e) {
        await DB.audit(DB.db, 'google_token_refresh_error', '$e', '');
      }
    }
    final auth = await a.authentication;
    final tok = auth.accessToken;
    if (tok == null) throw Exception(t('تعذر الحصول على صلاحية Drive|Could not get Drive access'));
    return tok;
  }

  // ───────────── النسخ الاحتياطي المشفر على Drive ─────────────
  static const _bkPrefix = 'asm_';

  static int get keep => Cfg.num('g_keep', 10).toInt().clamp(3, 60);

  static Future<List<DriveFile>> list() async {
    final all = await DriveApi.list(prefix: _bkPrefix);
    return [for (final f in all) if (f.name.endsWith('.asmbak')) f];
  }

  /// يرفع نسخة مشفرة (AES-256-GCM). لا يُعلن النجاح إلا بعد تأكيد Google للحجم وبصمة MD5.
  static Future<DriveFile> uploadNow() => Gate.run(t('رفع نسخة احتياطية|Backup upload'), () async {
        final pass = Backup.pass;
        if (pass.isEmpty) {
          throw Exception(t('عيّن كلمة مرور تشفير النسخ أولًا (النسخ والاستعادة) حتى لا تُرفع بياناتك دون تشفير.|Set a backup encryption password first so your data is not uploaded unencrypted.'));
        }
        final path = await Backup.create(pass: pass);
        if (!await Backup.verify(path, pass: pass)) throw Exception(t('فشل فحص النسخة المحلية قبل الرفع — لم تُرفع.|Local backup failed verification — not uploaded.'));
        final bytes = await File(path).readAsBytes();
        final f = await DriveApi.upload(p.basename(path), bytes);
        await Cfg.set('g_last_sync', nowStr());
        await Cfg.set('g_last_name', f.name);
        await Cfg.set('g_last_size', '${f.size}');
        await DB.audit(DB.db, 'drive_upload', f.name, '${f.size} bytes md5=${f.md5}');
        await _retention(f);
        return f;
      });

  /// سياسة الاحتفاظ: تُحذف الأقدم فقط بعد التأكد من وجود النسخة الجديدة السليمة، وتبقى `keep` نسخ على الأقل.
  static Future<void> _retention(DriveFile newest) async {
    try {
      final fs = await list();
      if (!fs.any((x) => x.id == newest.id)) return; // النسخة الجديدة غير ظاهرة بعد: لا نحذف شيئًا
      for (var i = keep; i < fs.length; i++) {
        await DriveApi.delete(fs[i].id);
      }
      await Cfg.set('g_warn', '');
    } catch (e) {
      await Cfg.set('g_warn', '${t('تعذر تطبيق سياسة الاحتفاظ|Retention failed')}: ${explain(e)}');
    }
  }

  static Future<void> delete(DriveFile f) async {
    final fs = await list();
    if (fs.length <= 1) throw Exception(t('هذه آخر نسخة على Drive — لن تُحذف.|This is the last backup on Drive — it will not be deleted.'));
    await DriveApi.delete(f.id);
    await DB.audit(DB.db, 'drive_delete', f.name, '');
  }

  /// ينزّل نسخة من Drive ويستعيدها (فحص → نسخة أمان محلية → استبدال ذري)
  static Future<void> restore(DriveFile f, String pass) => Gate.run(t('استعادة من Drive|Restore from Drive'), () async {
        final bytes = await DriveApi.download(f);
        final dir = await Backup.dir();
        final path = p.join(dir.path, f.name);
        await File(path).writeAsBytes(bytes, flush: true);
        await Backup.restore(path, pass: pass);
        await DB.audit(DB.db, 'drive_restore', f.name, '');
      });

  /// نسخ تلقائي صامت: مرة يوميًا على الأكثر عند توفر الإنترنت وتفعيل الخيار
  static Future<void> autoIfDue() async {
    if (!linked || !Cfg.on('g_auto')) return;
    final last = Cfg.get('g_last_sync');
    if (last.length >= 10 && last.substring(0, 10) == today()) return;
    await uploadNow();
  }
}
