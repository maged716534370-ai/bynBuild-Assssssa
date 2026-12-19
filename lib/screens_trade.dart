// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'analytics.dart';
import 'db.dart';
import 'engine.dart';
import 'screens_fin.dart';
import 'screens_scan.dart';
import 'screens_wa.dart';
import 'wa_api.dart';
import 'ui_kit.dart';

Future<int> defaultWh() async {
  final r = await DB.db.query('warehouses', where: 'active=1', orderBy: 'id', limit: 1);
  return r.isEmpty ? 1 : r.first['id'] as int;
}

// ───────────────────────── العملاء والموردون ─────────────────────────
int lastPartyId = 0;

Future<bool> editParty(BuildContext c, Rw? p, String type) async {
  final cu = await opts("SELECT code, code||' - '||name FROM currencies WHERE active=1");
  if (!c.mounted) return false;
  final r = await formDialog(c, p == null ? t('إضافة|Add') : t('تعديل|Edit'), [
    FD('name', t('الاسم|Name'), req: true, init: '${p?['name'] ?? ''}'),
    FD('type', t('النوع|Type'), type: 'drop', init: '${p?['type'] ?? type}', opts: [['customer', t('عميل|Customer')], ['supplier', t('مورد|Supplier')], ['both', t('عميل ومورد|Both')]]),
    FD('phone', t('الهاتف / واتساب (مع رمز الدولة أفضل)|Phone / WhatsApp'), init: '${p?['phone'] ?? ''}'),
    FD('email', t('البريد|Email'), init: '${p?['email'] ?? ''}'),
    FD('address', t('العنوان|Address'), init: '${p?['address'] ?? ''}'),
    FD('category', t('التصنيف|Category'), init: '${p?['category'] ?? ''}'),
    FD('credit_limit', t('الحد الائتماني (بالأساسية، 0 = بلا حد)|Credit limit (base, 0 = none)'), type: 'num', init: sv(p?['credit_limit'])),
    FD('terms_days', t('مدة السداد بالأيام|Payment terms (days)'), type: 'num', init: sv(p?['terms_days'])),
    FD('tier', t('قائمة الأسعار|Price list'), type: 'drop', init: '${p?['tier'] ?? 'retail'}', opts: [['retail', t('تجزئة|Retail')], ['wholesale', t('جملة|Wholesale')]]),
    FD('disc', t('خصم خاص %|Special discount %'), type: 'num', init: sv(p?['disc'])),
    FD('rating', t('تقييم 0-5|Rating 0-5'), type: 'num', init: sv(p?['rating'])),
    FD('notes', t('ملاحظات|Notes'), type: 'area', init: '${p?['notes'] ?? ''}'),
    if (p == null) ...[
      FD('ob', t('رصيد افتتاحي (اختياري)|Opening balance (optional)'), type: 'num'),
      FD('obdir', t('اتجاه الرصيد|Direction'), type: 'drop', opts: [['us', t('لنا عليه|He owes us')], ['them', t('له علينا|We owe him')]]),
      FD('obcur', t('عملة الرصيد|Balance currency'), type: 'drop', opts: cu, init: Cur.base),
    ],
  ]);
  if (r == null || !c.mounted) return false;
  return run(c, () async {
    final data = {
      'name': r['name'], 'type': r['type'], 'phone': r['phone'], 'email': r['email'], 'address': r['address'], 'category': r['category'],
      'credit_limit': dn(r['credit_limit']!), 'terms_days': dn(r['terms_days']!).toInt(), 'tier': r['tier'], 'disc': dn(r['disc']!), 'rating': dn(r['rating']!).clamp(0, 5).toInt(), 'notes': r['notes'],
    };
    if (p == null) {
      final id = await DB.db.insert('parties', {...data, 'created_at': nowStr()});
      lastPartyId = id;
      final ob = dn(r['ob'] ?? '0');
      if (ob > 0) await Fin.openingBalance(partyId: id, amount: ob, cur: r['obcur']!, theyOweUs: r['obdir'] == 'us');
      await DB.audit(DB.db, 'add_party', '${r['name']}', '');
    } else {
      await DB.db.update('parties', data, where: 'id=?', whereArgs: [p['id']]);
      await DB.audit(DB.db, 'edit_party', '${r['name']}', '');
    }
  });
}

class PartiesScreen extends StatelessWidget {
  final String type;
  const PartiesScreen(this.type, {super.key});
  @override
  Widget build(BuildContext context) {
    final isC = type == 'customer';
    return Lst(
      title: isC ? t('العملاء|Customers') : t('الموردون|Suppliers'),
      actions: [IconButton(tooltip: t('استيراد من نص CSV|Import CSV text'), icon: const Icon(Icons.upload_file), onPressed: () => importDialog(context, 'parties', type))],
      load: (q) => DB.db.rawQuery("SELECT p.*, (SELECT IFNULL(SUM(debit-credit),0) FROM lines WHERE party_id=p.id) bal FROM parties p WHERE p.deleted=0 AND p.type IN (?,'both') AND (p.name LIKE ? OR p.phone LIKE ? OR p.category LIKE ?) ORDER BY p.name", [type, '%$q%', '%$q%', '%$q%']),
      onAdd: () async {
        lastPartyId = 0;
        final ok = await editParty(context, null, type);
        if (ok && lastPartyId > 0 && context.mounted) await go(context, PartyDetail(lastPartyId));
      },
      item: (c, r, rl) => ListTile(
        leading: CircleAvatar(child: Text('${r['name']}'.isEmpty ? '?' : '${r['name']}'.substring(0, 1))),
        title: Text('${r['name']}'),
        subtitle: Text('${r['phone'] ?? ''}${(r['category'] ?? '').toString().isEmpty ? '' : ' · ${r['category']}'}'),
        trailing: Money(nz(r['bal']), signed: true),
        onTap: () async {
          await go(c, PartyDetail(r['id'] as int));
          rl();
        },
      ),
    );
  }
}

class PartyDetail extends StatefulWidget {
  final int id;
  const PartyDetail(this.id, {super.key});
  @override
  State<PartyDetail> createState() => _PartyDetailState();
}

class _PartyDetailState extends State<PartyDetail> {
  Rw? p;
  List<Rw> bal = [];
  Map<String, double> st = {};
  double points = 0;

  Future<void> _debt(bool theyOweUs) async {
    final cu = await opts("SELECT code, code||' - '||name FROM currencies WHERE active=1");
    if (!mounted) return;
    final f = await formDialog(context, theyOweUs ? t('إضافة دين لك (يدين لك)|Add debt owed to you') : t('إضافة دين عليك (تدين له)|Add debt you owe'), [
      FD('a', t('المبلغ|Amount'), type: 'num', req: true),
      FD('c', t('العملة|Currency'), type: 'drop', opts: cu, init: Cur.base),
      FD('n', t('ملاحظة|Note')),
    ]);
    if (f == null || !mounted) return;
    await run(context, () => Fin.openingBalance(partyId: widget.id, amount: dn(f['a']!), cur: f['c']!, theyOweUs: theyOweUs, memo: (f['n'] ?? '').isEmpty ? null : f['n']), ok: t('تم تسجيل الدين|Debt recorded'));
    _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = DB.db;
    p = (await d.query('parties', where: 'id=?', whereArgs: [widget.id])).first;
    bal = await Acc.partyBalByCur(d, widget.id);
    points = await Loyalty.balance(d, widget.id);
    Future<double> one(String sql) async => nz((await d.rawQuery(sql, [widget.id])).first.values.first);
    st = {
      'sales': await one("SELECT IFNULL(SUM(total*rate),0) FROM invoices WHERE party_id=? AND type='sale' AND status='posted'"),
      'purch': await one("SELECT IFNULL(SUM(total*rate),0) FROM invoices WHERE party_id=? AND type='purchase' AND status='posted'"),
      'cost': await one("SELECT IFNULL(SUM(il.cost*il.qty*il.factor),0) FROM inv_lines il JOIN invoices i ON i.id=il.invoice_id WHERE i.party_id=? AND i.type='sale' AND i.status='posted'"),
      'n': await one("SELECT COUNT(*) FROM invoices WHERE party_id=? AND type='sale' AND status='posted'"),
      'bal': await Acc.partyBal(d, widget.id),
    };
    st['overdue'] = nz((await d.rawQuery("SELECT IFNULL(SUM((total-paid)*rate),0) o FROM invoices WHERE party_id=? AND type='sale' AND status='posted' AND due!='' AND due<? AND total-paid>0.005", [widget.id, today()])).first['o']);
    if (mounted) setState(() {});
  }

  (String, Color) _risk(Rw pr) {
    final over = st['overdue'] ?? 0, bal = st['bal'] ?? 0, lim = nz(pr['credit_limit']);
    if (over > 0 && ((lim > 0 && bal > lim) || over >= bal * 0.5)) return (t('عالية|High'), Colors.red);
    if (over > 0 || (lim > 0 && bal > lim * 0.9)) return (t('متوسطة|Medium'), Colors.orange);
    return (t('منخفضة|Low'), Colors.green);
  }

