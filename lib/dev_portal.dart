// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// ASM DEVELOPER CONTROL CENTER — بوابة المطوّر.
// الأمان: (1) رمز المطوّر لا يُخزَّن في الكود نصًا؛ يُقارَن بتجزئة PBKDF2 (حاجز محلي فقط).
// (2) بيانات العملاء المركزية لا تُعرَض إلا بعد مصادقة الخادم (POST /admin/login) — الرمز المحلي وحده لا يكفي لها.
// (3) قفل مستمر عند التخمين، وخروج تلقائي بعد خمس دقائق دون استخدام، وتسجيل الدخول/الخروج في سجل الخادم.
import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pointycastle/export.dart';
import 'package:url_launcher/url_launcher.dart';
import 'central.dart';
import 'db.dart';
import 'engine.dart';
import 'google_sync.dart';
import 'screens_extra.dart';
import 'ui_kit.dart';

const _gold = Color(0xFFD4AF37);
const _violet = Color(0xFF5B2A86);
const _blue = Color(0xFF1E3A8A);

// ملح وتجزئة PBKDF2-HMAC-SHA256 (100000 تكرار) للرمز الأولي. تغيير الرمز يتم من الخادم (لوحة الإدارة) لا من هنا.
const _salt = 'a3f1c07be2d945861f0e9b7c3a5d2e48';
const _hash = 'dc471e40bd6988db80d086d8678c0dc343a8193b4f2de0e06a84653ed2e4fa17';

