// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'ai_chat.dart';
import 'ai_fab.dart';
import 'ai_voice.dart';
import 'analytics.dart';
import 'db.dart';
import 'engine.dart';
import 'modules.dart';
import 'screens_extra.dart';
import 'crypto_box.dart';
import 'google_sync.dart';
import 'screens_google.dart';
import 'screens_religion.dart';
import 'screens_trade.dart';
import 'ui_kit.dart';

// ───────────────────────── جدول تقرير ─────────────────────────
class RptBody extends StatelessWidget {
  final Rpt r;
  final GlobalKey? boundaryKey;
  const RptBody(this.r, {super.key, this.boundaryKey});
  @override
  Widget build(BuildContext context) {
    final tb = r.table;
    if (tb.isEmpty) return Center(child: Text(t('لا توجد بيانات في هذه الفترة|No data for this period')));
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: RepaintBoundary(
            key: boundaryKey,
            child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(8),
                child: Theme(
                    data: ThemeData.light(useMaterial3: true),
                    child: DataTable(
          columnSpacing: 18,
          headingRowHeight: 40,
          dataRowMinHeight: 34,
          dataRowMaxHeight: 44,
          columns: [for (final c in r.cols) DataColumn(label: Text(c, style: const TextStyle(fontWeight: FontWeight.bold)))],
          rows: [for (final row in tb) DataRow(cells: [for (final c in row) DataCell(Text(c))])],
        )))),
      ),
    );
  }
}

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('مركز التقارير|Reports center'))),
      body: ListView(children: [
        for (final r in Rep.catalog) ListTile(leading: const Icon(Icons.assessment), title: Text(t(r[1])), trailing: const Icon(Icons.chevron_left), onTap: () => go(context, ReportView(r[0], t(r[1])))),
      ]),
    );
  }
}

class ReportView extends StatefulWidget {
  final String id, title;
  const ReportView(this.id, this.title, {super.key});
  @override
  State<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends State<ReportView> {
  final from = TextEditingController(text: '${today().substring(0, 8)}01'), to = TextEditingController(text: today());
  Future<Rpt>? fut;
  Rpt? last;
  final boundary = GlobalKey();

  Future<Uint8List> _pdf() async {
    final b = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2.5);
    final w = img.width, h = img.height;
    final pageH = (w * 1.38).floor();
    final doc = pw.Document();
    for (var y = 0; y < h; y += pageH) {
      final ch = y + pageH > h ? h - y : pageH;
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      canvas.drawImageRect(img, Rect.fromLTWH(0, y.toDouble(), w.toDouble(), ch.toDouble()), Rect.fromLTWH(0, 0, w.toDouble(), ch.toDouble()), Paint());
      final part = await rec.endRecording().toImage(w, ch);
      final bd = await part.toByteData(format: ui.ImageByteFormat.png);
      final im = pw.MemoryImage(bd!.buffer.asUint8List());
      doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(16), build: (_) => pw.Align(alignment: pw.Alignment.topCenter, child: pw.Image(im, fit: pw.BoxFit.fitWidth))));
    }
    return doc.save();
  }

  @override
  void initState() {
    super.initState();
    _go();
  }

  void _go() => setState(() => fut = Rep.run(widget.id, from.text, to.text).then((v) {
        last = v;
        return v;
      }));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: [
        IconButton(icon: const Icon(Icons.ios_share), tooltip: 'CSV', onPressed: () async {
          if (last != null) await shareFile(await writeTemp('${widget.id}.csv', last!.csv()));
        }),
        IconButton(icon: const Icon(Icons.picture_as_pdf), tooltip: 'PDF', onPressed: () => run(context, () async {
          if (last == null || last!.rows.isEmpty) throw Exception(t('لا بيانات للتصدير|Nothing to export'));
          await Printing.sharePdf(bytes: await _pdf(), filename: '${widget.id}.pdf');
        })),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(8), child: Row(children: [
          Expanded(child: dateFld(context, from, t('من|From'), onPick: _go)),
          const SizedBox(width: 8),
          Expanded(child: dateFld(context, to, t('إلى|To'), onPick: _go)),
        ])),
        Expanded(child: FutureBuilder<Rpt>(future: fut, builder: (_, s) => s.hasError ? Center(child: Text(errMsg(s.error!))) : (s.hasData ? RptBody(s.data!, boundaryKey: boundary) : const Center(child: CircularProgressIndicator())))),
      ]),
    );
  }
}

// ───────────────────────── ASM AI ─────────────────────────
class AiScreen extends StatefulWidget {
  final String? initial;
  final bool sheet; // نافذة مصغّرة من الزر العائم
  const AiScreen({super.key, this.initial, this.sheet = false});
  @override
  State<AiScreen> createState() => _AiState();
}

class _AiState extends State<AiScreen> {
  final input = TextEditingController();
  final scroll = ScrollController();
  bool busy = false;
  List<AiMsg> get msgs => AiChat.msgs;

  @override
  void initState() {
    super.initState();
    AiVoice.state.addListener(_vs);
    WidgetsBinding.instance.addPostFrameCallback((_) => aiOpen.value = true);
    AiChat.load().then((_) {
      if (mounted) setState(() {});
      if (widget.initial != null) _send(widget.initial!);
    });
  }