  @override
  Widget build(BuildContext context) {
    if (p == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    final pr = p!;
    final profit = st['sales']! - st['cost']!;
    return Scaffold(
      appBar: AppBar(title: Text('${pr['name']}'), actions: [
        IconButton(icon: const Icon(Icons.edit), onPressed: () async {
          if (await editParty(context, pr, '${pr['type']}')) _load();
        }),
        if (can('finance'))
          IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
            if (pr['id'] == 1) return toast(context, t('لا يمكن حذف العميل النقدي الافتراضي|The default cash customer cannot be deleted'), err: true);
            if (await ask(context, t('نقل إلى سلة المحذوفات؟ (تبقى عملياته محفوظة)|Move to trash? (history is kept)')) && mounted) {
              await DB.db.update('parties', {'deleted': 1}, where: 'id=?', whereArgs: [pr['id']]);
              await DB.audit(DB.db, 'delete_party', '${pr['name']}', '');
              if (mounted) Navigator.pop(context);
            }
          }),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t('الأرصدة (لا تُدمج العملات)|Balances (currencies never merged)'), style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  if (bal.isEmpty) Text(t('لا رصيد|No balance')),
                  for (final b in bal)
                    Row(children: [
                      Expanded(child: Text(nz(b['fx']) > 0 ? t('لنا|Owed to us') : t('علينا|We owe'))),
                      Money(nz(b['fx']).abs(), cur: '${b['cur']}', signed: false, style: TextStyle(fontWeight: FontWeight.bold, color: nz(b['fx']) > 0 ? Colors.green.shade700 : Colors.red.shade700)),
                    ]),
                  const Divider(),
                  kv(t('الهاتف|Phone'), Text('${pr['phone'] ?? ''}')),
                  if (nz(pr['credit_limit']) > 0) kv(t('الحد الائتماني|Credit limit'), Money(nz(pr['credit_limit']))),
                  kv(t('إجمالي المبيعات|Total sales'), Money(st['sales']!)),
                  kv(t('إجمالي المشتريات|Total purchases'), Money(st['purch']!)),
                  kv(t('الربح من العميل|Profit from customer'), Money(profit, signed: true)),
                  if (st['n']! > 0) kv(t('متوسط الفاتورة|Avg invoice'), Money(st['sales']! / st['n']!)),
                  kv(t('درجة المخاطر|Risk'), statusChip(_risk(pr).$1, color: _risk(pr).$2)),
                  if (nz(pr['rating']) > 0) kv(t('التقييم|Rating'), Text('${'★' * nz(pr['rating']).toInt()}')),
                  if (Loyalty.perPoint() > 0) kv(t('نقاط الولاء|Loyalty points'), Text(fmt(points, 0), style: const TextStyle(fontWeight: FontWeight.bold))),
                ]))),
        Wrap(spacing: 8, runSpacing: 4, children: [
          ActionChip(avatar: const Icon(Icons.sell, size: 16), label: Text(t('أسعار خاصة|Special prices')), onPressed: () => go(context, SpecialPricesScreen(widget.id))),
          ActionChip(avatar: const Icon(Icons.add_card, size: 16), label: Text(t('دين لك|Debt to you')), onPressed: () => _debt(true)),
          ActionChip(avatar: const Icon(Icons.remove_circle_outline, size: 16), label: Text(t('دين عليك|Debt on you')), onPressed: () => _debt(false)),
          ActionChip(avatar: const Icon(Icons.south_west, size: 16), label: Text(t('قبض|Receive')), onPressed: () async {
            await showVoucher(context, 'in', partyId: pr['id'] as int);
            _load();
          }),
          ActionChip(avatar: const Icon(Icons.north_east, size: 16), label: Text(t('صرف|Pay')), onPressed: () async {
            await showVoucher(context, 'out', partyId: pr['id'] as int);
            _load();
          }),
          ActionChip(avatar: const Icon(Icons.receipt_long, size: 16), label: Text(t('كشف حساب|Statement')), onPressed: () => go(context, StatementScreen(pr['id'] as int))),
          ActionChip(avatar: const Icon(Icons.point_of_sale, size: 16), label: Text(t('فاتورة بيع|Sale')), onPressed: () async {
            await go(context, InvoiceEditor(type: 'sale', partyId: pr['id'] as int));
            _load();
          }),
          ActionChip(avatar: const Icon(Icons.shopping_cart, size: 16), label: Text(t('فاتورة شراء|Purchase')), onPressed: () async {
            await go(context, InvoiceEditor(type: 'purchase', partyId: pr['id'] as int));
            _load();
          }),
          if (Loyalty.perPoint() > 0)
            ActionChip(avatar: const Icon(Icons.stars, size: 16), label: Text(t('استبدال نقاط|Redeem points')), onPressed: () async {
              final f = await formDialog(context, t('استبدال نقاط الولاء|Redeem loyalty points'), [FD('p', t('عدد النقاط|Points'), type: 'num', req: true)]);
              if (f == null || !mounted) return;
              await run(context, () async {
                final v = await Loyalty.redeem(pr['id'] as int, dn(f['p']!));
                if (mounted) toast(context, '${t('تم خصم من رصيد العميل|Credited to customer')}: ${fmt(v)}');
              });
              _load();
            }),
          ActionChip(avatar: const Icon(Icons.chat, size: 16), label: Text(t('واتساب|WhatsApp')), onPressed: () async {
            final b = bal.where((e) => nz(e['fx']) > 0).toList();
            final msg = b.isEmpty ? '' : Wa.fill(Wa.tpl('tpl_debt'), {'name': '${pr['name']}', 'amount': fmt(nz(b.first['fx'])), 'cur': '${b.first['cur']}'});
            await run(context, () => Wa.send(partyId: pr['id'] as int, phoneRaw: '${pr['phone'] ?? ''}', body: msg, kind: 'debt'));
          }),
        ]),
        section(context, t('آخر الفواتير|Recent invoices')),
        FutureBuilder<List<Rw>>(
            future: DB.db.query('invoices', where: 'party_id=?', whereArgs: [widget.id], orderBy: 'id DESC', limit: 15),
            builder: (c, s) => Column(children: [
                  for (final i in s.data ?? const <Rw>[])
                    ListTile(dense: true, title: Text('${typeName('${i['type']}')} ${i['no']}'), subtitle: Text('${i['date']}'), trailing: Money(nz(i['total']), cur: '${i['cur']}'), onTap: () async {
                      await go(c, InvoiceView(i['id'] as int));
                      _load();
                    }),
                ])),
      ]),
    );
  }
}

class StatementScreen extends StatefulWidget {
  final int partyId;
  const StatementScreen(this.partyId, {super.key});
  @override
  State<StatementScreen> createState() => _StatementState();
}

class _StatementState extends State<StatementScreen> {
  final from = TextEditingController(text: '${DateTime.now().year}-01-01'), to = TextEditingController(text: today());
  Rw? p;
  List<Rw> rows = [];
  final open = <String, double>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    p = (await DB.db.query('parties', where: 'id=?', whereArgs: [widget.partyId])).first;
    open.clear();
    for (final r in await DB.db.rawQuery('SELECT l.cur, SUM(l.fx) fx FROM lines l JOIN entries e ON e.id=l.entry_id WHERE l.party_id=? AND e.date<? GROUP BY l.cur', [widget.partyId, from.text])) {
      open['${r['cur']}'] = nz(r['fx']);
    }
    rows = await DB.db.rawQuery('SELECT e.date,e.no,e.memo,l.cur,l.fx FROM lines l JOIN entries e ON e.id=l.entry_id WHERE l.party_id=? AND e.date>=? AND e.date<=? ORDER BY e.date,e.id,l.id', [widget.partyId, from.text, to.text]);
    if (mounted) setState(() {});
  }

  List<Map<String, Object>> _calc() {
    final run = Map<String, double>.of(open);
    final out = <Map<String, Object>>[];
    for (final r in rows) {
      final c = '${r['cur']}';
      run[c] = (run[c] ?? 0) + nz(r['fx']);
      out.add({'date': '${r['date']}', 'no': '${r['no']}', 'memo': '${r['memo'] ?? ''}', 'cur': c, 'fx': nz(r['fx']), 'bal': run[c]!});
    }
    return out;
  }

  String _text() {
    final b = StringBuffer('${t('كشف حساب|Statement')}: ${p!['name']}\n${from.text} → ${to.text}\n${Cfg.get('company')}\n\n');
    for (final r in _calc()) {
      b.writeln('${r['date']}  ${r['memo']}  ${fmt(r['fx'] as double)} ${r['cur']}  =  ${fmt(r['bal'] as double)}');
    }
    b.writeln('\n${t('الرصيد الحالي|Closing')}:');
    final fin = <String, double>{...open};
    for (final r in rows) {
      fin['${r['cur']}'] = (fin['${r['cur']}'] ?? 0) + nz(r['fx']);
    }
    fin.forEach((k, v) => b.writeln('${fmt(v)} $k ${v > 0 ? t('(لنا)|(owed to us)') : t('(علينا)|(we owe)')}'));
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final calc = _calc();
    return Scaffold(
      appBar: AppBar(title: Text(p == null ? '' : '${t('كشف حساب|Statement')} - ${p!['name']}'), actions: [
        IconButton(icon: const Icon(Icons.picture_as_pdf), tooltip: t('كشف PDF|Statement PDF'), onPressed: () => waGo(context, StatementPdfScreen(widget.partyId))),
        IconButton(icon: const Icon(Icons.ios_share), onPressed: () => shareText(_text())),
        IconButton(
            icon: const Icon(Icons.chat),
            onPressed: () => run(context, () => Wa.send(partyId: widget.partyId, phoneRaw: '${p?['phone'] ?? ''}', body: _text(), kind: 'statement'))),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(8), child: Row(children: [
          Expanded(child: dateFld(context, from, t('من|From'), onPick: _load)),
          const SizedBox(width: 8),
          Expanded(child: dateFld(context, to, t('إلى|To'), onPick: _load)),
        ])),
        for (final e in open.entries) ListTile(dense: true, title: Text('${t('رصيد سابق|Opening')} ${e.key}'), trailing: Text(fmt(e.value), textDirection: TextDirection.ltr)),
        Expanded(
            child: ListView.builder(
                itemCount: calc.length,
                itemBuilder: (_, i) {
                  final r = calc[i];
                  final fx = r['fx'] as double;
                  return ListTile(
                    dense: true,
                    title: Text('${r['memo']}'),
                    subtitle: Text('${r['date']} · ${r['no']}'),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text('${fx > 0 ? '+' : ''}${fmt(fx)} ${r['cur']}', style: TextStyle(color: fx > 0 ? Colors.green.shade700 : Colors.red.shade700), textDirection: TextDirection.ltr),
                      Text(fmt(r['bal'] as double), style: const TextStyle(fontSize: 11), textDirection: TextDirection.ltr),
                    ]),
                  );
                })),
      ]),
    );
  }
}