Uint8List _unhex(String s) => Uint8List.fromList([for (var i = 0; i + 1 < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);
String _hex(List<int> b) => b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

String _pbkdf2(List<String> a) {
  final kd = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(_unhex(a[1]), 100000, 32));
  return _hex(kd.process(Uint8List.fromList(utf8.encode(a[0]))));
}

class DevGate {
  static Future<bool> localCheck(String code) async {
    final h = await Isolate.run(() => _pbkdf2([code, _salt]));
    var d = h.length ^ _hash.length;
    for (var i = 0; i < h.length && i < _hash.length; i++) {
      d |= h.codeUnitAt(i) ^ _hash.codeUnitAt(i);
    }
    return d == 0;
  }

  static int lockLeft() {
    final u = int.tryParse(Cfg.get('dev_lock', '0')) ?? 0;
    final l = u - DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return l > 0 ? l : 0;
  }

  static Future<void> fail() async {
    final n = (int.tryParse(Cfg.get('dev_fails', '0')) ?? 0) + 1;
    await Cfg.set('dev_fails', '$n');
    if (n >= 3) {
      final w = (30 * (1 << (n - 3).clamp(0, 7).toInt())).clamp(30, 3600).toInt();
      await Cfg.set('dev_lock', '${DateTime.now().millisecondsSinceEpoch ~/ 1000 + w}');
    }
  }

  static Future<void> ok() async {
    await Cfg.set('dev_fails', '0');
    await Cfg.set('dev_lock', '0');
  }
}

/// صفحة الشروط والأحكام — المدخل السري مموَّه داخلها (لمس رقم الإصدار 7 مرات).
class TermsScreen extends StatefulWidget {
  const TermsScreen({super.key});
  @override
  State<TermsScreen> createState() => _TermsState();
}

class _TermsState extends State<TermsScreen> {
  int taps = 0;
  Timer? reset;

  Future<void> _enter() async {
    final left = DevGate.lockLeft();
    if (left > 0) {
      toast(context, t('غير متاح الآن.|Unavailable right now.'), err: true);
      return;
    }
    final r = await formDialog(context, t('رمز التحقق|Verification code'), [FD('c', t('الرمز|Code'), type: 'pass')]);
    if (r == null || !mounted) return;
    final code = r['c'] ?? '';
    final okLocal = await DevGate.localCheck(code);
    String? adminToken;
    var idle = 300;
    if (Central.configured) {
      try {
        final j = await Central.call('POST', '/admin/login', body: {'password': code});
        adminToken = '${j['token']}';
        idle = (j['idle_secs'] as int?) ?? 300;
        if (j['must_change'] == true && mounted) toast(context, t('غيّر كلمة مرور الإدارة الآن من الإعدادات.|Change the admin password now (Settings).'));
      } on CentralError catch (e) {
        if (!okLocal || e.status == 429) {
          await DevGate.fail();
          if (mounted) toast(context, t('رمز غير صحيح.|Invalid code.'), err: true); // لا تفاصيل عن النظام
          return;
        }
      } catch (e) {
        // الخادم غير متاح: يُسمح بالدخول المحلي فقط إن صح الرمز المحلي
        if (!okLocal) {
          await DevGate.fail();
          if (mounted) toast(context, t('رمز غير صحيح.|Invalid code.'), err: true);
          return;
        }
      }
    } else if (!okLocal) {
      await DevGate.fail();
      if (mounted) toast(context, t('رمز غير صحيح.|Invalid code.'), err: true);
      return;
    }
    await DevGate.ok();
    if (mounted) await go(context, DevPortal(adminToken: adminToken, idleSecs: idle));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('الشروط والأحكام|Terms & conditions'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(t('1) البيانات المحاسبية تُحفَظ على جهازك، ولا تُرسَل إلى أي جهة دون موافقتك.\n2) أنت المسؤول عن صحة البيانات المُدخلة وعن حفظ نسخ احتياطية دورية.\n3) الحساب السحابي اختياري؛ يعمل التطبيق محليًا دون إنترنت.\n4) لا تُرسَل إحصاءات استخدام إلا بموافقتك الصريحة، وتكون مجهولة الهوية.\n5) ميزة الذكاء الاصطناعي تقدّم معلومات استرشادية ولا تُنفّذ عملية مالية دون تأكيدك.\n6) يحق للمطوّر إيقاف الحسابات السحابية المخالفة دون المساس ببياناتك المحلية.\n7) جميع الحقوق محفوظة للمطوّر.|1) Your accounting data stays on your device and is not sent anywhere without consent.\n2) You are responsible for data accuracy and regular backups.\n3) A cloud account is optional; the app works offline.\n4) Usage statistics are sent only with your explicit consent and are anonymous.\n5) The AI assistant is advisory and never executes a financial action without your confirmation.\n6) The developer may suspend violating cloud accounts without touching your local data.\n7) All rights reserved to the developer.'), style: const TextStyle(height: 1.7)),
        const SizedBox(height: 20),
        GestureDetector(
          onTap: () {
            reset?.cancel();
            reset = Timer(const Duration(seconds: 4), () => taps = 0);
            if (++taps >= 7) {
              taps = 0;
              _enter();
            }
          },
          child: Center(child: Text('$kVersion', style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12))),
        ),
        Center(child: Text('© 2026 عصام ماجد رشاد حمود المليكي', style: TextStyle(color: Theme.of(context).hintColor, fontSize: 11))),
      ]),
    );
  }
}

class DevPortal extends StatefulWidget {
  final String? adminToken;
  final int idleSecs;
  const DevPortal({super.key, this.adminToken, this.idleSecs = 300});
  @override
  State<DevPortal> createState() => _DevState();
}

class _DevState extends State<DevPortal> {
  Timer? idle;
  Map<String, dynamic>? stats;
  List<Map<String, dynamic>> users = [], audit = [];
  String err = '';
  final search = TextEditingController();
  bool get online => widget.adminToken != null;

  Map<String, String> get _h => {'x-admin-token': widget.adminToken ?? ''};

  void _touch() {
    idle?.cancel();
    idle = Timer(Duration(seconds: widget.idleSecs.clamp(60, 900)), _out);
  }

