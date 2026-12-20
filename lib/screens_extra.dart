// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'analytics.dart';
import 'db.dart';
import 'engine.dart';
import 'screens_biz.dart';
import 'screens_fin.dart';
import 'screens_sys.dart';
import 'screens_trade.dart';
import 'dev_portal.dart';
import 'ui_kit.dart';

const kOwner = 'عصام ماجد رشاد حمود المليكي';
const kOwnerEn = 'Essam Majed Rashad Hamoud Al-Maliki';
const kWhatsapp = '711040694';
const kEmail = 'maged716534370@gmail.com';
const kVersion = 'ASM 2026 · 1.0.0';

String welcomeMessage() => t('المطور $kOwner يرحب بكم|Developer $kOwnerEn welcomes you');

// ───────────────────────── حول التطبيق وحقوق الملكية ─────────────────────────
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  Future<void> _wa(BuildContext c) async {
    final cc = Cfg.get('country_code').isEmpty ? '967' : Cfg.get('country_code');
    await run(c, () async {
      final ok = await launchUrl(Uri.parse('https://wa.me/$cc$kWhatsapp'), mode: LaunchMode.externalApplication);
      if (!ok) throw Exception(t('تعذر فتح واتساب|Could not open WhatsApp'));
    });
  }

  Future<void> _mail(BuildContext c) async {
    await run(c, () async {
      final ok = await launchUrl(Uri.parse('mailto:$kEmail'), mode: LaunchMode.externalApplication);
      if (!ok) throw Exception(t('لا يوجد تطبيق بريد|No mail app'));
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(t('حول التطبيق وحقوق الملكية|About & copyright'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Icon(Icons.account_balance, size: 72, color: cs.primary),
        const SizedBox(height: 8),
        Center(child: Text('ASM المحاسب العربي', style: Theme.of(context).textTheme.headlineSmall)),
        const Center(child: Text('ASM Arabic Accountant')),
        Center(child: Padding(padding: const EdgeInsets.all(6), child: Text(t('ASM المحاسب الشامل — عملاق التجارة وإدارة الأعمال|ASM — Complete trade & business management'), textAlign: TextAlign.center))),
        Center(child: Text('${t('الإصدار|Version')}: $kVersion', style: TextStyle(color: Theme.of(context).hintColor))),
        ListTile(dense: true, leading: const Icon(Icons.gavel), title: Text(t('الشروط والأحكام|Terms & conditions')), trailing: const Icon(Icons.chevron_left), onTap: () => go(context, const TermsScreen())),
        section(context, t('المطور وصاحب الحقوق|Developer & rights holder')),
        Card(
            child: Column(children: [
          ListTile(leading: const Icon(Icons.person), title: Text(lang == 'ar' ? kOwner : kOwnerEn), subtitle: Text(t('صاحب المشروع والمطور|Project owner & developer'))),
          ListTile(leading: const Icon(Icons.chat), title: const Text(kWhatsapp, textDirection: TextDirection.ltr), subtitle: Text(t('واتساب المطور (اضغط للمراسلة)|Developer WhatsApp (tap to chat)')), onTap: () => _wa(context)),
          ListTile(leading: const Icon(Icons.email), title: const Text(kEmail, textDirection: TextDirection.ltr), subtitle: Text(t('البريد الإلكتروني|Email')), onTap: () => _mail(context)),
        ])),
        section(context, t('إشعار حقوق الملكية|Copyright notice')),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                    '© 2026 — ${t('جميع الحقوق محفوظة.|All rights reserved.')}\n\nASM المحاسب العربي | ASM Arabic Accountant\n\n${t('حقوق تصميم وتطوير وبرمجة التطبيق محفوظة لصاحب المشروع والمطور $kOwner وفق اتفاقيات الملكية الفكرية المعمول بها.\n\nيُمنع نسخ أو إعادة توزيع أو بيع الكود المصدري أو إزالة إشعارات الملكية أو نسب العمل إلى جهة أخرى دون تصريح قانوني وموافقة خطية من صاحب الحقوق.\n\nجميع العلامات والأسماء والمكونات الخارجية تخضع لحقوق وتراخيص أصحابها.|Design, development and programming rights belong to the project owner and developer $kOwnerEn under applicable intellectual property agreements.\n\nCopying, redistributing or selling the source code, removing ownership notices, or attributing the work to others without legal authorization and written consent is prohibited.\n\nAll external trademarks, names and components remain subject to the rights and licenses of their owners.')}',
                    style: const TextStyle(height: 1.6)))),
        section(context, t('المكونات الخارجية وتراخيصها|Third-party components')),
        Card(
            child: Column(children: [
          for (final e in const [
            ['Flutter / Dart', 'BSD-3-Clause'],
            ['sqflite', 'BSD-2-Clause'],
            ['path / path_provider', 'BSD-3-Clause'],
            ['share_plus', 'BSD-3-Clause'],
            ['url_launcher', 'BSD-3-Clause'],
            ['pdf / printing', 'Apache-2.0'],
            ['crypto / intl', 'BSD-3-Clause'],
            ['encrypt', 'BSD-3-Clause'],
          ])
            ListTile(dense: true, title: Text(e[0]), trailing: Text(e[1], textDirection: TextDirection.ltr)),
          ListTile(
              leading: const Icon(Icons.description),
              title: Text(t('عرض نصوص التراخيص الكاملة|View full license texts')),
              onTap: () => showLicensePage(context: context, applicationName: 'ASM المحاسب العربي', applicationVersion: kVersion, applicationLegalese: '© 2026 $kOwner')),
        ])),
        section(context, t('سجل الإصدارات|Release history')),
        Card(child: ListTile(title: const Text('ASM 2026 · 1.0.0'), subtitle: Text(t('الإصدار الأول: محاسبة مزدوجة، مبيعات ومشتريات، مخزون، عملات، ديون وأقساط، موارد بشرية، أصول، مشاريع، تصنيع، ASM AI المحلي، تقارير، نسخ احتياطي مشفر.|First release: double-entry accounting, sales & purchases, inventory, currencies, debts, HR, assets, projects, manufacturing, local ASM AI, reports, encrypted backup.')))),
        const SizedBox(height: 20),
        Center(child: Text('© 2026 ASM — $kOwner', style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12))),
      ]),
    );
  }
}