// ───────────────────────── المنتجات والمخزون ─────────────────────────
Future<bool> editProduct(BuildContext c, Rw? p) async {
  final whs = await opts('SELECT id, name FROM warehouses WHERE active=1');
  if (!c.mounted) return false;
  final r = await formDialog(c, p == null ? t('منتج جديد|New product') : t('تعديل منتج|Edit product'), [
    FD('name', t('الاسم|Name'), req: true, init: '${p?['name'] ?? ''}'),
    FD('kind', t('النوع|Kind'), type: 'drop', init: '${p?['kind'] ?? 'stock'}', opts: [['stock', t('مخزني|Stock item')], ['service', t('خدمة|Service')], ['raw', t('مادة خام|Raw material')], ['finished', t('منتج نهائي|Finished good')]]),
    FD('sku', 'SKU', init: '${p?['sku'] ?? ''}'),
    FD('barcode', t('الباركود (اكتبه أو استخدم قارئ خارجي)|Barcode (type or external scanner)'), init: '${p?['barcode'] ?? ''}'),
    FD('category', t('التصنيف|Category'), init: '${p?['category'] ?? ''}'),
    FD('unit', t('الوحدة الأساسية (حبة/كيلو/متر/لتر…)|Base unit'), init: '${p?['unit'] ?? ''}'),
    FD('unit2', t('وحدة فرعية أكبر (كرتون/صندوق) اختياري|Larger unit (carton/box)'), init: '${p?['unit2'] ?? ''}'),
    FD('factor2', t('عدد الوحدات الأساسية في الوحدة الفرعية|Base units per larger unit'), type: 'num', init: sv(p?['factor2'] == 1 ? null : p?['factor2'])),
    FD('price', t('سعر البيع (تجزئة)|Retail price'), type: 'num', init: sv(p?['price'])),
    FD('price2', t('سعر الجملة|Wholesale price'), type: 'num', init: sv(p?['price2'])),
    if (p == null) FD('cost', t('تكلفة الوحدة (للرصيد الافتتاحي)|Unit cost (opening)'), type: 'num'),
    if (p == null) FD('oq', t('كمية افتتاحية|Opening quantity'), type: 'num'),
    if (p == null) FD('wh', t('المستودع|Warehouse'), type: 'drop', opts: whs),
    FD('min_qty', t('الحد الأدنى|Min stock'), type: 'num', init: sv(p?['min_qty'])),
    FD('reorder', t('نقطة إعادة الطلب|Reorder point'), type: 'num', init: sv(p?['reorder'])),
    FD('tax_free', t('خاضع للضريبة؟|Taxable?'), type: 'drop', init: '${p?['tax_free'] ?? 0}', opts: [['0', t('نعم|Yes')], ['1', t('معفى|Exempt')]]),
    FD('notes', t('ملاحظات|Notes'), type: 'area', init: '${p?['notes'] ?? ''}'),
  ]);
  if (r == null || !c.mounted) return false;
  return run(c, () async {
    final bc = (r['barcode'] ?? '').trim();
    if (bc.isNotEmpty) {
      final ex = await DB.db.query('products', where: 'barcode=? AND deleted=0 AND id!=?', whereArgs: [bc, p?['id'] ?? -1]);
      if (ex.isNotEmpty) throw Exception(t('الباركود مستخدم لمنتج آخر: ${ex.first['name']}|Barcode already used by ${ex.first['name']}'));
    }
    final f2 = dn(r['factor2']!);
    final data = {
      'name': r['name'], 'kind': r['kind'], 'sku': r['sku'], 'barcode': bc, 'category': r['category'], 'unit': r['unit'], 'unit2': r['unit2'], 'factor2': f2 <= 0 ? 1 : f2,
      'price': dn(r['price']!), 'price2': dn(r['price2']!), 'min_qty': dn(r['min_qty']!), 'reorder': dn(r['reorder']!), 'tax_free': int.parse(r['tax_free']!), 'notes': r['notes'],
    };
    if (p == null) {
      await DB.db.transaction<void>((x) async {
        final cost = dn(r['cost'] ?? '0');
        final id = await x.insert('products', {...data, 'cost': cost, 'created_at': nowStr()});
        final oq = dn(r['oq'] ?? '0');
        if (oq > 0 && r['kind'] != 'service') {
          await Stock.move(x, pid: id, wh: int.parse(r['wh']!), qty: oq, cost: cost, type: 'opening', refType: 'opening');
          if (cost > 0) {
            final inv = await Acc.id(x, '1400'), ob = await Acc.id(x, '3900');
            await Acc.post(x, date: today(), type: 'opening', memo: '${t('مخزون افتتاحي|Opening stock')} ${r['name']}', lines: [L(inv, dr: r4(oq * cost)), L(ob, cr: r4(oq * cost))]);
          }
        }
        await DB.audit(x, 'add_product', '${r['name']}', '');
      });
    } else {
      await DB.db.update('products', data, where: 'id=?', whereArgs: [p['id']]);
      await DB.audit(DB.db, 'edit_product', '${r['name']}', '');
    }
  });
}

class ProductsScreen extends StatelessWidget {
  const ProductsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('المنتجات|Products'),
      actions: [IconButton(tooltip: t('استيراد من نص CSV|Import CSV text'), icon: const Icon(Icons.upload_file), onPressed: () => importDialog(context, 'products', ''))],
      load: (q) => DB.db.rawQuery("SELECT p.*, IFNULL((SELECT SUM(qty) FROM moves WHERE product_id=p.id),0) q FROM products p WHERE p.deleted=0 AND (p.name LIKE ? OR p.sku LIKE ? OR p.barcode LIKE ? OR p.category LIKE ?) ORDER BY p.name LIMIT 300", ['%$q%', '%$q%', '%$q%', '%$q%']),
      onAdd: () async {
        await editProduct(context, null);
      },
      item: (c, r, rl) {
        final low = r['kind'] != 'service' && nz(r['q']) <= nz(r['min_qty']) && nz(r['min_qty']) > 0;
        return ListTile(
          leading: const CircleAvatar(child: Icon(Icons.inventory_2, size: 18)),
          title: Text('${r['name']}'),
          subtitle: Text('${r['barcode'] ?? ''}${(r['category'] ?? '').toString().isEmpty ? '' : ' · ${r['category']}'}'),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Money(nz(r['price'])),
            if (r['kind'] != 'service') Text('${fmt(nz(r['q']))} ${r['unit'] ?? ''}', style: TextStyle(fontSize: 12, color: low ? Colors.red : null)),
          ]),
          onTap: () async {
            await go(c, ProductDetail(r['id'] as int));
            rl();
          },
        );
      },
    );
  }
}

class ProductDetail extends StatefulWidget {
  final int id;
  const ProductDetail(this.id, {super.key});
  @override
  State<ProductDetail> createState() => _ProductDetailState();
}

class _ProductDetailState extends State<ProductDetail> {
  Rw? p;
  List<Rw> perWh = [], moves = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    p = (await DB.db.query('products', where: 'id=?', whereArgs: [widget.id])).first;
    perWh = await DB.db.rawQuery('SELECT w.name, IFNULL(SUM(m.qty),0) q FROM warehouses w LEFT JOIN moves m ON m.wh_id=w.id AND m.product_id=? GROUP BY w.id', [widget.id]);
    moves = await DB.db.rawQuery('SELECT m.*, w.name wname FROM moves m JOIN warehouses w ON w.id=m.wh_id WHERE m.product_id=? ORDER BY m.id DESC LIMIT 100', [widget.id]);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (p == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    final pr = p!;
    final total = perWh.fold<double>(0, (a, b) => a + nz(b['q']));
    return Scaffold(
      appBar: AppBar(title: Text('${pr['name']}'), actions: [
        IconButton(icon: const Icon(Icons.edit), onPressed: () async {
          if (await editProduct(context, pr)) _load();
        }),
        if (can('inventory'))
          IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
            if (await ask(context, t('نقل المنتج إلى سلة المحذوفات؟|Move product to trash?')) && mounted) {
              await DB.db.update('products', {'deleted': 1}, where: 'id=?', whereArgs: [pr['id']]);
              await DB.audit(DB.db, 'delete_product', '${pr['name']}', '');
              if (mounted) Navigator.pop(context);
            }
          }),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  kv(t('سعر التجزئة|Retail'), Money(nz(pr['price']))),
                  kv(t('سعر الجملة|Wholesale'), Money(nz(pr['price2']))),
                  kv(t('متوسط التكلفة|Avg cost'), Money(nz(pr['cost']))),
                  if (nz(pr['price']) > 0) kv(t('هامش الربح|Margin'), Text('${fmt((nz(pr['price']) - nz(pr['cost'])) * 100 / nz(pr['price']), 1)}%')),
                  if (pr['kind'] != 'service') kv(t('الكمية الكلية|Total qty'), Text('${fmt(total)} ${pr['unit'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold))),
                  if (pr['kind'] != 'service') kv(t('قيمة المخزون|Stock value'), Money(total * nz(pr['cost']))),
                  if ('${pr['unit2'] ?? ''}'.isNotEmpty) kv(t('الوحدة الفرعية|Larger unit'), Text('1 ${pr['unit2']} = ${fmt(nz(pr['factor2']))} ${pr['unit'] ?? ''}')),
                ]))),
        if (pr['kind'] != 'service') ...[
          section(context, t('الكمية في كل مستودع|Stock by warehouse')),
          for (final w in perWh) ListTile(dense: true, title: Text('${w['name']}'), trailing: Text(fmt(nz(w['q'])))),
          section(context, t('بطاقة الصنف (آخر 100 حركة)|Stock card (last 100)')),
          for (final m in moves)
            ListTile(
                dense: true,
                title: Text('${m['type']} · ${m['wname']}'),
                subtitle: Text('${m['date']}'),
                trailing: Text('${nz(m['qty']) > 0 ? '+' : ''}${fmt(nz(m['qty']))}', style: TextStyle(color: nz(m['qty']) > 0 ? Colors.green.shade700 : Colors.red.shade700), textDirection: TextDirection.ltr)),
        ],
      ]),
    );
  }
}

class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(title: Text(t('المخزون والمستودعات|Inventory & warehouses')), bottom: TabBar(isScrollable: true, tabs: [Tab(text: t('الأرصدة|Levels')), Tab(text: t('تحويل|Transfer')), Tab(text: t('جرد|Count')), Tab(text: t('إتلاف|Write-off')), Tab(text: t('الحركات|Moves')), Tab(text: t('المستودعات|Warehouses'))])),
        body: const TabBarView(children: [_Levels(), _TransferTab(), _CountTab(), _DamageTab(), _MovesTab(), _WhTab()]),
      ),
    );
  }
}

class _Levels extends StatefulWidget {
  const _Levels();
  @override
  State<_Levels> createState() => _LevelsState();
}

class _LevelsState extends State<_Levels> {
  String wh = '';
  List<List<String>> whs = [];
  final key = GlobalKey<State>();

  @override
  void initState() {
    super.initState();
    opts('SELECT id, name FROM warehouses WHERE active=1').then((v) {
      if (mounted) setState(() => whs = [['', t('كل المستودعات|All')], ...v]);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Lst(
      key: ValueKey(wh),
      title: '',
      embedded: true,
      header: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: drop(t('المستودع|Warehouse'), wh, whs, (v) => setState(() => wh = v ?? ''))),
      load: (q) => DB.db.rawQuery("SELECT p.name,p.unit,p.cost,p.min_qty, IFNULL((SELECT SUM(qty) FROM moves WHERE product_id=p.id${wh.isEmpty ? '' : ' AND wh_id=$wh'}),0) q FROM products p WHERE p.deleted=0 AND p.kind!='service' AND p.name LIKE ? ORDER BY p.name", ['%$q%']),
      item: (c, r, rl) => ListTile(
        title: Text('${r['name']}'),
        subtitle: Text('${t('القيمة|Value')}: ${fmt(nz(r['q']) * nz(r['cost']))}'),
        trailing: Text('${fmt(nz(r['q']))} ${r['unit'] ?? ''}', style: TextStyle(fontWeight: FontWeight.bold, color: nz(r['q']) <= nz(r['min_qty']) && nz(r['min_qty']) > 0 ? Colors.red : null)),
      ),
    );
  }
}

class _TransferTab extends StatefulWidget {
  const _TransferTab();
  @override
  State<_TransferTab> createState() => _TransferTabState();
}

class _TransferTabState extends State<_TransferTab> {
  Rw? prod;
  String? from, to;
  List<List<String>> whs = [];
  final qty = TextEditingController();

