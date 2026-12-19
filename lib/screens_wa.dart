// © 2026 ASM Arabic Accountant — Developed by: عصام ماجد رشاد حمود المليكي. All Rights Reserved.
// ASM WhatsApp Center — مركز واتساب ASM
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:url_launcher/url_launcher.dart';
import 'analytics.dart';
import 'db.dart';
import 'engine.dart';
import 'screens_sys.dart';
import 'screens_trade.dart';
import 'ui_kit.dart';
import 'wa_api.dart';

const _purple = Color(0xFF6A1B9A);
const _gold = Color(0xFFFFC107);
const _glow = Color(0xFFB388FF);
const _card = Color(0xFF241035);

/// هوية مركز واتساب: خلفية سوداء وبطاقات بنفسجية داكنة وأيقونات مضيئة ولمسات ذهبية (قابلة للإيقاف من الإعدادات).
class WaBrand extends StatelessWidget {
  final Widget child;
  const WaBrand({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    if (!Cfg.on('wa_brand', true)) return child;
    final cs = ColorScheme.fromSeed(seedColor: _purple, brightness: Brightness.dark).copyWith(surface: Colors.black, secondary: _gold, primary: _glow);
    return Theme(
      data: ThemeData(
        useMaterial3: true,
        colorScheme: cs,
        scaffoldBackgroundColor: Colors.black,
        cardTheme: CardTheme(color: _card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        iconTheme: const IconThemeData(color: _glow),
        appBarTheme: const AppBarTheme(backgroundColor: Colors.black, foregroundColor: _gold, centerTitle: false, scrolledUnderElevation: 0),
        inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: _card, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
        listTileTheme: const ListTileThemeData(iconColor: _glow),
        navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.black),
      ),
      child: child,
    );
  }
}

Future<T?> waGo<T>(BuildContext c, Widget w) => go<T>(c, WaBrand(child: w));

Widget waStatusIcon(String status, String source) {
  switch (status) {
    case 'read':
      return const Icon(Icons.done_all, size: 15, color: Colors.lightBlueAccent);
    case 'delivered':
      return const Icon(Icons.done_all, size: 15);
    case 'sent':
      return const Icon(Icons.done, size: 15);
    case 'failed':
      return const Icon(Icons.error_outline, size: 15, color: Colors.redAccent);
    case 'pending':
    case 'queued':
      return const Icon(Icons.schedule, size: 15, color: Colors.orangeAccent);
    case 'opened':
      return const Icon(Icons.open_in_new, size: 15);
  }
  return const SizedBox.shrink();
}

String waSourceName(String s) => s == 'api' ? 'Meta Cloud API' : (s == 'link' ? 'WhatsApp (wa.me)' : s);

/// معاينة الرسالة قبل الإرسال ثم الإرسال عبر Cloud API (إن كان مفعلًا) أو عبر رابط واتساب.
Future<bool> waCompose(BuildContext c, {required String phone, required String text, int? partyId, bool marketing = false, String title = ''}) async {
  if (phone.trim().isEmpty) {
    toast(c, t('لا يوجد رقم هاتف لهذا العميل|This customer has no phone number'), err: true);
    return false;
  }
  if (marketing && partyId != null && !await WaApi.optedIn(partyId)) {
    toast(c, t('العميل لم يوافق على الرسائل التسويقية|Customer has not opted in to marketing messages'), err: true);
    return false;
  }
  final ctl = TextEditingController(text: text);
  var viaApi = WaApi.configured;
  final ok = await showDialog<bool>(
      context: c,
      builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
                title: Text(title.isEmpty ? t('معاينة الرسالة|Message preview') : title),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${t('إلى|To')}: ${WaApi.digits(phone)}', style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 6),
                  TextField(controller: ctl, maxLines: 6, minLines: 3),
                  const SizedBox(height: 8),
                  if (WaApi.configured)
                    SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: [ButtonSegment(value: true, label: Text(t('Cloud API'))), ButtonSegment(value: false, label: Text(t('واتساب|WhatsApp')))],
                        selected: {viaApi},
                        onSelectionChanged: (v) => setS(() => viaApi = v.first))
                  else
                    Text(t('الربط الرسمي غير مفعّل: سيُفتح واتساب برسالة جاهزة وتضغط أنت إرسال.|Official API not enabled: WhatsApp opens with the message and you press send.'), style: const TextStyle(fontSize: 12)),
                ])),
                actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('إلغاء|Cancel'))), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('إرسال|Send')))],
              )));
  if (ok != true || !c.mounted) return false;
  final body = ctl.text.trim();
  if (body.isEmpty) return false;
  try {
    if (viaApi) {
      final m = await WaApi.sendText(phone, body, partyId: partyId);
      if (c.mounted) toast(c, m['status'] == 'failed' ? '${t('فشل الإرسال|Send failed')}: ${m['error']}' : (m['status'] == 'pending' ? '${t('تعذر الاتصال — حُفظت الرسالة كمعلّقة|Could not reach server — saved as pending')}: ${m['error']}' : t('أُرسلت عبر Cloud API|Sent via Cloud API')), err: m['status'] != 'sent');
    } else {
      await Wa.send(partyId: partyId, phoneRaw: phone, body: body, kind: marketing ? 'campaign' : 'center');
      await WaApi.logLink(phone, body, partyId: partyId);
    }
    return true;
  } catch (e) {
    if (c.mounted) toast(c, errMsg(e), err: true);
    return false;
  }
}

// ───────────────────────── الصفحة الرئيسية: لوحة التحكم ─────────────────────────
class WaCenterScreen extends StatefulWidget {
  const WaCenterScreen({super.key});
  @override
  State<WaCenterScreen> createState() => _WaCenterState();
}

class _WaCenterState extends State<WaCenterScreen> {
  late Future<Map<String, double>> fut = _stats();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WaApi.purgeOld();
  }

  Future<Map<String, double>> _stats() async {
    final d = DB.db;
    Future<double> one(String sql) async => nz((await d.rawQuery(sql)).first.values.first);
    return {
      'convs': await one('SELECT COUNT(*) FROM wa_conv'),
      'in': await one("SELECT COUNT(*) FROM wa_msgs WHERE direction='in'"),
      'out': await one("SELECT COUNT(*) FROM wa_msgs WHERE direction='out'"),
      'contacted': await one("SELECT COUNT(DISTINCT phone) FROM wa_msgs WHERE direction='out'"),
      'ok': await one("SELECT COUNT(*) FROM wa_msgs WHERE direction='out' AND status IN ('sent','delivered','read','opened')"),
      'failed': await one("SELECT COUNT(*) FROM wa_msgs WHERE status='failed'"),
      'pending': await one("SELECT COUNT(*) FROM wa_msgs WHERE status IN ('pending','queued')"),
      'camp': await one('SELECT COUNT(*) FROM wa_campaigns'),
      'new': await one('SELECT COUNT(*) FROM wa_conv WHERE created=1'),
    };
  }

  Future<void> _sync() async {
    setState(() => busy = true);
    await run(context, () async {
      final n = await WaApi.pull();
      final o = await WaApi.applyOptOuts();
      if (mounted) toast(context, t('تمت المزامنة: $n تحديث، $o إلغاء اشتراك|Synced: $n updates, $o opt-outs'));
    });
    if (mounted) setState(() {
      busy = false;
      fut = _stats();
    });
  }

  Widget _stat(String label, double v, IconData i, {Color? color}) => SizedBox(
      width: (MediaQuery.of(context).size.width - 40) / 3,
      child: Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [Icon(i, color: color ?? _glow, size: 22), const SizedBox(height: 4), Text(fmt(v, 0), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5))]))));

  @override
  Widget build(BuildContext context) {
    final tiles = <List<Object>>[
      [Icons.forum, t('المحادثات|Chats'), () => waGo(context, const WaChatsScreen())],
      [Icons.contacts, t('جهات الاتصال|Contacts'), () => waGo(context, const WaContactsScreen())],
      [Icons.qr_code_2, t('واتساب ويب|WhatsApp Web'), () => waGo(context, const WaWebScreen())],
      [Icons.cloud_sync, t('الربط الرسمي Meta|Meta API'), () => waGo(context, const WaApiScreen())],
      [Icons.move_to_inbox, t('الرسائل الواردة|Inbound'), () => waGo(context, const WaLogScreen(direction: 'in'))],
      [Icons.outbox, t('الرسائل الصادرة|Outbound'), () => waGo(context, const WaLogScreen(direction: 'out'))],
      [Icons.text_snippet, t('القوالب|Templates'), () => waGo(context, const WaTemplatesScreen())],
      [Icons.receipt_long, t('الفواتير والكشوف|Invoices & statements'), () => waGo(context, const WaDocsScreen())],
      [Icons.campaign, t('الحملات|Campaigns'), () => waGo(context, const WaCampaignsScreen())],
      [Icons.shopping_bag, t('المنتجات والعروض|Products & offers'), () => waGo(context, const WaProductsScreen())],
      [Icons.auto_awesome, t('مساعد واتساب AI|WhatsApp AI'), () => waGo(context, const WaAiScreen())],
      [Icons.history, t('سجل الإرسال|Send log'), () => waGo(context, const WaLogScreen())],
      [Icons.notifications_active, t('الإشعارات|Alerts'), () => waGo(context, const WaAlertsScreen())],
      [Icons.bar_chart, t('التقارير|Reports'), () => waGo(context, const WaReportsScreen())],
      [Icons.settings, t('الإعدادات|Settings'), () => waGo(context, const WaSettingsScreen())],
    ];
    return Scaffold(
      appBar: AppBar(title: Text(t('مركز واتساب ASM|ASM WhatsApp Center')), actions: [IconButton(tooltip: t('مزامنة|Sync'), icon: const Icon(Icons.sync), onPressed: busy || !WaApi.configured ? null : _sync)]),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => fut = _stats()),
        child: ListView(padding: const EdgeInsets.all(12), children: [
          if (busy) const LinearProgressIndicator(),
          Card(
              child: ListTile(
            leading: Icon(WaApi.configured ? Icons.link : Icons.link_off, color: WaApi.configured ? Colors.greenAccent : Colors.orangeAccent),
            title: Text(WaApi.configured ? t('الربط الرسمي مُعدّ (اضغط «اختبار» للتحقق)|Official API configured (tap Test to verify)') : t('الربط الرسمي غير مُعدّ — يعمل الإرسال عبر رابط واتساب|Official API not set — sending via WhatsApp link')),
            subtitle: Text(Cfg.get('wa_last_sync').isEmpty ? t('لم تتم مزامنة بعد|Never synced') : '${t('آخر مزامنة|Last sync')}: ${Cfg.get('wa_last_sync')}'),
            onTap: () => waGo(context, const WaApiScreen()),
          )),
          FutureBuilder<Map<String, double>>(
              future: fut,
              builder: (c, s) {
                final m = s.data;
                if (m == null) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
                return Wrap(spacing: 6, runSpacing: 6, children: [
                  _stat(t('المحادثات|Chats'), m['convs']!, Icons.forum),
                  _stat(t('واردة|Inbound'), m['in']!, Icons.south_west),
                  _stat(t('صادرة|Outbound'), m['out']!, Icons.north_east),
                  _stat(t('عملاء تم التواصل|Contacted'), m['contacted']!, Icons.people),
                  _stat(t('ناجحة|Successful'), m['ok']!, Icons.check_circle, color: Colors.greenAccent),
                  _stat(t('فاشلة|Failed'), m['failed']!, Icons.error, color: Colors.redAccent),
                  _stat(t('معلّقة|Pending'), m['pending']!, Icons.schedule, color: Colors.orangeAccent),
                  _stat(t('الحملات|Campaigns'), m['camp']!, Icons.campaign, color: _gold),
                  _stat(t('عملاء جدد من واتساب|New via WhatsApp'), m['new']!, Icons.person_add, color: _gold),
                ]);
              }),
          section(context, t('الأقسام|Sections')),
          GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.05,
              children: [
                for (final tl in tiles)
                  InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        sfx();
                        (tl[2] as VoidCallback)();
                      },
                      child: Container(
                          decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16), border: Border.all(color: _purple.withOpacity(0.6)), boxShadow: [BoxShadow(color: _purple.withOpacity(0.25), blurRadius: 10)]),
                          padding: const EdgeInsets.all(6),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(tl[0] as IconData, size: 30, color: _glow), const SizedBox(height: 6), Text(tl[1] as String, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5))]))),
              ]),
          const SizedBox(height: 18),
          Center(child: Text('ASM Arabic Accountant · Developed by: عصام ماجد رشاد حمود المليكي\nAll Rights Reserved.', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: _gold.withOpacity(0.8)))),
        ]),
      ),
    );
  }
}