// ───────────────────────── Primo: بوابة الوحدات المتقدمة ─────────────────────────
class PrimoScreen extends StatelessWidget {
  const PrimoScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final items = <List<Object?>>[
      [t('المحاسبة الشاملة|Full accounting'), 'ready', Icons.menu_book, () => const AccountingScreen()],
      [t('التقارير المتقدمة|Advanced reports'), 'ready', Icons.assessment, () => const ReportsScreen()],
      [t('الذكاء الاصطناعي (محلي على بياناتك)|AI (local, on your data)'), 'ready', Icons.auto_awesome, () => const AiScreen()],
      [t('إدارة الفروع|Branches'), 'ready', Icons.store, () => const BranchesScreen()],
      [t('النسخ الاحتياطي والتشفير AES|Backup & AES encryption'), 'ready', Icons.enhanced_encryption, () => const BackupScreen()],
      [t('الرواتب والموارد البشرية|Payroll & HR'), 'ready', Icons.badge, () => const HrScreen()],
      [t('التصنيع والإنتاج|Manufacturing'), 'ready', Icons.precision_manufacturing, () => const MfgScreen()],
      [t('المزامنة السحابية|Cloud sync'), 'needs-config', Icons.sync, null],
      [t('قراءة الفواتير OCR|Invoice OCR'), 'planned', Icons.document_scanner, null],
      [t('الأوامر الصوتية|Voice commands'), 'planned', Icons.mic, null],
    ];
    Color col(String s) => s == 'ready' ? Colors.green : (s == 'needs-config' ? Colors.orange : Colors.grey);
    return Scaffold(
      appBar: AppBar(title: const Text('Primo')),
      body: ListView(padding: const EdgeInsets.all(10), children: [
        Padding(padding: const EdgeInsets.all(8), child: Text(t('بوابة الوحدات المتقدمة. الحالة تعكس ما هو مفعّل فعليًا في هذا الإصدار؛ لا توجد وحدة تفتح تلقائيًا دون اختيارك.|Advanced modules hub. Status reflects what really works in this build; nothing opens automatically.'))),
        for (final i in items)
          Card(
              child: ListTile(
            leading: Icon(i[2] as IconData, color: col('${i[1]}')),
            title: Text('${i[0]}'),
            trailing: statusChip('${i[1]}', color: col('${i[1]}')),
            onTap: i[3] == null ? null : () => go(context, (i[3] as Widget Function())()),
          )),
      ]),
    );
  }
}