  @override
  void initState() {
    super.initState();
    opts('SELECT id, name FROM warehouses WHERE active=1').then((v) {
      if (mounted) {
        setState(() {
          whs = v;
          if (v.length > 1) {
            from = v[0][0];
            to = v[1][0];
          }
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(14), children: [
      if (whs.length < 2) Padding(padding: const EdgeInsets.all(8), child: Text(t('أضف مستودعًا ثانيًا من تبويب المستودعات للتحويل بينهما.|Add a second warehouse in the Warehouses tab to transfer between them.'))),
      Card(
          child: ListTile(
        leading: const Icon(Icons.inventory_2),
        title: Text(prod == null ? t('اختر الصنف|Choose item') : '${prod!['name']}'),
        onTap: () async {
          final r = await pick(context, t('الصنف|Item'), (q) => DB.db.query('products', where: "deleted=0 AND kind!='service' AND (name LIKE ? OR barcode LIKE ?)", whereArgs: ['%$q%', '%$q%'], limit: 50), (r) => '${r['name']}');
          if (r != null) setState(() => prod = r);
        },
      )),
      drop(t('من مستودع|From warehouse'), from, whs, (v) => setState(() => from = v)),
      drop(t('إلى مستودع|To warehouse'), to, whs, (v) => setState(() => to = v)),
      fld(qty, t('الكمية (بالوحدة الأساسية)|Quantity (base unit)'), num: true),
      FilledButton.icon(
          icon: const Icon(Icons.swap_horiz),
          label: Text(t('تنفيذ التحويل|Transfer')),
          onPressed: () async {
            if (prod == null || from == null || to == null) return toast(context, t('أكمل البيانات|Complete the form'), err: true);
            final ok = await run(context, () => Stock.transfer(prod!['id'] as int, int.parse(from!), int.parse(to!), dn(qty.text)), ok: t('تم التحويل|Transferred'));
            if (ok) qty.clear();
          }),
    ]);
  }
}

class _CountTab extends StatefulWidget {
  const _CountTab();
  @override
  State<_CountTab> createState() => _CountTabState();
}

class _CountTabState extends State<_CountTab> {
  String? wh;
  List<List<String>> whs = [];
  List<Rw> items = [];
  final ctl = <int, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    opts('SELECT id, name FROM warehouses WHERE active=1').then((v) {
      if (mounted) {
        setState(() {
          whs = v;
          if (v.isNotEmpty) wh = v.first[0];
        });
        _load();
      }
    });
  }

  Future<void> _load() async {
    if (wh == null) return;
    items = await DB.db.rawQuery("SELECT p.id,p.name,p.unit, IFNULL((SELECT SUM(qty) FROM moves WHERE product_id=p.id AND wh_id=?),0) q FROM products p WHERE p.deleted=0 AND p.kind!='service' ORDER BY p.name", [wh]);
    ctl.clear();
    for (final i in items) {
      ctl[i['id'] as int] = TextEditingController();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(padding: const EdgeInsets.all(10), child: drop(t('المستودع|Warehouse'), wh, whs, (v) {
        wh = v;
        _load();
      })),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(t('اكتب الكمية الفعلية فقط للأصناف التي جردتها. الفروقات تُسوّى بقيد وحركة مخزون.|Enter counted quantities only for items you counted. Differences are posted as adjustments.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
      Expanded(
          child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) {
                final it = items[i];
                return ListTile(
                  dense: true,
                  title: Text('${it['name']}'),
                  subtitle: Text('${t('بالنظام|System')}: ${fmt(nz(it['q']))} ${it['unit'] ?? ''}'),
                  trailing: SizedBox(width: 90, child: TextField(controller: ctl[it['id'] as int], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(isDense: true, hintText: t('الفعلي|Counted'), border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)))))),
                );
              })),
      Padding(
          padding: const EdgeInsets.all(10),
          child: FilledButton.icon(
              icon: const Icon(Icons.fact_check),
              label: Text(t('اعتماد الجرد وتسوية الفروقات|Approve count')),
              onPressed: () async {
                final m = <int, double>{};
                ctl.forEach((k, v) {
                  if (v.text.trim().isNotEmpty) m[k] = dn(v.text);
                });
                if (m.isEmpty) return toast(context, t('لم تُدخل أي كمية|No quantities entered'), err: true);
                if (!await ask(context, t('سيتم تسوية ${m.length} صنف. متابعة؟|Adjust ${m.length} items. Continue?')) || !mounted) return;
                final ok = await run(context, () async {
                  final n = await Stock.count(int.parse(wh!), m);
                  if (mounted) toast(context, t('تمت تسوية $n صنف|$n items adjusted'));
                });
                if (ok) _load();
              })),
    ]);
  }
}

class _MovesTab extends StatelessWidget {
  const _MovesTab();
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      load: (q) => DB.db.rawQuery('SELECT m.*, p.name pname, w.name wname FROM moves m JOIN products p ON p.id=m.product_id JOIN warehouses w ON w.id=m.wh_id WHERE p.name LIKE ? OR m.type LIKE ? ORDER BY m.id DESC LIMIT 300', ['%$q%', '%$q%']),
      item: (c, r, rl) => ListTile(
        dense: true,
        title: Text('${r['pname']}'),
        subtitle: Text('${r['date']} · ${r['type']} · ${r['wname']}'),
        trailing: Text('${nz(r['qty']) > 0 ? '+' : ''}${fmt(nz(r['qty']))}', style: TextStyle(color: nz(r['qty']) > 0 ? Colors.green.shade700 : Colors.red.shade700), textDirection: TextDirection.ltr),
      ),
    );
  }
}

class _WhTab extends StatelessWidget {
  const _WhTab();
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      search: false,
      onAdd: () async {
        final br = await opts('SELECT id, name FROM branches WHERE active=1');
        if (!context.mounted) return;
        final r = await formDialog(context, t('مستودع جديد|New warehouse'), [FD('name', t('الاسم|Name'), req: true), FD('branch', t('الفرع|Branch'), type: 'drop', opts: br)]);
        if (r == null) return;
        await DB.db.insert('warehouses', {'name': r['name'], 'branch_id': int.tryParse(r['branch'] ?? '')});
        await DB.audit(DB.db, 'add_warehouse', '${r['name']}', '');
      },
      load: (_) => DB.db.rawQuery('SELECT w.*, b.name bname FROM warehouses w LEFT JOIN branches b ON b.id=w.branch_id ORDER BY w.id'),
      item: (c, r, rl) => ListTile(leading: const Icon(Icons.warehouse), title: Text('${r['name']}'), subtitle: Text('${r['bname'] ?? ''}')),
    );
  }
}

// ───────────────────────── قوائم الفواتير ─────────────────────────
class InvoicesScreen extends StatelessWidget {
  final List<String> types;
  final String title;
  const InvoicesScreen(this.title, this.types, {super.key});
  @override
  Widget build(BuildContext context) {
    final main = types.first;
    return Lst(
      title: title,
      load: (q) => DB.db.rawQuery(
          "SELECT i.*, p.name pname FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type IN (${types.map((e) => "'$e'").join(',')}) AND (p.name LIKE ? OR i.no LIKE ? OR CAST(i.total AS TEXT) LIKE ?) ORDER BY i.id DESC LIMIT 300",
          ['%$q%', '%$q%', '%$q%']),
      onAdd: () async {
        if (types.length > 1) {
          final r = await formDialog(context, t('نوع المستند|Document type'), [FD('t', t('النوع|Type'), type: 'drop', opts: [for (final x in types) [x, typeName(x)]])]);
          if (r == null || !context.mounted) return;
          await go(context, InvoiceEditor(type: r['t']!));
        } else {
          await go(context, InvoiceEditor(type: main));
        }
      },
      item: (c, r, rl) {
        final rem = nz(r['total']) - nz(r['paid']);
        final st = '${r['status']}';
        return ListTile(
          title: Text('${r['pname']}'),
          subtitle: Text('${typeName('${r['type']}')} ${r['no']} · ${r['date']}'),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Money(nz(r['total']), cur: '${r['cur']}', style: TextStyle(fontWeight: FontWeight.bold, decoration: st == 'cancelled' ? TextDecoration.lineThrough : null)),
            if (st == 'posted' && rem > 0.005) Text('${t('متبقي|Due')} ${fmt(rem)}', style: const TextStyle(fontSize: 11, color: Colors.red))
            else statusChip(statusName(st), color: st == 'cancelled' ? Colors.red : (st == 'posted' ? Colors.green : Colors.orange)),
          ]),
          onTap: () async {
            await go(c, InvoiceView(r['id'] as int));
            rl();
          },
        );
      },
    );
  }
}

// ───────────────────────── محرر الفاتورة ─────────────────────────
class _PayRow {
  String? acc;
  final amt = TextEditingController();
}

class InvoiceEditor extends StatefulWidget {
  final String type;
  final int? partyId, fromId, editId;
  final bool convert, asReturn;
  const InvoiceEditor({super.key, required this.type, this.partyId, this.fromId, this.editId, this.convert = false, this.asReturn = false});
  @override
  State<InvoiceEditor> createState() => _InvoiceEditorState();
}

class _InvoiceEditorState extends State<InvoiceEditor> {
  final date = TextEditingController(text: today()), due = TextEditingController(), rate = TextEditingController(text: '1'), disc = TextEditingController(), taxC = TextEditingController(), ship = TextEditingController(), note = TextEditingController(), barcode = TextEditingController(), instN = TextEditingController(text: '0'), instD = TextEditingController(text: '30');
  Rw? party;
  String? wh, project, agent;
  String cur = Cur.base;
  List<List<String>> whs = [], curs = [], cash = [], projects = [], agents = [];
  List<Rw> cashRows = [];
  final lines = <LineIn>[];
  final pays = <_PayRow>[];
  bool busy = false, discTouched = false;