  @override
  void dispose() {
    AiVoice.state.removeListener(_vs);
    WidgetsBinding.instance.addPostFrameCallback((_) => aiOpen.value = false);
    AiVoice.stopListening();
    AiVoice.stopSpeaking();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _vs() {
    if (mounted) setState(() {});
  }

  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });

  Future<void> _send(String q, {bool byVoice = false}) async {
    if (q.trim().isEmpty) return;
    setState(() {
      busy = true;
    });
    await AiChat.add(AiMsg(true, q));
    input.clear();
    String? reply;
    try {
      final r = await AiEngine.ask(q);
      reply = r.text;
      await AiChat.add(AiMsg(false, r.text, action: r.action));
      if (r.nav != null) await _nav(r.nav!);
    } catch (e) {
      reply = errMsg(e);
      await AiChat.add(AiMsg(false, reply));
    }
    if (mounted) setState(() => busy = false);
    _down();
    // قراءة الرد صوتيًا إذا سُئل بالصوت أو فُعّلت القراءة، ثم متابعة الاستماع في وضع المحادثة المستمرة
    if (mounted && (byVoice || Cfg.on('voice_speak', false))) {
      await AiVoice.speak(reply);
      if (mounted && byVoice && Cfg.on('voice_continuous', false)) await _mic();
    }
  }

  Future<void> _mic() async {
    if (AiVoice.state.value == VoiceState.listening) {
      await AiVoice.stopListening();
      return;
    }
    final ok = await AiVoice.listen((text, done) {
      if (!mounted) return;
      input.text = text;
      if (done && text.trim().isNotEmpty) {
        if (Cfg.on('voice_autosend', true)) {
          _send(text, byVoice: true);
        }
      }
    });
    if (!ok && mounted) toast(context, t('التعرف على الصوت غير متاح أو لم تمنح إذن الميكروفون.|Speech recognition unavailable or microphone permission denied.'), err: true);
  }

  Future<void> _voiceSettings() async {
    final voices = await AiVoice.voices();
    if (!mounted) return;
    await showModalBottomSheet(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, set) => SafeArea(
                    child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
                  SwitchListTile(title: Text(t('قراءة الردود صوتيًا دائمًا|Always read replies aloud')), value: Cfg.on('voice_speak', false), onChanged: (v) async { await Cfg.set('voice_speak', v ? '1' : '0'); set(() {}); }),
                  SwitchListTile(title: Text(t('إرسال تلقائي بعد انتهاء الكلام|Auto-send after speech')), value: Cfg.on('voice_autosend', true), onChanged: (v) async { await Cfg.set('voice_autosend', v ? '1' : '0'); set(() {}); }),
                  SwitchListTile(title: Text(t('محادثة صوتية مستمرة|Continuous voice chat')), value: Cfg.on('voice_continuous', false), onChanged: (v) async { await Cfg.set('voice_continuous', v ? '1' : '0'); set(() {}); }),
                  SwitchListTile(title: Text(t('تفضيل التعرف دون إنترنت (يلزم حزمة عربية على الجهاز)|Prefer on-device recognition (needs Arabic pack)')), value: Cfg.on('voice_ondevice', false), onChanged: (v) async { await Cfg.set('voice_ondevice', v ? '1' : '0'); set(() {}); }),
                  ListTile(title: Text(t('سرعة القراءة|Speech rate')), subtitle: Slider(min: 0.2, max: 1.0, value: Cfg.num('tts_rate', 0.5).clamp(0.2, 1.0).toDouble(), onChanged: (v) async { await Cfg.set('tts_rate', v.toStringAsFixed(2)); set(() {}); })),
                  ListTile(title: Text(t('مستوى الصوت|Volume')), subtitle: Slider(min: 0.1, max: 1.0, value: Cfg.num('tts_volume', 1.0).clamp(0.1, 1.0).toDouble(), onChanged: (v) async { await Cfg.set('tts_volume', v.toStringAsFixed(2)); set(() {}); })),
                  if (voices.isNotEmpty)
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('الصوت|Voice'), Cfg.get('tts_voice'), [['', t('الافتراضي|Default')], for (final v in voices) [v['name'] ?? '', v['name'] ?? '']], (v) async { await Cfg.set('tts_voice', v ?? ''); set(() {}); }))
                  else
                    ListTile(title: Text(t('لا أصوات عربية مثبّتة على الجهاز؛ ثبّت صوتًا عربيًا من إعدادات النظام (تحويل النص إلى كلام).|No Arabic voices installed; install one in system text-to-speech settings.'))),
                  ListTile(leading: const Icon(Icons.play_arrow), title: Text(t('تجربة الصوت|Test voice')), onTap: () => AiVoice.speak(t('مرحبًا، أنا مساعد إيه إس إم. المبلغ 50000 ريال.|Hello, I am ASM assistant.'))),
                ]))));
  }

  Widget _stateChip() {
    final s = AiVoice.state.value;
    if (s == VoiceState.idle && !busy) return const SizedBox.shrink();
    final txt = busy ? t('يفكّر…|Thinking…') : s == VoiceState.listening ? t('يستمع…|Listening…') : s == VoiceState.speaking ? t('يتحدث…|Speaking…') : t('يفكّر…|Thinking…');
    return Padding(padding: const EdgeInsets.all(4), child: Chip(avatar: Icon(busy ? Icons.hourglass_top : s == VoiceState.listening ? Icons.mic : Icons.volume_up, size: 16), label: Text(txt)));
  }

  Future<void> _nav(String n) async {
    if (n.startsWith('mod:')) {
      final id = n.substring(4);
      final m = mods.where((e) => e.id == id && e.build != null).toList();
      if (m.isEmpty || !can(m.first.perm)) {
        await AiChat.add(AiMsg(false, t('لا تملك صلاحية لفتح هذه الشاشة أو الوحدة غير متاحة.|No permission or module unavailable.')));
        return;
      }
      if (mounted) await go(context, m.first.build!());
    } else if (n.startsWith('party:') || n.startsWith('stmt:')) {
      final id = int.tryParse(n.substring(6)) ?? 0;
      if (id > 0 && mounted) await go(context, n.startsWith('party:') ? PartyDetail(id) as Widget : StatementScreen(id));
    } else if (n == 'screen:religion') {
      if (mounted) await go(context, const ReligionScreen());
    } else if (n == 'screen:tasbih') {
      if (mounted) await go(context, const TasbihScreen());
    } else if (n.startsWith('seed:')) {
      await Cfg.set('seed', n.substring(5));
      appTick.value++;
    } else if (n.startsWith('mode:')) {
      await Cfg.set('theme', n.substring(5));
      appTick.value++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final listening = AiVoice.state.value == VoiceState.listening;
    return Scaffold(
      appBar: AppBar(
          title: const Text('ASM AI'),
          automaticallyImplyLeading: !widget.sheet,
          actions: [
            if (AiVoice.state.value == VoiceState.speaking) IconButton(icon: const Icon(Icons.stop_circle), tooltip: t('إيقاف القراءة|Stop reading'), onPressed: AiVoice.stopSpeaking),
            IconButton(icon: const Icon(Icons.tune), tooltip: t('إعدادات الصوت|Voice settings'), onPressed: _voiceSettings),
            IconButton(
                icon: const Icon(Icons.add_comment),
                tooltip: t('محادثة جديدة (تحذف السجل)|New chat (clears history)'),
                onPressed: () async {
                  if (msgs.isEmpty || await ask(context, t('حذف سجل المحادثة من هذا الجهاز؟|Delete chat history from this device?'))) {
                    await AiChat.clear();
                    if (mounted) setState(() {});
                  }
                }),
            if (widget.sheet)
              IconButton(icon: const Icon(Icons.open_in_full), tooltip: t('توسيع|Expand'), onPressed: () {
                Navigator.of(context).pop();
                openAiFull();
              }),
          ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(8), child: Text(t('المساعد يعمل محليًا دون إنترنت ولا يرسل بياناتك لأي جهة. أذكر مصدر كل رقم وفترته، وألتزم بصلاحياتك، ولا تُنفَّذ أي عملية مالية قبل المعاينة وتأكيدك الصريح.|Works locally offline and sends nothing out. Every figure cites its source and period, respects your permissions, and no financial action runs without preview and your explicit confirmation.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
        Expanded(
            child: ListView(controller: scroll, padding: const EdgeInsets.all(10), children: [
          if (msgs.isEmpty)
            Wrap(spacing: 8, children: [
              for (final s in [t('كيف كانت تجارتي اليوم؟|Today summary'), t('من أكثر عميل عليه دين؟|Top debtors'), t('ما أكثر منتج ربحًا؟|Most profitable product'), t('ما الأصناف التي ستنفد؟|What will run out?'), t('لماذا انخفض الربح؟ قارن بالشهر السابق|Compare with last month'), t('ابحث عن الأخطاء|Scan for errors'), t('ما هو ميزان المراجعة؟|What is a trial balance?'), t('ماذا تستطيع أن تفعل؟|What can you do?')])
                ActionChip(label: Text(s), onPressed: () => _send(s)),
            ]),
          for (final m in msgs)
            Align(
                alignment: m.me ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(10),
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.88),
                    decoration: BoxDecoration(color: m.me ? cs.primaryContainer : cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SelectableText(m.text),
                      if (!m.me) Align(alignment: AlignmentDirectional.centerEnd, child: InkWell(onTap: () => AiVoice.speak(m.text), child: const Padding(padding: EdgeInsets.all(2), child: Icon(Icons.volume_up, size: 16)))),
                      if (m.action != null) ...[
                        const Divider(),
                        for (final d in m.action!.details) Text(d),
                        const SizedBox(height: 8),
                        if (m.done) Text(t('✓ تم التنفيذ|✓ Done'), style: const TextStyle(color: Colors.green)) else Row(children: [
                          FilledButton(onPressed: () async {
                            final ok = await run(context, m.action!.run, ok: t('تم التنفيذ|Done'));
                            if (ok) setState(() => m.done = true);
                          }, child: Text(m.action!.title)),
                          const SizedBox(width: 8),
                          OutlinedButton(onPressed: () => setState(() => m.done = true), child: Text(t('إلغاء|Cancel'))),
                        ]),
                      ],
                    ]))),
          if (busy) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
        ])),
        _stateChip(),
        SafeArea(child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [
          IconButton(
              icon: Icon(listening ? Icons.mic : Icons.mic_none, color: listening ? Colors.red : null),
              tooltip: t('تحدّث|Speak'),
              onPressed: busy ? null : _mic),
          Expanded(child: TextField(controller: input, onSubmitted: _send, decoration: InputDecoration(hintText: t('اسأل أو اكتب أمرًا...|Ask or type a command...'), border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))), isDense: true))),
          IconButton(icon: const Icon(Icons.send), onPressed: () => _send(input.text)),
        ]))),
      ]),
    );
  }
}