// ───────────────────────── لعبة التسلية (منفصلة عن المحاسبة) ─────────────────────────
class GameScreen extends StatefulWidget {
  const GameScreen({super.key});
  @override
  State<GameScreen> createState() => _GameState();
}

class _GameState extends State<GameScreen> {
  late List<String> cards;
  late List<bool> up, done;
  int? first;
  int moves = 0;
  bool lock = false;

  @override
  void initState() {
    super.initState();
    _new();
  }

  void _new() {
    const e = ['🍎', '🚗', '⚽', '🎲', '🌙', '🔔', '🍀', '🎈'];
    cards = [...e, ...e]..shuffle();
    up = List<bool>.filled(16, false);
    done = List<bool>.filled(16, false);
    first = null;
    moves = 0;
    lock = false;
  }

  Future<void> _win() async {
    final best = Cfg.num('game_best', 0);
    if (best == 0 || moves < best) await Cfg.set('game_best', '$moves');
    if (mounted) toast(context, t('أحسنت! أنهيتها بـ $moves حركة|Well done! $moves moves'));
  }

  void _tap(int i) {
    if (lock || up[i] || done[i]) return;
    setState(() => up[i] = true);
    if (first == null) {
      first = i;
      return;
    }
    final f = first!;
    first = null;
    setState(() => moves++);
    if (cards[f] == cards[i]) {
      setState(() {
        done[f] = true;
        done[i] = true;
      });
      if (done.every((d) => d)) _win();
    } else {
      lock = true;
      Future.delayed(const Duration(milliseconds: 700), () {
        if (!mounted) return;
        setState(() {
          up[f] = false;
          up[i] = false;
          lock = false;
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final best = Cfg.num('game_best', 0).toInt();
    return Scaffold(
      appBar: AppBar(title: Text(t('لعبة التسلية|Fun game')), actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(_new))]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Text('${t('الحركات|Moves')}: $moves   ${t('أفضل نتيجة|Best')}: ${best == 0 ? '-' : best}')),
        Expanded(
            child: GridView.count(
          crossAxisCount: 4,
          padding: const EdgeInsets.all(12),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (var i = 0; i < 16; i++)
              InkWell(
                  onTap: () => _tap(i),
                  child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: done[i] ? Colors.green.withOpacity(0.25) : Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(12)),
                      child: Text(up[i] || done[i] ? cards[i] : '?', style: const TextStyle(fontSize: 30)))),
          ],
        )),
        Padding(padding: const EdgeInsets.all(8), child: OutlinedButton.icon(icon: const Icon(Icons.arrow_back), label: Text(t('الرجوع إلى ASM|Back to ASM')), onPressed: () => Navigator.pop(context))),
      ]),
    );
  }
}


// ───────────────────────── الإغلاق اليومي ─────────────────────────
class DailyCloseScreen extends StatefulWidget {
  const DailyCloseScreen({super.key});
  @override
  State<DailyCloseScreen> createState() => _DailyCloseState();
}

class _DailyCloseState extends State<DailyCloseScreen> {
  final date = TextEditingController(text: today());
  late Future<Map<String, Object>> fut = _load();

  Future<Map<String, Object>> _load() async {
    final d = date.text;
    final nSales = nz((await DB.db.rawQuery("SELECT COUNT(*) n FROM invoices WHERE type='sale' AND status='posted' AND date=?", [d])).first['n']);
    final cash = await DB.db.rawQuery(
        "SELECT a.name,a.cur, SUM(CASE WHEN e.date<? THEN l.fx ELSE 0 END) opn, SUM(CASE WHEN e.date=? AND l.fx>0 THEN l.fx ELSE 0 END) inn, SUM(CASE WHEN e.date=? AND l.fx<0 THEN -l.fx ELSE 0 END) outt FROM accounts a LEFT JOIN lines l ON l.account_id=a.id LEFT JOIN entries e ON e.id=l.entry_id WHERE a.kind IN ('cash','bank') AND a.active=1 GROUP BY a.id ORDER BY a.kind, a.id",
        [d, d, d]);
    final diffs = await DB.db.rawQuery("SELECT user, diff FROM shifts WHERE status='closed' AND substr(closed_at,1,10)=?", [d]);
    return {
      'n': nSales,
      'sales': await Rep.salesNet(d, d),
      'purch': await Rep.purchasesNet(d, d),
      'exp': await Rep.accSum('expense', d, d),
      'profit': await Rep.profit(d, d),
      'cash': cash,
      'diffs': diffs,
    };
  }