  bool get isSaleSide => widget.type == 'sale' || widget.type == 'sale_return' || widget.type == 'quote' || widget.type == 'sale_order';
  bool get isDoc => Trade.docTypes.contains(widget.type);
  bool get canPay => !isDoc;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    whs = await opts('SELECT id, name FROM warehouses WHERE active=1');
    curs = await opts("SELECT code, code||' - '||name FROM currencies WHERE active=1");
    final pj = await opts("SELECT id, name FROM projects WHERE status='active'");
    projects = [['', t('— بدون —|— none —')], ...pj];
    final ag = await opts('SELECT id, name FROM agents WHERE active=1');
    agents = [['', t('— بدون —|— none —')], ...ag];
    cashRows = await DB.db.query('accounts', where: "kind IN ('cash','bank') AND active=1", orderBy: 'kind, id');
    wh = whs.isEmpty ? null : whs.first[0];
    taxC.text = Cfg.get('tax_pct', '0') == '0' ? '' : Cfg.get('tax_pct');
    final pid = widget.partyId ?? (widget.type == 'sale' || widget.type == 'quote' || widget.type == 'sale_order' ? 1 : null);
    if (pid != null) {
      final r = await DB.db.query('parties', where: 'id=?', whereArgs: [pid]);
      if (r.isNotEmpty) party = r.first;
    }
    if (widget.fromId != null) {
      final inv = (await DB.db.query('invoices', where: 'id=?', whereArgs: [widget.fromId])).first;
      party = (await DB.db.query('parties', where: 'id=?', whereArgs: [inv['party_id']])).first;
      cur = '${inv['cur']}';
      rate.text = '${inv['rate']}';
      wh = '${inv['wh_id']}';
      taxC.text = nz(inv['tax_pct']) == 0 ? '' : '${inv['tax_pct']}';
      if (!widget.asReturn) {
        disc.text = sv(inv['discount']);
        ship.text = sv(inv['shipping']);
        note.text = '${inv['note'] ?? ''}';
      }
      if (widget.editId != null) {
        date.text = '${inv['date']}';
        due.text = '${inv['due'] ?? ''}';
        oldRef = inv['ref_inv'] as int?;
        project = inv['project_id'] == null ? null : '${inv['project_id']}';
        agent = inv['agent_id'] == null ? null : '${inv['agent_id']}';
        for (final a in await DB.db.rawQuery("SELECT p.account_id acc, a.amount amt FROM allocs a JOIN payments p ON p.id=a.payment_id WHERE a.invoice_id=? AND p.status='posted'", [widget.editId])) {
          final r = _PayRow();
          r.acc = '${a['acc']}';
          r.amt.text = '${nz(a['amt'])}';
          pays.add(r);
        }
      }
      for (final l in await DB.db.rawQuery('SELECT il.*, p.tax_free, p.unit FROM inv_lines il LEFT JOIN products p ON p.id=il.product_id WHERE il.invoice_id=?', [widget.fromId])) {
        lines.add(LineIn(pid: l['product_id'] as int?, name: '${l['name']}', qty: nz(l['qty']), unitIdx: (l['unit_idx'] as int?) ?? 1, factor: nz(l['factor']) == 0 ? 1 : nz(l['factor']), price: nz(l['price']), disc: nz(l['disc']), taxFree: nz(l['tax_free']) == 1, unitName: '${l['unit'] ?? ''}'));
      }
    } else if (cur != Cur.base) {
      await _setCur(cur);
    }
    await _loadSpecial();
    if (party != null && due.text.isEmpty && nz(party!['terms_days']) > 0) {
      due.text = DateTime.now().add(Duration(days: nz(party!['terms_days']).toInt())).toIso8601String().substring(0, 10);
    }
    if (mounted) setState(() {});
  }

  Future<void> _setCur(String c) async {
    cur = c;
    try {
      rate.text = '${await Cur.rate(DB.db, c)}';
    } catch (e) {
      rate.text = '';
      if (mounted) toast(context, errMsg(e), err: true);
    }
    for (final p in pays) {
      p.acc = null;
    }
    if (mounted) setState(() {});
  }

  double get sub => lines.fold(0.0, (a, l) => a + l.total);
  double get taxable => lines.where((l) => !l.taxFree).fold(0.0, (a, l) => a + l.total);
  double get dsc => dn(disc.text);
  double get net => sub - dsc;
  double get tax => sub == 0 ? 0 : taxable * (net / sub) * dn(taxC.text) / 100;
  double get total => net + tax + dn(ship.text);

  void _autoDisc() {
    final d = nz(party?['disc']);
    if (d > 0 && !discTouched) disc.text = (sub * d / 100).toStringAsFixed(2);
  }

  Map<int, double> special = {};
  int? oldRef;

  Future<void> _loadSpecial() async {
    special = {};
    if (party == null) return;
    for (final r in await DB.db.query('special_prices', where: 'party_id=?', whereArgs: [party!['id']])) {
      special[r['product_id'] as int] = nz(r['price']);
    }
  }

  double _basePrice(Rw p, int unitIdx) {
    final isBuy = widget.type.startsWith('purchase');
    final sp = isBuy ? null : special[p['id'] as int];
    final base = isBuy ? nz(p['cost']) : (sp ?? ((party?['tier'] == 'wholesale' && nz(p['price2']) > 0) ? nz(p['price2']) : nz(p['price'])));
    return unitIdx == 2 ? base * nz(p['factor2']) : base;
  }

  void _add(Rw p) {
    final ex = lines.indexWhere((l) => l.pid == p['id'] && l.unitIdx == 1);
    if (ex >= 0) {
      lines[ex].qty += 1;
    } else {
      lines.add(LineIn(pid: p['id'] as int, name: '${p['name']}', price: _basePrice(p, 1), taxFree: nz(p['tax_free']) == 1, unitName: '${p['unit'] ?? ''}'));
    }
    _autoDisc();
    setState(() {});
  }

  Future<void> _byBarcode(String v) async {
    final s = v.trim();
    if (s.isEmpty) return;
    final r = await DB.db.query('products', where: 'deleted=0 AND (barcode=? OR sku=?)', whereArgs: [s, s], limit: 1);
    barcode.clear();
    if (r.isEmpty) {
      if (mounted) toast(context, t('لا يوجد منتج بهذا الباركود|No product with this barcode'), err: true);
    } else {
      _add(r.first);
    }
  }

  Future<void> _editLine(int i) async {
    final l = lines[i];
    Rw? p;
    if (l.pid != null) p = (await DB.db.query('products', where: 'id=?', whereArgs: [l.pid])).first;
    if (!mounted) return;
    final has2 = p != null && '${p['unit2'] ?? ''}'.isNotEmpty && nz(p['factor2']) > 0;
    final r = await formDialog(context, l.name, [
      FD('qty', t('الكمية|Quantity'), type: 'num', init: '${l.qty}'),
      if (has2) FD('unit', t('الوحدة|Unit'), type: 'drop', init: '${l.unitIdx}', opts: [['1', '${p['unit'] ?? ''}'], ['2', '${p['unit2']}']]),
      FD('price', t('السعر|Price'), type: 'num', init: '${l.price}'),
      FD('disc', t('خصم على السطر (مبلغ)|Line discount (amount)'), type: 'num', init: sv(l.disc)),
    ]);
    if (r == null) return;
    setState(() {
      l.qty = dn(r['qty']!);
      l.price = dn(r['price']!);
      l.disc = dn(r['disc']!);
      if (has2) {
        final nu = int.parse(r['unit']!);
        if (nu != l.unitIdx) {
          l.unitIdx = nu;
          l.factor = nu == 2 ? nz(p!['factor2']) : 1;
          l.price = _basePrice(p!, nu);
        }
      }
      _autoDisc();
    });
  }

  Future<void> _save(bool post) async {
    if (party == null) return toast(context, t('اختر الطرف|Choose the party'), err: true);
    if (wh == null) return toast(context, t('لا يوجد مستودع|No warehouse'), err: true);
    setState(() => busy = true);
    try {
      final pm = <PayIn>[];
      for (final p in pays) {
        if (p.acc != null && dn(p.amt.text) > 0) pm.add(PayIn(int.parse(p.acc!), dn(p.amt.text), 'cash'));
      }
      final id = widget.editId != null
          ? await Trade.editInvoice(widget.editId!,
        type: widget.type,
        date: date.text,
        due: due.text,
        partyId: party!['id'] as int,
        whId: int.parse(wh!),
        cur: cur,
        rate: dn(rate.text),
        lines: lines,
        discount: dsc,
        taxPct: dn(taxC.text),
        shipping: dn(ship.text),
        note: note.text,
        pays: pm,
        post: post,
        project: (project ?? '').isEmpty ? null : int.parse(project!),
        agentId: (agent ?? '').isEmpty ? null : int.parse(agent!),
        refInv: widget.asReturn ? widget.fromId : oldRef,
        instCount: dn(instN.text).toInt(),
        instDays: dn(instD.text).toInt() <= 0 ? 30 : dn(instD.text).toInt(),
      )
          : await Trade.saveInvoice(
        type: widget.type,
        date: date.text,
        due: due.text,
        partyId: party!['id'] as int,
        whId: int.parse(wh!),
        cur: cur,
        rate: dn(rate.text),
        lines: lines,
        discount: dsc,
        taxPct: dn(taxC.text),
        shipping: dn(ship.text),
        note: note.text,
        pays: pm,
        post: post,
        project: (project ?? '').isEmpty ? null : int.parse(project!),
        agentId: (agent ?? '').isEmpty ? null : int.parse(agent!),
        refInv: widget.asReturn ? widget.fromId : oldRef,
        instCount: dn(instN.text).toInt(),
        instDays: dn(instD.text).toInt() <= 0 ? 30 : dn(instD.text).toInt(),
      );
      if (widget.convert && widget.fromId != null) {
        await DB.db.update('invoices', {'status': 'converted'}, where: 'id=?', whereArgs: [widget.fromId]);
      }
      if (!mounted) return;
      if (Trade.warn.isNotEmpty) toast(context, Trade.warn);
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => InvoiceView(id)));
    } catch (e) {
      if (mounted) toast(context, errMsg(e), err: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final want = isSaleSide ? 'customer' : 'supplier';
    final accOpts = [for (final a in cashRows) if (('${a['cur']}'.isEmpty ? Cur.base : '${a['cur']}') == cur) ['${a['id']}', '${a['name']}']];
    return Scaffold(
      appBar: AppBar(title: Text(typeName(widget.type))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
            child: ListTile(
          leading: const Icon(Icons.person),
          title: Text(party == null ? (isSaleSide ? t('اختر العميل|Choose customer') : t('اختر المورد|Choose supplier')) : '${party!['name']}'),
          onTap: () async {
            final r = await pick(context, t('الطرف|Party'), (q) => DB.db.query('parties', where: "deleted=0 AND (name LIKE ? OR phone LIKE ?) AND type IN (?,'both')", whereArgs: ['%$q%', '%$q%', want], orderBy: 'name', limit: 60), (r) => '${r['name']}', sub: (r) => '${r['phone'] ?? ''}');
            if (r != null) {
              setState(() {
                party = r;
                _loadSpecial();
                if (due.text.isEmpty && nz(r['terms_days']) > 0) due.text = DateTime.now().add(Duration(days: nz(r['terms_days']).toInt())).toIso8601String().substring(0, 10);
                _autoDisc();
              });
            }
          },
        )),
        Row(children: [
          Expanded(child: dateFld(context, date, t('التاريخ|Date'))),
          const SizedBox(width: 8),
          Expanded(child: dateFld(context, due, t('الاستحقاق|Due'))),
        ]),
        Row(children: [
          Expanded(child: drop(t('العملة|Currency'), cur, curs, (v) => _setCur(v ?? Cur.base))),
          const SizedBox(width: 8),
          Expanded(child: fld(rate, t('سعر الصرف (مقفل بالفاتورة)|Rate (locked)'), num: true, enabled: cur != Cur.base)),
        ]),
        drop(t('المستودع|Warehouse'), wh, whs, (v) => setState(() => wh = v)),
        if (projects.length > 1) drop(t('المشروع|Project'), project ?? '', projects, (v) => setState(() => project = v)),
        if (agents.length > 1 && isSaleSide) drop(t('المندوب|Agent'), agent ?? '', agents, (v) => setState(() => agent = v)),
        section(context, t('الأصناف|Items'), trailing: TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text(t('إضافة|Add')),
            onPressed: () async {
              final r = await pick(context, t('الصنف|Item'), (q) => DB.db.query('products', where: 'deleted=0 AND (name LIKE ? OR barcode LIKE ? OR sku LIKE ?)', whereArgs: ['%$q%', '%$q%', '%$q%'], orderBy: 'name', limit: 60), (r) => '${r['name']}', sub: (r) => '${fmt(nz(r['price']))}');
              if (r != null) _add(r);
            })),
        fld(barcode, t('باركود / SKU ثم Enter|Barcode / SKU then Enter'), onSubmit: _byBarcode, suffix: IconButton(icon: const Icon(Icons.qr_code_scanner), onPressed: () async {
          final c = await scanBarcode(context);
          if (c != null) _byBarcode(c);
        })),
        for (var i = 0; i < lines.length; i++)
          Dismissible(
            key: ObjectKey(lines[i]),
            background: Container(color: Colors.red, alignment: AlignmentDirectional.centerStart, padding: const EdgeInsets.all(12), child: const Icon(Icons.delete, color: Colors.white)),
            onDismissed: (_) => setState(() {
              lines.removeAt(i);
              _autoDisc();
            }),
            child: Card(
                child: ListTile(
              title: Text(lines[i].name),
              subtitle: Text('${fmt(lines[i].qty)} × ${fmt(lines[i].price)}${lines[i].disc > 0 ? ' − ${fmt(lines[i].disc)}' : ''}'),
              trailing: Text(fmt(lines[i].total), style: const TextStyle(fontWeight: FontWeight.bold)),
              onTap: () => _editLine(i),
            )),
          ),
        if (lines.isEmpty) Padding(padding: const EdgeInsets.all(14), child: Center(child: Text(t('لم تُضف أصناف بعد|No items yet')))),
        section(context, t('الإجماليات|Totals')),
        Row(children: [
          Expanded(child: fld(disc, t('خصم على الفاتورة (مبلغ)|Invoice discount'), num: true, onChanged: (_) {
            discTouched = true;
            setState(() {});
          })),
          const SizedBox(width: 8),
          Expanded(child: fld(taxC, t('ضريبة %|VAT %'), num: true, onChanged: (_) => setState(() {}))),
          const SizedBox(width: 8),
          Expanded(child: fld(ship, widget.type.startsWith('purchase') ? t('تكاليف إضافية|Extra costs') : t('شحن|Shipping'), num: true, onChanged: (_) => setState(() {}))),
        ]),
        kv(t('المجموع|Subtotal'), Text(fmt(sub))),
        kv(t('بعد الخصم|After discount'), Text(fmt(net))),
        kv(t('الضريبة|VAT'), Text(fmt(tax))),
        kv(t('الإجمالي|Total'), Text('${fmt(total)} $cur', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
        if (canPay) ...[
          section(context, t('الدفع|Payment'), trailing: Row(children: [
            TextButton(onPressed: () => setState(() {
              if (pays.isEmpty) pays.add(_PayRow());
              pays.first.amt.text = total.toStringAsFixed(2);
              if (pays.first.acc == null && accOpts.isNotEmpty) pays.first.acc = accOpts.first[0];
            }), child: Text(t('سداد كامل|Pay in full'))),
            TextButton(onPressed: () => setState(() => pays.add(_PayRow())), child: Text(t('دفعة|+ Payment'))),
          ])),
          if (accOpts.isEmpty) Text(t('لا يوجد صندوق/بنك بهذه العملة — ستُسجَّل الفاتورة آجلة.|No cash/bank account in this currency — invoice will be on credit.'), style: const TextStyle(fontSize: 12)),
          for (var i = 0; i < pays.length; i++)
            Row(children: [
              Expanded(flex: 3, child: drop(t('الحساب|Account'), pays[i].acc, accOpts, (v) => setState(() => pays[i].acc = v))),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: fld(pays[i].amt, t('المبلغ|Amount'), num: true, onChanged: (_) => setState(() {}))),
              IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => pays.removeAt(i))),
            ]),
          kv(t('المتبقي (آجل)|Remaining (credit)'), Text(fmt(total - pays.fold(0.0, (a, p) => a + dn(p.amt.text))), style: const TextStyle(fontWeight: FontWeight.bold))),
          if (widget.type == 'sale' || widget.type == 'purchase')
            Row(children: [
              Expanded(child: fld(instN, t('عدد الأقساط للمتبقي (0 = بدون)|Installments (0 = none)'), num: true)),
              const SizedBox(width: 8),
              Expanded(child: fld(instD, t('كل كم يوم|Every N days'), num: true)),
            ]),
        ],
        fld(note, t('ملاحظات تظهر في الفاتورة|Invoice notes'), lines: 2),
        const SizedBox(height: 8),
        if (busy) const Center(child: CircularProgressIndicator()) else ...[
          FilledButton.icon(onPressed: () => _save(true), icon: const Icon(Icons.check), label: Text(isDoc ? t('حفظ المستند|Save document') : t('اعتماد وترحيل|Post'))),
          if (widget.type == 'sale') OutlinedButton.icon(onPressed: () => _save(false), icon: const Icon(Icons.pause), label: Text(t('تعليق (مسودة)|Hold (draft)'))),
        ],
      ]),
    );
  }
}