// ───────────────────────── مركز واتساب ─────────────────────────
class WaScreen extends StatelessWidget {
  const WaScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(title: Text(t('مركز واتساب|WhatsApp center')), bottom: TabBar(tabs: [Tab(text: t('تذكير جماعي|Bulk reminders')), Tab(text: t('القوالب|Templates')), Tab(text: t('السجل|Log'))])),
        body: TabBarView(children: [
          Lst(
            title: '',
            embedded: true,
            header: Padding(padding: const EdgeInsets.all(8), child: Text(t('اضغط إرسال لفتح واتساب برسالة جاهزة لكل مدين. الإرسال النهائي بيدك.|Tap send to open WhatsApp with a ready message per debtor. You press send in WhatsApp.'), style: const TextStyle(fontSize: 12))),
            load: (q) => DB.db.rawQuery('SELECT p.id,p.name,p.phone,l.cur, SUM(l.fx) fx FROM parties p JOIN lines l ON l.party_id=p.id WHERE p.deleted=0 AND p.name LIKE ? GROUP BY p.id,l.cur HAVING fx>0.005 ORDER BY fx DESC', ['%$q%']),
            item: (c, r, rl) => ListTile(
              title: Text('${r['name']}'),
              subtitle: Text('${r['phone'] ?? t('بلا رقم|no phone')}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [Money(nz(r['fx']), cur: '${r['cur']}'), IconButton(icon: const Icon(Icons.send), onPressed: () async {
                final msg = Wa.fill(Wa.tpl('tpl_debt'), {'name': '${r['name']}', 'amount': fmt(nz(r['fx'])), 'cur': '${r['cur']}'});
                await run(c, () => Wa.send(partyId: r['id'] as int, phoneRaw: '${r['phone'] ?? ''}', body: msg, kind: 'debt'));
              })]),
            ),
          ),
          const _Templates(),
          Lst(
            title: '',
            embedded: true,
            load: (q) => DB.db.rawQuery('SELECT m.*, p.name pname FROM msgs m LEFT JOIN parties p ON p.id=m.party_id WHERE m.body LIKE ? OR p.name LIKE ? ORDER BY m.id DESC LIMIT 200', ['%$q%', '%$q%']),
            item: (c, r, rl) => ListTile(dense: true, title: Text('${r['pname'] ?? r['phone']} · ${r['kind']}'), subtitle: Text('${r['at']}\n${r['body']}', maxLines: 3, overflow: TextOverflow.ellipsis), trailing: statusChip('${r['status']}')),
          ),
        ]),
      ),
    );
  }
}

class _Templates extends StatefulWidget {
  const _Templates();
  @override
  State<_Templates> createState() => _TemplatesState();
}

class _TemplatesState extends State<_Templates> {
  @override
  Widget build(BuildContext context) {
    final names = {'tpl_debt': t('تذكير بدين|Debt reminder'), 'tpl_invoice': t('إرسال فاتورة|Invoice'), 'tpl_due': t('تذكير بقسط|Installment due'), 'tpl_paid': t('تأكيد استلام دفعة|Payment received')};
    return ListView(padding: const EdgeInsets.all(10), children: [
      Text(t('المتغيرات المتاحة: {name} {amount} {cur} {no} {total} {remaining} {due}|Variables: {name} {amount} {cur} {no} {total} {remaining} {due}'), style: const TextStyle(fontSize: 12)),
      for (final e in names.entries)
        Card(
            child: ListTile(
          title: Text(e.value),
          subtitle: Text(Wa.tpl(e.key)),
          trailing: const Icon(Icons.edit),
          onTap: () async {
            final r = await formDialog(context, e.value, [FD('v', t('نص الرسالة|Message'), type: 'area', init: Wa.tpl(e.key))]);
            if (r == null) return;
            await Cfg.set(e.key, r['v'] ?? '');
            setState(() {});
          },
        )),
    ]);
  }
}

// ───────────────────────── البحث الشامل ─────────────────────────
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchState();
}