  Future<void> _out() async {
    if (online) {
      try {
        await Central.call('POST', '/admin/logout', headers: _h);
      } catch (e) {
        // الجلسة تنتهي على الخادم بالمهلة أيضًا
      }
    }
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  void initState() {
    super.initState();
    _touch();
    if (online) _load();
  }

  @override
  void dispose() {
    idle?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await Central.call('GET', '/admin/stats', headers: _h);
      final u = await Central.call('GET', '/admin/users?q=${Uri.encodeQueryComponent(search.text.trim())}', headers: _h);
      final a = await Central.call('GET', '/admin/audit', headers: _h);
      if (!mounted) return;
      setState(() {
        stats = s;
        users = ((u['items'] ?? []) as List).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
        audit = ((a['items'] ?? []) as List).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
        err = '';
      });
    } catch (e) {
      if (mounted) setState(() => err = Central.explain(e));
    }
  }

  Future<void> _openSite() async {
    final u = online ? await Central.devSite() : Cfg.get('dev_site_url');
    if (u.isEmpty) {
      if (mounted) toast(context, t('لم يُحدَّد رابط الموقع بعد. عيّنه من الإعدادات.|No site URL set yet. Set it in Settings.'), err: true);
      return;
    }
    await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
  }

  String _ts(Object? v) => v == null || v == 0 ? '—' : DateTime.fromMillisecondsSinceEpoch((v as int) * 1000).toString().substring(0, 16);