// ───────────────────────── عرض الفاتورة وطباعتها ─────────────────────────
class InvoiceView extends StatefulWidget {
  final int id;
  const InvoiceView(this.id, {super.key});
  @override
  State<InvoiceView> createState() => _InvoiceViewState();
}

class _InvoiceViewState extends State<InvoiceView> {
  final key = GlobalKey();
  Rw? inv, party;
  List<Rw> lines = [], inst = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    inv = (await DB.db.query('invoices', where: 'id=?', whereArgs: [widget.id])).first;
    party = (await DB.db.query('parties', where: 'id=?', whereArgs: [inv!['party_id']])).first;
    lines = await DB.db.query('inv_lines', where: 'invoice_id=?', whereArgs: [widget.id]);
    inst = await DB.db.query('installments', where: "invoice_id=? AND status!='cancelled'", whereArgs: [widget.id], orderBy: 'due');
    if (mounted) setState(() {});
  }

  PdfPageFormat _fmt() {
    switch (Cfg.get('paper', 'a4')) {
      case 'roll80':
        return PdfPageFormat.roll80;
      case 'roll57':
        return PdfPageFormat.roll57;
    }
    return PdfPageFormat.a4;
  }

  double? _paperW() => Cfg.get('paper', 'a4') == 'roll80' ? 300 : (Cfg.get('paper', 'a4') == 'roll57' ? 220 : null);

  Future<Uint8List> _pdf() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 3);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    final png = bd!.buffer.asUint8List();
    final doc = pw.Document();
    final im = pw.MemoryImage(png);
    doc.addPage(pw.Page(pageFormat: _fmt(), margin: const pw.EdgeInsets.all(18), build: (_) => pw.Align(alignment: pw.Alignment.topCenter, child: pw.Image(im, fit: pw.BoxFit.contain))));
    return doc.save();
  }

  String _waText() {
    final i = inv!;
    final rem = nz(i['total']) - nz(i['paid']);
    return Wa.fill(Wa.tpl('tpl_invoice'), {'name': '${party!['name']}', 'no': '${i['no']}', 'total': fmt(nz(i['total'])), 'cur': '${i['cur']}', 'remaining': fmt(rem < 0 ? 0 : rem)});
  }

  @override
  Widget build(BuildContext context) {
    if (inv == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    final i = inv!;
    final st = '${i['status']}';
    final type = '${i['type']}';
    final rem = nz(i['total']) - nz(i['paid']);
    final cur = '${i['cur']}';
    final canAct = can('finance') || can('trade') || can('pos');
    return Scaffold(
      appBar: AppBar(title: Text('${typeName(type)} ${i['no']}'), actions: [
        IconButton(icon: const Icon(Icons.print), onPressed: () async {
          final bytes = await _pdf();
          await Printing.layoutPdf(onLayout: (_) async => bytes, name: '${i['no']}');
        }),
        IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: () async {
          final bytes = await _pdf();
          await Printing.sharePdf(bytes: bytes, filename: '${i['no']}.pdf');
        }),
        IconButton(icon: const Icon(Icons.chat), onPressed: () => run(context, () => Wa.send(partyId: party!['id'] as int, phoneRaw: '${party!['phone'] ?? ''}', body: _waText(), kind: 'invoice'))),
      ]),
      body: ListView(padding: const EdgeInsets.all(10), children: [
        RepaintBoundary(
            key: key,
            child: Container(
                width: _paperW(),
                color: Colors.white,
                padding: const EdgeInsets.all(16),
                child: DefaultTextStyle(
                    style: const TextStyle(color: Colors.black, fontSize: 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Center(child: Text(Cfg.get('company'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
                      if (Cfg.get('company_phone').isNotEmpty) Center(child: Text('${Cfg.get('company_phone')} ${Cfg.get('company_address')}', style: const TextStyle(fontSize: 12))),
                      if (Cfg.on('show_tax_no') && Cfg.get('tax_no').isNotEmpty) Center(child: Text('${t('الرقم الضريبي|Tax no')}: ${Cfg.get('tax_no')}', style: const TextStyle(fontSize: 12))),
                      const Divider(color: Colors.black54),
                      Row(children: [Expanded(child: Text(typeName(type), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))), Text('${i['no']}')]),
                      Row(children: [Expanded(child: Text('${t('التاريخ|Date')}: ${i['date']}')), if ('${i['due'] ?? ''}'.isNotEmpty) Text('${t('الاستحقاق|Due')}: ${i['due']}')]),
                      Text('${t('الطرف|Party')}: ${party!['name']}  ${party!['phone'] ?? ''}'),
                      const SizedBox(height: 8),
                      Container(color: Colors.black12, padding: const EdgeInsets.all(4), child: Row(children: [
                        Expanded(flex: 4, child: Text(t('الصنف|Item'), style: const TextStyle(fontWeight: FontWeight.bold))),
                        Expanded(flex: 1, child: Text(t('الكمية|Qty'), style: const TextStyle(fontWeight: FontWeight.bold))),
                        Expanded(flex: 2, child: Text(t('السعر|Price'), style: const TextStyle(fontWeight: FontWeight.bold))),
                        Expanded(flex: 2, child: Text(t('الإجمالي|Total'), style: const TextStyle(fontWeight: FontWeight.bold))),
                      ])),
                      for (final l in lines)
                        Padding(padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4), child: Row(children: [
                          Expanded(flex: 4, child: Text('${l['name']}')),
                          Expanded(flex: 1, child: Text(fmt(nz(l['qty']), 2).replaceAll(RegExp(r'\.00$'), ''))),
                          Expanded(flex: 2, child: Text(fmt(nz(l['price'])))),
                          Expanded(flex: 2, child: Text(fmt(nz(l['total'])))),
                        ])),
                      const Divider(color: Colors.black54),
                      _tot(t('المجموع|Subtotal'), nz(i['subtotal']), cur),
                      if (nz(i['discount']) > 0) _tot(t('الخصم|Discount'), -nz(i['discount']), cur),
                      if (nz(i['tax']) > 0) _tot('${t('الضريبة|VAT')} ${fmt(nz(i['tax_pct']), 1)}%', nz(i['tax']), cur),
                      if (nz(i['shipping']) > 0) _tot(t('شحن/تكاليف|Shipping'), nz(i['shipping']), cur),
                      _tot(t('الإجمالي|Total'), nz(i['total']), cur, bold: true),
                      if (st == 'posted') _tot(t('المدفوع|Paid'), nz(i['paid']), cur),
                      if (st == 'posted') _tot(t('المتبقي|Remaining'), rem < 0 ? 0 : rem, cur, bold: true),
                      if (inst.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(t('جدول الأقساط|Installments'), style: const TextStyle(fontWeight: FontWeight.bold)),
                        for (final x in inst) Text('${x['due']}  ${fmt(nz(x['amount']))} $cur  ${x['status'] == 'paid' ? '✓' : ''}'),
                      ],
                      if ('${i['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${t('ملاحظات|Notes')}: ${i['note']}')),
                      if (Cfg.get('inv_footer').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Center(child: Text(Cfg.get('inv_footer'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)))),
                      if (st == 'cancelled') Center(child: Text(t('ملغاة|CANCELLED'), style: const TextStyle(color: Colors.red, fontSize: 22, fontWeight: FontWeight.bold))),
                    ])))),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          if (st == 'posted' && rem > 0.005 && (type == 'sale' || type == 'purchase' || type == 'sale_return' || type == 'purchase_return'))
            FilledButton.icon(
                icon: const Icon(Icons.payments),
                label: Text(t('تسجيل دفعة|Add payment')),
                onPressed: () async {
                  final isIn = type == 'sale' || type == 'purchase_return';
                  await showVoucher(context, isIn ? 'in' : 'out', partyId: i['party_id'] as int, invoiceId: i['id'] as int, amount: rem);
                  _load();
                }),
          if (st == 'posted' && (type == 'sale' || type == 'purchase'))
            OutlinedButton.icon(icon: const Icon(Icons.undo), label: Text(t('إنشاء مرتجع|Create return')), onPressed: () => go(context, InvoiceEditor(type: type == 'sale' ? 'sale_return' : 'purchase_return', fromId: i['id'] as int, asReturn: true))),
          if (st == 'open' || st == 'draft')
            FilledButton.icon(
                icon: const Icon(Icons.transform),
                label: Text(t('تحويل إلى فاتورة|Convert to invoice')),
                onPressed: () => go(context, InvoiceEditor(type: type == 'purchase_order' ? 'purchase' : 'sale', fromId: i['id'] as int, convert: true))),
          if (st != 'cancelled' && st != 'converted' && canAct)
            OutlinedButton.icon(
                icon: const Icon(Icons.cancel, color: Colors.red),
                label: Text(t('إلغاء|Cancel'), style: const TextStyle(color: Colors.red)),
                onPressed: () async {
                  if (!await ask(context, t('إلغاء المستند؟ ستُعكس قيوده وحركات مخزونه وسنداته المرتبطة.|Cancel? Entries, stock moves and linked vouchers will be reversed.')) || !mounted) return;
                  await run(context, () => Trade.cancel(i['id'] as int), ok: t('تم الإلغاء|Cancelled'));
                  _load();
                }),
          OutlinedButton.icon(
              icon: const Icon(Icons.chat),
              label: Text(t('إرسال PDF عبر واتساب|Send PDF via WhatsApp')),
              onPressed: () async {
                final bytes = await _pdf();
                final rem2 = nz(i['total']) - nz(i['paid']);
                final cap = WaTpl.fill(t('مرحبًا {customer_name}، فاتورتك رقم {invoice_number} بإجمالي {amount} {currency}، المتبقي {remaining_balance}. {business_name}|Hello {customer_name}, invoice {invoice_number} total {amount} {currency}, remaining {remaining_balance}. {business_name}'), WaTpl.base(name: '${party!['name']}', invoice: '${i['no']}', amount: fmt(nz(i['total'])), cur: cur, remaining: fmt(rem2 < 0 ? 0 : rem2)));
                if (mounted) await waSendPdf(context, bytes: bytes, filename: '${i['no']}.pdf', phone: '${party!['phone'] ?? ''}', caption: cap, partyId: party!['id'] as int);
              }),
          if ((st == 'posted' || st == 'open' || st == 'draft') && canAct)
            OutlinedButton.icon(icon: const Icon(Icons.edit), label: Text(t('تعديل|Edit')), onPressed: () async {
              if (!await ask(context, t('سيُعدَّل المستند بإلغاء النسخة الحالية (عكس قيودها ومخزونها) وإنشاء نسخة جديدة في خطوة واحدة آمنة، وإن فشل الحفظ تبقى الحالية كما هي. متابعة؟|The document is edited by cancelling the current version and creating a new one in one safe step; if saving fails the current one stays. Continue?')) || !mounted) return;
              await go(context, InvoiceEditor(type: type, fromId: i['id'] as int, editId: i['id'] as int));
              _load();
            }),
          OutlinedButton.icon(icon: const Icon(Icons.copy), label: Text(t('نسخ|Duplicate')), onPressed: () => go(context, InvoiceEditor(type: type, fromId: i['id'] as int))),
        ]),
      ]),
    );
  }

  Widget _tot(String k, double v, String cur, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(children: [Expanded(child: Text(k, style: TextStyle(fontWeight: bold ? FontWeight.bold : null))), Text('${fmt(v)} $cur', style: TextStyle(fontWeight: bold ? FontWeight.bold : null), textDirection: TextDirection.ltr)]));
}

