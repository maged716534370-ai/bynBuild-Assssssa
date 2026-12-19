// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'analytics.dart';
import 'db.dart';
import 'engine.dart';
import 'google_sync.dart';
import 'modules.dart';
import 'screens_extra.dart';
import 'screens_fin.dart';
import 'screens_sys.dart';
import 'screens_trade.dart';
import 'sync.dart';
import 'ui_kit.dart';

const _groupColors = {'trade': Color(0xFF1E88E5), 'fin': Color(0xFF2E7D32), 'biz': Color(0xFFEF6C00), 'more': Color(0xFF8E24AA)};

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int idx = 0;
  bool online = true;
  Timer? timer;
  static bool _welcomed = false;

  @override
  void initState() {
    super.initState();
    if (!_welcomed) {
      _welcomed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || !Cfg.on('welcome_msg', true)) return;
        if (Cfg.get('first_welcome').isEmpty) {
          await Cfg.set('first_welcome', '1');
          if (!mounted) return;
          await showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                    icon: const Icon(Icons.waving_hand, size: 40),
                    title: Text(t('مرحبًا بك في ASM|Welcome to ASM')),
                    content: Text('${welcomeMessage()}\n\n${t('ابدأ بإضافة عميل أو منتج، أو اسأل ASM AI. كل بياناتك محفوظة على جهازك وتعمل دون إنترنت. يمكنك إيقاف هذه الرسالة من الإعدادات.|Start by adding a customer or a product, or ask ASM AI. Your data stays on your device and works offline. You can turn this message off in Settings.')}'),
                    actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(t('ابدأ|Start')))],
                  ));
        } else {
          toast(context, welcomeMessage(), sound: false);
        }
      });
    }
    SyncEngine.startAuto();
    _ping();
    timer = Timer.periodic(const Duration(seconds: 10), (_) => _ping());
  }

  @override
  void dispose() {
    timer?.cancel();
    SyncEngine.stopAuto();
    super.dispose();
  }

  Future<void> _ping() async {
    bool ok;
    try {
      final r = await InternetAddress.lookup('example.com').timeout(const Duration(seconds: 4));
      ok = r.isNotEmpty;
    } catch (_) {
      ok = false;
    }
    if (mounted && ok != online) {
      final was = online;
      setState(() => online = ok);
      if (!ok) {
        _offlineNote();
      } else if (!was) {
        _reconnected();
      }
    }
  }

  void _offlineNote() {
    Cfg.set('sync_pending', '1');
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentMaterialBanner();
    m.showMaterialBanner(MaterialBanner(
      leading: const Icon(Icons.cloud_off, color: Colors.orange),
      content: Text(t('أنت غير متصل بالإنترنت — يعمل التطبيق محليًا، وعند عودة الاتصال سيُحدَّث النسخ الاحتياطي تلقائيًا.|You are offline — the app works locally; when the connection returns the backup is refreshed automatically.')),
      actions: [TextButton(onPressed: () => m.hideCurrentMaterialBanner(), child: Text(t('إخفاء|Hide')))],
    ));
    Timer(const Duration(seconds: 5), () {
      if (mounted) m.hideCurrentMaterialBanner();
    });
  }

  Future<void> _reconnected() async {
    if (SyncEngine.enabled && !SyncEngine.paused) {
      try {
        await SyncEngine.syncNow(silent: true);
        if (mounted) toast(context, t('عاد الاتصال — تمت مزامنة التغييرات ✓|Back online — changes synced ✓'));
      } catch (e) {
        if (mounted) toast(context, GoogleSync.explain(e), err: true);
      }
    }
    if (Cfg.get('sync_pending') != '1') return;
    await Cfg.set('sync_pending', '');
    try {
      await Backup.create(pass: Backup.pass);
      var msg = t('عاد الاتصال — تم تحديث النسخة الاحتياطية المحلية.|Back online — local backup refreshed.');
      if (GoogleSync.linked && Cfg.on('g_auto')) {
        try {
          await GoogleSync.uploadNow();
          msg = t('عاد الاتصال — رُفعت نسخة مشفرة إلى Google Drive ✓|Back online — encrypted backup uploaded to Google Drive ✓');
        } catch (e) {
          msg = '$msg ${GoogleSync.explain(e)}';
        }
      }
      if (mounted) toast(context, msg);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    const groups = ['', 'trade', 'fin', 'biz', 'more'];
    final titles = [Cfg.get('company').isEmpty ? 'ASM' : Cfg.get('company'), t('التجارة والمخزون|Trade & inventory'), t('المالية|Finance'), t('إدارة الأعمال|Business'), t('المزيد|More')];
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(titles[idx], style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          Tooltip(
              message: online ? t('متصل — الذكاء الخارجي متاح|Online — external AI available') : t('دون إنترنت — كل بياناتك محفوظة على الجهاز|Offline — data stored on device'),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(online ? Icons.cloud_done_outlined : Icons.cloud_off, size: 20, color: online ? Colors.green : Colors.orange))),
          IconButton(icon: const Icon(Icons.search), onPressed: () => go(context, const SearchScreen())),
          IconButton(icon: const Icon(Icons.notifications_none), onPressed: () => go(context, const NotifScreen())),
          ValueListenableBuilder<bool>(
              valueListenable: hideBal,
              builder: (_, h, __) => IconButton(
                  icon: Icon(h ? Icons.visibility_off : Icons.visibility),
                  onPressed: () async {
                    hideBal.value = !h;
                    await Cfg.set('hide_bal', hideBal.value ? '1' : '0');
                  })),
        ],
      ),
      body: AnimatedSwitcher(duration: Cfg.on('reduce_motion') ? Duration.zero : const Duration(milliseconds: 220), child: KeyedSubtree(key: ValueKey(idx), child: idx == 0 ? const Dashboard() : ModuleGrid(groups[idx]))),
      floatingActionButton: can('pos') && idx == 0
          ? FloatingActionButton.extended(
              onPressed: () => go(context, const PosScreen()),
              icon: const Icon(Icons.point_of_sale),
              label: Text(t('بيع سريع|Quick sale')),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: idx,
        onDestinationSelected: (i) {
          sfx();
          setState(() => idx = i);
        },
        destinations: [
          NavigationDestination(icon: const Icon(Icons.dashboard_outlined), selectedIcon: const Icon(Icons.dashboard), label: t('الرئيسية|Home')),
          NavigationDestination(icon: const Icon(Icons.storefront_outlined), selectedIcon: const Icon(Icons.storefront), label: t('التجارة|Trade')),
          NavigationDestination(icon: const Icon(Icons.account_balance_outlined), selectedIcon: const Icon(Icons.account_balance), label: t('المالية|Finance')),
          NavigationDestination(icon: const Icon(Icons.business_outlined), selectedIcon: const Icon(Icons.business), label: t('الأعمال|Business')),
          NavigationDestination(icon: const Icon(Icons.apps_outlined), selectedIcon: const Icon(Icons.apps), label: t('المزيد|More')),
        ],
      ),
    );
  }
}

