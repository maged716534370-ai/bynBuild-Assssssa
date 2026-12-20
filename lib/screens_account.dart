// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// حساب ASM السحابي (اختياري): Google أو بريد/كلمة مرور، واستعادة كلمة المرور/PIN. العمل المحلي دون حساب متاح دائمًا.
import 'package:flutter/material.dart';
import 'central.dart';
import 'db.dart';
import 'google_sync.dart';
import 'ui_kit.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});
  @override
  State<AccountScreen> createState() => _AccountState();
}

class _AccountState extends State<AccountScreen> {
  final email = TextEditingController(), pass = TextEditingController(), name = TextEditingController(), phone = TextEditingController(), company = TextEditingController();
  bool register = false, busy = false;

  bool get signedIn => Cfg.get('acct_email').isNotEmpty;

  Future<void> _do(Future<void> Function() f, {String? ok}) async {
    setState(() => busy = true);
    try {
      await f();
      if (ok != null && mounted) toast(context, ok);
    } catch (e) {
      if (mounted) toast(context, Central.explain(e), err: true);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _google() => _do(() async {
        await GoogleSync.signInRaw();
        final tok = await GoogleSync.idToken();
        if (tok == null) throw Exception(t('تسجيل Google غير مهيأ بعد من المطوّر (serverClientId).|Google sign-in is not fully configured by the developer yet.'));
        await Central.loginGoogle(tok);
      }, ok: t('تم تسجيل الدخول|Signed in'));

  Future<void> _forgot() async {
    final r = await formDialog(context, t('استعادة كلمة المرور|Password recovery'), [FD('e', t('البريد الإلكتروني|Email'), init: email.text)]);
    if (r == null) return;
    await _do(() => Central.forgot((r['e'] ?? '').trim()));
    if (!mounted) return;
    final c = await formDialog(context, t('إن كان البريد مسجلًا وصلك رمز مؤقت|If the email is registered you get a temp code'), [FD('e', t('البريد|Email'), init: r['e']), FD('c', t('الرمز (8 أرقام)|Code (8 digits)')), FD('p', t('كلمة المرور الجديدة|New password'), type: 'pass')]);
    if (c == null) return;
    await _do(() => Central.reset((c['e'] ?? '').trim(), (c['c'] ?? '').trim(), c['p'] ?? ''), ok: t('تم تغيير كلمة المرور. سجّل الدخول.|Password changed. Sign in.'));
  }

  /// رمز يصدره الدعم بعد التحقق من الهوية؛ نجاحه يمسح PIN المحلي لهذا الجهاز فقط ويطلب تعيين غيره.
  Future<void> _pinRecovery() async {
    final c = await formDialog(context, t('استعادة PIN|PIN recovery'), [FD('e', t('بريد حسابك|Your account email'), init: Cfg.get('acct_email')), FD('c', t('رمز الدعم|Support code'))]);
    if (c == null) return;
    await _do(() async {
      final ok = await Central.pinRecovery((c['e'] ?? '').trim(), (c['c'] ?? '').trim());
      if (ok) {
        await DB.db.update('users', {'pin': ''}, where: "role='owner'");
        await DB.audit(DB.db, 'pin_recovery', Cfg.get('acct_email'), 'owner PIN cleared after support code');
      }
    }, ok: t('أُلغي PIN المالك. عيّن PIN جديدًا من الإعدادات.|Owner PIN cleared. Set a new PIN in Settings.'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('حساب ASM|ASM account'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!Central.configured)
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(t('الحسابات السحابية غير مفعّلة في هذا الإصدار. التطبيق يعمل محليًا بالكامل دون حساب.|Cloud accounts are not enabled in this build. The app works fully offline without an account.')))),
        if (signedIn) ...[
          ListTile(leading: const Icon(Icons.account_circle, size: 40), title: Text(Cfg.get('acct_name')), subtitle: Text('${Cfg.get('acct_email')} · ${Cfg.get('acct_provider')}')),
          SwitchListTile(title: Text(t('إرسال إحصاءات استخدام مجهولة|Send anonymous usage stats')), subtitle: Text(t('اختياري؛ لا بيانات محاسبية ولا أسماء.|Optional; no accounting data or names.')), value: Cfg.on('telemetry_consent', false), onChanged: (v) async {
            await Cfg.set('telemetry_consent', v ? '1' : '0');
            if (v) Central.telemetry();
            setState(() {});
          }),
          OutlinedButton.icon(icon: const Icon(Icons.logout), label: Text(t('تسجيل الخروج (بياناتك المحلية تبقى)|Sign out (local data stays)')), onPressed: busy ? null : () => _do(() async {
                await Central.logout();
              })),
        ] else ...[
          FilledButton.icon(icon: const Icon(Icons.login), label: Text(t('المتابعة باستخدام Google|Continue with Google')), onPressed: busy || !Central.configured ? null : _google),
          const Divider(height: 28),
          if (register) ...[
            TextField(controller: name, decoration: InputDecoration(labelText: t('الاسم الكامل|Full name'))),
            TextField(controller: company, decoration: InputDecoration(labelText: t('اسم المنشأة (اختياري)|Business (optional)'))),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: t('الهاتف (اختياري)|Phone (optional)'))),
          ],
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: t('البريد الإلكتروني|Email'))),
          TextField(controller: pass, obscureText: true, decoration: InputDecoration(labelText: t('كلمة المرور (8 أحرف+)|Password (8+)'))),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: busy || !Central.configured
                  ? null
                  : () => _do(() async {
                        if (register) {
                          await Central.register(email.text.trim(), pass.text, name.text.trim(), phone: phone.text.trim(), company: company.text.trim());
                        } else {
                          await Central.login(email.text.trim(), pass.text);
                        }
                        pass.clear();
                      }, ok: t('تم|Done')),
              child: Text(register ? t('إنشاء حساب|Create account') : t('تسجيل الدخول|Sign in'))),
          TextButton(onPressed: () => setState(() => register = !register), child: Text(register ? t('لدي حساب|I have an account') : t('إنشاء حساب جديد|Create new account'))),
          TextButton(onPressed: Central.configured ? _forgot : null, child: Text(t('نسيت كلمة المرور؟|Forgot password?'))),
          const Divider(),
          OutlinedButton.icon(icon: const Icon(Icons.offline_bolt), label: Text(t('المتابعة دون حساب|Continue without an account')), onPressed: () => Navigator.of(context).pop()),
        ],
        const SizedBox(height: 8),
        TextButton.icon(icon: const Icon(Icons.pin), label: Text(t('نسيت PIN؟ لدي رمز من الدعم|Forgot PIN? I have a support code')), onPressed: Central.configured ? _pinRecovery : null),
        if (busy) const LinearProgressIndicator(),
      ]),
    );
  }
}