// ───────────────────────── نقطة البيع POS ─────────────────────────
class PosScreen extends StatefulWidget {
  const PosScreen({super.key});
  @override
  State<PosScreen> createState() => _PosState();
}

class _PosState extends State<PosScreen> {
  final search = TextEditingController(), disc = TextEditingController(), coupon = TextEditingController();
  List<Rw> prods = [];
  final cart = <LineIn>[];
  Rw? party;
  Rw? shift;
  int wh = 1;
  Rw? couponRow;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    wh = await defaultWh();
    party = (await DB.db.query('parties', where: 'id=1')).first;
    shift = await Shifts.current();
    await _load('');
    if (Cfg.on('pos_shift') && shift == null && mounted) {
      await openShiftDialog(context);
      shift = await Shifts.current();
    }
    if (mounted) setState(() {});
  }

  Future<void> _load(String q) async {
    prods = await DB.db.query('products', where: 'deleted=0 AND (name LIKE ? OR barcode LIKE ? OR sku LIKE ? OR category LIKE ?)', whereArgs: ['%$q%', '%$q%', '%$q%', '%$q%'], orderBy: 'name', limit: 60);
    if (mounted) setState(() {});
  }

  void _add(Rw p) {
    final price = (party?['tier'] == 'wholesale' && nz(p['price2']) > 0) ? nz(p['price2']) : nz(p['price']);
    final ex = cart.indexWhere((l) => l.pid == p['id']);
    setState(() {
      if (ex >= 0) {
        cart[ex].qty += 1;
      } else {
        cart.add(LineIn(pid: p['id'] as int, name: '${p['name']}', price: price, taxFree: nz(p['tax_free']) == 1, unitName: '${p['unit'] ?? ''}'));
      }
    });
  }

  Future<void> _submit(String v) async {
    final s = v.trim();
    if (s.isEmpty) return;
    final r = await DB.db.query('products', where: 'deleted=0 AND (barcode=? OR sku=?)', whereArgs: [s, s], limit: 1);
    if (r.isNotEmpty) {
      _add(r.first);
      search.clear();
      _load('');
    }
  }

  double get sub => cart.fold(0.0, (a, l) => a + l.total);
  double get taxable => cart.where((l) => !l.taxFree).fold(0.0, (a, l) => a + l.total);
  double get couponDisc {
    if (couponRow == null) return 0;
    final d = jsonDecode('${couponRow!['data']}') as Map<String, dynamic>;
    return sub * (double.tryParse('${d['percent']}') ?? 0) / 100;
  }

  double get dsc => dn(disc.text) + couponDisc;
  double get tax => sub == 0 ? 0 : taxable * ((sub - dsc) / sub) * Cfg.num('tax_pct') / 100;
  double get total => sub - dsc + tax;

  Future<void> _applyCoupon() async {
    final code = coupon.text.trim().toLowerCase();
    if (code.isEmpty) {
      setState(() => couponRow = null);
      return;
    }
    final rows = await DB.db.query('entities', where: "type='coupon' AND deleted=0 AND status='active'");
    Rw? found;
    for (final r in rows) {
      final d = jsonDecode('${r['data']}') as Map<String, dynamic>;
      if ('${d['code']}'.toLowerCase() == code) {
        final exp = '${d['expires'] ?? ''}';
        final minT = double.tryParse('${d['min_total']}') ?? 0;
        if (exp.isNotEmpty && exp.compareTo(today()) < 0) {
          if (mounted) toast(context, t('الكوبون منتهي|Coupon expired'), err: true);
          return;
        }
        if (sub < minT) {
          if (mounted) toast(context, t('الحد الأدنى للكوبون ${fmt(minT)}|Coupon minimum ${fmt(minT)}'), err: true);
          return;
        }
        found = r;
      }
    }
    if (found == null && mounted) toast(context, t('كوبون غير صالح|Invalid coupon'), err: true);
    setState(() => couponRow = found);
  }

  Future<void> _hold() async {
    if (cart.isEmpty) return;
    await run(context, () async {
      await Trade.saveInvoice(type: 'sale', date: today(), partyId: party!['id'] as int, whId: wh, cur: Cur.base, rate: 1, lines: cart, discount: dsc, taxPct: Cfg.num('tax_pct'), post: false);
    }, ok: t('تم التعليق|Held'));
    setState(() {
      cart.clear();
      disc.clear();
    });
  }

  Future<void> _resume() async {
    final r = await pick(context, t('الفواتير المعلقة|Held invoices'), (q) => DB.db.rawQuery("SELECT i.*, p.name pname FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='draft' ORDER BY i.id DESC"), (r) => '${r['pname']} · ${fmt(nz(r['total']))}', sub: (r) => '${r['no']} ${r['date']}');
    if (r == null) return;
    final ls = await DB.db.rawQuery('SELECT il.*, p.tax_free FROM inv_lines il LEFT JOIN products p ON p.id=il.product_id WHERE il.invoice_id=?', [r['id']]);
    party = (await DB.db.query('parties', where: 'id=?', whereArgs: [r['party_id']])).first;
    cart
      ..clear()
      ..addAll([for (final l in ls) LineIn(pid: l['product_id'] as int?, name: '${l['name']}', qty: nz(l['qty']), factor: nz(l['factor']) == 0 ? 1 : nz(l['factor']), price: nz(l['price']), disc: nz(l['disc']), taxFree: nz(l['tax_free']) == 1)]);
    await Trade.cancel(r['id'] as int);
    setState(() {});
  }

  Future<void> _pay() async {
    if (cart.isEmpty) return;
    final accs = await DB.db.query('accounts', where: "kind IN ('cash','bank') AND active=1 AND cur=?", whereArgs: [Cur.base], orderBy: 'kind, id');
    if (!mounted) return;
    final ctl = {for (final a in accs) a['id'] as int: TextEditingController()};
    if (accs.isNotEmpty) ctl[accs.first['id'] as int]!.text = total.toStringAsFixed(2);
    final go1 = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
              final paid = ctl.values.fold(0.0, (a, c) => a + dn(c.text));
              final change = paid - total;
              return Padding(
                  padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
                  child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${t('الإجمالي|Total')}: ${fmt(total)} ${Cur.base}', style: Theme.of(ctx).textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    for (final a in accs) fld(ctl[a['id'] as int]!, '${a['name']}', num: true, onChanged: (_) => setS(() {})),
                    kv(t('المدفوع|Paid'), Text(fmt(paid))),
                    kv(change >= 0 ? t('الباقي للعميل|Change') : t('المتبقي آجل|On credit'), Text(fmt(change.abs()), style: const TextStyle(fontWeight: FontWeight.bold))),
                    const SizedBox(height: 8),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('إتمام البيع|Complete sale'))),
                    const SizedBox(height: 16),
                  ])));
            }));
    if (go1 != true || !mounted) return;
    final pm = <PayIn>[];
    var paid = ctl.values.fold(0.0, (a, c) => a + dn(c.text));
    var left = total;
    for (final a in accs) {
      var v = dn(ctl[a['id'] as int]!.text);
      if (v <= 0) continue;
      if (v > left) v = left;
      if (v > 0) pm.add(PayIn(a['id'] as int, v, a['kind'] == 'bank' ? 'transfer' : 'cash'));
      left -= v;
    }
    paid = pm.fold(0.0, (a, b) => a + b.amount);
    if (party!['id'] == 1 && total - paid > 0.005) return toast(context, t('العميل النقدي يجب أن يدفع كامل المبلغ. اختر عميلًا للبيع الآجل.|Cash customer must pay in full. Choose a customer for credit sales.'), err: true);
    try {
      final id = await Trade.saveInvoice(type: 'sale', date: today(), partyId: party!['id'] as int, whId: wh, cur: Cur.base, rate: 1, lines: cart, discount: dsc, taxPct: Cfg.num('tax_pct'), pays: pm, coupon: coupon.text.trim());
      if (couponRow != null) {
        final d = jsonDecode('${couponRow!['data']}') as Map<String, dynamic>;
        d['uses'] = (int.tryParse('${d['uses']}') ?? 0) + 1;
        await DB.db.update('entities', {'data': jsonEncode(d)}, where: 'id=?', whereArgs: [couponRow!['id']]);
      }
      if (!mounted) return;
      if (Trade.warn.isNotEmpty) toast(context, Trade.warn);
      setState(() {
        cart.clear();
        disc.clear();
        coupon.clear();
        couponRow = null;
      });
      await go(context, InvoiceView(id));
      _load(search.text);
    } catch (e) {
      if (mounted) toast(context, errMsg(e), err: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('نقطة البيع|Point of sale')), actions: [
        IconButton(tooltip: t('الفواتير المعلقة|Held'), icon: const Icon(Icons.pause_circle), onPressed: _resume),
        IconButton(
            tooltip: t('الوردية|Shift'),
            icon: Icon(shift == null ? Icons.lock_open : Icons.lock_clock),
            onPressed: () async {
              if (shift == null) {
                await openShiftDialog(context);
              } else {
                await closeShiftDialog(context, shift!);
              }
              shift = await Shifts.current();
              if (mounted) setState(() {});
            }),
      ]),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Row(children: [
              Expanded(child: fld(search, t('بحث أو باركود ثم Enter|Search or barcode + Enter'), onChanged: _load, onSubmit: _submit, suffix: IconButton(icon: const Icon(Icons.qr_code_scanner), onPressed: () async {
                final c = await scanBarcode(context);
                if (c != null) _submit(c);
              }))),
              const SizedBox(width: 6),
              ActionChip(
                  avatar: const Icon(Icons.person, size: 16),
                  label: Text('${party?['name'] ?? ''}'),
                  onPressed: () async {
                    final r = await pick(context, t('العميل|Customer'), (q) => DB.db.query('parties', where: "deleted=0 AND type IN ('customer','both') AND (name LIKE ? OR phone LIKE ?)", whereArgs: ['%$q%', '%$q%'], limit: 50), (r) => '${r['name']}');
                    if (r != null) setState(() => party = r);
                  }),
            ])),
        SizedBox(
            height: 150,
            child: GridView.builder(
                padding: const EdgeInsets.all(6),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 130, mainAxisExtent: 64, crossAxisSpacing: 6, mainAxisSpacing: 6),
                itemCount: prods.length,
                itemBuilder: (_, i) => InkWell(
                    onTap: () => _add(prods[i]),
                    child: Container(
                        decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.all(6),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text('${prods[i]['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)), Text(fmt(nz(prods[i]['price'])), style: const TextStyle(fontWeight: FontWeight.bold))]))))),
        const Divider(height: 1),
        Expanded(
            child: cart.isEmpty
                ? Center(child: Text(t('السلة فارغة — اضغط على منتج|Cart is empty — tap a product')))
                : ListView.builder(
                    itemCount: cart.length,
                    itemBuilder: (_, i) => Dismissible(
                          key: ObjectKey(cart[i]),
                          onDismissed: (_) => setState(() => cart.removeAt(i)),
                          background: Container(color: Colors.red),
                          child: ListTile(
                            dense: true,
                            title: Text(cart[i].name),
                            subtitle: Text('${fmt(cart[i].price)} × ${fmt(cart[i].qty)}'),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => setState(() {
                                    if (cart[i].qty > 1) {
                                      cart[i].qty -= 1;
                                    } else {
                                      cart.removeAt(i);
                                    }
                                  })),
                              Text(fmt(cart[i].total), style: const TextStyle(fontWeight: FontWeight.bold)),
                              IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => setState(() => cart[i].qty += 1)),
                            ]),
                            onTap: () async {
                              final r = await formDialog(context, cart[i].name, [FD('q', t('الكمية|Qty'), type: 'num', init: '${cart[i].qty}'), FD('p', t('السعر|Price'), type: 'num', init: '${cart[i].price}')]);
                              if (r != null) {
                                setState(() {
                                  cart[i].qty = dn(r['q']!) <= 0 ? 1 : dn(r['q']!);
                                  cart[i].price = dn(r['p']!);
                                });
                              }
                            },
                          ),
                        ))),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              Expanded(child: fld(disc, t('خصم|Discount'), num: true, onChanged: (_) => setState(() {}))),
              const SizedBox(width: 6),
              Expanded(child: fld(coupon, t('كوبون|Coupon'), onSubmit: (_) => _applyCoupon(), suffix: IconButton(icon: const Icon(Icons.check), onPressed: _applyCoupon))),
            ])),
        Container(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (dsc > 0 || tax > 0) Text('${t('خصم|Disc')} ${fmt(dsc)} · ${t('ضريبة|VAT')} ${fmt(tax)}', style: const TextStyle(fontSize: 12)),
                Text('${fmt(total)} ${Cur.base}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              ])),
              OutlinedButton(onPressed: cart.isEmpty ? null : _hold, child: Text(t('تعليق|Hold'))),
              const SizedBox(width: 8),
              FilledButton.icon(onPressed: cart.isEmpty ? null : _pay, icon: const Icon(Icons.payments), label: Text(t('دفع|Pay'))),
            ])),
      ]),
    );
  }
}