// ───────────────────────── المحادثات ─────────────────────────
class WaChatsScreen extends StatefulWidget {
  const WaChatsScreen({super.key});
  @override
  State<WaChatsScreen> createState() => _WaChatsState();
}

class _WaChatsState extends State<WaChatsScreen> {
  String filter = 'active';

  @override
  Widget build(BuildContext context) {
    final where = {'active': 'archived=0', 'unread': 'archived=0 AND unread>0', 'pinned': 'pinned=1', 'archived': 'archived=1'}[filter]!;
    return Lst(
      key: ValueKey(filter),
      title: t('المحادثات|Chats'),
      header: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: drop(t('عرض|Show'), filter, [['active', t('الكل|All')], ['unread', t('غير المقروءة|Unread')], ['pinned', t('المثبتة|Pinned')], ['archived', t('المؤرشفة|Archived')]], (v) => setState(() => filter = v ?? 'active'))),
      onAdd: () async {
        final p = await pick(context, t('عميل|Customer'), (q) => DB.db.query('parties', where: "deleted=0 AND phone IS NOT NULL AND phone!='' AND (name LIKE ? OR phone LIKE ?)", whereArgs: ['%$q%', '%$q%'], limit: 50), (r) => '${r['name']}', sub: (r) => '${r['phone']}');
        if (p == null || !context.mounted) return;
        final ph = WaApi.digits('${p['phone']}');
        await WaApi.touchConv(ph, name: '${p['name']}', partyId: p['id'] as int);
        if (context.mounted) await waGo(context, WaChatScreen(ph));
      },
      load: (q) => DB.db.rawQuery("SELECT c.*, p.name pname FROM wa_conv c LEFT JOIN parties p ON p.id=c.party_id WHERE $where AND (IFNULL(p.name,'') LIKE ? OR IFNULL(c.name,'') LIKE ? OR c.phone LIKE ?) ORDER BY c.pinned DESC, c.last_at DESC", ['%$q%', '%$q%', '%$q%']),
      item: (c, r, rl) {
        final name = '${r['pname'] ?? r['name'] ?? r['phone']}';
        final unread = nz(r['unread']).toInt();
        return ListTile(
          leading: CircleAvatar(backgroundColor: _purple, child: Text(name.isEmpty ? '?' : name.substring(0, 1), style: const TextStyle(color: Colors.white))),
          title: Row(children: [if (r['pinned'] == 1) const Icon(Icons.push_pin, size: 14), Expanded(child: Text(name, overflow: TextOverflow.ellipsis))]),
          subtitle: Text('${r['last_text'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${r['last_at'] ?? ''}'.length >= 16 ? '${r['last_at']}'.substring(5, 16) : '', style: const TextStyle(fontSize: 10)),
            if (unread > 0) CircleAvatar(radius: 10, backgroundColor: _gold, child: Text('$unread', style: const TextStyle(fontSize: 11, color: Colors.black))),
          ]),
          onTap: () async {
            await waGo(c, WaChatScreen('${r['phone']}'));
            rl();
          },
        );
      },
    );
  }
}

class WaChatScreen extends StatefulWidget {
  final String phone;
  const WaChatScreen(this.phone, {super.key});
  @override
  State<WaChatScreen> createState() => _WaChatState();
}

class _WaChatState extends State<WaChatScreen> {
  Rw? conv, party;
  List<Rw> msgs = [];
  final input = TextEditingController(), search = TextEditingController();
  bool searching = false, busy = false;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load(markRead: true);
  }

  Future<void> _load({bool markRead = false}) async {
    final d = DB.db;
    var c = await d.query('wa_conv', where: 'phone=?', whereArgs: [widget.phone]);
    if (c.isEmpty) {
      await WaApi.touchConv(widget.phone);
      c = await d.query('wa_conv', where: 'phone=?', whereArgs: [widget.phone]);
    }
    conv = c.first;
    if (conv!['party_id'] != null) party = (await d.query('parties', where: 'id=?', whereArgs: [conv!['party_id']])).firstOrNull;
    if (markRead) await d.update('wa_conv', {'unread': 0}, where: 'phone=?', whereArgs: [widget.phone]);
    msgs = await d.query('wa_msgs', where: 'phone=?', whereArgs: [widget.phone], orderBy: 'id ASC');
    if (mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      });
    }
  }

  String get title => '${party?['name'] ?? conv?['name'] ?? widget.phone}';

  Future<void> _send() async {
    final text = input.text.trim();
    if (text.isEmpty) return;
    setState(() => busy = true);
    try {
      if (WaApi.configured) {
        final m = await WaApi.sendText(widget.phone, text, partyId: party?['id'] as int?);
        if (m['status'] == 'failed' && mounted) toast(context, '${t('فشل|Failed')}: ${m['error']}', err: true);
        if (m['status'] == 'pending' && mounted) toast(context, t('الخادم غير متاح — حُفظت كمعلّقة. اضغط عليها لإعادة الإرسال بعد موافقتك.|Server unreachable — saved as pending. Tap it to resend after you confirm.'));
      } else {
        await Wa.send(partyId: party?['id'] as int?, phoneRaw: widget.phone, body: text, kind: 'chat');
        await WaApi.logLink(widget.phone, text, partyId: party?['id'] as int?);
      }
      input.clear();
    } catch (e) {
      if (mounted) toast(context, errMsg(e), err: true);
    }
    if (mounted) setState(() => busy = false);
    _load();
  }

  Future<void> _linkCustomer() async {
    final p = await pick(context, t('ربط بعميل|Link to customer'), (q) => DB.db.query('parties', where: 'deleted=0 AND (name LIKE ? OR phone LIKE ?)', whereArgs: ['%$q%', '%$q%'], limit: 50), (r) => '${r['name']}', sub: (r) => '${r['phone'] ?? ''}');
    if (p == null) return;
    await DB.db.update('wa_conv', {'party_id': p['id']}, where: 'phone=?', whereArgs: [widget.phone]);
    if ('${p['phone'] ?? ''}'.isEmpty) await DB.db.update('parties', {'phone': widget.phone}, where: 'id=?', whereArgs: [p['id']]);
    await DB.audit(DB.db, 'wa_link_customer', widget.phone, '${p['name']}');
    _load();
  }

  Future<void> _createCustomer() async {
    final dup = await WaApi.partyFor(widget.phone);
    if (dup != null) {
      if (!mounted) return;
      toast(context, t('يوجد عميل بنفس الرقم — اربط المحادثة به بدل إنشاء مكرر.|A customer with this number exists — link instead of duplicating.'), err: true);
      return;
    }
    final f = await formDialog(context, t('عميل جديد من واتساب|New customer from WhatsApp'), [FD('n', t('الاسم|Name'), req: true, init: '${conv?['name'] ?? ''}')]);
    if (f == null) return;
    final id = await DB.db.insert('parties', {'name': f['n'], 'type': 'customer', 'phone': widget.phone, 'created_at': nowStr()});
    await DB.db.update('wa_conv', {'party_id': id, 'created': 1}, where: 'phone=?', whereArgs: [widget.phone]);
    await DB.audit(DB.db, 'wa_new_customer', '${f['n']}', widget.phone);
    _load();
  }

  Future<void> _menu(String v) async {
    switch (v) {
      case 'account':
        if (party != null) await go(context, PartyDetail(party!['id'] as int));
        break;
      case 'link':
        await _linkCustomer();
        break;
      case 'new':
        await _createCustomer();
        break;
      case 'pin':
        await DB.db.update('wa_conv', {'pinned': conv!['pinned'] == 1 ? 0 : 1}, where: 'phone=?', whereArgs: [widget.phone]);
        _load();
        break;
      case 'archive':
        await DB.db.update('wa_conv', {'archived': conv!['archived'] == 1 ? 0 : 1}, where: 'phone=?', whereArgs: [widget.phone]);
        _load();
        break;
      case 'note':
        final f = await formDialog(context, t('ملاحظة داخلية (لا تُرسل للعميل)|Internal note (not sent)'), [FD('n', t('الملاحظة|Note'), type: 'area', init: '${conv?['note'] ?? ''}'), FD('l', t('تصنيف|Label'), init: '${conv?['label'] ?? ''}')]);
        if (f != null) {
          await DB.db.update('wa_conv', {'note': f['n'], 'label': f['l']}, where: 'phone=?', whereArgs: [widget.phone]);
          _load();
        }
        break;
      case 'sale':
        if (party == null) return toast(context, t('اربط المحادثة بعميل أولًا|Link the chat to a customer first'), err: true);
        final inv = await pick(context, t('فاتورة البيع|Sales invoice'), (q) => DB.db.rawQuery("SELECT * FROM invoices WHERE party_id=? AND type='sale' AND status='posted' AND no LIKE ? ORDER BY id DESC LIMIT 40", [party!['id'], '%$q%']), (r) => '${r['no']} · ${fmt(nz(r['total']))} ${r['cur']}', sub: (r) => '${r['date']}');
        if (inv != null) {
          await DB.db.insert('wa_links', {'phone': widget.phone, 'invoice_id': inv['id'], 'at': nowStr(), 'user': Session.name}, conflictAlgorithm: ConflictAlgorithm.ignore);
          if (mounted) toast(context, t('تم ربط المحادثة بالمبيعة (يُحتسب في تقرير التحويل)|Linked to the sale (counted in conversion report)'));
        }
        break;
      case 'ai':
        await waGo(context, WaAiScreen(phone: widget.phone));
        break;
      case 'template':
        await _template();
        break;
      case 'meta':
        await _metaTemplate();
        break;
      case 'search':
        setState(() => searching = !searching);
        break;
    }
  }

  Future<void> _template() async {
    await WaTpl.seedIfEmpty();
    final tp = await pick(context, t('قالب داخلي|Internal template'), (q) => DB.db.query('wa_templates', where: 'name LIKE ?', whereArgs: ['%$q%']), (r) => '${r['name']}', sub: (r) => '${r['body']}');
    if (tp == null) return;
    var rem = '';
    if (party != null) {
      final b = await Acc.partyBalByCur(DB.db, party!['id'] as int);
      if (b.isNotEmpty) rem = fmt(nz(b.first['fx']).abs());
    }
    input.text = WaTpl.fill('${tp['body']}', WaTpl.base(name: '${party?['name'] ?? conv?['name'] ?? ''}', remaining: rem));
    setState(() {});
  }

  Future<void> _metaTemplate() async {
    if (!WaApi.configured) return toast(context, t('فعّل الربط الرسمي أولًا|Enable the official API first'), err: true);
    final f = await formDialog(context, t('قالب Meta معتمد (يجب أن يكون معتمدًا في حسابك)|Meta-approved template'), [FD('n', t('اسم القالب كما في Meta|Template name in Meta'), req: true), FD('l', t('رمز اللغة (ar, en_US)|Language code'), init: lang == 'ar' ? 'ar' : 'en_US'), FD('p', t('المتغيرات مفصولة بفاصلة|Params, comma-separated'))]);
    if (f == null || !mounted) return;
    await run(context, () async {
      final m = await WaApi.sendTemplate(widget.phone, f['n']!, f['l']!, (f['p'] ?? '').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(), partyId: party?['id'] as int?);
      if (m['status'] == 'failed') throw Exception('${m['error']}');
    }, ok: t('أُرسل القالب|Template sent'));
    _load();
  }

  Future<void> _tapMsg(Rw m) async {
    if (m['direction'] != 'out') return;
    final st = '${m['status']}';
    if ((st == 'pending' || st == 'failed') && WaApi.configured) {
      if (!await ask(context, '${t('إعادة إرسال هذه الرسالة؟|Resend this message?')}\n${m['error'] ?? ''}') || !mounted) return;
      await run(context, () => WaApi.resend(m['id'] as int));
      _load();
    } else if (m['error'] != null) {
      toast(context, '${m['error']}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = search.text.trim().toLowerCase();
    final shown = q.isEmpty ? msgs : msgs.where((m) => '${m['body'] ?? ''}'.toLowerCase().contains(q)).toList();
    final pending = msgs.where((m) => m['status'] == 'pending').length;
    return Scaffold(
      appBar: AppBar(
        title: searching ? TextField(controller: search, autofocus: true, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: t('بحث داخل المحادثة|Search chat'), border: InputBorder.none)) : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 16)), Text(widget.phone, style: const TextStyle(fontSize: 11), textDirection: TextDirection.ltr)]),
        actions: [
          PopupMenuButton<String>(
              onSelected: _menu,
              itemBuilder: (_) => [
                    if (party != null) PopupMenuItem(value: 'account', child: Text(t('فتح حساب العميل|Open customer account'))),
                    PopupMenuItem(value: 'link', child: Text(t('ربط بعميل موجود|Link to existing customer'))),
                    if (party == null) PopupMenuItem(value: 'new', child: Text(t('إنشاء عميل جديد|Create customer'))),
                    PopupMenuItem(value: 'search', child: Text(t('بحث داخل المحادثة|Search in chat'))),
                    PopupMenuItem(value: 'template', child: Text(t('قالب داخلي|Internal template'))),
                    PopupMenuItem(value: 'meta', child: Text(t('قالب Meta معتمد|Meta template'))),
                    PopupMenuItem(value: 'ai', child: Text(t('ASM AI لهذه المحادثة|ASM AI for this chat'))),
                    PopupMenuItem(value: 'note', child: Text(t('ملاحظة داخلية/تصنيف|Note / label'))),
                    PopupMenuItem(value: 'sale', child: Text(t('ربط بفاتورة بيع|Link to a sale'))),
                    PopupMenuItem(value: 'pin', child: Text(conv?['pinned'] == 1 ? t('إلغاء التثبيت|Unpin') : t('تثبيت|Pin'))),
                    PopupMenuItem(value: 'archive', child: Text(conv?['archived'] == 1 ? t('إلغاء الأرشفة|Unarchive') : t('أرشفة|Archive'))),
                  ]),
        ],
      ),
      body: Column(children: [
        if ('${conv?['note'] ?? ''}'.isNotEmpty) Container(width: double.infinity, color: _gold.withOpacity(0.12), padding: const EdgeInsets.all(8), child: Text('📝 ${conv!['note']}', style: const TextStyle(fontSize: 12))),
        if (pending > 0) Container(width: double.infinity, color: Colors.orange.withOpacity(0.15), padding: const EdgeInsets.all(8), child: Text(t('$pending رسالة معلّقة — اضغط على الرسالة لإعادة الإرسال بعد موافقتك.|$pending pending — tap a message to resend after you confirm.'), style: const TextStyle(fontSize: 12))),
        Expanded(
            child: shown.isEmpty
                ? Center(child: Text(t('لا رسائل بعد|No messages yet')))
                : ListView.builder(
                    controller: scroll,
                    padding: const EdgeInsets.all(10),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final m = shown[i];
                      final out = m['direction'] == 'out';
                      final media = '${m['kind']}' != 'text' && '${m['kind']}' != 'template';
                      return Align(
                          alignment: out ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                          child: GestureDetector(
                              onTap: () => _tapMsg(m),
                              child: Container(
                                  margin: const EdgeInsets.symmetric(vertical: 3),
                                  padding: const EdgeInsets.all(10),
                                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                                  decoration: BoxDecoration(color: out ? _purple.withOpacity(0.55) : _card, borderRadius: BorderRadius.circular(14)),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    if (media) Row(mainAxisSize: MainAxisSize.min, children: [Icon(m['kind'] == 'image' ? Icons.image : Icons.insert_drive_file, size: 16), const SizedBox(width: 4), Flexible(child: Text('${m['filename'] ?? m['kind']}', style: const TextStyle(fontSize: 12)))]),
                                    if ('${m['body'] ?? ''}'.isNotEmpty) Text('${m['body']}'),
                                    const SizedBox(height: 3),
                                    Row(mainAxisSize: MainAxisSize.min, children: [
                                      Text('${m['at'] ?? ''}'.length >= 16 ? '${m['at']}'.substring(5, 16) : '', style: TextStyle(fontSize: 9.5, color: cs.onSurface.withOpacity(0.6))),
                                      const SizedBox(width: 6),
                                      Text(waSourceName('${m['source']}'), style: TextStyle(fontSize: 9, color: _gold.withOpacity(0.85))),
                                      if (out) ...[const SizedBox(width: 4), waStatusIcon('${m['status']}', '${m['source']}')],
                                    ]),
                                  ]))));
                    })),
        SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  Expanded(child: TextField(controller: input, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: WaApi.configured ? t('اكتب رسالة (Cloud API)|Message (Cloud API)') : t('اكتب رسالة (يفتح واتساب)|Message (opens WhatsApp)')))),
                  const SizedBox(width: 6),
                  CircleAvatar(backgroundColor: _purple, child: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : IconButton(icon: const Icon(Icons.send, color: Colors.white), onPressed: _send)),
                ]))),
      ]),
    );
  }
}