  String _text(Map<String, Object> m) {
    final b = StringBuffer('${t('الإغلاق اليومي|Daily close')} ${date.text} — ${Cfg.get('company')}\n');
    b.writeln('${t('مبيعات|Sales')}: ${fmt(m['sales'] as double)} (${(m['n'] as double).toInt()})');
    b.writeln('${t('مشتريات|Purchases')}: ${fmt(m['purch'] as double)}');
    b.writeln('${t('مصروفات|Expenses')}: ${fmt(m['exp'] as double)}');
    b.writeln('${t('صافي الربح|Net profit')}: ${fmt(m['profit'] as double)}');
    for (final r in m['cash'] as List<Rw>) {
      b.writeln('${r['name']}: ${fmt(nz(r['opn']))} + ${fmt(nz(r['inn']))} − ${fmt(nz(r['outt']))} = ${fmt(nz(r['opn']) + nz(r['inn']) - nz(r['outt']))} ${r['cur']}');
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('الإغلاق اليومي|Daily close')), actions: [
        IconButton(icon: const Icon(Icons.ios_share), onPressed: () async => shareText(_text(await fut))),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(8), child: dateFld(context, date, t('اليوم|Day'), onPick: () => setState(() => fut = _load()))),
        Expanded(
            child: FutureBuilder<Map<String, Object>>(
                future: fut,
                builder: (c, s) {
                  if (s.hasError) return Center(child: Text(errMsg(s.error!)));
                  if (!s.hasData) return const Center(child: CircularProgressIndicator());
                  final m = s.data!;
                  return ListView(padding: const EdgeInsets.all(10), children: [
                    Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                      kv('${t('المبيعات|Sales')} (${(m['n'] as double).toInt()} ${t('فاتورة|inv')})', Money(m['sales'] as double)),
                      kv(t('المشتريات|Purchases'), Money(m['purch'] as double)),
                      kv(t('المصروفات|Expenses'), Money(m['exp'] as double)),
                      const Divider(),
                      kv(t('صافي ربح اليوم|Net profit'), Money(m['profit'] as double, signed: true, style: const TextStyle(fontWeight: FontWeight.bold))),
                    ]))),
                    section(c, t('حركة الصناديق والبنوك|Cash & bank movement')),
                    for (final r in m['cash'] as List<Rw>)
                      Card(child: ListTile(
                        title: Text('${r['name']}'),
                        subtitle: Text('${t('افتتاحي|Open')} ${fmt(nz(r['opn']))} · ${t('وارد|In')} ${fmt(nz(r['inn']))} · ${t('صادر|Out')} ${fmt(nz(r['outt']))}'),
                        trailing: Money(nz(r['opn']) + nz(r['inn']) - nz(r['outt']), cur: '${r['cur']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      )),
                    if ((m['diffs'] as List).isNotEmpty) section(c, t('فروقات إغلاق الورديات|Shift differences')),
                    for (final r in m['diffs'] as List<Rw>) ListTile(dense: true, title: Text('${r['user']}'), trailing: Money(nz(r['diff']), signed: true)),
                  ]);
                })),
      ]),
    );
  }
}

// ───────────────────────── اقتراح إعادة الطلب ─────────────────────────
class ReorderScreen extends StatefulWidget {
  const ReorderScreen({super.key});
  @override
  State<ReorderScreen> createState() => _ReorderState();
}

class _ReorderState extends State<ReorderScreen> {
  late Future<List<Rw>> fut = _load();

  Future<List<Rw>> _load() async {
    final r = await DB.db.rawQuery(
        "SELECT * FROM (SELECT p.id,p.name,p.unit,p.cost,p.min_qty,p.reorder, MAX(p.min_qty,p.reorder) lim, IFNULL((SELECT SUM(qty) FROM moves WHERE product_id=p.id),0) q, (SELECT i.party_id FROM inv_lines il JOIN invoices i ON i.id=il.invoice_id WHERE il.product_id=p.id AND i.type='purchase' AND i.status='posted' ORDER BY i.id DESC LIMIT 1) sup FROM products p WHERE p.deleted=0 AND p.kind!='service') WHERE lim>0 AND q<=lim ORDER BY q");
    return [for (final x in r) {...x, 'need': (nz(x['reorder']) > 0 ? nz(x['reorder']) * 2 : nz(x['min_qty']) * 2) - nz(x['q'])}];
  }