// ───────────────────────── إتلاف المخزون ─────────────────────────
class _DamageTab extends StatefulWidget {
  const _DamageTab();
  @override
  State<_DamageTab> createState() => _DamageTabState();
}

class _DamageTabState extends State<_DamageTab> {
  Rw? prod;
  String? wh;
  List<List<String>> whs = [];
  final qty = TextEditingController(), reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    opts('SELECT id, name FROM warehouses WHERE active=1').then((v) {
      if (mounted) {
        setState(() {
          whs = v;
          if (v.isNotEmpty) wh = v.first[0];
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(14), children: [
      Text(t('إتلاف أو شطب أصناف تالفة/منتهية: يخرج من المخزون بالتكلفة ويُسجَّل كخسارة بقيد محاسبي.|Write off damaged/expired goods: leaves stock at cost and is posted as a loss.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
      Card(
          child: ListTile(
        leading: const Icon(Icons.inventory_2),
        title: Text(prod == null ? t('اختر الصنف|Choose item') : '${prod!['name']}'),
        onTap: () async {
          final r = await pick(context, t('الصنف|Item'), (q) => DB.db.query('products', where: "deleted=0 AND kind!='service' AND name LIKE ?", whereArgs: ['%$q%'], limit: 50), (r) => '${r['name']}');
          if (r != null) setState(() => prod = r);
        },
      )),
      drop(t('المستودع|Warehouse'), wh, whs, (v) => setState(() => wh = v)),
      fld(qty, t('الكمية التالفة|Damaged quantity'), num: true),
      fld(reason, t('السبب (تلف/انتهاء صلاحية/كسر...)|Reason'), lines: 2),
      FilledButton.icon(
          icon: const Icon(Icons.delete_forever),
          label: Text(t('تنفيذ الإتلاف|Write off')),
          onPressed: () async {
            if (prod == null || wh == null) return toast(context, t('أكمل البيانات|Complete the form'), err: true);
            if (!await ask(context, t('سيتم إخراج الكمية وتسجيل خسارة. متابعة؟|Quantity will be removed and a loss posted. Continue?')) || !mounted) return;
            final ok = await run(context, () => Stock.writeOff(prod!['id'] as int, int.parse(wh!), dn(qty.text), reason.text.trim().isEmpty ? '-' : reason.text.trim()), ok: t('تم الإتلاف|Written off'));
            if (ok) {
              qty.clear();
              reason.clear();
            }
          }),
    ]);
  }
}


Future<void> importDialog(BuildContext c, String kind, String type) async {
  final hint = kind == 'parties'
      ? t('كل سطر: الاسم، الهاتف، النوع (customer/supplier)، التصنيف\nمثال: محمد أحمد، 777000111، customer، جملة|Each line: name, phone, type, category')
      : t('كل سطر: الاسم، الباركود، الوحدة، سعر البيع، التكلفة، الكمية الافتتاحية\nمثال: سكر 1كجم، 6291001، كيس، 900، 700، 50|Each line: name, barcode, unit, price, cost, opening qty');
  final r = await formDialog(c, t('استيراد (الصق الأسطر هنا)|Import (paste rows)'), [FD('text', hint, type: 'area', req: true)]);
  if (r == null || !c.mounted) return;
  await run(c, () async {
    final n = kind == 'parties' ? await Importer.parties(r['text']!, type) : await Importer.products(r['text']!);
    if (c.mounted) toast(c, t('تم استيراد $n سجل — اسحب القائمة للتحديث|Imported $n records — pull to refresh'));
  });
}


// ───────────────────────── أسعار خاصة لعميل ─────────────────────────
class SpecialPricesScreen extends StatelessWidget {
  final int partyId;
  const SpecialPricesScreen(this.partyId, {super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('أسعار خاصة بالعميل|Customer special prices'),
      search: false,
      onAdd: () async {
        final pr = await pick(context, t('المنتج|Product'), (q) => DB.db.query('products', where: 'deleted=0 AND name LIKE ?', whereArgs: ['%$q%'], limit: 50), (r) => '${r['name']}', sub: (r) => fmt(nz(r['price'])));
        if (pr == null || !context.mounted) return;
        final f = await formDialog(context, '${pr['name']}', [FD('p', t('السعر الخاص|Special price'), type: 'num', req: true, init: sv(pr['price']))]);
        if (f == null) return;
        await DB.db.insert('special_prices', {'party_id': partyId, 'product_id': pr['id'], 'price': dn(f['p']!)}, conflictAlgorithm: ConflictAlgorithm.replace);
        await DB.audit(DB.db, 'special_price', '${pr['name']}', f['p'] ?? '');
      },
      load: (_) => DB.db.rawQuery('SELECT s.*, p.name, p.price base FROM special_prices s JOIN products p ON p.id=s.product_id WHERE s.party_id=? ORDER BY p.name', [partyId]),
      item: (c, r, rl) => ListTile(
        title: Text('${r['name']}'),
        subtitle: Text('${t('السعر العادي|Regular')}: ${fmt(nz(r['base']))}'),
        trailing: Text(fmt(nz(r['price'])), style: const TextStyle(fontWeight: FontWeight.bold)),
        onLongPress: () async {
          await DB.db.delete('special_prices', where: 'id=?', whereArgs: [r['id']]);
          rl();
        },
      ),
    );
  }
}