// ───────────────────────── مساعدات إرسال المستندات ─────────────────────────
/// معاينة ملف PDF قبل الإرسال ثم إرساله عبر Cloud API، وإلا مشاركته ليختار المستخدم واتساب.
Future<void> waSendPdf(BuildContext c, {required Uint8List bytes, required String filename, required String phone, required String caption, int? partyId}) async {
  final ctl = TextEditingController(text: caption);
  final ok = await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.picture_as_pdf),
            title: Text(t('معاينة قبل الإرسال|Preview before sending')),
            content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${t('الملف|File')}: $filename (${(bytes.length / 1024).toStringAsFixed(0)} KB)'),
              Text('${t('إلى|To')}: ${phone.isEmpty ? t('(اختيار من واتساب)|(choose in WhatsApp)') : WaApi.digits(phone)}'),
              const SizedBox(height: 8),
              TextField(controller: ctl, maxLines: 4, minLines: 2, decoration: InputDecoration(labelText: t('نص مرفق بالملف|Caption'))),
              const SizedBox(height: 6),
              Text(WaApi.configured && phone.isNotEmpty ? t('سيُرسل عبر Meta Cloud API.|Will be sent via Meta Cloud API.') : t('سيُفتح خيار المشاركة لتختار واتساب.|The share sheet opens so you can pick WhatsApp.'), style: const TextStyle(fontSize: 12)),
            ])),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('إلغاء|Cancel'))), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('إرسال|Send')))],
          ));
  if (ok != true || !c.mounted) return;
  if (WaApi.configured && phone.isNotEmpty) {
    await run(c, () async {
      final m = await WaApi.sendMedia(phone, filename, 'application/pdf', bytes, caption: ctl.text.trim(), partyId: partyId);
      if (m['status'] == 'failed') throw Exception('${m['error']}');
      if (m['status'] == 'pending') throw Exception('${t('الخادم غير متاح — حُفظ كمعلّق|Server unreachable — saved as pending')}: ${m['error']}');
    }, ok: t('أُرسل المستند عبر Cloud API ✓|Document sent via Cloud API ✓'));
  } else {
    await Printing.sharePdf(bytes: bytes, filename: filename);
    if (phone.isNotEmpty) await WaApi.logLink(phone, '[PDF] $filename', partyId: partyId, kind: 'document');
  }
}

/// نص إيصال سداد من بيانات الدفعة الفعلية والرصيد المتبقي
Future<String> waReceiptText(int paymentId) async {
  final p = (await DB.db.rawQuery('SELECT p.*, pa.name pname FROM payments p JOIN parties pa ON pa.id=p.party_id WHERE p.id=?', [paymentId])).first;
  final bal = await Acc.partyBalByCur(DB.db, p['party_id'] as int);
  final m = bal.where((b) => '${b['cur']}' == '${p['cur']}').toList();
  final rem = m.isEmpty ? 0.0 : (p['kind'] == 'in' ? (nz(m.first['fx']) > 0 ? nz(m.first['fx']) : 0.0) : (nz(m.first['fx']) < 0 ? -nz(m.first['fx']) : 0.0));
  return '${p['kind'] == 'in' ? t('إيصال سداد|Payment receipt') : t('سند صرف|Payment voucher')} ${p['no']}\n'
      '${t('العميل|Customer')}: ${p['pname']}\n${t('المبلغ|Amount')}: ${fmt(nz(p['amount']))} ${p['cur']}\n${t('التاريخ|Date')}: ${p['date']}\n'
      '${t('طريقة الدفع|Method')}: ${p['method']}\n${t('الرصيد المتبقي|Remaining')}: ${fmt(rem)} ${p['cur']}\n${Cfg.get('company')}';
}

// ───────────────────────── جهات الاتصال ─────────────────────────
class WaContactsScreen extends StatelessWidget {
  const WaContactsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('جهات الاتصال|Contacts'),
      onAdd: () async {
        await editParty(context, null, 'customer');
      },
      load: (q) async {
        final rows = await DB.db.rawQuery("SELECT p.*, IFNULL(o.marketing,0) opt FROM parties p LEFT JOIN wa_optin o ON o.party_id=p.id WHERE p.deleted=0 AND p.phone IS NOT NULL AND p.phone!='' AND (p.name LIKE ? OR p.phone LIKE ?) ORDER BY p.name", ['%$q%', '%$q%']);
        final cnt = <String, int>{};
        for (final r in rows) {
          final d = WaApi.digits('${r['phone']}');
          cnt[d] = (cnt[d] ?? 0) + 1;
        }
        return [for (final r in rows) {...r, 'dup': (cnt[WaApi.digits('${r['phone']}')] ?? 0) > 1 ? 1 : 0}];
      },
      item: (c, r, rl) => ListTile(
        leading: CircleAvatar(backgroundColor: _purple, child: Text('${r['name']}'.isEmpty ? '?' : '${r['name']}'.substring(0, 1), style: const TextStyle(color: Colors.white))),
        title: Row(children: [Expanded(child: Text('${r['name']}', overflow: TextOverflow.ellipsis)), if (r['dup'] == 1) Tooltip(message: t('رقم مكرر|Duplicate number'), child: const Icon(Icons.warning_amber, size: 16, color: Colors.orangeAccent))]),
        subtitle: Text('${r['phone']} · ${r['opt'] == 1 ? t('موافق على التسويق|Marketing OK') : t('لا موافقة تسويقية|No marketing consent')}'),
        trailing: Switch(value: r['opt'] == 1, onChanged: (v) async {
          await WaApi.setOptIn(r['id'] as int, v);
          rl();
        }),
        onTap: () => _sheet(c, r),
        onLongPress: () async {
          await editParty(c, r, '${r['type']}');
          rl();
        },
      ),
    );
  }

  Future<void> _sheet(BuildContext c, Rw r) async {
    final id = r['id'] as int;
    final d = DB.db;
    final sales = nz((await d.rawQuery("SELECT IFNULL(SUM(total*rate),0) s FROM invoices WHERE party_id=? AND type='sale' AND status='posted'", [id])).first['s']);
    final paid = nz((await d.rawQuery("SELECT IFNULL(SUM(amount*rate),0) s FROM payments WHERE party_id=? AND kind='in' AND status='posted'", [id])).first['s']);
    final bal = await Acc.partyBal(d, id);
    final last = (await d.rawQuery("SELECT MAX(date) m FROM invoices WHERE party_id=? AND status='posted'", [id])).first['m'];
    final n = nz((await d.rawQuery('SELECT COUNT(*) n FROM wa_msgs WHERE party_id=?', [id])).first['n']).toInt();
    if (!c.mounted) return;
    await showModalBottomSheet<void>(
        context: c,
        builder: (ctx) => SafeArea(
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
              Text('${r['name']}', style: Theme.of(ctx).textTheme.titleMedium),
              Text('${r['phone']}', textDirection: TextDirection.ltr),
              const Divider(),
              kv(t('إجمالي المبيعات|Total sales'), Money(sales)),
              kv(t('إجمالي المدفوعات|Total paid'), Money(paid)),
              kv(t('الرصيد الحالي (لنا + / علينا -)|Balance'), Money(bal, signed: true)),
              kv(t('آخر عملية|Last operation'), Text('${last ?? '-'}')),
              kv(t('رسائل واتساب|WhatsApp messages'), Text('$n')),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                FilledButton.icon(icon: const Icon(Icons.forum), label: Text(t('مراسلة|Chat')), onPressed: () async {
                  Navigator.pop(ctx);
                  final ph = WaApi.digits('${r['phone']}');
                  await WaApi.touchConv(ph, name: '${r['name']}', partyId: id);
                  if (c.mounted) await waGo(c, WaChatScreen(ph));
                }),
                OutlinedButton.icon(icon: const Icon(Icons.receipt_long), label: Text(t('كشف حساب PDF|Statement PDF')), onPressed: () {
                  Navigator.pop(ctx);
                  waGo(c, StatementPdfScreen(id));
                }),
                OutlinedButton.icon(icon: const Icon(Icons.description), label: Text(t('إرسال فاتورة|Send invoice')), onPressed: () async {
                  Navigator.pop(ctx);
                  final inv = await pick(c, t('الفاتورة|Invoice'), (q) => DB.db.rawQuery("SELECT * FROM invoices WHERE party_id=? AND status='posted' AND no LIKE ? ORDER BY id DESC LIMIT 40", [id, '%$q%']), (x) => '${typeName('${x['type']}')} ${x['no']} · ${fmt(nz(x['total']))} ${x['cur']}', sub: (x) => '${x['date']}');
                  if (inv != null && c.mounted) await go(c, InvoiceView(inv['id'] as int));
                }),
                OutlinedButton.icon(icon: const Icon(Icons.payments), label: Text(t('إرسال إيصال|Send receipt')), onPressed: () async {
                  Navigator.pop(ctx);
                  final pm = await pick(c, t('الدفعة|Payment'), (q) => DB.db.rawQuery("SELECT * FROM payments WHERE party_id=? AND status='posted' AND no LIKE ? ORDER BY id DESC LIMIT 40", [id, '%$q%']), (x) => '${x['no']} · ${fmt(nz(x['amount']))} ${x['cur']}', sub: (x) => '${x['date']}');
                  if (pm != null && c.mounted) await waCompose(c, phone: '${r['phone']}', text: await waReceiptText(pm['id'] as int), partyId: id, title: t('إيصال السداد|Payment receipt'));
                }),
              ]),
            ])));
  }
}