  Future<void> _createOrders(List<Rw> rows) async {
    final bySup = <int, List<Rw>>{};
    for (final r in rows) {
      if (r['sup'] != null && nz(r['need']) > 0) bySup.putIfAbsent(r['sup'] as int, () => []).add(r);
    }
    if (bySup.isEmpty) return toast(context, t('لا يوجد مورد سابق لهذه الأصناف — اشترِ مرة أولًا أو أنشئ الأمر يدويًا.|No previous supplier for these items.'), err: true);
    final wh = (await DB.db.query('warehouses', where: 'active=1', orderBy: 'id', limit: 1)).first['id'] as int;
    await run(context, () async {
      for (final e in bySup.entries) {
        await Trade.saveInvoice(
            type: 'purchase_order',
            date: today(),
            partyId: e.key,
            whId: wh,
            cur: Cur.base,
            rate: 1,
            lines: [for (final r in e.value) LineIn(pid: r['id'] as int, name: '${r['name']}', qty: nz(r['need']), price: nz(r['cost']))],
            note: t('اقتراح تلقائي لإعادة الطلب|Auto reorder suggestion'));
      }
      if (mounted) toast(context, t('تم إنشاء ${bySup.length} أمر شراء (راجعها من عروض الأسعار والطلبات)|Created ${bySup.length} purchase orders (see Quotes & orders)'));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('اقتراح إعادة الطلب|Reorder suggestions'))),
      body: FutureBuilder<List<Rw>>(
          future: fut,
          builder: (c, s) {
            if (s.hasError) return Center(child: Text(errMsg(s.error!)));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final rows = s.data!;
            if (rows.isEmpty) return Center(child: Text(t('لا أصناف تحت الحد ✓ (حدّد الحد الأدنى/نقطة الطلب في بطاقة الصنف)|Nothing below limits ✓')));
            return Column(children: [
              Expanded(
                  child: ListView(children: [
                for (final r in rows)
                  ListTile(
                    title: Text('${r['name']}'),
                    subtitle: Text('${t('المتاح|On hand')} ${fmt(nz(r['q']))} · ${t('الحد|Limit')} ${fmt(nz(r['lim']))}'),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Text(t('المقترح|Suggested'), style: const TextStyle(fontSize: 11)), Text(fmt(nz(r['need'])), style: const TextStyle(fontWeight: FontWeight.bold))]),
                  ),
              ])),
              Padding(padding: const EdgeInsets.all(10), child: Row(children: [
                Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.ios_share), label: Text(t('مشاركة القائمة|Share list')), onPressed: () => shareText('${t('قائمة طلب شراء|Purchase list')}\n${rows.map((r) => '- ${r['name']}: ${fmt(nz(r['need']))} ${r['unit'] ?? ''}').join('\n')}'))),
                const SizedBox(width: 8),
                Expanded(child: FilledButton.icon(icon: const Icon(Icons.shopping_cart_checkout), label: Text(t('إنشاء أوامر شراء|Create POs')), onPressed: () => _createOrders(rows))),
              ])),
            ]);
          }),
    );
  }
}


