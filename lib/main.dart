// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'crypto_box.dart';
import 'db.dart';
import 'engine.dart';
import 'google_sync.dart';
import 'home.dart';
import 'screens_extra.dart';
import 'screens_google.dart';
import 'sync.dart';
import 'ui_kit.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('en');
  await DB.open();
  await Cfg.load();
  await Vault.load();
  SyncEngine.init();
  lang = Cfg.get('lang', 'ar');
  hideBal.value = Cfg.on('hide_bal');
  runApp(const AsmApp());
}

class AsmApp extends StatelessWidget {
  const AsmApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: appTick,
      builder: (_, __, ___) {
        final seed = Color(int.tryParse(Cfg.get('seed', '${0xFF6A1B9A}')) ?? 0xFF6A1B9A);
        ThemeData th(Brightness b) {
          var cs = ColorScheme.fromSeed(seedColor: seed, brightness: b);
          final black = b == Brightness.dark && Cfg.on('amoled');
          if (black) cs = cs.copyWith(surface: Colors.black);
          return ThemeData(
            useMaterial3: true,
            colorScheme: cs,
            scaffoldBackgroundColor: black ? Colors.black : null,
            visualDensity: Cfg.on('dense') ? VisualDensity.compact : VisualDensity.standard,
            cardTheme: CardTheme(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Cfg.num('radius', 12)))),
            appBarTheme: const AppBarTheme(centerTitle: false, scrolledUnderElevation: 0),
            navigationBarTheme: const NavigationBarThemeData(height: 68, labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected),
            inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: cs.surfaceContainerHighest.withOpacity(0.45)),
            filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), minimumSize: const Size(48, 46))),
            pageTransitionsTheme: Cfg.on('reduce_motion') ? const PageTransitionsTheme(builders: {TargetPlatform.android: _NoAnim(), TargetPlatform.iOS: _NoAnim()}) : null,
          );
        }
        final mode = {'light': ThemeMode.light, 'dark': ThemeMode.dark}[Cfg.get('theme', 'system')] ?? ThemeMode.system;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'ASM المحاسب العربي',
          locale: Locale(lang),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          theme: th(Brightness.light),
          darkTheme: th(Brightness.dark),
          themeMode: mode,
          builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(Cfg.num('font', 1.0))), child: child!),
          home: const Root(),
        );
      },
    );
  }
}

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> with WidgetsBindingObserver {
  bool unlocked = false, started = false;
  DateTime? pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<bool> _needsLogin() async {
    final us = await DB.db.query('users', where: 'active=1');
    return us.length > 1 || us.any((u) => '${u['pin'] ?? ''}'.isNotEmpty);
  }

  Future<void> _boot() async {
    if (Cfg.get('setup').isEmpty) {
      if (mounted) setState(() => started = true);
      return;
    }
    if (!await _needsLogin()) {
      Session.user = (await DB.db.query('users', where: 'active=1', limit: 1)).first;
      unlocked = true;
      _background();
    }
    if (mounted) setState(() => started = true);
  }

  Future<void> _background() async {
    try {
      await Recur.run();
    } catch (_) {}
    try {
      await Backup.auto();
    } catch (_) {}
    try {
      await GoogleSync.autoIfDue();
    } catch (e) {
      await Cfg.set('g_warn', GoogleSync.explain(e)); // يظهر في شاشة Google ولا يُبتلع
    }
    try {
      if (SyncEngine.enabled && !SyncEngine.paused) await SyncEngine.syncNow(silent: true);
    } catch (e) {
      debugPrint('boot sync: $e'); // الخطأ محفوظ في sync_last_err
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) pausedAt = DateTime.now();
    if (s == AppLifecycleState.resumed && pausedAt != null && unlocked && Cfg.on('autolock', true)) {
      final secs = Cfg.num('lock_secs', 30).toInt();
      if (DateTime.now().difference(pausedAt!).inSeconds >= secs) {
        _needsLogin().then((need) {
          if (need && mounted) setState(() => unlocked = false);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!started) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (Cfg.get('setup').isEmpty) {
      return SetupScreen(onDone: () {
        unlocked = true;
        _background();
        setState(() {});
      });
    }
    if (!unlocked) {
      return LoginScreen(onOk: () {
        unlocked = true;
        _background();
        setState(() {});
      });
    }
    return const Shell();
  }
}

class SetupScreen extends StatefulWidget {
  final VoidCallback onDone;
  const SetupScreen({super.key, required this.onDone});
  @override
  State<SetupScreen> createState() => _SetupState();
}

class _SetupState extends State<SetupScreen> {
  final company = TextEditingController(), owner = TextEditingController(), pin = TextEditingController();
  String language = 'ar', base = 'YER';
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          const SizedBox(height: 20),
          Icon(Icons.account_balance, size: 64, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 8),
          Center(child: Text('ASM المحاسب العربي', style: Theme.of(context).textTheme.headlineSmall)),
          const SizedBox(height: 4),
          Center(child: Text(t('إعداد أولي سريع|Quick setup'))),
          const SizedBox(height: 20),
          drop('اللغة | Language', language, [['ar', 'العربية'], ['en', 'English']], (v) {
            language = v ?? 'ar';
            lang = language;
            setState(() {});
          }),
          fld(company, t('اسم الشركة / المتجر|Company name')),
          drop(t('العملة الأساسية (لا تتغير لاحقًا)|Base currency (fixed later)'), base, [
            ['YER', 'YER - ريال يمني'], ['SAR', 'SAR - ريال سعودي'], ['USD', 'USD - دولار'], ['EUR', 'EUR - يورو'], ['AED', 'AED - درهم'], ['KWD', 'KWD - دينار كويتي'], ['JOD', 'JOD - دينار أردني'], ['EGP', 'EGP - جنيه مصري'], ['GBP', 'GBP - جنيه إسترليني'], ['SYP', 'SYP - ليرة سورية'],
          ], (v) => setState(() => base = v ?? 'YER')),
          fld(owner, t('اسمك (المالك)|Your name (owner)')),
          fld(pin, t('رمز PIN (اختياري، أرقام)|PIN (optional, digits)'), pass: true),
          Text(t('يمكنك استخدام التطبيق دون حساب أو إنترنت. أسعار الصرف تُدخلها أنت من شاشة العملات.|No account or internet needed. You enter exchange rates yourself in Currencies.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (company.text.trim().isEmpty || owner.text.trim().isEmpty) return toast(context, t('أدخل اسم الشركة واسمك|Enter company and your name'), err: true);
                      setState(() => busy = true);
                      try {
                        await DB.seed(base: base, company: company.text.trim(), owner: owner.text.trim(), pin: pin.text.trim(), language: language);
                        Acc.clear();
                        appTick.value++;
                        widget.onDone();
                      } catch (e) {
                        if (mounted) toast(context, errMsg(e), err: true);
                        setState(() => busy = false);
                      }
                    },
              child: Text(t('ابدأ|Start'))),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              icon: const Icon(Icons.login),
              label: Text(t('لدي شركة على جهاز آخر — انضمام عبر Google|I have a company on another device — join via Google')),
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      final ok = await joinCompanyFlow(context);
                      if (ok) {
                        Acc.clear();
                        appTick.value++;
                        widget.onDone();
                      } else if (mounted) {
                        setState(() => busy = false);
                      }
                    }),
          const SizedBox(height: 20),
          Center(child: Text(welcomeMessage(), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
        ]),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  final VoidCallback onOk;
  const LoginScreen({super.key, required this.onOk});
  @override
  State<LoginScreen> createState() => _LoginState();
}

class _LoginState extends State<LoginScreen> {
  List<Rw> users = [];
  String? uid;
  final pin = TextEditingController();
  int fails = 0;
  DateTime? lockedUntil;

  @override
  void initState() {
    super.initState();
    DB.db.query('users', where: 'active=1', orderBy: 'id').then((u) {
      if (mounted) {
        setState(() {
          users = u;
          uid = '${(Session.user?['id'] ?? u.first['id'])}';
        });
      }
    });
  }

  Future<void> _login() async {
    if (lockedUntil != null && DateTime.now().isBefore(lockedUntil!)) {
      toast(context, t('محاولات كثيرة خاطئة — انتظر قليلًا|Too many wrong attempts — wait a moment'), err: true);
      return;
    }
    final u = users.firstWhere((e) => '${e['id']}' == uid);
    final stored = '${u['pin'] ?? ''}';
    if (stored.isEmpty || stored == hashPin(pin.text.trim())) {
      Session.user = u;
      await DB.audit(DB.db, 'login', '${u['name']}', '');
      widget.onOk();
    } else {
      fails++;
      pin.clear();
      if (fails >= 5) lockedUntil = DateTime.now().add(Duration(seconds: 30 * (fails - 4)));
      toast(context, t('رمز PIN خاطئ|Wrong PIN') + (fails >= 3 ? ' ($fails)' : ''), err: true);
      await DB.audit(DB.db, 'login_failed', '${u['name']}', 'attempt $fails');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
              Icon(Icons.lock, size: 56, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 12),
              Center(child: Text(Cfg.get('company'), style: Theme.of(context).textTheme.titleLarge)),
              const SizedBox(height: 16),
              drop(t('المستخدم|User'), uid, [for (final u in users) ['${u['id']}', '${u['name']}']], (v) => setState(() => uid = v)),
              fld(pin, 'PIN', pass: true, onSubmit: (_) => _login()),
              const SizedBox(height: 8),
              FilledButton(onPressed: users.isEmpty ? null : _login, child: Text(t('دخول|Unlock'))),
              if (GoogleSync.linked) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                    icon: const Icon(Icons.account_circle),
                    label: Text(t('الدخول بحساب Google (يتطلب إنترنت)|Sign in with Google (needs internet)')),
                    onPressed: () async {
                      try {
                        final a = await GoogleSync.signInRaw();
                        if (a.email.toLowerCase() == Cfg.get('g_email').toLowerCase() && users.isNotEmpty) {
                          Session.user = users.firstWhere((u) => u['role'] == 'owner', orElse: () => users.first);
                          await DB.audit(DB.db, 'login_google', a.email, '');
                          widget.onOk();
                        } else if (mounted) {
                          toast(context, t('هذا الحساب غير مرتبط بالتطبيق|This account is not linked to the app'), err: true);
                        }
                      } catch (e) {
                        if (mounted) toast(context, GoogleSync.explain(e), err: true);
                      }
                    }),
              ],
              const SizedBox(height: 24),
              Center(child: Text(welcomeMessage(), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
              Center(child: Text('© 2026 ASM', style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor))),
            ]),
          ),
        ),
      ),
    );
  }
}


class _NoAnim extends PageTransitionsBuilder {
  const _NoAnim();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) => child;
}