// ───────────────────────── واتساب ويب ─────────────────────────
class WaWebScreen extends StatefulWidget {
  const WaWebScreen({super.key});
  @override
  State<WaWebScreen> createState() => _WaWebState();
}

class _WaWebState extends State<WaWebScreen> {
  Future<void> _open() async {
    await run(context, () async {
      final ok = await launchUrl(Uri.parse('https://web.whatsapp.com/'), mode: LaunchMode.externalApplication);
      if (!ok) throw Exception(t('تعذر فتح المتصفح|Could not open the browser'));
      await Cfg.set('wa_web_opened', nowStr());
    });
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final steps = [
      t('اضغط «فتح واتساب ويب» ليُفتح في متصفح هاتفك (يُفضّل وضع «موقع سطح المكتب» في المتصفح).|Tap "Open WhatsApp Web" to open it in your phone browser (use "Desktop site").'),
      t('على هاتف آخر أو الجهاز الذي يحمل واتساب: الإعدادات ← الأجهزة المرتبطة ← ربط جهاز.|On the phone that has WhatsApp: Settings → Linked devices → Link a device.'),
      t('امسح رمز QR الظاهر في الصفحة.|Scan the QR code shown on the page.'),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(t('ربط واتساب ويب|WhatsApp Web'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Card(child: ListTile(leading: const Icon(Icons.qr_code_2, size: 36), title: const Text('https://web.whatsapp.com/', textDirection: TextDirection.ltr), subtitle: Text(Cfg.get('wa_web_opened').isEmpty ? t('لم يُفتح بعد من التطبيق|Not opened from the app yet') : '${t('آخر فتح|Last opened')}: ${Cfg.get('wa_web_opened')}'))),
        const SizedBox(height: 8),
        FilledButton.icon(icon: const Icon(Icons.open_in_new), label: Text(t('فتح واتساب ويب|Open WhatsApp Web')), onPressed: _open),
        const SizedBox(height: 6),
        OutlinedButton.icon(icon: const Icon(Icons.refresh), label: Text(t('إعادة المحاولة / تحديث الصفحة|Retry / refresh')), onPressed: _open),
        section(context, t('خطوات الربط|Linking steps')),
        for (var i = 0; i < steps.length; i++) ListTile(leading: CircleAvatar(radius: 13, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))), title: Text(steps[i])),
        section(context, t('فصل الجلسة|Disconnect')),
        Text(t('لفصل الجلسة: من هاتفك افتح واتساب ← الأجهزة المرتبطة ← اختر الجهاز ← تسجيل الخروج، أو اضغط «تسجيل الخروج» داخل صفحة واتساب ويب.|To disconnect: WhatsApp → Linked devices → pick the device → Log out, or use Log out inside WhatsApp Web.')),
        const SizedBox(height: 12),
        Card(
            color: Colors.orange.withOpacity(0.12),
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                    t('مهم وصريح: واتساب ويب يُفتح في متصفح خارجي بوسيلة واتساب الرسمية. لا يستطيع ASM معرفة حالة تسجيل الدخول فيه ولا قراءة رسائله ولا حفظها في قاعدة بياناته، ولا نستخدم أي وسيلة غير رسمية لذلك. محادثات واتساب ويب منفصلة عن محادثات Meta Cloud API ولا تتزامن معها. لإدارة الرسائل داخل ASM استخدم «الربط الرسمي Meta».|Important: WhatsApp Web opens in an external browser via WhatsApp’s official means. ASM cannot know the login state, read its messages or store them, and uses no unofficial method. Web chats are separate from Meta Cloud API chats and are not synced. To manage messages inside ASM use the official Meta link.'),
                    style: const TextStyle(height: 1.5))))
      ]),
    );
  }
}

// ───────────────────────── الربط الرسمي Meta ─────────────────────────
class WaApiScreen extends StatefulWidget {
  const WaApiScreen({super.key});
  @override
  State<WaApiScreen> createState() => _WaApiState();
}

class _WaApiState extends State<WaApiScreen> {
  Map<String, dynamic>? st;
  String? err;
  bool busy = false;

  Future<void> _test() async {
    setState(() {
      busy = true;
      err = null;
      st = null;
    });
    try {
      await WaApi.health();
      st = await WaApi.status();
    } catch (e) {
      err = errMsg(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Widget _row(String k, Object? v, {bool? good}) => ListTile(dense: true, title: Text(k), trailing: Row(mainAxisSize: MainAxisSize.min, children: [if (good != null) Icon(good ? Icons.check_circle : Icons.cancel, size: 16, color: good ? Colors.greenAccent : Colors.redAccent), const SizedBox(width: 6), Text('${v ?? '-'}', textDirection: TextDirection.ltr)]));

  @override
  Widget build(BuildContext context) {
    final s = st;
    return Scaffold(
      appBar: AppBar(title: Text(t('الربط الرسمي Meta Cloud API|Meta Cloud API'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (busy) const LinearProgressIndicator(),
        Card(
            child: Column(children: [
          ListTile(
              leading: const Icon(Icons.dns),
              title: Text(t('عنوان الخادم الخلفي (https)|Backend URL (https)')),
              subtitle: Text(Cfg.get('wa_url').isEmpty ? '—' : Cfg.get('wa_url'), textDirection: TextDirection.ltr),
              trailing: const Icon(Icons.edit),
              onTap: () async {
                final f = await formDialog(context, t('إعداد الخادم|Server setup'), [FD('u', t('عنوان الخادم|Server URL'), init: Cfg.get('wa_url')), FD('k', t('مفتاح التطبيق API_KEY (16 حرفًا فأكثر)|App API key (16+ chars)'), type: 'pass', init: Cfg.get('wa_key'))]);
                if (f == null) return;
                await Cfg.set('wa_url', f['u'] ?? '');
                await Cfg.set('wa_key', f['k'] ?? '');
                if (mounted) setState(() => st = null);
              }),
          SwitchListTile(title: Text(t('تفعيل الربط الرسمي|Enable official API')), value: Cfg.on('wa_api_on', true), onChanged: (v) async {
            await Cfg.set('wa_api_on', v ? '1' : '0');
            setState(() {});
          }),
        ])),
        Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: FilledButton.icon(icon: const Icon(Icons.network_check), label: Text(t('اختبار الاتصال الفعلي|Run a real connection test')), onPressed: busy || WaApi.base.isEmpty ? null : _test)),
        if (err != null) Card(color: Colors.red.withOpacity(0.15), child: Padding(padding: const EdgeInsets.all(12), child: Text('${t('فشل الاختبار|Test failed')}: $err'))),
        if (s != null)
          Card(
              child: Column(children: [
            _row(t('الخادم مُهيّأ بمفاتيح Meta|Server has Meta keys'), s['configured'], good: s['configured'] == true),
            _row(t('الاتصال بـ Meta|Connected to Meta'), s['connected'], good: s['connected'] == true),
            _row(t('صلاحية الرمز|Token valid'), s['token_valid'], good: s['token_valid'] == true),
            _row(t('رقم واتساب التجاري|Business number'), s['phone']),
            _row(t('اسم النشاط المعتمد|Verified name'), s['name']),
            _row(t('جودة الرقم|Quality'), s['quality']),
            _row(t('Webhook تم التحقق منه|Webhook verified'), s['webhook_verified'], good: s['webhook_verified'] == true),
            _row(t('أحداث Webhook المستلمة|Webhook events'), s['webhook_events']),
            if (s['error'] != null) ListTile(dense: true, title: Text('${t('رسالة Meta|Meta message')}: ${s['error']}', style: const TextStyle(color: Colors.redAccent))),
          ])),
        if (WaApi.base.isNotEmpty) ListTile(dense: true, title: Text(t('عنوان Webhook لإدخاله في Meta|Webhook URL for Meta')), subtitle: SelectableText('${WaApi.base}/webhook', textDirection: TextDirection.ltr)),
        Row(children: [
          Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.sync), label: Text(t('مزامنة الرسائل|Sync messages')), onPressed: !WaApi.configured || busy ? null : () => run(context, () async {
                final n = await WaApi.pull();
                if (mounted) toast(context, t('تمت مزامنة $n رسالة/حالة|Synced $n items'));
              }))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.link_off), label: Text(t('فصل الربط|Disconnect')), onPressed: () async {
            if (!await ask(context, t('فصل الربط؟ تبقى الرسائل المحفوظة.|Disconnect? Stored messages remain.'))) return;
            await Cfg.set('wa_url', '');
            await Cfg.set('wa_key', '');
            await Cfg.set('wa_rev', '0');
            setState(() => st = null);
          })),
        ]),
        section(context, t('كيف تكمل الربط|How to finish linking')),
        Text(t('1) أنشئ حساب Meta Business وتطبيقًا من نوع Business وأضف منتج WhatsApp.\n2) خذ Phone Number ID وWABA ID ورمز وصول دائم (System User).\n3) شغّل الخادم من مجلد whatsapp_backend على استضافة HTTPS وضع الأسرار في متغيرات البيئة (لا في التطبيق).\n4) في Meta أدخل عنوان Webhook ورمز التحقق، واشترك في حقل messages.\n5) هنا أدخل عنوان الخادم ومفتاح التطبيق ثم اضغط «اختبار الاتصال الفعلي». التفاصيل في docs/WHATSAPP_SETUP.md.|1) Create a Meta Business account and a Business app, add the WhatsApp product.\n2) Get Phone Number ID, WABA ID and a permanent token.\n3) Run whatsapp_backend on an HTTPS host; keep secrets in env vars (never in the app).\n4) In Meta set the webhook URL + verify token, subscribe to messages.\n5) Enter the server URL and app key here and run the real test. See docs/WHATSAPP_SETUP.md.'), style: const TextStyle(height: 1.6)),
      ]),
    );
  }
}