class _SearchState extends State<SearchScreen> {
  List<Widget> out = [];
  Future<void> _go(String q) async {
    final toks = q.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (toks.isEmpty) return setState(() => out = []);
    final d = DB.db;
    String cond(String expr) => toks.map((_) => '($expr) LIKE ?').join(' AND ');
    List<String> args() => [for (final t0 in toks) '%$t0%'];
    final res = <Widget>[];
    final pa = await d.rawQuery("SELECT id,name,phone FROM parties WHERE deleted=0 AND ${cond("name||' '||IFNULL(phone,'')||' '||IFNULL(category,'')")} LIMIT 15", args());
    for (final r in pa) {
      res.add(ListTile(leading: const Icon(Icons.person), title: Text('${r['name']}'), subtitle: Text('${r['phone'] ?? ''}'), onTap: () => go(context, PartyDetail(r['id'] as int))));
    }
    final pr = await d.rawQuery("SELECT id,name,barcode FROM products WHERE deleted=0 AND ${cond("name||' '||IFNULL(sku,'')||' '||IFNULL(barcode,'')||' '||IFNULL(category,'')")} LIMIT 15", args());
    for (final r in pr) {
      res.add(ListTile(leading: const Icon(Icons.inventory_2), title: Text('${r['name']}'), subtitle: Text('${r['barcode'] ?? ''}'), onTap: () => go(context, ProductDetail(r['id'] as int))));
    }
    final iv = await d.rawQuery("SELECT i.id,i.no,i.type,i.date,i.total,i.cur,p.name pname FROM invoices i JOIN parties p ON p.id=i.party_id WHERE ${cond("i.no||' '||p.name||' '||i.total||' '||i.date||' '||IFNULL(i.note,'')")} ORDER BY i.id DESC LIMIT 15", args());
    for (final r in iv) {
      res.add(ListTile(leading: const Icon(Icons.receipt), title: Text('${typeName('${r['type']}')} ${r['no']} · ${r['pname']}'), subtitle: Text('${r['date']} · ${fmt(nz(r['total']))} ${r['cur']}'), onTap: () => go(context, InvoiceView(r['id'] as int))));
    }
    final en = await d.rawQuery("SELECT no,date,memo FROM entries WHERE ${cond("no||' '||IFNULL(memo,'')||' '||date")} ORDER BY id DESC LIMIT 10", args());
    for (final r in en) {
      res.add(ListTile(leading: const Icon(Icons.book), title: Text('${r['memo'] ?? ''}'), subtitle: Text('${r['no']} · ${r['date']}')));
    }
    final em = await d.rawQuery("SELECT name,job,phone FROM employees WHERE ${cond("name||' '||IFNULL(job,'')||' '||IFNULL(phone,'')")} LIMIT 10", args());
    for (final r in em) {
      res.add(ListTile(leading: const Icon(Icons.badge), title: Text('${r['name']}'), subtitle: Text('${r['job'] ?? ''}')));
    }
    if (mounted) setState(() => out = res);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: TextField(autofocus: true, onChanged: _go, decoration: InputDecoration(hintText: t('ابحث: اسم، رقم فاتورة، مبلغ، باركود...|Search: name, invoice no, amount, barcode...'), border: InputBorder.none))),
      body: out.isEmpty ? Center(child: Text(t('اكتب للبحث في العملاء والمنتجات والفواتير والقيود والموظفين|Type to search everything'))) : ListView(children: out),
    );
  }
}

// ───────────────────────── التنبيهات ─────────────────────────
class NotifScreen extends StatelessWidget {
  const NotifScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('التنبيهات|Notifications'))),
      body: FutureBuilder<List<Alert>>(
          future: Notify.compute(),
          builder: (c, s) {
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            if (s.data!.isEmpty) return Center(child: Text(t('لا توجد تنبيهات ✓|No alerts ✓')));
            return ListView(children: [for (final a in s.data!) ListTile(leading: Icon(a.level == 2 ? Icons.error : Icons.warning_amber, color: a.level == 2 ? Colors.red : Colors.orange), title: Text(a.text))]);
          }),
    );
  }
}

// ───────────────────────── سجل التدقيق ─────────────────────────
class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('سجل العمليات والتدقيق|Audit log'),
      load: (q) => DB.db.query('audit', where: 'action LIKE ? OR ref LIKE ? OR user LIKE ? OR detail LIKE ?', whereArgs: ['%$q%', '%$q%', '%$q%', '%$q%'], orderBy: 'id DESC', limit: 400),
      item: (c, r, rl) => ListTile(dense: true, title: Text('${r['action']} · ${r['ref']}'), subtitle: Text('${r['at']} · ${r['user']}\n${r['detail'] ?? ''}'), isThreeLine: true),
    );
  }
}

// ───────────────────────── النسخ الاحتياطي ─────────────────────────
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupState();
}