class ModuleGrid extends StatelessWidget {
  final String group;
  const ModuleGrid(this.group, {super.key});
  @override
  Widget build(BuildContext context) {
    final list = mods.where((m) => m.group == group && m.build != null && Cfg.get('mod_${m.id}', '1') == '1' && can(m.perm)).toList();
    if (list.isEmpty) return Center(child: Text(t('لا توجد وحدات متاحة لصلاحياتك|No modules available for your role')));
    return GridView.builder(
      padding: const EdgeInsets.all(14),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150, mainAxisExtent: 118, crossAxisSpacing: 12, mainAxisSpacing: 12),
      itemCount: list.length,
      itemBuilder: (c, i) => _Tile(list[i]),
    );
  }
}

class _Tile extends StatelessWidget {
  final Mod m;
  const _Tile(this.m);
  @override
  Widget build(BuildContext context) {
    final col = _groupColors[m.group] ?? Theme.of(context).colorScheme.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        sfx();
        go(context, m.build!());
      },
      child: Container(
        decoration: BoxDecoration(color: col.withOpacity(0.10), borderRadius: BorderRadius.circular(18), border: Border.all(color: col.withOpacity(0.25))),
        padding: const EdgeInsets.all(8),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: col.withOpacity(0.18), shape: BoxShape.circle), child: Icon(m.icon, size: 26, color: col)),
          const SizedBox(height: 8),
          Text(t(m.name), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _Qa extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _Qa(this.icon, this.label, this.color, this.onTap);
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          sfx();
          onTap();
        },
        child: SizedBox(
            width: 78,
            child: Column(children: [
              CircleAvatar(radius: 24, backgroundColor: color.withOpacity(0.15), child: Icon(icon, color: color)),
              const SizedBox(height: 4),
              Text(label, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 11.5)),
            ])),
      );
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  late Future<List<Object>> fut = _load();
  bool months = false;

  Future<List<Object>> _load() async {
    Future<double> cnt(String sql) async => nz((await DB.db.rawQuery(sql)).first.values.first);
    return [
      await Rep.kpis(),
      await Rep.last7(),
      await Notify.compute(),
      await DB.db.rawQuery('SELECT e.no,e.date,e.memo,e.type,(SELECT IFNULL(SUM(debit),0) FROM lines WHERE entry_id=e.id) amt FROM entries e ORDER BY e.id DESC LIMIT 8'),
      [await cnt('SELECT COUNT(*) FROM products WHERE deleted=0'), await cnt("SELECT COUNT(*) FROM invoices WHERE status='posted'"), await cnt('SELECT COUNT(*) FROM parties WHERE deleted=0 AND id!=1')],
      await Rep.last6Months(),
      await Suggest.compute(),
    ];
  }

  void _refresh() => setState(() => fut = _load());

  Future<void> _open(Widget w) async {
    await go(context, w);
    if (mounted) _refresh();
  }

  Widget _kpi(BuildContext c, String title, double v, IconData ic, {bool signed = false, Color? color}) {
    final col = color ?? Theme.of(c).colorScheme.primary;
    return Container(
      width: (MediaQuery.of(c).size.width - 34) / 2,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: col.withOpacity(0.09), borderRadius: BorderRadius.circular(16), border: Border.all(color: col.withOpacity(0.2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(ic, size: 18, color: col), const SizedBox(width: 6), Expanded(child: Text(title, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis))]),
        const SizedBox(height: 6),
        FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Money(v, signed: signed, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
      ]),
    );
  }

  Widget _mini(Color on, String label, double v) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: on.withOpacity(0.8), fontSize: 11.5)),
        FittedBox(fit: BoxFit.scaleDown, child: Money(v, style: TextStyle(color: on, fontWeight: FontWeight.w600))),
      ]));

  @override
  Widget build(BuildContext context) {
    final pins = Cfg.get('pins').split(',').where((e) => e.isNotEmpty).toList();
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: () async => _refresh(),
      child: FutureBuilder<List<Object>>(
          future: fut,
          builder: (c, s) {
            if (s.hasError) return ListView(children: [Padding(padding: const EdgeInsets.all(20), child: Text(errMsg(s.error!)))]);
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final k = s.data![0] as Map<String, double>;
            final ch7 = s.data![1] as List<List<double>>;
            final alerts = s.data![2] as List<Alert>;
            final recent = s.data![3] as List<Rw>;
            final counts = s.data![4] as List<double>;
            final ch6 = s.data![5] as List<List<double>>;
            final tips = s.data![6] as List<Tip>;
            final empty = counts[0] == 0 && counts[1] == 0 && counts[2] == 0;
            final target = Cfg.num('sales_target', 0);
            return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 90), children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [cs.primary, cs.tertiary]), borderRadius: BorderRadius.circular(24)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${t('مرحبًا|Hello')} ${Session.name} 👋', style: TextStyle(color: cs.onPrimary, fontSize: 15)),
                  const SizedBox(height: 10),
                  Text(t('إجمالي النقد والبنوك|Cash & banks total'), style: TextStyle(color: cs.onPrimary.withOpacity(0.8), fontSize: 12)),
                  FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Money(k['cash']!, style: TextStyle(color: cs.onPrimary, fontSize: 32, fontWeight: FontWeight.bold))),
                  const SizedBox(height: 12),
                  Row(children: [_mini(cs.onPrimary, t('لك|Owed to you'), k['recv']!), _mini(cs.onPrimary, t('عليك|You owe'), k['pay']!), _mini(cs.onPrimary, t('المخزون|Stock'), k['stock']!)]),
                ]),
              ),
              if (target > 0) ...[
                const SizedBox(height: 12),
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [const Icon(Icons.flag, size: 18), const SizedBox(width: 6), Expanded(child: Text(t('هدف مبيعات الشهر|Monthly sales target'))), Text('${fmt((k['sales_month']! * 100 / target).clamp(0, 999), 0)}%', style: const TextStyle(fontWeight: FontWeight.bold))]),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(value: (k['sales_month']! / target).clamp(0, 1).toDouble(), minHeight: 8, borderRadius: BorderRadius.circular(8)),
                          const SizedBox(height: 4),
                          Text('${fmt(k['sales_month']!)} / ${fmt(target)} ${Cur.base}', style: const TextStyle(fontSize: 12)),
                        ]))),
              ],
              if (empty)
                Card(
                    margin: const EdgeInsets.only(top: 12),
                    child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t('ابدأ بإدخال بياناتك الحقيقية|Start with your real data'), style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 6),
                          Text(t('1) أضف عملاءك وموردك 2) أضف منتجاتك (أو استورد من CSV) 3) أدخل أسعار الصرف إن تعاملت بعملات أخرى 4) سجّل أول عملية بيع.|1) Add parties 2) Add products (or import CSV) 3) Set exchange rates 4) Record your first sale.')),
                          const SizedBox(height: 8),
                          Wrap(spacing: 8, children: [
                            ActionChip(avatar: const Icon(Icons.person_add, size: 16), label: Text(t('عميل|Customer')), onPressed: () async {
                              await editParty(c, null, 'customer');
                              _refresh();
                            }),
                            ActionChip(avatar: const Icon(Icons.add_box, size: 16), label: Text(t('منتج|Product')), onPressed: () async {
                              await editProduct(c, null);
                              _refresh();
                            }),
                          ]),
                        ]))),
              section(c, t('إجراءات سريعة|Quick actions')),
              Wrap(spacing: 6, runSpacing: 10, children: [
                if (can('pos')) _Qa(Icons.point_of_sale, t('نقطة البيع|POS'), Colors.blue, () => _open(const PosScreen())),
                if (can('trade')) _Qa(Icons.receipt_long, t('فاتورة بيع|Sale'), Colors.indigo, () => _open(const InvoiceEditor(type: 'sale'))),
                if (can('trade')) _Qa(Icons.shopping_cart, t('فاتورة شراء|Purchase'), Colors.teal, () => _open(const InvoiceEditor(type: 'purchase'))),
                if (can('finance')) _Qa(Icons.south_west, t('سند قبض|Receipt'), Colors.green, () => _open(const VoucherScreen('in'))),
                if (can('finance')) _Qa(Icons.north_east, t('سند صرف|Payment'), Colors.red, () => _open(const VoucherScreen('out'))),
                if (can('finance')) _Qa(Icons.money_off, t('مصروف|Expense'), Colors.deepOrange, () async {
                  await addExpense(c, 'expense');
                  _refresh();
                }),
                if (can('trade')) _Qa(Icons.person_add, t('عميل جديد|New customer'), Colors.purple, () async {
                  await editParty(c, null, 'customer');
                  _refresh();
                }),
                if (can('inventory')) _Qa(Icons.add_box, t('منتج جديد|New product'), Colors.brown, () async {
                  await editProduct(c, null);
                  _refresh();
                }),
                if (can('finance')) _Qa(Icons.event_available, t('إغلاق يومي|Daily close'), Colors.cyan.shade700, () => _open(const DailyCloseScreen())),
                if (can('inventory')) _Qa(Icons.auto_graph, t('إعادة الطلب|Reorder'), Colors.amber.shade800, () => _open(const ReorderScreen())),
                if (can('ai')) _Qa(Icons.auto_awesome, 'ASM AI', Colors.pink, () => _open(const AiScreen())),
                if (can('reports')) _Qa(Icons.assessment, t('التقارير|Reports'), Colors.blueGrey, () => _open(const ReportsScreen())),
              ]),
              section(c, t('مؤشرات الأداء|Performance')),
              Wrap(spacing: 10, runSpacing: 10, children: [
                _kpi(c, t('مبيعات اليوم|Sales today'), k['sales_today']!, Icons.today),
                _kpi(c, t('مبيعات الشهر|Sales (month)'), k['sales_month']!, Icons.trending_up, color: Colors.blue),
                _kpi(c, t('مشتريات الشهر|Purchases (month)'), k['purch_month']!, Icons.shopping_cart, color: Colors.teal),
                _kpi(c, t('مصروفات الشهر|Expenses (month)'), k['exp_month']!, Icons.money_off, color: Colors.red),
                _kpi(c, t('ربح اليوم|Profit today'), k['profit_today']!, Icons.today, signed: true),
                _kpi(c, t('ربح الشهر|Profit (month)'), k['profit_month']!, Icons.paid, signed: true),
                _kpi(c, t('ربح السنة|Profit (year)'), k['profit_year']!, Icons.calendar_month, signed: true),
                _kpi(c, t('ديون متأخرة|Overdue debts'), k['overdue']!, Icons.warning_amber, color: Colors.orange),
              ]),
              section(c, t('المبيعات مقابل المصروفات|Sales vs expenses'), trailing: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [ButtonSegment(value: false, label: Text(t('7 أيام|7d'))), ButtonSegment(value: true, label: Text(t('6 أشهر|6m')))],
                  selected: {months},
                  onSelectionChanged: (v) => setState(() => months = v.first))),
              Card(child: Padding(padding: const EdgeInsets.all(12), child: months ? Bars(Rep.last6Labels(), ch6[0], ch6[1]) : Bars(Rep.last7Labels(), ch7[0], ch7[1]))),
              if (can('ai'))
                Card(
                    margin: const EdgeInsets.only(top: 12),
                    child: ListTile(
                      leading: const Icon(Icons.auto_awesome),
                      title: Text(t('تقرير المدير من ASM AI|ASM AI manager brief')),
                      subtitle: Text(t('محلي دائمًا، وذكاء خارجي عند توفر الإنترنت|Always local, external AI when online')),
                      onTap: () => _open(AiScreen(initial: t('تقرير المدير|Manager brief'))),
                    )),
              if (pins.isNotEmpty) ...[
                section(c, t('المفضلة|Pinned')),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final m in mods.where((m) => pins.contains(m.id) && m.build != null && can(m.perm)))
                    ActionChip(avatar: Icon(m.icon, size: 16), label: Text(t(m.name)), onPressed: () => _open(m.build!())),
                ]),
              ],
              section(c, t('اقتراحات ASM الذكية|ASM smart suggestions')),
              Card(
                  child: Column(children: [
                for (final tp in tips)
                  ListTile(
                    dense: true,
                    leading: Icon(tp.level == 2 ? Icons.priority_high : (tp.level == 1 ? Icons.lightbulb : Icons.info_outline), color: tp.level == 2 ? Colors.red : (tp.level == 1 ? Colors.orange : Colors.blueGrey), size: 20),
                    title: Text(tp.text, style: const TextStyle(fontSize: 13)),
                    trailing: tp.mod == null ? null : const Icon(Icons.chevron_left, size: 18),
                    onTap: tp.mod == null
                        ? null
                        : () {
                            final m = mods.where((e) => e.id == tp.mod && e.build != null).toList();
                            if (m.isNotEmpty && can(m.first.perm)) _open(m.first.build!());
                          },
                  ),
              ])),
              if (alerts.isNotEmpty) ...[
                section(c, t('تنبيهات|Alerts'), trailing: TextButton(onPressed: () => go(c, const NotifScreen()), child: Text(t('الكل|All')))),
                for (final a in alerts.take(4)) ListTile(dense: true, leading: Icon(a.level == 2 ? Icons.error : Icons.warning_amber, color: a.level == 2 ? Colors.red : Colors.orange, size: 20), title: Text(a.text, style: const TextStyle(fontSize: 13))),
              ],
              section(c, t('آخر العمليات|Recent activity')),
              if (recent.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(t('لا توجد عمليات بعد.|No activity yet.'))),
              for (final r in recent) ListTile(dense: true, leading: const Icon(Icons.history, size: 18), title: Text('${r['memo'] ?? ''}'), subtitle: Text('${r['no']} · ${r['date']}'), trailing: Money(nz(r['amt']))),
            ]);
          }),
    );
  }
}