// ───────────────────────── سجل الرسائل ─────────────────────────
class WaLogScreen extends StatelessWidget {
  final String? direction;
  const WaLogScreen({super.key, this.direction});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: direction == 'in' ? t('الرسائل الواردة|Inbound') : (direction == 'out' ? t('الرسائل الصادرة|Outbound') : t('سجل الإرسال|Send log')),
      load: (q) => DB.db.rawQuery("SELECT m.*, p.name pname FROM wa_msgs m LEFT JOIN parties p ON p.id=m.party_id WHERE ${direction == null ? '1=1' : "m.direction='$direction'"} AND (IFNULL(m.body,'') LIKE ? OR m.phone LIKE ? OR IFNULL(p.name,'') LIKE ?) ORDER BY m.id DESC LIMIT 300", ['%$q%', '%$q%', '%$q%']),
      item: (c, r, rl) => ListTile(
        dense: true,
        leading: Icon(r['direction'] == 'in' ? Icons.south_west : Icons.north_east, size: 18),
        title: Text('${r['pname'] ?? r['phone']} · ${r['kind']}'),
        subtitle: Text('${r['at']} · ${waSourceName('${r['source']}')} · ${r['user'] ?? ''}\n${r['body'] ?? ''}${r['error'] == null ? '' : '\n⚠ ${r['error']}'}', maxLines: 4, overflow: TextOverflow.ellipsis),
        isThreeLine: true,
        trailing: waStatusIcon('${r['status']}', '${r['source']}'),
        onTap: () async {
          if (r['direction'] == 'out' && (r['status'] == 'pending' || r['status'] == 'failed') && WaApi.configured) {
            if (await ask(c, t('إعادة إرسال هذه الرسالة؟|Resend this message?')) && c.mounted) {
              await run(c, () => WaApi.resend(r['id'] as int));
              rl();
            }
          }
        },
      ),
    );
  }
}

// ───────────────────────── القوالب ─────────────────────────
class WaTemplatesScreen extends StatefulWidget {
  const WaTemplatesScreen({super.key});
  @override
  State<WaTemplatesScreen> createState() => _WaTplState();
}

class _WaTplState extends State<WaTemplatesScreen> {
  bool ready = false;

  @override
  void initState() {
    super.initState();
    WaTpl.seedIfEmpty().then((_) {
      if (mounted) setState(() => ready = true);
    });
  }

  Future<void> _edit(Rw? r) async {
    final f = await formDialog(context, r == null ? t('قالب جديد|New template') : t('تعديل قالب|Edit template'), [
      FD('n', t('الاسم|Name'), req: true, init: '${r?['name'] ?? ''}'),
      FD('c', t('التصنيف|Category'), type: 'drop', init: '${r?['category'] ?? 'general'}', opts: [['general', t('عام|General')], ['invoice', t('فواتير|Invoices')], ['debt', t('ديون|Debts')], ['payment', t('سداد|Payments')], ['marketing', t('تسويق|Marketing')], ['order', t('طلبات|Orders')], ['statement', t('كشوف|Statements')]]),
      FD('b', '${t('النص — المتغيرات|Text — variables')}: ${WaTpl.vars.map((e) => '{$e}').join(' ')}', type: 'area', req: true, init: '${r?['body'] ?? ''}'),
    ]);
    if (f == null) return;
    final data = {'name': f['n'], 'category': f['c'], 'body': f['b'], 'lang': lang};
    if (r == null) {
      await DB.db.insert('wa_templates', {...data, 'builtin': 0});
    } else {
      await DB.db.update('wa_templates', data, where: 'id=?', whereArgs: [r['id']]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    return Lst(
      title: t('القوالب الجاهزة|Templates'),
      onAdd: () => _edit(null),
      header: Container(margin: const EdgeInsets.all(8), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: _gold.withOpacity(0.10), borderRadius: BorderRadius.circular(10)), child: Text(t('هذه قوالب داخلية محفوظة في ASM للصياغة السريعة. قوالب WhatsApp Business الرسمية تُنشأ وتُعتمد من Meta وتُرسل عبر «قالب Meta معتمد» داخل المحادثة؛ لا يُعامل أي قالب داخلي كقالب معتمد.|Internal templates are drafts stored in ASM. Official WhatsApp Business templates are created/approved in Meta and sent via "Meta template" inside a chat; no internal template is treated as approved.'), style: const TextStyle(fontSize: 11.5))),
      load: (q) => DB.db.query('wa_templates', where: 'name LIKE ? OR body LIKE ?', whereArgs: ['%$q%', '%$q%'], orderBy: 'category, id'),
      item: (c, r, rl) => ListTile(
        leading: const Icon(Icons.text_snippet),
        title: Text('${r['name']}'),
        subtitle: Text('${r['body']}', maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: statusChip('${r['category']}', color: _gold),
        onTap: () async {
          await _edit(r);
          rl();
        },
        onLongPress: () async {
          if (await ask(c, t('حذف القالب؟|Delete template?'))) {
            await DB.db.delete('wa_templates', where: 'id=?', whereArgs: [r['id']]);
            rl();
          }
        },
      ),
    );
  }
}

// ───────────────────────── الفواتير وكشوف الحساب ─────────────────────────
class WaDocsScreen extends StatelessWidget {
  const WaDocsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('الفواتير وكشوف الحساب|Invoices & statements'),
      load: (q) => DB.db.rawQuery("SELECT p.*, (SELECT IFNULL(SUM(debit-credit),0) FROM lines WHERE party_id=p.id) bal FROM parties p WHERE p.deleted=0 AND p.phone IS NOT NULL AND p.phone!='' AND (p.name LIKE ? OR p.phone LIKE ?) ORDER BY ABS(bal) DESC", ['%$q%', '%$q%']),
      item: (c, r, rl) => ListTile(
        leading: CircleAvatar(backgroundColor: _purple, child: Text('${r['name']}'.isEmpty ? '?' : '${r['name']}'.substring(0, 1), style: const TextStyle(color: Colors.white))),
        title: Text('${r['name']}'),
        subtitle: Text('${r['phone']}'),
        trailing: Money(nz(r['bal']), signed: true),
        onTap: () => showModalBottomSheet<void>(
            context: c,
            builder: (ctx) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(leading: const Icon(Icons.receipt_long), title: Text(t('كشف حساب PDF (معاينة ثم إرسال)|Statement PDF (preview then send)')), onTap: () {
                    Navigator.pop(ctx);
                    waGo(c, StatementPdfScreen(r['id'] as int));
                  }),
                  ListTile(leading: const Icon(Icons.description), title: Text(t('إرسال فاتورة|Send an invoice')), onTap: () async {
                    Navigator.pop(ctx);
                    final inv = await pick(c, t('الفاتورة|Invoice'), (q) => DB.db.rawQuery("SELECT * FROM invoices WHERE party_id=? AND status='posted' AND no LIKE ? ORDER BY id DESC LIMIT 40", [r['id'], '%$q%']), (x) => '${typeName('${x['type']}')} ${x['no']} · ${fmt(nz(x['total']))} ${x['cur']}', sub: (x) => '${x['date']}');
                    if (inv != null && c.mounted) await go(c, InvoiceView(inv['id'] as int));
                  }),
                  ListTile(leading: const Icon(Icons.payments), title: Text(t('إرسال إيصال سداد|Send a payment receipt')), onTap: () async {
                    Navigator.pop(ctx);
                    final pm = await pick(c, t('الدفعة|Payment'), (q) => DB.db.rawQuery("SELECT * FROM payments WHERE party_id=? AND status='posted' AND no LIKE ? ORDER BY id DESC LIMIT 40", [r['id'], '%$q%']), (x) => '${x['no']} · ${fmt(nz(x['amount']))} ${x['cur']}', sub: (x) => '${x['date']}');
                    if (pm != null && c.mounted) await waCompose(c, phone: '${r['phone']}', text: await waReceiptText(pm['id'] as int), partyId: r['id'] as int, title: t('إيصال السداد|Payment receipt'));
                  }),
                  ListTile(leading: const Icon(Icons.notifications_active), title: Text(t('تذكير بالدين (معاينة)|Debt reminder (preview)')), onTap: () async {
                    Navigator.pop(ctx);
                    final b = await Acc.partyBalByCur(DB.db, r['id'] as int);
                    final owed = b.where((x) => nz(x['fx']) > 0).toList();
                    if (owed.isEmpty) return toast(c, t('لا يوجد دين مستحق على هذا العميل|This customer owes nothing'), err: true);
                    final inv = (await DB.db.rawQuery("SELECT no, due FROM invoices WHERE party_id=? AND type='sale' AND status='posted' AND total-paid>0.005 ORDER BY IFNULL(NULLIF(due,''),date) LIMIT 1", [r['id']]));
                    await WaTpl.seedIfEmpty();
                    final tp = (await DB.db.query('wa_templates', where: "category='debt'", limit: 1));
                    final body = tp.isEmpty ? '' : '${tp.first['body']}';
                    final text = WaTpl.fill(body.isEmpty ? '{customer_name}: {remaining_balance} {currency}' : body, WaTpl.base(name: '${r['name']}', invoice: inv.isEmpty ? '' : '${inv.first['no']}', amount: fmt(nz(owed.first['fx'])), cur: '${owed.first['cur']}', remaining: fmt(nz(owed.first['fx'])), due: inv.isEmpty ? '' : '${inv.first['due'] ?? ''}'));
                    if (c.mounted) await waCompose(c, phone: '${r['phone']}', text: text, partyId: r['id'] as int, title: t('تذكير بالدين|Debt reminder'));
                  }),
                ]))),
      ),
    );
  }
}

/// كشف حساب قابل للمعاينة والتصدير PDF والإرسال
class StatementPdfScreen extends StatefulWidget {
  final int partyId;
  const StatementPdfScreen(this.partyId, {super.key});
  @override
  State<StatementPdfScreen> createState() => _StatementPdfState();
}

class _StatementPdfState extends State<StatementPdfScreen> {
  final from = TextEditingController(text: '${DateTime.now().year}-01-01'), to = TextEditingController(text: today());
  final key = GlobalKey();
  Rw? p;
  Rpt? rpt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = DB.db;
    p = (await d.query('parties', where: 'id=?', whereArgs: [widget.partyId])).first;
    final open = <String, double>{};
    for (final r in await d.rawQuery('SELECT l.cur, SUM(l.fx) fx FROM lines l JOIN entries e ON e.id=l.entry_id WHERE l.party_id=? AND e.date<? GROUP BY l.cur', [widget.partyId, from.text])) {
      open['${r['cur']}'] = nz(r['fx']);
    }
    final rows = await d.rawQuery('SELECT e.date,e.no,e.memo,l.cur,l.fx FROM lines l JOIN entries e ON e.id=l.entry_id WHERE l.party_id=? AND e.date>=? AND e.date<=? ORDER BY e.date,e.id,l.id', [widget.partyId, from.text, to.text]);
    final run = Map<String, double>.of(open);
    final out = <List<Object?>>[
      [Cfg.get('company'), '', '', '', '', ''],
      ['${t('كشف حساب|Statement')}: ${p!['name']}', '${p!['phone'] ?? ''}', '', '', '', ''],
      ['${from.text} → ${to.text}', '', '', '', '', ''],
    ];
    open.forEach((c, v) => out.add([from.text, t('رصيد سابق|Opening balance'), c, '', '', v]));
    for (final r in rows) {
      final c = '${r['cur']}';
      final fx = nz(r['fx']);
      run[c] = (run[c] ?? 0) + fx;
      out.add([r['date'], '${r['memo'] ?? ''}', c, fx > 0 ? fx : null, fx < 0 ? -fx : null, run[c]]);
    }
    run.forEach((c, v) => out.add([to.text, t('الرصيد النهائي|Closing balance'), c, '', '', v]));
    rpt = Rpt(t('كشف حساب|Statement'), [t('التاريخ|Date'), t('البيان|Description'), t('العملة|Cur'), t('مدين|Debit'), t('دائن|Credit'), t('الرصيد|Balance')], out);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('كشف حساب PDF|Statement PDF')), actions: [
        IconButton(icon: const Icon(Icons.share), tooltip: 'PDF', onPressed: rpt == null ? null : () => run(context, () async => Printing.sharePdf(bytes: await captureToPdf(key), filename: 'statement_${p!['name']}.pdf'))),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(8), child: Row(children: [
          Expanded(child: dateFld(context, from, t('من|From'), onPick: _load)),
          const SizedBox(width: 8),
          Expanded(child: dateFld(context, to, t('إلى|To'), onPick: _load)),
        ])),
        Expanded(child: rpt == null ? const Center(child: CircularProgressIndicator()) : RptBody(rpt!, boundaryKey: key)),
        SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton.icon(
                    icon: const Icon(Icons.send),
                    label: Text(WaApi.configured ? t('معاينة وإرسال عبر Cloud API|Preview & send via Cloud API') : t('معاينة ومشاركة PDF|Preview & share PDF')),
                    onPressed: rpt == null
                        ? null
                        : () async {
                            final bytes = await captureToPdf(key);
                            final bal = await Acc.partyBalByCur(DB.db, widget.partyId);
                            final cap = WaTpl.fill(t('مرحبًا {customer_name}، كشف حسابك لدى {business_name}. الرصيد: {remaining_balance} {currency}.|Hello {customer_name}, your statement from {business_name}. Balance: {remaining_balance} {currency}.'), WaTpl.base(name: '${p!['name']}', remaining: bal.isEmpty ? '0' : fmt(nz(bal.first['fx']).abs()), cur: bal.isEmpty ? Cur.base : '${bal.first['cur']}'));
                            if (context.mounted) await waSendPdf(context, bytes: bytes, filename: 'statement_${p!['name']}.pdf', phone: '${p!['phone'] ?? ''}', caption: cap, partyId: widget.partyId);
                          }))),
      ]),
    );
  }
}