class _BackupState extends State<BackupScreen> {
  List<dynamic> files = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    files = await Backup.list();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('النسخ الاحتياطي والاستعادة|Backup & restore'))),
      body: ListView(padding: const EdgeInsets.all(10), children: [
        SwitchListTile(title: Text(t('نسخ تلقائي يومي عند الفتح|Daily auto backup')), value: Cfg.on('auto_backup', true), onChanged: (v) async {
          await Cfg.set('auto_backup', v ? '1' : '0');
          setState(() {});
        }),
        ListTile(
            title: Text(t('كلمة مرور تشفير النسخ|Backup encryption password')),
            subtitle: Text(Backup.pass.isEmpty ? t('بدون تشفير|Not encrypted') : t('مفعّلة (AES-256-GCM، محفوظة في Keystore) — احفظها جيدًا، لا يمكن استعادتها|Enabled (AES-256-GCM, kept in Keystore) — keep it safe')),
            trailing: const Icon(Icons.lock),
            onTap: Session.role != 'owner' ? null : () async {
              final r = await formDialog(context, t('كلمة المرور (اتركها فارغة لإيقاف التشفير)|Password (empty = off)'), [FD('p', t('كلمة المرور|Password'), type: 'pass', init: Backup.pass)]);
              if (r == null) return;
              await Vault.put('backup_pass', r['p'] ?? '');
              await Cfg.set('backup_pass', '');
              setState(() {});
            }),
        Padding(padding: const EdgeInsets.all(8), child: FilledButton.icon(icon: const Icon(Icons.backup), label: Text(t('إنشاء نسخة الآن|Create backup now')), onPressed: () async {
          await run(context, () async {
            final p = await Backup.create(pass: Backup.pass);
            final ok = await Backup.verify(p, pass: Backup.pass);
            if (!ok) throw Exception(t('فشل التحقق من النسخة|Backup verification failed'));
          }, ok: t('تم إنشاء النسخة والتحقق منها ✓|Backup created and verified ✓'));
          _load();
        })),
        section(context, t('تصدير البيانات CSV|Export data CSV')),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final e in [['parties', t('الأطراف|Parties')], ['products', t('المنتجات|Products')], ['invoices', t('الفواتير|Invoices')], ['inv_lines', t('بنود الفواتير|Invoice lines')], ['payments', t('السندات|Vouchers')], ['entries', t('القيود|Entries')], ['lines', t('بنود القيود|Entry lines')], ['moves', t('حركات المخزون|Stock moves')], ['accounts', t('الحسابات|Accounts')], ['employees', t('الموظفون|Employees')], ['assets', t('الأصول|Assets')], ['audit', t('سجل التدقيق|Audit')]])
            ActionChip(avatar: const Icon(Icons.table_view, size: 16), label: Text(e[1]), onPressed: () => run(context, () async => shareFile(await Backup.exportCsv(e[0])))),
        ]),
        const SizedBox(height: 8),
        Text(t('النسخ المحفوظة (اضغط للخيارات)|Saved backups (tap for options)'), style: Theme.of(context).textTheme.titleSmall),
        for (final f in files)
          ListTile(
            leading: Icon('${f.path}'.endsWith('.asmbak') ? Icons.enhanced_encryption : Icons.storage),
            title: Text('${f.path}'.split('/').last),
            subtitle: Text('${(f.lengthSync() / 1024).toStringAsFixed(0)} KB'),
            onTap: () => showModalBottomSheet(
                context: context,
                builder: (ctx) => SafeArea(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ListTile(leading: const Icon(Icons.share), title: Text(t('مشاركة / حفظ خارجي|Share / save externally')), onTap: () {
                        Navigator.pop(ctx);
                        shareFile(f.path);
                      }),
                      if (Session.role == 'owner')
                        ListTile(leading: const Icon(Icons.restore), title: Text(t('استعادة هذه النسخة|Restore this backup')), onTap: () async {
                          Navigator.pop(ctx);
                          var pass = '';
                          if ('${f.path}'.endsWith('.asmbak')) {
                            final r = await formDialog(context, t('كلمة مرور النسخة|Backup password'), [FD('p', t('كلمة المرور|Password'), type: 'pass', req: true)]);
                            if (r == null) return;
                            pass = r['p']!;
                          }
                          if (!context.mounted || !await ask(context, t('سيتم استبدال كل البيانات الحالية (مع أخذ نسخة أمان قبل ذلك). متابعة؟|All current data will be replaced (a safety backup is taken first). Continue?')) || !context.mounted) return;
                          await run(context, () async {
                            await Backup.restore(f.path, pass: pass);
                            appTick.value++;
                          }, ok: t('تمت الاستعادة|Restored'));
                          _load();
                        }),
                      ListTile(leading: const Icon(Icons.delete, color: Colors.red), title: Text(t('حذف النسخة|Delete'), style: const TextStyle(color: Colors.red)), onTap: () async {
                        Navigator.pop(ctx);
                        await f.delete();
                        _load();
                      }),
                    ]))),
          ),
        ListTile(leading: const Icon(Icons.cloud_upload), title: Text(t('نسخ Google Drive والمزامنة|Google Drive backup & sync')), subtitle: Text(GoogleSync.linked ? '${t('آخر رفع|Last upload')}: ${Cfg.get('g_last_sync').isEmpty ? t('لا يوجد|none') : Cfg.get('g_last_sync')}' : t('غير مربوط — اربط حسابك من شاشة Google|Not linked — link your account in the Google screen')), onTap: () => go(context, const GoogleScreen())),
      ]),
    );
  }
}

// ───────────────────────── المستخدمون والصلاحيات ─────────────────────────
class UsersScreen extends StatelessWidget {
  const UsersScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Future<void> edit(Rw? u) async {
      final r = await formDialog(context, u == null ? t('مستخدم جديد|New user') : t('تعديل مستخدم|Edit user'), [
        FD('name', t('الاسم|Name'), req: true, init: '${u?['name'] ?? ''}'),
        FD('pin', t('رمز PIN جديد (اتركه فارغًا لعدم التغيير)|New PIN (empty = keep)'), type: 'pass'),
        FD('role', t('الدور|Role'), type: 'drop', init: '${u?['role'] ?? 'cashier'}', opts: [
          ['owner', t('مالك (كل شيء)|Owner (everything)')],
          ['manager', t('مدير|Manager')],
          ['accountant', t('محاسب|Accountant')],
          ['sales', t('مبيعات|Sales')],
          ['cashier', t('كاشير (نقطة البيع فقط)|Cashier (POS only)')],
          ['warehouse', t('أمين مخزن|Warehouse')],
        ]),
      ]);
      if (r == null) return;
      final data = <String, Object?>{'name': r['name'], 'role': r['role']};
      if ((r['pin'] ?? '').isNotEmpty) data['pin'] = hashPin(r['pin']!);
      if (u == null) {
        data['pin'] ??= '';
        await DB.db.insert('users', data);
      } else {
        await DB.db.update('users', data, where: 'id=?', whereArgs: [u['id']]);
      }
      await DB.audit(DB.db, 'user', '${r['name']}', '${r['role']}');
    }

    return Lst(
      title: t('المستخدمون والصلاحيات|Users & roles'),
      search: false,
      onAdd: () => edit(null),
      load: (_) => DB.db.query('users', orderBy: 'id'),
      item: (c, r, rl) => ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person)),
        title: Text('${r['name']}'),
        subtitle: Text('${r['role']} · ${'${r['pin'] ?? ''}'.isEmpty ? t('بدون PIN|no PIN') : 'PIN ✓'}'),
        trailing: Switch(value: r['active'] == 1, onChanged: (v) async {
          if (r['id'] == Session.user?['id']) return;
          await DB.db.update('users', {'active': v ? 1 : 0}, where: 'id=?', whereArgs: [r['id']]);
          rl();
        }),
        onTap: () async {
          await edit(r);
          rl();
        },
      ),
    );
  }
}

// ───────────────────────── الإعدادات ─────────────────────────
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsState();
}

class _SettingsState extends State<SettingsScreen> {
  Future<void> _set(String k, String v) async {
    await Cfg.set(k, v);
    if (k == 'lang') lang = v;
    appTick.value++;
    if (mounted) setState(() {});
  }

  Widget _sw(String k, String title, {bool def = false}) => SwitchListTile(title: Text(title), value: Cfg.on(k, def), onChanged: (v) => _set(k, v ? '1' : '0'));