  Widget _stat(String l, Object? v) => Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${v ?? '—'}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _gold)), Text(l, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))])));

  Widget _overview() => ListView(padding: const EdgeInsets.all(12), children: [
        Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(gradient: const LinearGradient(colors: [_violet, _blue]), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              const Text('ASM DEVELOPER CONTROL CENTER', style: TextStyle(color: _gold, fontWeight: FontWeight.bold, letterSpacing: 1)),
              const SizedBox(height: 4),
              Text(t('المالك والمطوّر: عصام ماجد رشاد|Owner & developer: Essam Majed Rashad'), style: const TextStyle(color: Colors.white)),
            ])),
        const SizedBox(height: 10),
        FilledButton.icon(onPressed: _openSite, icon: const Icon(Icons.public), label: Text(t('موقع المطوّر الرسمي|Official developer site'))),
        if (!online) Card(color: Colors.amber.withOpacity(.15), child: Padding(padding: const EdgeInsets.all(12), child: Text(Central.configured ? t('تعذر الاتصال بالخادم أو لم تتم مصادقة الإدارة؛ لوحة العملاء غير متاحة. المتاح: الحالة المحلية والإعدادات.|Server unreachable / admin not authenticated: customer panels unavailable.') : t('الخادم المركزي غير مُعدّ في هذا البناء (ASM_CENTRAL_URL). لا توجد إحصاءات عملاء لعرضها — لا أرقام وهمية.|Central server not configured in this build (ASM_CENTRAL_URL). No customer statistics to show — no fake numbers.')))),
        if (err.isNotEmpty) Text(err, style: const TextStyle(color: Colors.red)),
        if (stats != null) ...[
          section(context, t('الحسابات|Accounts')),
          GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 3, childAspectRatio: 1.3, children: [
            _stat(t('إجمالي الحسابات|Total'), stats!['total_accounts']),
            _stat(t('نشط 30 يومًا|Active 30d'), stats!['active_30d']),
            _stat(t('جديد اليوم|New today'), stats!['new_today']),
            _stat(t('جديد الأسبوع|New week'), stats!['new_week']),
            _stat(t('جديد الشهر|New month'), stats!['new_month']),
            _stat('Google', stats!['google']),
            _stat(t('بريد إلكتروني|Email'), stats!['email']),
            _stat(t('موقوف|Suspended'), stats!['suspended']),
            _stat(t('تثبيتات مجهولة (بموافقة)|Anon installs (opt-in)'), stats!['anonymous_installs_opt_in']),
          ]),
          Padding(padding: const EdgeInsets.all(8), child: Text('${stats!['note']}', style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor))),
          section(context, t('الإصدارات|Versions')),
          for (final v in (stats!['versions'] as List)) ListTile(dense: true, title: Text('${(v as Map)['v']}'.isEmpty ? '—' : '${v['v']}'), trailing: Text('${v['n']}')),
        ],
        section(context, t('حالة الخدمات|Services')),
        ListTile(dense: true, leading: const Icon(Icons.cloud), title: Text(t('الخادم المركزي|Central server')), subtitle: Text(Central.configured ? Central.base : t('غير مُعدّ|Not configured'))),
        ListTile(dense: true, leading: const Icon(Icons.login), title: Text('Google OAuth'), subtitle: Text(GoogleSync.oauthState == 'ok' ? t('يعمل (آخر محاولة ناجحة)|Working (last attempt OK)') : GoogleSync.oauthState == 'error' ? t('فشل — راجع إعداد Google في الإعدادات|Failed — see Google setup in Settings') : t('لم يُختبر بعد على هذا الجهاز|Not yet tested on this device'))),
        ListTile(dense: true, leading: const Icon(Icons.auto_awesome), title: const Text('ASM AI'), subtitle: Text(t('محلي دائمًا. السحابي: ${Cfg.on('ai_online', false) && Cfg.on('ai_consent', false) ? 'مفعّل بموافقة' : 'معطّل'}|Local always. Cloud: ${Cfg.on('ai_online', false) && Cfg.on('ai_consent', false) ? 'on (consented)' : 'off'}'))),
      ]);

  Future<void> _userActions(Map<String, dynamic> u) async {
    final id = u['id'];
    await showModalBottomSheet(
        context: context,
        builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(title: Text('${u['name']} — ${u['email']}'), subtitle: Text('#$id · ${u['provider']} · ${u['status']} · ${t('آخر دخول|last login')}: ${_ts(u['last_login'])}')),
              if (u['status'] == 'active')
                ListTile(leading: const Icon(Icons.block), title: Text(t('إيقاف الحساب|Suspend')), onTap: () async {
                  Navigator.pop(c);
                  if (await ask(context, t('إيقاف هذا الحساب؟ ستنتهي جلساته. بياناته المحلية على جهازه لا تتأثر.|Suspend this account? Sessions end; local data is untouched.'))) {
                    await run(context, () => Central.call('POST', '/admin/users/$id/suspend', body: {}, headers: _h));
                    _load();
                  }
                })
              else if (u['status'] == 'suspended')
                ListTile(leading: const Icon(Icons.check_circle), title: Text(t('إعادة التفعيل|Reactivate')), onTap: () async {
                  Navigator.pop(c);
                  await run(context, () => Central.call('POST', '/admin/users/$id/reactivate', body: {}, headers: _h));
                  _load();
                }),
              for (final kind in ['password', 'pin'])
                ListTile(
                    leading: const Icon(Icons.key),
                    title: Text(kind == 'pin' ? t('رمز استعادة مؤقت لـ PIN المحلي|Temp recovery code for local PIN') : t('رمز استعادة مؤقت لكلمة المرور|Temp recovery code for password')),
                    subtitle: Text(t('أصدره فقط بعد التحقق من هوية العميل. لا يمكن عرض أي كلمة مرور قديمة.|Issue only after verifying identity. Old passwords cannot be shown.')),
                    onTap: () async {
                      Navigator.pop(c);
                      final v = await formDialog(context, t('كيف تحققت من الهوية؟|How did you verify identity?'), [FD('v', t('البريد/الهاتف/غيره|email/phone/other'))]);
                      if (v == null || !mounted) return;
                      try {
                        final j = await Central.call('POST', '/admin/users/$id/recovery-code', body: {'kind': kind, 'verified_by': v['v']}, headers: _h);
                        if (mounted) {
                          await showDialog(context: context, builder: (d) => AlertDialog(title: Text(t('الرمز (يُعرض مرة واحدة)|Code (shown once)')), content: SelectableText('${j['code']}\n${t('صالح 15 دقيقة|valid 15 min')}', style: const TextStyle(fontSize: 24)), actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(t('تم|Done')))]));
                        }
                      } catch (e) {
                        if (mounted) toast(context, Central.explain(e), err: true);
                      }
                      _load();
                    }),
            ])));
  }

  Widget _users() => Column(children: [
        Padding(padding: const EdgeInsets.all(8), child: TextField(controller: search, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('بحث بالاسم أو البريد أو رقم المستخدم|Search name, email or id'), border: const OutlineInputBorder()), onSubmitted: (_) => _load())),
        Expanded(
            child: users.isEmpty
                ? Center(child: Text(online ? t('لا نتائج|No results') : t('غير متصل بالخادم|Not connected')))
                : ListView(children: [
                    for (final u in users)
                      ListTile(title: Text('${u['name']}'), subtitle: Text('${u['email']} · ${u['provider']} · ${t('آخر دخول|last')}: ${_ts(u['last_login'])}'), trailing: Chip(label: Text('${u['status']}')), onTap: () => _userActions(u)),
                  ])),
        Padding(padding: const EdgeInsets.all(8), child: OutlinedButton.icon(icon: const Icon(Icons.download), label: Text(t('تصدير المستخدمين (CSV يفتحه Excel)|Export users (CSV, opens in Excel)')), onPressed: !online ? null : () => run(context, () async {
              final j = await Central.call('GET', '/admin/export/users.csv', headers: _h);
              await Cfg.set('last_export_note', '${DateTime.now()}');
              await shareText('${j['raw']}', subject: 'asm_users.csv');
            }))),
      ]);

  Widget _notify() => ListView(padding: const EdgeInsets.all(12), children: [
        FilledButton.icon(icon: const Icon(Icons.campaign), label: Text(t('إشعار لجميع العملاء|Notify all')), onPressed: !online ? null : () => _sendNotice(null)),
        const SizedBox(height: 8),
        OutlinedButton.icon(icon: const Icon(Icons.person), label: Text(t('إشعار لمستخدم محدد (برقمه)|Notify one user (by id)')), onPressed: !online ? null : () async {
          final r = await formDialog(context, t('رقم المستخدم|User id'), [FD('id', 'ID', type: 'num')]);
          if (r != null) _sendNotice(int.tryParse(r['id'] ?? ''));
        }),
      ]);

  Future<void> _sendNotice(int? uid) async {
    final r = await formDialog(context, t('الإشعار|Notice'), [FD('t', t('العنوان|Title')), FD('b', t('النص|Body'))]);
    if (r == null) return;
    await run(context, () => Central.call('POST', '/admin/notify', body: {'title': r['t'], 'body': r['b'], if (uid != null) 'user_id': uid}, headers: _h), ok: t('تم الإرسال|Sent'));
  }

  Widget _audit() => RefreshIndicator(
      onRefresh: _load,
      child: ListView(children: [
        if (audit.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(t('لا سجل (غير متصل بالخادم أو لا عمليات).|No log.'))),
        for (final a in audit) ListTile(dense: true, title: Text('${a['action']}'), subtitle: Text('${_ts(a['at'])} · ${a['actor']} · ${a['target']} ${a['detail']}')),
      ]));

  Widget _settings() => ListView(padding: const EdgeInsets.all(12), children: [
        ListTile(leading: const Icon(Icons.public), title: Text(t('رابط موقع المطوّر (https)|Developer site URL (https)')), subtitle: Text(Cfg.get('dev_site_url').isEmpty ? t('غير محدد|not set') : Cfg.get('dev_site_url')), onTap: () async {
          final r = await formDialog(context, t('رابط الموقع|Site URL'), [FD('u', 'https://…', init: Cfg.get('dev_site_url'))]);
          if (r == null) return;
          final u = (r['u'] ?? '').trim();
          if (u.isNotEmpty && !u.startsWith('https://')) {
            if (mounted) toast(context, t('https فقط|https only'), err: true);
            return;
          }
          await run(context, () async {
            if (online) await Central.call('PUT', '/admin/config', body: {'dev_site_url': u}, headers: _h); // يتغيّر لكل العملاء دون تحديث APK
            await Cfg.set('dev_site_url', u);
          });
          if (mounted) setState(() {});
        }),
        ListTile(leading: const Icon(Icons.password), title: Text(t('تغيير كلمة مرور بوابة المطوّر|Change developer password')), subtitle: Text(t('تُغيَّر على الخادم؛ تنتهي كل جلسات الإدارة.|Changed on the server; all admin sessions end.')), enabled: online, onTap: () async {
          final r = await formDialog(context, t('تغيير كلمة المرور|Change password'), [FD('o', t('الحالية|Current'), type: 'pass'), FD('n', t('الجديدة (10 أحرف على الأقل)|New (min 10)'), type: 'pass')]);
          if (r == null) return;
          await run(context, () => Central.call('POST', '/admin/change-password', body: {'old_password': r['o'], 'new_password': r['n']}, headers: _h), ok: t('تم. أعد الدخول.|Done. Sign in again.'));
          if (mounted) Navigator.of(context).popUntil((x) => x.isFirst);
        }),
        section(context, t('إعداد Google (للمطوّر فقط — مرة واحدة)|Google setup (developer only, once)')),
        Text(t('العميل لا يرى هذا. يجب تسجيل التطبيق في Google Cloud مرة واحدة:\n1) مشروع جديد ← فعّل Drive API.\n2) شاشة موافقة OAuth ثم Credentials ← OAuth client ID نوع Android بالحزمة والبصمة أدناه (أضف بصمة Release أيضًا عند النشر).\n3) أنشئ OAuth client من نوع Web وضع معرفه في --dart-define=ASM_GOOGLE_SERVER_CLIENT_ID لتحصل على id_token يتحقق منه الخادم عبر ASM_GOOGLE_CLIENT_IDS.\nلا تضع أي secret للخادم داخل التطبيق.|Customers never see this. Register the app in Google Cloud once (see steps).'), style: const TextStyle(height: 1.6)),
        SelectableText('${t('الحزمة|Package')}: $kPackageName\nSHA-1 debug: $kSha1'),
        section(context, t('الذكاء الاصطناعي|AI')),
        Text(t('المساعد المحلي يعمل تلقائيًا بلا مفاتيح. الذكاء السحابي الاختياري يُدار عبر خادم وسيط يحتفظ بمفتاح المزوّد؛ لم يُنشأ هذا الوسيط بعد في هذا الإصدار.|Local assistant needs no key. The optional cloud AI should go through a proxy holding the provider key; that proxy is not built yet.')),
        section(context, t('تقارير|Reports')),
        Text(t('التصدير الحالي: CSV يفتحه Excel. PDF وXLSX الأصلي غير منفذين بعد.|Current export: CSV (opens in Excel). Native PDF/XLSX not implemented yet.')),
      ]);

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _touch(),
      child: DefaultTabController(
          length: 5,
          child: Scaffold(
            appBar: AppBar(
                title: const Text('ASM DEVELOPER CONTROL CENTER', style: TextStyle(fontSize: 14, color: _gold)),
                backgroundColor: _violet,
                foregroundColor: Colors.white,
                actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: online ? _load : null), IconButton(icon: const Icon(Icons.logout), tooltip: t('خروج|Sign out'), onPressed: _out)],
                bottom: TabBar(isScrollable: true, labelColor: _gold, unselectedLabelColor: Colors.white70, indicatorColor: _gold, tabs: [Tab(text: t('نظرة عامة|Overview')), Tab(text: t('العملاء|Customers')), Tab(text: t('الإشعارات|Notices')), Tab(text: t('سجل الإدارة|Audit')), Tab(text: t('الإعدادات|Settings'))])),
            body: TabBarView(children: [_overview(), _users(), _notify(), _audit(), _settings()]),
          )),
    );
  }
}