// ───────────────────────── الحملات التسويقية ─────────────────────────
String _footer() => Cfg.on('wa_footer', true) ? '\n\n${t('لإلغاء الاشتراك أرسل: إلغاء الاشتراك|To unsubscribe reply: STOP')}' : '';

Future<List<Rw>> _audience(String kind, String param) async {
  final where = StringBuffer("p.deleted=0 AND p.phone IS NOT NULL AND p.phone!='' AND o.marketing=1");
  final args = <Object?>[];
  switch (kind) {
    case 'new':
      where.write(' AND p.created_at>=?');
      args.add(DateTime.now().subtract(const Duration(days: 30)).toString().substring(0, 19));
      break;
    case 'loyal':
      where.write(" AND (SELECT COUNT(*) FROM invoices WHERE party_id=p.id AND type='sale' AND status='posted')>=3");
      break;
    case 'category':
      where.write(' AND p.category LIKE ?');
      args.add('%$param%');
      break;
    case 'bought':
      where.write(" AND EXISTS (SELECT 1 FROM invoices i JOIN inv_lines il ON il.invoice_id=i.id WHERE i.party_id=p.id AND i.type='sale' AND i.status='posted' AND il.name LIKE ?)");
      args.add('%$param%');
      break;
    case 'interested':
      where.write(" AND EXISTS (SELECT 1 FROM wa_msgs m WHERE m.party_id=p.id AND m.direction='in' AND m.body LIKE ?)");
      args.add('%$param%');
      break;
  }
  final rows = await DB.db.rawQuery('SELECT p.* FROM parties p JOIN wa_optin o ON o.party_id=p.id WHERE $where ORDER BY p.name', args);
  final seen = <String>{};
  return [
    for (final r in rows)
      if (seen.add(WaApi.digits('${r['phone']}'))) r
  ];
}

Future<void> waNewCampaign(BuildContext c, {String body = ''}) async {
  final f = await formDialog(c, t('حملة جديدة|New campaign'), [
    FD('n', t('عنوان الحملة|Title'), req: true),
    FD('k', t('نوع الحملة|Type'), type: 'drop', opts: [['offer', t('عرض خاص|Special offer')], ['new_product', t('منتج جديد|New product')], ['announcement', t('إعلان|Announcement')], ['reminder', t('تذكير|Reminder')]]),
    FD('a', t('الفئة المستهدفة (الموافقون على التسويق فقط)|Audience (opted-in only)'), type: 'drop', opts: [
      ['all', t('جميع الموافقين|All opted-in')],
      ['new', t('العملاء الجدد (30 يومًا)|New customers (30d)')],
      ['loyal', t('الدائمون (3 فواتير فأكثر)|Loyal (3+ invoices)')],
      ['bought', t('اشتروا منتجًا معينًا|Bought a product')],
      ['interested', t('سألوا عن منتج في واتساب|Asked about a product')],
      ['category', t('حسب تصنيف العميل|By customer category')],
    ]),
    FD('p', t('المنتج/التصنيف (للفئات المحددة)|Product / category (for the filters)')),
    FD('b', '${t('نص الإعلان — المتغيرات|Ad text — variables')}: {customer_name} {business_name} {product_name} {product_price}', type: 'area', req: true, init: body),
  ]);
  if (f == null || !c.mounted) return;
  final aud = await _audience(f['a']!, (f['p'] ?? '').trim());
  if (!c.mounted) return;
  if (aud.isEmpty) return toast(c, t('لا يوجد عملاء موافقون ضمن هذه الفئة. فعّل موافقة التسويق من «جهات الاتصال».|No opted-in customers in this audience. Enable consent in Contacts.'), err: true);
  final sample = WaTpl.fill(f['b']!, WaTpl.base(name: '${aud.first['name']}', product: (f['p'] ?? '').trim())) + _footer();
  final ok = await ask(c, '${t('سيتم إنشاء الحملة لـ|The campaign will target')} ${aud.length} ${t('عميل موافق. معاينة:|opted-in customers. Preview:')}\n\n$sample\n\n${t('لن يُرسل شيء قبل أن تشغّلها بنفسك.|Nothing is sent until you start it yourself.')}');
  if (!ok || !c.mounted) return;
  final id = await DB.db.transaction<int>((x) async {
    final id = await x.insert('wa_campaigns', {'name': f['n'], 'kind': f['k'], 'body': f['b'], 'audience': jsonEncode({'a': f['a'], 'p': f['p']}), 'status': 'draft', 'created_at': nowStr(), 'user': Session.name});
    for (final r in aud) {
      await x.insert('wa_rcpt', {'campaign_id': id, 'party_id': r['id'], 'phone': WaApi.digits('${r['phone']}'), 'status': 'queued'});
    }
    await DB.audit(x, 'wa_campaign', '${f['n']}', '${aud.length} recipients');
    return id;
  });
  if (c.mounted) await waGo(c, WaCampaignDetail(id));
}

class WaCampaignsScreen extends StatelessWidget {
  const WaCampaignsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('الحملات التسويقية|Campaigns'),
      onAdd: () => waNewCampaign(context),
      load: (q) => DB.db.rawQuery("SELECT c.*, (SELECT COUNT(*) FROM wa_rcpt WHERE campaign_id=c.id) n, (SELECT COUNT(*) FROM wa_rcpt WHERE campaign_id=c.id AND status IN ('sent','opened')) ok, (SELECT COUNT(*) FROM wa_rcpt WHERE campaign_id=c.id AND status='failed') bad FROM wa_campaigns c WHERE c.name LIKE ? ORDER BY c.id DESC", ['%$q%']),
      item: (c, r, rl) => ListTile(
        leading: const Icon(Icons.campaign),
        title: Text('${r['name']}'),
        subtitle: Text('${r['created_at']} · ${t('مستلمون|recipients')} ${r['n']} · ✓ ${r['ok']} · ✗ ${r['bad']}'),
        trailing: statusChip('${r['status']}', color: _gold),
        onTap: () async {
          await waGo(c, WaCampaignDetail(r['id'] as int));
          rl();
        },
      ),
    );
  }
}

class WaCampaignDetail extends StatefulWidget {
  final int id;
  const WaCampaignDetail(this.id, {super.key});
  @override
  State<WaCampaignDetail> createState() => _WaCampDetailState();
}

class _WaCampDetailState extends State<WaCampaignDetail> {
  Rw? camp;
  List<Rw> rc = [];
  bool running = false, stop = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    camp = (await DB.db.query('wa_campaigns', where: 'id=?', whereArgs: [widget.id])).first;
    rc = await DB.db.rawQuery('SELECT r.*, p.name pname FROM wa_rcpt r LEFT JOIN parties p ON p.id=r.party_id WHERE r.campaign_id=? ORDER BY r.id', [widget.id]);
    if (mounted) setState(() {});
  }

  String _msg(Rw r) => WaTpl.fill('${camp!['body']}', WaTpl.base(name: '${r['pname'] ?? ''}')) + _footer();

  Future<void> _setRcpt(int id, String status, String? error) => DB.db.update('wa_rcpt', {'status': status, 'error': error}, where: 'id=?', whereArgs: [id]);

  Future<void> _runAll() async {
    final todo = rc.where((r) => const ['queued', 'failed', 'pending'].contains(r['status'])).toList();
    if (todo.isEmpty) return;
    if (!await ask(context, t('سيتم إرسال ${todo.length} رسالة تسويقية عبر Cloud API بفاصل ثانية ونصف بين كل رسالة. يمكنك الإيقاف في أي وقت. متابعة؟|Send ${todo.length} marketing messages via Cloud API, 1.5s apart. You can stop any time. Continue?')) || !mounted) return;
    setState(() {
      running = true;
      stop = false;
    });
    await DB.db.update('wa_campaigns', {'status': 'running'}, where: 'id=?', whereArgs: [widget.id]);
    for (final r in todo) {
      if (stop || !mounted) break;
      final ph = '${r['phone']}';
      try {
        final last = await DB.db.query('wa_msgs', where: 'ref LIKE ?', whereArgs: ['c${widget.id}-$ph-%'], orderBy: 'id DESC', limit: 1);
        Rw m;
        if (last.isEmpty) {
          m = await WaApi.sendText(ph, _msg(r), partyId: r['party_id'] as int?, ref: 'c${widget.id}-$ph-0');
        } else if (last.first['status'] == 'pending') {
          m = await WaApi.resend(last.first['id'] as int);
        } else if (last.first['status'] == 'failed') {
          final n = (int.tryParse('${last.first['ref']}'.split('-').last) ?? 0) + 1;
          m = await WaApi.sendText(ph, _msg(r), partyId: r['party_id'] as int?, ref: 'c${widget.id}-$ph-$n');
        } else {
          m = last.first;
        }
        final st = '${m['status']}';
        await _setRcpt(r['id'] as int, st == 'failed' ? 'failed' : (st == 'pending' ? 'pending' : 'sent'), m['error'] as String?);
      } catch (e) {
        await _setRcpt(r['id'] as int, 'failed', errMsg(e));
      }
      await _load();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
    final left = (await DB.db.rawQuery("SELECT COUNT(*) n FROM wa_rcpt WHERE campaign_id=? AND status IN ('queued','failed','pending')", [widget.id])).first['n'];
    await DB.db.update('wa_campaigns', {'status': nz(left) == 0 ? 'done' : 'stopped'}, where: 'id=?', whereArgs: [widget.id]);
    if (mounted) setState(() => running = false);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (camp == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    int cnt(List<String> s) => rc.where((r) => s.contains(r['status'])).length;
    return Scaffold(
      appBar: AppBar(title: Text('${camp!['name']}'), actions: [
        IconButton(icon: const Icon(Icons.delete_outline), onPressed: running ? null : () async {
          if (!await ask(context, t('حذف الحملة وسجلها؟|Delete this campaign and its log?')) || !mounted) return;
          await DB.db.delete('wa_rcpt', where: 'campaign_id=?', whereArgs: [widget.id]);
          await DB.db.delete('wa_campaigns', where: 'id=?', whereArgs: [widget.id]);
          if (mounted) Navigator.pop(context);
        }),
      ]),
      body: Column(children: [
        Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(WaTpl.fill('${camp!['body']}', WaTpl.base(name: t('اسم العميل|Customer'))) + _footer()),
          const Divider(),
          Wrap(spacing: 14, children: [
            Text('${t('الإجمالي|Total')}: ${rc.length}'),
            Text('✓ ${cnt(['sent', 'opened'])}', style: const TextStyle(color: Colors.greenAccent)),
            Text('✗ ${cnt(['failed'])}', style: const TextStyle(color: Colors.redAccent)),
            Text('⏳ ${cnt(['queued', 'pending'])}', style: const TextStyle(color: Colors.orangeAccent)),
          ]),
          const SizedBox(height: 6),
          Text(t('تُرسل فقط للموافقين على التسويق، مع رابط إلغاء اشتراك، وبمرجع يمنع التكرار عند إعادة المحاولة. التزم بسياسات Meta وحدود الإرسال.|Only opted-in customers, with an unsubscribe line and a dedupe reference on retries. Follow Meta policies and limits.'), style: const TextStyle(fontSize: 11)),
        ]))),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              Expanded(child: FilledButton.icon(icon: Icon(running ? Icons.hourglass_top : Icons.play_arrow), label: Text(running ? t('جارٍ الإرسال...|Sending...') : t('تشغيل / استكمال (Cloud API)|Run / resume (Cloud API)')), onPressed: running || !WaApi.configured ? null : _runAll)),
              if (running) ...[const SizedBox(width: 8), OutlinedButton.icon(icon: const Icon(Icons.stop), label: Text(t('إيقاف|Stop')), onPressed: () => setState(() => stop = true))],
            ])),
        if (!WaApi.configured) Padding(padding: const EdgeInsets.all(8), child: Text(t('الربط الرسمي غير مفعّل: أرسل لكل مستلم يدويًا عبر واتساب بالضغط على اسمه.|Official API is off: send to each recipient manually by tapping their name.'), style: const TextStyle(fontSize: 12))),
        Expanded(
            child: ListView.builder(
                itemCount: rc.length,
                itemBuilder: (_, i) {
                  final r = rc[i];
                  return ListTile(
                    dense: true,
                    title: Text('${r['pname'] ?? r['phone']}'),
                    subtitle: Text('${r['phone']}${r['error'] == null ? '' : ' · ⚠ ${r['error']}'}'),
                    trailing: statusChip('${r['status']}', color: r['status'] == 'sent' || r['status'] == 'opened' ? Colors.green : (r['status'] == 'failed' ? Colors.red : Colors.orange)),
                    onTap: running || r['status'] == 'sent' || r['status'] == 'opened' ? null : () async {
                      if (WaApi.configured) {
                        if (await waCompose(context, phone: '${r['phone']}', text: _msg(r), partyId: r['party_id'] as int?, marketing: true, title: t('رسالة حملة|Campaign message'))) {
                          await _setRcpt(r['id'] as int, 'sent', null);
                        }
                      } else {
                        await Wa.send(partyId: r['party_id'] as int?, phoneRaw: '${r['phone']}', body: _msg(r), kind: 'campaign');
                        await WaApi.logLink('${r['phone']}', _msg(r), partyId: r['party_id'] as int?);
                        await _setRcpt(r['id'] as int, 'opened', null);
                      }
                      _load();
                    },
                  );
                })),
      ]),
    );
  }
}