  @override
  Widget build(BuildContext context) {
    final owner = Session.role == 'owner';
    return Scaffold(
      appBar: AppBar(title: Text(t('الإعدادات|Settings'))),
      body: ListView(children: [
        section(context, t('المظهر|Appearance')),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('اللغة|Language'), Cfg.get('lang', 'ar'), [['ar', 'العربية'], ['en', 'English']], (v) => _set('lang', v ?? 'ar'))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('الوضع|Theme'), Cfg.get('theme', 'system'), [['system', t('تلقائي|System')], ['light', t('فاتح|Light')], ['dark', t('داكن|Dark')]], (v) => _set('theme', v ?? 'system'))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('الثيم (28 لونًا)|Theme (28 colors)'), Cfg.get('seed', '${0xFF6A1B9A}'), [
          ['${0xFF6A1B9A}', t('بنفسجي|Purple')], ['${0xFF1565C0}', t('أزرق|Blue')], ['${0xFF2E7D32}', t('أخضر|Green')], ['${0xFFC62828}', t('أحمر|Red')],
          ['${0xFFEF6C00}', t('برتقالي|Orange')], ['${0xFF00695C}', t('تركوازي|Teal')], ['${0xFFB8860B}', t('ذهبي|Gold')], ['${0xFF212121}', t('أسود|Black')],
          ['${0xFF607D8B}', t('رمادي|Grey')], ['${0xFFAD1457}', t('وردي|Pink')], ['${0xFF5D4037}', t('بني|Brown')], ['${0xFF283593}', t('نيلي|Indigo')],
          ['${0xFF00838F}', t('سماوي|Cyan')], ['${0xFF0D47A1}', t('أزرق ملكي|Navy')], ['${0xFF9E9D24}', t('ليموني|Lime')], ['${0xFFFF8F00}', t('عنبري|Amber')],
          ['${0xFF6A1B4D}', t('برقوقي|Plum')], ['${0xFF37474F}', t('رمادي فحمي|Slate')], ['${0xFFE91E63}', t('وردي فاقع|Rose')], ['${0xFF0288D1}', t('أزرق سماوي|Sky')],
          ['${0xFF047857}', t('زمردي|Emerald')], ['${0xFF9B1C31}', t('ياقوتي|Ruby')], ['${0xFF006D77}', t('محيطي|Ocean')], ['${0xFFF4511E}', t('غروب|Sunset')],
          ['${0xFF2BB673}', t('نعناعي|Mint')], ['${0xFF6F4E37}', t('قهوة|Coffee')], ['${0xFF7E57C2}', t('خزامي|Lavender')], ['${0xFF263238}', t('جرافيت|Graphite')],
        ], (v) => _set('seed', v ?? '${0xFF6A1B9A}'))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('حجم الخط|Font size'), Cfg.get('font', '1.0'), [['0.9', t('صغير|Small')], ['1.0', t('عادي|Normal')], ['1.15', t('كبير|Large')], ['1.3', t('كبير جدًا|Extra large')]], (v) => _set('font', v ?? '1.0'))),
        _sw('dense', t('واجهة مضغوطة|Compact UI')),
        _sw('sounds', t('أصوات النظام (نقر/تنبيه خطأ)|System sounds'), def: true),
        _sw('haptics', t('اهتزاز خفيف عند الإجراءات|Haptic feedback'), def: true),
        ListTile(leading: const Icon(Icons.volume_up), title: Text(t('تجربة أصوات النجاح والخطأ|Test success / error sounds')), onTap: () async {
          sfx(kind: 'ok');
          await Future<void>.delayed(const Duration(milliseconds: 700));
          sfx(kind: 'err');
        }),
        _sw('welcome_msg', t('رسالة الترحيب عند الدخول|Welcome message on start'), def: true),
        ListTile(title: Text(t('هدف المبيعات الشهري (يظهر في الرئيسية)|Monthly sales target')), subtitle: Text(Cfg.get('sales_target', '0')), trailing: const Icon(Icons.flag), onTap: () async {
          final r = await formDialog(context, t('هدف المبيعات الشهري|Monthly sales target'), [FD('v', t('المبلغ بالعملة الأساسية (0 = بدون)|Amount (0 = none)'), type: 'num', init: Cfg.get('sales_target', '0'))]);
          if (r != null) _set('sales_target', '${dn(r['v']!)}');
        }),
        _sw('amoled', t('أسود AMOLED في الوضع الداكن|AMOLED black in dark mode')),
        _sw('reduce_motion', t('تقليل الحركة / وضع الأجهزة الضعيفة|Reduce motion / low-end mode')),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('استدارة البطاقات|Card corners'), Cfg.get('radius', '12'), [['4', t('حادة|Sharp')], ['12', t('عادية|Normal')], ['22', t('مستديرة|Round')]], (v) => _set('radius', v ?? '12'))),
        section(context, t('الفواتير والولاء|Invoices & loyalty')),
        ListTile(title: Text(t('نص أسفل الفاتورة|Invoice footer')), subtitle: Text(Cfg.get('inv_footer').isEmpty ? '—' : Cfg.get('inv_footer')), trailing: const Icon(Icons.edit), onTap: () async {
          final r = await formDialog(context, t('نص أسفل الفاتورة|Invoice footer'), [FD('v', t('النص|Text'), type: 'area', init: Cfg.get('inv_footer'))]);
          if (r != null) _set('inv_footer', r['v'] ?? '');
        }),
        _sw('show_tax_no', t('إظهار الرقم الضريبي في الفاتورة|Show tax number on invoice')),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('ورق الطباعة|Print paper'), Cfg.get('paper', 'a4'), [['a4', 'A4'], ['roll80', t('إيصال حراري 80mm|Thermal 80mm')], ['roll57', t('إيصال حراري 57mm|Thermal 57mm')]], (v) => _set('paper', v ?? 'a4'))),
        ListTile(title: Text(t('الولاء: كل كم من المبيعات = نقطة (0 = معطل)|Loyalty: spend per point (0 = off)')), subtitle: Text(Cfg.get('loyalty_per', '0')), trailing: const Icon(Icons.edit), onTap: () async {
          final r = await formDialog(context, t('إنفاق لكل نقطة|Spend per point'), [FD('v', t('المبلغ بالعملة الأساسية|Amount (base)'), type: 'num', init: Cfg.get('loyalty_per', '0'))]);
          if (r != null) _set('loyalty_per', '${dn(r['v']!)}');
        }),
        ListTile(title: Text(t('قيمة النقطة عند الاستبدال|Value of one point')), subtitle: Text(Cfg.get('loyalty_value', '0')), trailing: const Icon(Icons.edit), onTap: () async {
          final r = await formDialog(context, t('قيمة النقطة|Point value'), [FD('v', t('بالعملة الأساسية|Base currency'), type: 'num', init: Cfg.get('loyalty_value', '0'))]);
          if (r != null) _set('loyalty_value', '${dn(r['v']!)}');
        }),
        section(context, t('المحاسبة والمبيعات|Accounting & sales')),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('الخانات العشرية|Decimals'), Cfg.get('decimals', '2'), [['0', '0'], ['1', '1'], ['2', '2'], ['3', '3']], (v) => _set('decimals', v ?? '2'))),
        ListTile(title: Text(t('نسبة الضريبة الافتراضية %|Default VAT %')), subtitle: Text(Cfg.get('tax_pct', '0')), trailing: const Icon(Icons.edit), onTap: () async {
          final r = await formDialog(context, t('نسبة الضريبة|VAT'), [FD('v', '%', type: 'num', init: Cfg.get('tax_pct', '0'))]);
          if (r != null) _set('tax_pct', '${dn(r['v']!)}');
        }),
        _sw('neg_stock', t('السماح بالبيع بمخزون سالب|Allow negative stock')),
        _sw('block_credit', t('منع البيع عند تجاوز الحد الائتماني|Block sales over credit limit')),
        _sw('pos_shift', t('إلزام فتح وردية في نقطة البيع|Require shift in POS')),
        section(context, t('الذكاء الاصطناعي|AI')),
        ListTile(leading: const Icon(Icons.shield_outlined), title: Text(t('ASM AI يعمل محليًا بدون إنترنت افتراضيًا. لا تُرسَل أي بيانات مالية لأي جهة خارجية إلا بموافقتك الصريحة أدناه.|ASM AI works locally offline by default. No financial data is sent to any external party without your explicit consent below.'))),
        SwitchListTile(
            title: Text(t('السماح بذكاء خارجي (اختياري)|Allow external AI (optional)')),
            subtitle: Text(t('يُرسَل نص سؤالك فقط (وملخص الأرقام إن فعّلته) إلى العنوان الذي تحدده أنت عبر HTTPS|Only your question text (plus figures summary if enabled) is sent to the HTTPS endpoint you set')),
            value: Cfg.on('ai_online', false) && Cfg.on('ai_consent', false),
            onChanged: (v) async {
              if (v) {
                if (Cfg.get('ai_url').isEmpty) {
                  toast(context, t('حدّد أولًا عنوان الخدمة (https) من الأسفل|Set the HTTPS endpoint below first'), err: true);
                  return;
                }
                final ok = await ask(context, t('سيُرسَل نص أسئلتك إلى الخدمة الخارجية التي حددتها (${Cfg.get('ai_url')}) وقد تخزّنه وفق سياستها. لن تُرسَل أسماء العملاء ولا كشوف الحسابات. لا يُنفَّذ أي شيء تلقائيًا من ردودها. هل توافق؟|Your question text will be sent to the external service you set (${Cfg.get('ai_url')}), which may store it under its own policy. Customer names and statements are never sent. Nothing is executed automatically from its replies. Do you agree?'));
                if (!ok) return;
                await Cfg.set('ai_consent', '1');
                await Cfg.set('ai_online', '1');
                await DB.audit(DB.db, 'ai_consent', 'external_ai', 'on');
              } else {
                await Cfg.set('ai_consent', '0');
                await Cfg.set('ai_online', '0');
                await Cfg.set('ai_share_ctx', '0');
                await DB.audit(DB.db, 'ai_consent', 'external_ai', 'off');
              }
              if (mounted) setState(() {});
            }),
        if (Cfg.on('ai_online', false) && Cfg.on('ai_consent', false))
          _sw('ai_share_ctx', t('إرسال ملخص أرقام مجمّع (دون أسماء) مع السؤال — للمالك/المحاسب فقط|Share aggregated figures with the question (owner/accountant only)')),
        ListTile(title: Text(t('عنوان ذكاء مخصص (متوافق مع OpenAI) — اختياري|Custom OpenAI-compatible URL (optional)')), subtitle: Text(Cfg.get('ai_url').isEmpty ? t('غير محدد — لا اتصال خارجي|Not set — no external connection') : Cfg.get('ai_url')), trailing: const Icon(Icons.edit), onTap: () async {
          final r = await formDialog(context, t('إعداد الذكاء الخارجي|External AI setup'), [
            FD('url', t('العنوان https://…/v1/chat/completions أو فارغ|HTTPS endpoint or empty'), init: Cfg.get('ai_url')),
            FD('key', t('المفتاح (اختياري، يُحفظ على الجهاز)|Key (optional, stored on device)'), init: Cfg.get('ai_key')),
            FD('model', t('النموذج|Model'), init: Cfg.get('ai_model', 'gpt-4o-mini')),
          ]);
          if (r == null) return;
          final u = (r['url'] ?? '').trim();
          if (u.isNotEmpty && !u.startsWith('https://')) {
            if (mounted) toast(context, t('يُقبل عنوان https فقط|Only https endpoints are accepted'), err: true);
            return;
          }
          await Cfg.set('ai_url', u);
          if (u.isEmpty) {
            await Cfg.set('ai_online', '0');
            await Cfg.set('ai_consent', '0');
          }
          await Cfg.set('ai_key', r['key'] ?? '');
          await Cfg.set('ai_model', (r['model'] ?? '').isEmpty ? 'gpt-4o-mini' : r['model']!);
          if (mounted) setState(() {});
        }),
        section(context, t('الأمان|Security')),
        SwitchListTile(title: Text(t('إخفاء الأرصدة|Hide balances')), value: hideBal.value, onChanged: (v) async {
          hideBal.value = v;
          await Cfg.set('hide_bal', v ? '1' : '0');
          setState(() {});
        }),
        _sw('autolock', t('قفل تلقائي بعد الخروج من التطبيق|Auto-lock after leaving app'), def: true),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: drop(t('مهلة القفل|Lock delay'), Cfg.get('lock_secs', '30'), [['0', t('فورًا|Immediately')], ['30', t('30 ثانية|30 s')], ['120', t('دقيقتان|2 min')], ['600', t('10 دقائق|10 min')]], (v) => _set('lock_secs', v ?? '30'))),
        ListTile(
            leading: const Icon(Icons.pin),
            title: Text(t('تغيير رمز PIN الخاص بي|Change my PIN')),
            onTap: () async {
              final r = await formDialog(context, t('رمز PIN جديد (فارغ = بلا PIN)|New PIN (empty = none)'), [FD('p', 'PIN', type: 'pass')]);
              if (r == null) return;
              await DB.db.update('users', {'pin': hashPin(r['p'] ?? '')}, where: 'id=?', whereArgs: [Session.user!['id']]);
              Session.user = (await DB.db.query('users', where: 'id=?', whereArgs: [Session.user!['id']])).first;
              if (mounted) toast(context, t('تم|Done'));
            }),
        if (owner) ListTile(leading: const Icon(Icons.group), title: Text(t('المستخدمون والصلاحيات|Users & roles')), onTap: () => go(context, const UsersScreen())),
        section(context, t('أقسام التطبيق|App')),
        ListTile(leading: const Icon(Icons.apps), title: Text(t('مدير الوحدات|Modules manager')), onTap: () => go(context, const ModulesScreen())),
        ListTile(leading: const Icon(Icons.cloud_sync), title: Text(t('حساب Google ونسخ Drive|Google & Drive backup')), subtitle: Text(GoogleSync.linked ? Cfg.get('g_email') : t('غير مربوط|Not linked')), onTap: () async {
          await go(context, const GoogleScreen());
          if (mounted) setState(() {});
        }),
        ListTile(leading: const Icon(Icons.backup), title: Text(t('النسخ الاحتياطي|Backup')), onTap: () => go(context, const BackupScreen())),
        ListTile(leading: const Icon(Icons.history), title: Text(t('سجل التدقيق|Audit log')), onTap: () => go(context, const AuditScreen())),
        ListTile(leading: const Icon(Icons.health_and_safety), title: Text(t('طبيب النظام|System doctor')), onTap: () => go(context, const DoctorScreen())),
        ListTile(leading: const Icon(Icons.delete_sweep), title: Text(t('سلة المحذوفات|Trash')), onTap: () => go(context, const TrashScreen())),
        section(context, t('قسم الديانة|Religion')),
        ListTile(leading: const Icon(Icons.menu_book), title: Text(t('قسم الديانة: القرآن، الأذكار، المسبحة|Religion: Quran, adhkar, tasbih')), onTap: () => go(context, const ReligionScreen())),
        _sw('game_on', t('تفعيل لعبة التسلية|Enable fun game'), def: true),
        if (Cfg.on('game_on', true)) ListTile(leading: const Icon(Icons.sports_esports), title: Text(t('لعبة التسلية (تعمل دون إنترنت ومنفصلة عن المحاسبة)|Fun game (offline, separate from accounting)')), onTap: () => go(context, const GameScreen())),
        ListTile(leading: const Icon(Icons.info_outline), title: Text(t('حول التطبيق وحقوق الملكية|About & copyright')), subtitle: Text('$kVersion · ${Cfg.get('company')} · ${t('العملة الأساسية|Base')}: ${Cur.base}'), onTap: () => go(context, const AboutScreen())),
      ]),
    );
  }
}

