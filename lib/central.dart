// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// عميل الخادم المركزي (central_backend/). المحاسبة تعمل محليًا دون إنترنت؛ هذا الملف للحسابات والإشعارات والإحصاءات فقط.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'crypto_box.dart';
import 'db.dart';

class CentralError implements Exception {
  final int status;
  final String code;
  final int? retryAfter;
  CentralError(this.status, this.code, [this.retryAfter]);
  @override
  String toString() => Central.explain(this);
}

class Central {
  /// عنوان الخادم يُحقن وقت البناء (--dart-define=ASM_CENTRAL_URL=https://...) فلا يُطلب من العميل شيء.
  static const _built = String.fromEnvironment('ASM_CENTRAL_URL');
  static String get base => (_built.isNotEmpty ? _built : Cfg.get('central_url')).replaceAll(RegExp(r'/+$'), '');
  static bool get configured => base.startsWith('https://');
  static String get token => Vault.token;

  static String explain(Object e) {
    if (e is CentralError) {
      switch (e.code) {
        case 'bad_credentials': return t('البريد أو كلمة المرور غير صحيحة.|Wrong email or password.');
        case 'exists': return t('هذا البريد مسجل مسبقًا.|This email is already registered.');
        case 'invalid_input': return t('تحقق من البيانات المدخلة (كلمة المرور 8 أحرف على الأقل).|Check the input (password min 8 chars).');
        case 'locked': return t('محاولات كثيرة، انتظر ${e.retryAfter ?? 60} ثانية.|Too many attempts, wait ${e.retryAfter ?? 60}s.');
        case 'account_suspended': return t('هذا الحساب موقوف. تواصل مع الدعم.|This account is suspended. Contact support.');
        case 'account_deleted': return t('هذا الحساب محذوف.|This account was deleted.');
        case 'bad_code': return t('الرمز غير صحيح أو منتهي.|Code is wrong or expired.');
        case 'bad_google_token': return t('تعذر التحقق من حساب Google.|Could not verify the Google account.');
        case 'weak_password': return t('كلمة المرور ضعيفة.|Password too weak.');
        default: return t('تعذر إتمام الطلب (${e.code}).|Request failed (${e.code}).');
      }
    }
    if (e is SocketException || e is TimeoutException) return t('لا يوجد اتصال بالخادم. يمكنك متابعة العمل محليًا.|No connection to the server. You can keep working offline.');
    return e.toString().replaceFirst('Exception: ', '');
  }

  static Future<Map<String, dynamic>> call(String method, String path, {Map<String, dynamic>? body, Map<String, String>? headers, bool auth = false}) async {
    if (!configured) throw Exception(t('خدمة الحسابات السحابية غير مفعّلة في هذا الإصدار. العمل المحلي متاح بالكامل.|Cloud accounts are not enabled in this build. Local use is fully available.'));
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await c.openUrl(method, Uri.parse('$base$path'));
      req.headers.contentType = ContentType.json;
      if (auth && token.isNotEmpty) req.headers.set('authorization', 'Bearer $token');
      headers?.forEach(req.headers.set);
      if (body != null) req.add(utf8.encode(jsonEncode(body)));
      final resp = await req.close().timeout(const Duration(seconds: 20));
      final txt = await resp.transform(utf8.decoder).join();
      Map<String, dynamic> j = {};
      try {
        j = (jsonDecode(txt) as Map).cast<String, dynamic>();
      } on FormatException {
        j = {'raw': txt}; // ليس JSON (مثل CSV)
      }
      if (resp.statusCode >= 400) throw CentralError(resp.statusCode, '${j['error'] ?? 'http_${resp.statusCode}'}', j['retry_after'] as int?);
      return j;
    } finally {
      c.close(force: true);
    }
  }

  static Future<void> _saveSession(Map<String, dynamic> j) async {
    await Vault.put('central_token', '${j['token']}');
    final u = (j['user'] as Map).cast<String, dynamic>();
    await Cfg.set('acct_email', '${u['email']}');
    await Cfg.set('acct_name', '${u['name']}');
    await Cfg.set('acct_provider', '${u['provider']}');
  }

  static Map<String, dynamic> get _meta => {'version': 'ASM 2026', 'platform': Platform.operatingSystem};

  static Future<void> register(String email, String password, String name, {String phone = '', String company = ''}) async =>
      _saveSession(await call('POST', '/v1/auth/register', body: {'email': email, 'password': password, 'name': name, 'phone': phone, 'company': company, ..._meta}));

  static Future<void> login(String email, String password) async => _saveSession(await call('POST', '/v1/auth/login', body: {'email': email, 'password': password, ..._meta}));

  static Future<void> loginGoogle(String idToken) async => _saveSession(await call('POST', '/v1/auth/google', body: {'id_token': idToken, ..._meta}));

  static Future<void> logout() async {
    try {
      if (token.isNotEmpty) await call('POST', '/v1/auth/logout', auth: true);
    } catch (e) {
      // الخروج المحلي يتم حتى لو تعذر الخادم؛ الجلسة تنتهي من جهته بالمهلة
    }
    await Vault.put('central_token', '');
    await Cfg.set('acct_email', '');
  }

  static Future<void> forgot(String email) async => call('POST', '/v1/auth/forgot', body: {'email': email});
  static Future<void> reset(String email, String code, String pw) async => call('POST', '/v1/auth/reset', body: {'email': email, 'code': code, 'new_password': pw});

  /// رمز استعادة PIN يصدره المدير بعد التحقق من الهوية؛ عند نجاحه يُمسح PIN المحلي ليعيّن المستخدم غيره.
  static Future<bool> pinRecovery(String email, String code) async {
    final j = await call('POST', '/v1/auth/pin-recovery', body: {'email': email, 'code': code});
    return j['clear_local_pin'] == true;
  }

  /// إحصاءات مجهولة — لا تُرسَل إلا إذا وافق المستخدم صراحةً (Cfg telemetry_consent).
  static Future<void> telemetry() async {
    if (!configured || !Cfg.on('telemetry_consent', false)) return;
    var id = Cfg.get('install_id');
    if (id.isEmpty) {
      final rng = Random.secure();
      final r = List<int>.generate(16, (_) => rng.nextInt(256));
      id = r.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      await Cfg.set('install_id', id);
    }
    try {
      await call('POST', '/v1/telemetry', body: {'install_id': id, 'consent': true, ..._meta});
    } catch (e) {
      // الإحصاء اختياري؛ الفشل لا يؤثر على التطبيق
    }
  }

  /// رابط موقع المطوّر يُجلب من الخادم (قابل للتغيير دون تحديث APK). لا رابط وهمي: يعيد '' إن لم يُحدَّد.
  static Future<String> devSite() async {
    try {
      final j = await call('GET', '/v1/config');
      final u = '${j['dev_site_url'] ?? ''}';
      await Cfg.set('dev_site_url', u);
      return u;
    } catch (e) {
      return Cfg.get('dev_site_url');
    }
  }

  static Future<List<Map<String, dynamic>>> notifications() async {
    final since = int.tryParse(Cfg.get('notif_since', '0')) ?? 0;
    final j = await call('GET', '/v1/notifications?since=$since', auth: true);
    final items = ((j['items'] ?? []) as List).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
    if (items.isNotEmpty) await Cfg.set('notif_since', '${items.last['id']}');
    return items;
  }
}