// ───────────────────────── الأدوات والاستيراد ─────────────────────────
class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});

  void _show(BuildContext c, String title, String body) => showDialog<void>(
      context: c,
      builder: (ctx) => AlertDialog(title: Text(title), content: SingleChildScrollView(child: SelectableText(body)), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('إغلاق|Close')))]));

  Future<void> _converter(BuildContext c) async {
    final cu = await opts("SELECT code, code||' - '||name FROM currencies WHERE active=1");
    if (!c.mounted || cu.isEmpty) return;
    final r = await formDialog(c, t('محول العملات|Currency converter'), [
      FD('a', t('المبلغ|Amount'), type: 'num', req: true),
      FD('f', t('من|From'), type: 'drop', opts: cu, init: Cur.base),
      FD('to', t('إلى|To'), type: 'drop', opts: cu, init: cu.length > 1 ? cu[1][0] : Cur.base),
    ]);
    if (r == null || !c.mounted) return;
    try {
      final a = dn(r['a']!);
      final rf = await Cur.rate(DB.db, r['f']!), rt = await Cur.rate(DB.db, r['to']!);
      _show(c, t('النتيجة|Result'), '${fmt(a)} ${r['f']} = ${fmt(a * rf / rt, 4)} ${r['to']}\n(1 ${r['f']} = ${fmt(rf / rt, 6)} ${r['to']})');
    } catch (e) {
      toast(c, errMsg(e), err: true);
    }
  }

  Future<void> _vat(BuildContext c) async {
    final r = await formDialog(c, t('حاسبة الضريبة|VAT calculator'), [
      FD('a', t('المبلغ|Amount'), type: 'num', req: true),
      FD('p', t('نسبة الضريبة %|VAT %'), type: 'num', init: Cfg.get('tax_pct', '0')),
      FD('m', t('المبلغ|The amount is'), type: 'drop', opts: [['ex', t('بدون ضريبة|Excluding VAT')], ['in', t('شامل الضريبة|Including VAT')]]),
    ]);
    if (r == null || !c.mounted) return;
    final a = dn(r['a']!), p = dn(r['p']!);
    final net = r['m'] == 'in' ? a / (1 + p / 100) : a;
    final vat = net * p / 100;
    _show(c, t('النتيجة|Result'), '${t('الصافي|Net')}: ${fmt(net)}\n${t('الضريبة|VAT')}: ${fmt(vat)}\n${t('الإجمالي|Gross')}: ${fmt(net + vat)}');
  }

  Future<void> _margin(BuildContext c) async {
    final r = await formDialog(c, t('حاسبة الهامش والتسعير|Margin & pricing'), [
      FD('c', t('التكلفة|Cost'), type: 'num', req: true),
      FD('p', t('سعر البيع (اختياري)|Selling price (optional)'), type: 'num'),
      FD('m', t('هامش مطلوب % (اختياري)|Target margin % (optional)'), type: 'num'),
    ]);
    if (r == null || !c.mounted) return;
    final cost = dn(r['c']!), price = dn(r['p']!), m = dn(r['m']!);
    final b = StringBuffer();
    if (price > 0) {
      b.writeln('${t('الربح|Profit')}: ${fmt(price - cost)}');
      b.writeln('${t('هامش الربح|Margin')}: ${fmt((price - cost) * 100 / price, 2)}%');
      if (cost > 0) b.writeln('${t('نسبة الزيادة على التكلفة|Markup')}: ${fmt((price - cost) * 100 / cost, 2)}%');
    }
    if (m > 0 && m < 100) b.writeln('${t('السعر لتحقيق الهامش المطلوب|Price for target margin')}: ${fmt(cost / (1 - m / 100))}');
    _show(c, t('النتيجة|Result'), b.isEmpty ? t('أدخل سعرًا أو هامشًا|Enter a price or margin') : b.toString());
  }

  Future<void> _installments(BuildContext c) async {
    final r = await formDialog(c, t('حاسبة الأقساط|Installment calculator'), [
      FD('t', t('الإجمالي|Total'), type: 'num', req: true),
      FD('d', t('الدفعة الأولى|Down payment'), type: 'num'),
      FD('n', t('عدد الأقساط|Installments'), type: 'num', req: true),
      FD('days', t('كل كم يوم|Every N days'), type: 'num', init: '30'),
    ]);
    if (r == null || !c.mounted) return;
    final total = dn(r['t']!), down = dn(r['d']!), n = dn(r['n']!).toInt(), days = dn(r['days']!).toInt();
    if (n <= 0 || total <= down) return toast(c, t('بيانات غير صالحة|Invalid input'), err: true);
    final each = (total - down) / n;
    final b = StringBuffer('${t('القسط|Installment')}: ${fmt(each)}\n');
    var d = DateTime.now();
    for (var i = 1; i <= n; i++) {
      d = d.add(Duration(days: days <= 0 ? 30 : days));
      b.writeln('$i) ${d.toIso8601String().substring(0, 10)}  ${fmt(each)}');
    }
    _show(c, t('جدول الأقساط|Schedule'), b.toString());
  }

  Future<void> _import(BuildContext c, bool products) async {
    final r = await formDialog(c, products ? t('استيراد منتجات|Import products') : t('استيراد عملاء/موردين|Import parties'), [
      FD('rows', products ? t('الصق صفوف Excel: الاسم، الباركود، الوحدة، سعر البيع، التكلفة، الكمية، التصنيف|Paste rows: name, barcode, unit, price, cost, qty, category') : t('الصق صفوف Excel: الاسم، الهاتف، النوع (عميل/مورد)، التصنيف|Paste rows: name, phone, type, category'), type: 'area', req: true),
    ]);
    if (r == null || !c.mounted) return;
    await run(c, () async {
      final rows = r['rows']!.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      var added = 0, skipped = 0;
      final wh = await defaultWh();
      for (final line in rows) {
        final p = line.split(RegExp(r'[\t;،,]')).map((e) => e.trim()).toList();
        String g(int i) => i < p.length ? p[i] : '';
        if (g(0).isEmpty) {
          skipped++;
          continue;
        }
        if (!products) {
          final ex = await DB.db.query('parties', where: "deleted=0 AND (name=? OR (phone!='' AND phone=?))", whereArgs: [g(0), g(1)]);
          if (ex.isNotEmpty) {
            skipped++;
            continue;
          }
          final sup = RegExp('مورد|supplier', caseSensitive: false).hasMatch(g(2));
          await DB.db.insert('parties', {'name': g(0), 'phone': g(1), 'type': sup ? 'supplier' : 'customer', 'category': g(3), 'created_at': nowStr()});
          added++;
        } else {
          final bc = g(1);
          final ex = await DB.db.query('products', where: bc.isEmpty ? 'deleted=0 AND name=?' : 'deleted=0 AND (name=? OR barcode=?)', whereArgs: bc.isEmpty ? [g(0)] : [g(0), bc]);
          if (ex.isNotEmpty) {
            skipped++;
            continue;
          }
          final price = dn(g(3)), cost = dn(g(4)), qty = dn(g(5));
          await DB.db.transaction<void>((x) async {
            final id = await x.insert('products', {'name': g(0), 'barcode': bc, 'unit': g(2), 'price': price, 'cost': cost, 'category': g(6), 'kind': 'stock', 'created_at': nowStr()});
            if (qty > 0) {
              await Stock.move(x, pid: id, wh: wh, qty: qty, cost: cost, type: 'opening', refType: 'opening');
              if (cost > 0) {
                final inv = await Acc.id(x, '1400'), ob = await Acc.id(x, '3900');
                await Acc.post(x, date: today(), type: 'opening', memo: '${t('مخزون افتتاحي|Opening stock')} ${g(0)}', lines: [L(inv, dr: r4(qty * cost)), L(ob, cr: r4(qty * cost))]);
              }
            }
          });
          added++;
        }
      }
      await DB.audit(DB.db, 'import', products ? 'products' : 'parties', '$added added, $skipped skipped');
      if (c.mounted) toast(c, t('أُضيف $added وتُجوهل $skipped (مكرر/فارغ)|Added $added, skipped $skipped'));
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData i, String title, String sub, VoidCallback on) => Card(child: ListTile(leading: CircleAvatar(child: Icon(i)), title: Text(title), subtitle: Text(sub), onTap: on));
    return Scaffold(
      appBar: AppBar(title: Text(t('الأدوات والاستيراد|Tools & import'))),
      body: ListView(padding: const EdgeInsets.all(10), children: [
        section(context, t('حاسبات|Calculators')),
        tile(Icons.currency_exchange, t('محول العملات|Currency converter'), t('بأسعار الصرف المسجلة عندك|Using your recorded rates'), () => _converter(context)),
        tile(Icons.percent, t('حاسبة الضريبة|VAT calculator'), t('إضافة أو استخراج الضريبة|Add or extract VAT'), () => _vat(context)),
        tile(Icons.trending_up, t('حاسبة الهامش والتسعير|Margin & pricing'), t('الربح والهامش والسعر المطلوب|Profit, margin, target price'), () => _margin(context)),
        tile(Icons.event_note, t('حاسبة الأقساط|Installment calculator'), t('جدول سداد بالتواريخ|Dated schedule'), () => _installments(context)),
        section(context, t('استيراد من Excel (الصق الصفوف)|Import from Excel (paste rows)')),
        tile(Icons.people_alt, t('استيراد عملاء/موردين|Import parties'), t('الاسم، الهاتف، النوع، التصنيف — يتجاوز المكرر|name, phone, type, category — skips duplicates'), () => _import(context, false)),
        tile(Icons.inventory, t('استيراد منتجات|Import products'), t('الاسم، الباركود، الوحدة، السعر، التكلفة، الكمية — يسجل مخزونًا افتتاحيًا|with opening stock entry'), () => _import(context, true)),
      ]),
    );
  }
}