// ───────────────────────── مدير الوحدات ─────────────────────────
class ModulesScreen extends StatefulWidget {
  const ModulesScreen({super.key});
  @override
  State<ModulesScreen> createState() => _ModulesState();
}

class _ModulesState extends State<ModulesScreen> {
  @override
  Widget build(BuildContext context) {
    final ready = mods.where((m) => m.build != null).toList();
    final no = mods.where((m) => m.build == null).toList();
    return Scaffold(
      appBar: AppBar(title: Text(t('مدير الوحدات|Modules manager'))),
      body: ListView(children: [
        section(context, t('الوحدات المتاحة (شغّل/أوقف / ثبّت في الرئيسية)|Available modules')),
        for (final m in ready)
          ListTile(
            leading: Icon(m.icon),
            title: Text(t(m.name)),
            subtitle: Row(children: [Text(modGroupName(m.group)), const SizedBox(width: 8), statusChip(Cfg.get('mod_${m.id}', '1') == '1' ? 'ready' : 'disabled', color: Cfg.get('mod_${m.id}', '1') == '1' ? Colors.green : Colors.grey)]),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: Icon(Cfg.get('pins').split(',').contains(m.id) ? Icons.push_pin : Icons.push_pin_outlined), onPressed: () async {
                final pins = Cfg.get('pins').split(',').where((e) => e.isNotEmpty).toList();
                if (pins.contains(m.id)) {
                  pins.remove(m.id);
                } else {
                  pins.add(m.id);
                }
                await Cfg.set('pins', pins.join(','));
                appTick.value++;
                setState(() {});
              }),
              Switch(value: Cfg.get('mod_${m.id}', '1') == '1', onChanged: (v) async {
                await Cfg.set('mod_${m.id}', v ? '1' : '0');
                appTick.value++;
                setState(() {});
              }),
            ]),
          ),
        section(context, t('غير متاحة في هذا الإصدار|Not available in this version')),
        for (final m in no) ListTile(leading: Icon(m.icon, color: Colors.grey), title: Text(t(m.name), style: const TextStyle(color: Colors.grey)), subtitle: Text(t(m.reason)), trailing: statusChip(m.id == 'sync' ? 'needs-config' : 'planned', color: m.id == 'sync' ? Colors.orange : Colors.grey)),
      ]),
    );
  }
}