// ───────────────────────── المنتجات والعروض ─────────────────────────
class WaProductsScreen extends StatefulWidget {
  const WaProductsScreen({super.key});
  @override
  State<WaProductsScreen> createState() => _WaProductsState();
}

class _WaProductsState extends State<WaProductsScreen> {
  List<Rw> items = [];
  final sel = <int>{};

  @override
  void initState() {
    super.initState();
    DB.db.rawQuery("SELECT p.*, IFNULL((SELECT SUM(qty) FROM moves WHERE product_id=p.id),0) q FROM products p WHERE p.deleted=0 ORDER BY p.name").then((v) {
      if (mounted) setState(() => items = v);
    });
  }

  bool _avail(Rw p) => p['kind'] == 'service' || nz(p['q']) > 0;

  String get ad {
    final chosen = items.where((p) => sel.contains(p['id']) && _avail(p)).toList();
    if (chosen.isEmpty) return '';
    return '${Cfg.get('company')}\n${t('عروضنا لك:|Our offers for you:')}\n${chosen.map((p) => '• ${p['name']} — ${fmt(nz(p['price']))} ${Cur.base}${p['kind'] == 'service' ? '' : ' (${t('متوفر|in stock')})'}').join('\n')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('المنتجات والعروض|Products & offers'))),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(10), child: Text(t('اختر منتجًا أو أكثر لإنشاء إعلان من بياناتك الفعلية. الأصناف غير المتوفرة لا تدخل الإعلان، ولا يتغير أي سعر أو مخزون.|Pick products to build an ad from your real data. Out-of-stock items are excluded; no price or stock is changed.'), style: const TextStyle(fontSize: 12))),
        Expanded(
            child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final p = items[i];
                  final av = _avail(p);
                  return CheckboxListTile(
                    dense: true,
                    value: sel.contains(p['id']),
                    onChanged: av ? (v) => setState(() => v == true ? sel.add(p['id'] as int) : sel.remove(p['id'] as int)) : null,
                    title: Text('${p['name']}'),
                    subtitle: Text(av ? '${fmt(nz(p['price']))} ${Cur.base}${p['kind'] == 'service' ? '' : ' · ${t('المتاح|Stock')} ${fmt(nz(p['q']))}'}' : t('غير متوفر — لن يُضمَّن|Out of stock — excluded')),
                  );
                })),
        SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  Expanded(child: FilledButton.icon(icon: const Icon(Icons.person), label: Text(t('إرسال لعميل|Send to customer')), onPressed: ad.isEmpty ? null : () async {
                    final p = await pick(context, t('العميل|Customer'), (q) => DB.db.query('parties', where: "deleted=0 AND phone IS NOT NULL AND phone!='' AND (name LIKE ? OR phone LIKE ?)", whereArgs: ['%$q%', '%$q%'], limit: 50), (r) => '${r['name']}', sub: (r) => '${r['phone']}');
                    if (p != null && context.mounted) await waCompose(context, phone: '${p['phone']}', text: ad, partyId: p['id'] as int, title: t('إعلان منتجات|Product ad'));
                  })),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.campaign), label: Text(t('حملة بهذا الإعلان|Campaign')), onPressed: ad.isEmpty ? null : () => waNewCampaign(context, body: ad))),
                ]))),
      ]),
    );
  }
}

// ───────────────────────── مساعد واتساب ASM AI ─────────────────────────
class WaAiScreen extends StatefulWidget {
  final String? phone;
  const WaAiScreen({super.key, this.phone});
  @override
  State<WaAiScreen> createState() => _WaAiState();
}

class _WaAiState extends State<WaAiScreen> {
  String? phone;
  Rw? conv;
  List<Rw> msgs = [];
  String out = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.phone != null) _pick(widget.phone!);
  }

  Future<void> _pick(String ph) async {
    phone = ph;
    conv = (await DB.db.rawQuery('SELECT c.*, p.name pname FROM wa_conv c LEFT JOIN parties p ON p.id=c.party_id WHERE c.phone=?', [ph])).firstOrNull;
    msgs = await DB.db.query('wa_msgs', where: 'phone=?', whereArgs: [ph], orderBy: 'id ASC');
    out = '';
    if (mounted) setState(() {});
  }

  String get _name => '${conv?['pname'] ?? conv?['name'] ?? ''}';
  String get _lastIn {
    final ins = msgs.where((m) => m['direction'] == 'in').toList();
    return ins.isEmpty ? '' : '${ins.last['body'] ?? ''}';
  }

  String get _excerpt => msgs.skip(msgs.length > 12 ? msgs.length - 12 : 0).map((m) => '${m['direction'] == 'in' ? 'Customer' : 'Us'}: ${m['body'] ?? '[${m['kind']}]'}').join('\n');

  Future<bool> _consent() async {
    if (!Cfg.on('wa_ai_online')) return false;
    return true;
  }

  Future<String?> _online(String system, String user) async {
    if (!await _consent()) return null;
    return AiOnline.askWith(system, user);
  }

  Future<void> _do(String what) async {
    if (phone == null) return;
    setState(() {
      busy = true;
      out = '';
    });
    try {
      if (what == 'summary') {
        final local = await WaAi.summary(msgs);
        final on = await _online('You summarize a WhatsApp customer conversation for a shop owner. Answer in Arabic, 4 short bullet points, only from the text.', _excerpt);
        out = on == null ? '💻 $local' : '🌐 $on\n\n💻 $local';
      } else if (what == 'reply') {
        final local = await WaAi.localReply(_name, _lastIn);
        final facts = (await WaAi.products(_lastIn)).map((p) => '${p['name']}: price ${p['price']}, stock ${p['stock']}').join('; ');
        final on = await _online('You draft a short, polite WhatsApp reply for a shop in the same language as the customer. Use ONLY the FACTS for prices and stock; never invent numbers. Do not promise anything financial.', 'FACTS: ${facts.isEmpty ? 'none' : facts}\nConversation:\n$_excerpt\n\nWrite the reply:');
        out = '${on == null ? '' : '🌐 $on\n\n'}💻 $local';
      } else if (what == 'classify') {
        final i = WaAi.intent(_lastIn);
        final ps = await WaAi.products(_lastIn);
        out = '${t('التصنيف|Class')}: ${t(WaAi.intentLabel(i))}\n${t('منتجات مكتشفة|Products')}: ${ps.isEmpty ? '-' : ps.map((p) => '${p['name']} × ${fmt(nz(p['qty']))} (${fmt(nz(p['price']))})').join('، ')}';
        if (i == 'purchase' || ps.isNotEmpty) out += '\n\n${t('يمكنك إنشاء مسودة عرض سعر ثم مراجعتها وتأكيدها.|You can create a draft quotation, then review and confirm it.')}';
      } else if (what == 'followup') {
        final rows = await DB.db.rawQuery("SELECT c.phone, c.name, p.name pname, c.last_at FROM wa_conv c LEFT JOIN parties p ON p.id=c.party_id WHERE c.archived=0 AND (SELECT direction FROM wa_msgs WHERE phone=c.phone ORDER BY id DESC LIMIT 1)='in' ORDER BY c.last_at LIMIT 15");
        out = rows.isEmpty ? t('لا عملاء بانتظار رد ✓|No customers waiting ✓') : '${t('عملاء بانتظار ردك|Customers waiting for your reply')}:\n${rows.map((r) => '• ${r['pname'] ?? r['name'] ?? r['phone']} (${r['last_at']})').join('\n')}';
      }
    } catch (e) {
      out = errMsg(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _quote() async {
    final ps = await WaAi.products(msgs.where((m) => m['direction'] == 'in').map((m) => '${m['body'] ?? ''}').join(' \n '));
    if (ps.isEmpty) return toast(context, t('لم أجد منتجات في رسائل العميل|No products found in the customer’s messages'), err: true);
    if (conv?['party_id'] == null) return toast(context, t('اربط المحادثة بعميل أولًا|Link the chat to a customer first'), err: true);
    if (!mounted) return;
    final ok = await ask(context, '${t('مسودة عرض سعر (لن تُرحَّل محاسبيًا):|Draft quotation (not posted to accounts):')}\n${ps.map((p) => '• ${p['name']} × ${fmt(nz(p['qty']))} = ${fmt(nz(p['qty']) * nz(p['price']))}').join('\n')}\n\n${t('إنشاء المسودة؟|Create the draft?')}');
    if (!ok || !mounted) return;
    await run(context, () async {
      final id = await Trade.saveInvoice(type: 'quote', date: today(), partyId: conv!['party_id'] as int, whId: await defaultWh(), cur: Cur.base, rate: 1, lines: [for (final p in ps) LineIn(pid: p['id'] as int, name: '${p['name']}', qty: nz(p['qty']), price: nz(p['price']))], post: false, note: 'WhatsApp ${conv!['phone']}');
      if (mounted) await go(context, InvoiceView(id));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('مساعد واتساب ASM AI|WhatsApp ASM AI'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
            child: ListTile(
          leading: const Icon(Icons.forum),
          title: Text(phone == null ? t('اختر محادثة|Choose a chat') : (_name.isEmpty ? phone! : _name)),
          subtitle: Text(phone == null ? '' : '${msgs.length} ${t('رسالة|messages')}'),
          onTap: () async {
            final r = await pick(context, t('المحادثة|Chat'), (q) => DB.db.rawQuery("SELECT c.phone, IFNULL(p.name, IFNULL(c.name, c.phone)) n FROM wa_conv c LEFT JOIN parties p ON p.id=c.party_id WHERE IFNULL(p.name,'') LIKE ? OR c.phone LIKE ? ORDER BY c.last_at DESC LIMIT 50", ['%$q%', '%$q%']), (x) => '${x['n']}', sub: (x) => '${x['phone']}');
            if (r != null) await _pick('${r['phone']}');
          },
        )),
        SwitchListTile(
            title: Text(t('السماح بذكاء خارجي عند توفر الإنترنت|Allow external AI when online')),
            subtitle: Text(t('يُرسَل مقتطف المحادثة (آخر 12 رسالة) للخدمة. اتركه مغلقًا ليعمل المحلي فقط.|The last 12 messages are sent to the service. Keep off for local-only.'), style: const TextStyle(fontSize: 11)),
            value: Cfg.on('wa_ai_online'),
            onChanged: (v) async {
              await Cfg.set('wa_ai_online', v ? '1' : '0');
              setState(() {});
            }),
        Wrap(spacing: 8, runSpacing: 6, children: [
          ActionChip(avatar: const Icon(Icons.summarize, size: 16), label: Text(t('تلخيص|Summarize')), onPressed: phone == null || busy ? null : () => _do('summary')),
          ActionChip(avatar: const Icon(Icons.reply, size: 16), label: Text(t('اقتراح رد|Suggest reply')), onPressed: phone == null || busy ? null : () => _do('reply')),
          ActionChip(avatar: const Icon(Icons.category, size: 16), label: Text(t('تصنيف واستخراج منتجات|Classify & extract')), onPressed: phone == null || busy ? null : () => _do('classify')),
          ActionChip(avatar: const Icon(Icons.request_quote, size: 16), label: Text(t('مسودة عرض سعر|Quote draft')), onPressed: phone == null || busy ? null : _quote),
          ActionChip(avatar: const Icon(Icons.schedule_send, size: 16), label: Text(t('من يحتاج متابعة؟|Who needs follow-up?')), onPressed: busy ? null : () => _do('followup')),
        ]),
        if (busy) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
        if (out.isNotEmpty) Card(child: Padding(padding: const EdgeInsets.all(12), child: SelectableText(out, style: const TextStyle(height: 1.6)))),
        if (out.isNotEmpty && phone != null && out.contains('💻'))
          OutlinedButton.icon(
              icon: const Icon(Icons.send),
              label: Text(t('استخدم الرد المقترح (تعديل ثم إرسال)|Use suggested reply (edit then send)')),
              onPressed: () async {
                final i = out.indexOf('💻');
                final text = out.substring(i + 2).trim();
                await waCompose(context, phone: phone!, text: text, partyId: conv?['party_id'] as int?);
                _pick(phone!);
              }),
        Padding(padding: const EdgeInsets.all(8), child: Text(t('المساعد لا ينفذ أي عملية مالية: عند اكتشاف طلب شراء يُنشئ مسودة عرض سعر فقط بعد موافقتك، ولا يُحفظ شيء محاسبيًا قبل تأكيدك.|The assistant never executes financial actions: a detected purchase becomes a draft quotation only after you approve.'), style: TextStyle(fontSize: 11, color: _gold.withOpacity(0.85)))),
      ]),
    );
  }
}

// ───────────────────────── الإشعارات ─────────────────────────
class WaAlertsScreen extends StatelessWidget {
  const WaAlertsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('إشعارات واتساب|WhatsApp alerts'))),
      body: FutureBuilder<List<Alert>>(
          future: Notify.compute(),
          builder: (c, s) {
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final l = s.data!.where((a) => a.text.contains('واتساب') || a.text.contains('WhatsApp')).toList();
            if (l.isEmpty) return Center(child: Text(t('لا إشعارات ✓|No alerts ✓')));
            return ListView(children: [for (final a in l) ListTile(leading: Icon(a.level == 2 ? Icons.error : Icons.notifications_active, color: a.level == 2 ? Colors.redAccent : _gold), title: Text(a.text))]);
          }),
    );
  }
}