// ───────────────────────── طبيب النظام ─────────────────────────
class DoctorScreen extends StatefulWidget {
  const DoctorScreen({super.key});
  @override
  State<DoctorScreen> createState() => _DoctorState();
}

class _DoctorState extends State<DoctorScreen> {
  Future<List<Finding>> fut = Doctor.scan();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('طبيب النظام|System doctor')), actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => fut = Doctor.scan()))]),
      body: FutureBuilder<List<Finding>>(
          future: fut,
          builder: (c, s) {
            if (s.hasError) return Center(child: Text(errMsg(s.error!)));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            return ListView(children: [
              for (final f in s.data!)
                ListTile(
                  leading: Icon(f.level == 0 ? Icons.check_circle : (f.level == 1 ? Icons.warning_amber : Icons.error), color: f.level == 0 ? Colors.green : (f.level == 1 ? Colors.orange : Colors.red)),
                  title: Text(f.title),
                  subtitle: Text(f.detail),
                  trailing: f.fix == null ? null : TextButton(onPressed: () async {
                    await f.fix!();
                    setState(() => fut = Doctor.scan());
                  }, child: Text(t('إصلاح آمن|Safe fix'))),
                ),
            ]);
          }),
    );
  }
}

// ───────────────────────── سلة المحذوفات ─────────────────────────
class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('سلة المحذوفات|Trash'),
      search: false,
      load: (_) async {
        final out = <Rw>[];
        for (final r in await DB.db.query('parties', where: 'deleted=1')) {
          out.add({'t': 'parties', 'id': r['id'], 'name': r['name'], 'kind': t('عميل/مورد|Party')});
        }
        for (final r in await DB.db.query('products', where: 'deleted=1')) {
          out.add({'t': 'products', 'id': r['id'], 'name': r['name'], 'kind': t('منتج|Product')});
        }
        for (final r in await DB.db.query('entities', where: 'deleted=1')) {
          out.add({'t': 'entities', 'id': r['id'], 'name': '${r['type']} #${r['id']}', 'kind': t('سجل|Record')});
        }
        return out;
      },
      item: (c, r, rl) => ListTile(
        title: Text('${r['name']}'),
        subtitle: Text('${r['kind']}'),
        trailing: TextButton(onPressed: () async {
          await DB.db.update('${r['t']}', {'deleted': 0}, where: 'id=?', whereArgs: [r['id']]);
          await DB.audit(DB.db, 'restore', '${r['name']}', '${r['t']}');
          rl();
        }, child: Text(t('استعادة|Restore'))),
      ),
    );
  }
}

/// يلتقط ويدجت مُحاط بـ RepaintBoundary إلى ملف PDF متعدد الصفحات (A4).
Future<Uint8List> captureToPdf(GlobalKey boundary) async {
  final b = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final img = await b.toImage(pixelRatio: 2.5);
  final w = img.width, h = img.height;
  final pageH = (w * 1.38).floor();
  final doc = pw.Document();
  for (var y = 0; y < h; y += pageH) {
    final ch = y + pageH > h ? h - y : pageH;
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    canvas.drawImageRect(img, Rect.fromLTWH(0, y.toDouble(), w.toDouble(), ch.toDouble()), Rect.fromLTWH(0, 0, w.toDouble(), ch.toDouble()), Paint());
    final part = await rec.endRecording().toImage(w, ch);
    final bd = await part.toByteData(format: ui.ImageByteFormat.png);
    final im = pw.MemoryImage(bd!.buffer.asUint8List());
    doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(16), build: (_) => pw.Align(alignment: pw.Alignment.topCenter, child: pw.Image(im, fit: pw.BoxFit.fitWidth))));
  }
  return doc.save();
}