// ───────────────────────── التقارير ─────────────────────────
class WaReportsScreen extends StatelessWidget {
  const WaReportsScreen({super.key});

  Future<List<Widget>> _build(BuildContext c) async {
    final d = DB.db;
    final w = <Widget>[];
    final since = DateTime.now().subtract(const Duration(days: 13)).toString().substring(0, 10);
    final days = await d.rawQuery("SELECT substr(at,1,10) d, SUM(CASE WHEN direction='out' THEN 1 ELSE 0 END) o, SUM(CASE WHEN direction='in' THEN 1 ELSE 0 END) i FROM wa_msgs WHERE at>=? GROUP BY d ORDER BY d", [since]);
    w.add(section(c, t('الرسائل اليومية (آخر 14 يومًا: صادرة / واردة)|Daily messages (14 days: out / in)')));
    w.add(days.isEmpty ? Text(t('لا بيانات بعد|No data yet')) : Card(child: Padding(padding: const EdgeInsets.all(12), child: Bars([for (final r in days) '${r['d']}'.substring(8)], [for (final r in days) nz(r['o'])], [for (final r in days) nz(r['i'])]))));
    final months = await d.rawQuery("SELECT substr(at,1,7) m, COUNT(*) n FROM wa_msgs GROUP BY m ORDER BY m DESC LIMIT 6");
    w.add(section(c, t('الرسائل الشهرية|Monthly messages')));
    for (final r in months) {
      w.add(ListTile(dense: true, title: Text('${r['m']}'), trailing: Text('${r['n']}')));
    }
    final top = await d.rawQuery("SELECT IFNULL(p.name, m.phone) n, COUNT(*) c FROM wa_msgs m LEFT JOIN parties p ON p.id=m.party_id GROUP BY m.phone ORDER BY c DESC LIMIT 10");
    w.add(section(c, t('العملاء الأكثر تواصلًا|Most contacted')));
    for (final r in top) {
      w.add(ListTile(dense: true, title: Text('${r['n']}'), trailing: Text('${r['c']}')));
    }
    final camps = await d.rawQuery("SELECT c.name, (SELECT COUNT(*) FROM wa_rcpt WHERE campaign_id=c.id) n, (SELECT COUNT(*) FROM wa_rcpt WHERE campaign_id=c.id AND status IN ('sent','opened')) ok FROM wa_campaigns c ORDER BY c.id DESC LIMIT 10");
    w.add(section(c, t('نتائج الحملات|Campaign results')));
    for (final r in camps) {
      w.add(ListTile(dense: true, title: Text('${r['name']}'), trailing: Text('${r['ok']} / ${r['n']}  (${nz(r['n']) == 0 ? 0 : (nz(r['ok']) * 100 / nz(r['n'])).round()}%)')));
    }
    final ins = await d.rawQuery("SELECT body FROM wa_msgs WHERE direction='in' AND at>=?", [DateTime.now().subtract(const Duration(days: 90)).toString().substring(0, 19)]);
    var inq = 0, buy = 0;
    for (final r in ins) {
      final i = WaAi.intent('${r['body'] ?? ''}');
      if (i == 'price' || i == 'availability') inq++;
      if (i == 'purchase') buy++;
    }
    w.add(section(c, t('الاستفسارات وطلبات الشراء (آخر 90 يومًا، تصنيف آلي)|Inquiries & purchase requests (90 days, auto-classified)')));
    w.add(ListTile(dense: true, title: Text(t('استفسارات سعر/توفر|Price/availability inquiries')), trailing: Text('$inq')));
    w.add(ListTile(dense: true, title: Text(t('طلبات شراء محتملة|Possible purchase requests')), trailing: Text('$buy')));
    final conv = await d.rawQuery("SELECT COUNT(*) n, IFNULL(SUM(i.total*i.rate),0) s FROM wa_links l JOIN invoices i ON i.id=l.invoice_id WHERE i.status='posted'");
    w.add(section(c, t('التحويل إلى مبيعات (موثّق يدويًا فقط)|Conversion to sales (manually documented only)')));
    w.add(ListTile(dense: true, title: Text(t('مبيعات مرتبطة بمحادثات|Sales linked to chats')), trailing: Text('${conv.first['n']} · ${fmt(nz(conv.first['s']))} ${Cur.base}')));
    return w;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('تقارير واتساب|WhatsApp reports'))),
      body: FutureBuilder<List<Widget>>(future: _build(context), builder: (c, s) => s.hasError ? Center(child: Text(errMsg(s.error!))) : (s.hasData ? ListView(padding: const EdgeInsets.all(12), children: s.data!) : const Center(child: CircularProgressIndicator()))),
    );
  }
}

// ───────────────────────── الإعدادات ─────────────────────────
class WaSettingsScreen extends StatefulWidget {
  const WaSettingsScreen({super.key});
  @override
  State<WaSettingsScreen> createState() => _WaSettingsState();
}

class _WaSettingsState extends State<WaSettingsScreen> {
  Widget _sw(String k, String title, {bool def = true, String? sub}) => SwitchListTile(
      title: Text(title),
      subtitle: sub == null ? null : Text(sub, style: const TextStyle(fontSize: 11)),
      value: Cfg.on(k, def),
      onChanged: (v) async {
        await Cfg.set(k, v ? '1' : '0');
        appTick.value++;
        setState(() {});
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('إعدادات مركز واتساب|WhatsApp Center settings'))),
      body: ListView(children: [
        section(context, t('الاتصال|Connection')),
        _sw('wa_api_on', t('تفعيل Meta Cloud API|Enable Meta Cloud API')),
        _sw('wa_web_on', t('تفعيل واتساب ويب|Enable WhatsApp Web')),
        ListTile(leading: const Icon(Icons.cloud_sync), title: Text(t('إعداد الخادم واختبار الاتصال|Server setup & test')), onTap: () => waGo(context, const WaApiScreen())),
        section(context, t('الرسائل والتسويق|Messages & marketing')),
        _sw('wa_footer', t('إضافة سطر إلغاء الاشتراك للحملات|Add unsubscribe line to campaigns')),
        _sw('wa_receipt_prompt', t('اقتراح إرسال إيصال بعد كل سند قبض|Offer to send a receipt after each receipt voucher')),
        _sw('wa_notif', t('إشعارات واتساب|WhatsApp notifications')),
        section(context, t('الخصوصية|Privacy')),
        ListTile(
            leading: const Icon(Icons.auto_delete),
            title: Text(t('الاحتفاظ بالرسائل (أيام، 0 = للأبد)|Retention (days, 0 = forever)')),
            subtitle: Text(Cfg.get('wa_retention', '0')),
            onTap: () async {
              final r = await formDialog(context, t('مدة الاحتفاظ|Retention'), [FD('d', t('الأيام|Days'), type: 'num', init: Cfg.get('wa_retention', '0'))]);
              if (r == null) return;
              await Cfg.set('wa_retention', '${dn(r['d']!).toInt()}');
              final n = await WaApi.purgeOld();
              if (mounted) {
                toast(context, t('حُذفت $n رسالة قديمة|Deleted $n old messages'));
                setState(() {});
              }
            }),
        ListTile(
            leading: const Icon(Icons.delete_forever, color: Colors.redAccent),
            title: Text(t('حذف كل بيانات واتساب من الجهاز|Delete all WhatsApp data from this device'), style: const TextStyle(color: Colors.redAccent)),
            onTap: () async {
              if (!await ask(context, t('سيُحذف كل ما في مركز واتساب (محادثات، رسائل، حملات). لا يمس بيانات المحاسبة. متابعة؟|All WhatsApp Center data will be deleted (chats, messages, campaigns). Accounting is untouched. Continue?')) || !mounted) return;
              await WaApi.wipe();
              if (mounted) toast(context, t('تم الحذف|Deleted'));
            }),
        section(context, t('الذكاء الاصطناعي|AI')),
        _sw('wa_ai_online', t('السماح بذكاء خارجي (مقتطف المحادثة يُرسَل للخدمة)|Allow external AI (excerpt is sent)'), def: false),
        section(context, t('المظهر|Appearance')),
        _sw('wa_brand', t('هوية مركز واتساب (أسود/بنفسجي/ذهبي)|WhatsApp Center look (black/purple/gold)'), sub: t('أوقفه لاستخدام ثيم التطبيق العادي|Turn off to use the normal app theme')),
        const SizedBox(height: 16),
        Center(child: Text('ASM Arabic Accountant · Developed by: عصام ماجد رشاد حمود المليكي\nAll Rights Reserved.', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: _gold.withOpacity(0.8)))),
        const SizedBox(height: 20),
      ]),
    );
  }
}
