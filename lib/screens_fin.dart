// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'analytics.dart';
import 'db.dart';
import 'engine.dart';
import 'screens_sys.dart';
import 'screens_trade.dart';
import 'screens_wa.dart';
import 'ui_kit.dart';

Future<void> showVoucher(BuildContext c, String kind, {int? partyId, int? invoiceId, double? amount}) => go(c, VoucherScreen(kind, partyId: partyId, invoiceId: invoiceId, amount: amount));

Future<List<List<String>>> cashOpts() => opts("SELECT id, name||' ('||cur||')' FROM accounts WHERE kind IN ('cash','bank') AND active=1 ORDER BY kind, id");

class VoucherScreen extends StatefulWidget {
  final String kind;
  final int? partyId, invoiceId;
  final double? amount;
  const VoucherScreen(this.kind, {super.key, this.partyId, this.invoiceId, this.amount});
  @override
  State<VoucherScreen> createState() => _VoucherState();
}

class _VoucherState extends State<VoucherScreen> {
  Rw? party;
  String? acc;
  List<List<String>> accs = [];
  List<Rw> bal = [];
  final amt = TextEditingController(), date = TextEditingController(text: today()), note = TextEditingController();
  String method = 'cash';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    accs = await cashOpts();
    if (widget.partyId != null) await _setParty((await DB.db.query('parties', where: 'id=?', whereArgs: [widget.partyId])).first);
    if (widget.amount != null) amt.text = widget.amount!.toStringAsFixed(2);
    if (accs.isNotEmpty) acc = accs.first[0];
    if (mounted) setState(() {});
  }

  Future<void> _setParty(Rw p) async {
    party = p;
    bal = await Acc.partyBalByCur(DB.db, p['id'] as int);
  }

  Future<void> _save() async {
    if (party == null) return toast(context, t('اختر الطرف|Choose a party'), err: true);
    if (acc == null) return toast(context, t('اختر الصندوق/البنك|Choose cash/bank'), err: true);
    final sh = await Shifts.current();
    int? savedPid;
    final ok = await run(context, () async {
      savedPid = await DB.db.transaction<int>((x) => Pay.save(x, kind: widget.kind, partyId: party!['id'] as int, accountId: int.parse(acc!), amount: dn(amt.text), date: date.text, invoiceId: widget.invoiceId, method: method, note: note.text, shiftId: sh?['id'] as int?));
    }, ok: t('تم الحفظ|Saved'));
    if (ok && mounted && widget.kind == 'in' && savedPid != null && Cfg.on('wa_receipt_prompt', true) && '${party?['phone'] ?? ''}'.isNotEmpty) {
      if (await ask(context, t('إرسال إيصال السداد للعميل عبر واتساب؟|Send the payment receipt to the customer via WhatsApp?')) && mounted) {
        await waCompose(context, phone: '${party!['phone']}', text: await waReceiptText(savedPid!), partyId: party!['id'] as int, title: t('إيصال السداد|Payment receipt'));
      }
    }
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isIn = widget.kind == 'in';
    return Scaffold(
      appBar: AppBar(title: Text(isIn ? t('سند قبض|Receipt voucher') : t('سند صرف|Payment voucher'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Card(
            child: ListTile(
          leading: const Icon(Icons.person),
          title: Text(party == null ? t('اختر العميل/المورد|Choose party') : '${party!['name']}'),
          subtitle: party == null ? null : Wrap(spacing: 8, children: [for (final b in bal) Money(nz(b['fx']), cur: '${b['cur']}', signed: true)]),
          onTap: widget.partyId != null
              ? null
              : () async {
                  final p = await pick(context, t('الطرف|Party'), (q) => DB.db.query('parties', where: 'deleted=0 AND (name LIKE ? OR phone LIKE ?)', whereArgs: ['%$q%', '%$q%'], orderBy: 'name', limit: 60), (r) => '${r['name']}', sub: (r) => '${r['phone'] ?? ''}');
                  if (p != null) {
                    await _setParty(p);
                    setState(() {});
                  }
                },
        )),
        if (widget.invoiceId != null) Padding(padding: const EdgeInsets.all(6), child: Text(t('سيُسدَّد على الفاتورة المحددة|Will be applied to the selected invoice'), style: TextStyle(color: Theme.of(context).hintColor))) else Padding(padding: const EdgeInsets.all(6), child: Text(t('يُوزَّع تلقائيًا على أقدم الفواتير المفتوحة بنفس العملة|Auto-allocated to the oldest open invoices in the same currency'), style: TextStyle(color: Theme.of(context).hintColor))),
        drop(isIn ? t('إلى (صندوق/بنك)|Into (cash/bank)') : t('من (صندوق/بنك)|From (cash/bank)'), acc, accs, (v) => setState(() => acc = v)),
        fld(amt, t('المبلغ (بعملة الحساب)|Amount (account currency)'), num: true),
        dateFld(context, date, t('التاريخ|Date')),
        drop(t('طريقة الدفع|Method'), method, [
          ['cash', t('نقد|Cash')],
          ['card', t('بطاقة|Card')],
          ['transfer', t('تحويل بنكي|Bank transfer')],
          ['wallet', t('محفظة إلكترونية|E-wallet')],
          ['cheque', t('شيك|Cheque')]
        ], (v) => setState(() => method = v ?? 'cash')),
        fld(note, t('ملاحظات|Notes'), lines: 2),
        const SizedBox(height: 10),
        FilledButton.icon(onPressed: busy ? null : _save, icon: const Icon(Icons.check), label: Text(t('حفظ السند|Save voucher'))),
      ]),
    );
  }
}

// ───────────────────────── كشف حساب (دفتر أستاذ لحساب) ─────────────────────────
class LedgerScreen extends StatefulWidget {
  final int accId;
  const LedgerScreen(this.accId, {super.key});
  @override
  State<LedgerScreen> createState() => _LedgerState();
}

class _LedgerState extends State<LedgerScreen> {
  final from = TextEditingController(text: '${DateTime.now().year}-01-01'), to = TextEditingController(text: today());
  Rw? acc;
  List<Rw> rows = [];
  double open = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    acc = await Acc.row(DB.db, widget.accId);
    open = await Acc.bal(DB.db, widget.accId, to: DateTime.tryParse(from.text)?.subtract(const Duration(days: 1)).toIso8601String().substring(0, 10) ?? '1900-01-01');
    rows = await DB.db.rawQuery('SELECT e.date,e.no,e.memo,l.debit,l.credit,l.fx,l.cur,pa.name pname FROM lines l JOIN entries e ON e.id=l.entry_id LEFT JOIN parties pa ON pa.id=l.party_id WHERE l.account_id=? AND e.date>=? AND e.date<=? ORDER BY e.date,e.id,l.id', [widget.accId, from.text, to.text]);
    if (mounted) setState(() {});
  }

  String _csv() {
    final b = StringBuffer('\uFEFFdate,no,memo,debit,credit,balance\n');
    var run = open;
    for (final r in rows) {
      run += nz(r['debit']) - nz(r['credit']);
      b.writeln('${r['date']},${r['no']},"${r['memo'] ?? ''}",${r['debit']},${r['credit']},$run');
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    var run = open;
    final tiles = <Widget>[];
    for (final r in rows) {
      run += nz(r['debit']) - nz(r['credit']);
      tiles.add(ListTile(
        dense: true,
        title: Text('${r['memo'] ?? ''}${r['pname'] != null ? ' - ${r['pname']}' : ''}'),
        subtitle: Text('${r['date']} · ${r['no']}'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(nz(r['debit']) > 0 ? '+${fmt(nz(r['debit']))}' : '-${fmt(nz(r['credit']))}', style: TextStyle(color: nz(r['debit']) > 0 ? Colors.green.shade700 : Colors.red.shade700), textDirection: TextDirection.ltr),
          Text(fmt(run), style: const TextStyle(fontSize: 11), textDirection: TextDirection.ltr),
        ]),
      ));
    }
    final cashAcc = acc != null && (acc!['kind'] == 'cash' || acc!['kind'] == 'bank');
    return Scaffold(
      appBar: AppBar(title: Text(acc == null ? '' : '${acc!['code']} ${acc!['name']}'), actions: [
        IconButton(icon: const Icon(Icons.ios_share), onPressed: () async => shareFile(await writeTemp('ledger.csv', _csv()))),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(8), child: Row(children: [
          Expanded(child: dateFld(context, from, t('من|From'), onPick: _load)),
          const SizedBox(width: 8),
          Expanded(child: dateFld(context, to, t('إلى|To'), onPick: _load)),
        ])),
        ListTile(dense: true, title: Text(t('رصيد افتتاحي (بالأساسية)|Opening (base)')), trailing: Money(open)),
        Expanded(child: ListView(children: tiles)),
        Container(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: ListTile(
                title: Text(t('الرصيد الختامي (بالأساسية)|Closing (base)')),
                subtitle: cashAcc ? FutureBuilder<List<Rw>>(future: Acc.cashAccounts(DB.db), builder: (_, s) => Text(s.hasData ? '${t('بعملة الحساب|In account currency')}: ${fmt(nz(s.data!.firstWhere((e) => e['id'] == widget.accId, orElse: () => {'fx': 0})['fx']))} ${acc!['cur']}' : '')) : null,
                trailing: Money(run, style: const TextStyle(fontWeight: FontWeight.bold)))),
      ]),
    );
  }
}

// ───────────────────────── الصناديق والبنوك ─────────────────────────
class CashScreen extends StatelessWidget {
  const CashScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: Text(t('الصناديق والبنوك|Cash & banks')), bottom: TabBar(tabs: [Tab(text: t('الحسابات|Accounts')), Tab(text: t('السندات|Vouchers'))])),
        body: TabBarView(children: [_Balances(), _Vouchers()]),
      ),
    );
  }
}

class _Balances extends StatelessWidget {
  Future<void> _transfer(BuildContext c) async {
    final o = await cashOpts();
    if (o.length < 2) return toast(c, t('أضف حسابين على الأقل|Add at least two accounts'), err: true);
    final r = await formDialog(c, t('تحويل بين الحسابات|Transfer between accounts'), [
      FD('from', t('من|From'), type: 'drop', opts: o),
      FD('to', t('إلى|To'), type: 'drop', opts: o, init: o[1][0]),
      FD('amt', t('المبلغ المُرسل|Amount sent'), type: 'num', req: true),
      FD('amt2', t('المبلغ المستلم (اتركه فارغًا لنفس العملة أو للحساب بسعر الصرف)|Amount received (leave empty to convert by rates)'), type: 'num'),
      FD('date', t('التاريخ|Date'), type: 'date', init: today()),
      FD('memo', t('ملاحظة|Note')),
    ]);
    if (r == null || !c.mounted) return;
    await run(c, () async {
      final f = int.parse(r['from']!), tt = int.parse(r['to']!);
      final amt = dn(r['amt']!);
      var amt2 = dn(r['amt2']!);
      if (amt2 <= 0) {
        final fa = await Acc.row(DB.db, f), ta = await Acc.row(DB.db, tt);
        final cf = '${fa['cur']}', ct = '${ta['cur']}';
        amt2 = cf == ct ? amt : amt * await Cur.rate(DB.db, cf) / await Cur.rate(DB.db, ct);
      }
      await Fin.transfer(from: f, to: tt, amount: amt, amountTo: amt2, date: r['date'], memo: r['memo'] ?? '');
    }, ok: t('تم التحويل|Transferred'));
  }

  Future<void> _addAcc(BuildContext c) async {
    final cu = await opts("SELECT code, code||' - '||name FROM currencies WHERE active=1");
    final r = await formDialog(c, t('حساب جديد|New account'), [
      FD('name', t('الاسم|Name'), req: true),
      FD('kind', t('النوع|Type'), type: 'drop', opts: [['cash', t('صندوق|Cash box')], ['bank', t('حساب بنكي|Bank account')]]),
      FD('cur', t('العملة|Currency'), type: 'drop', opts: cu, init: Cur.base),
    ]);
    if (r == null || !c.mounted) return;
    await run(c, () async {
      final prefix = r['kind'] == 'cash' ? '11' : '12';
      final mx = await DB.db.rawQuery("SELECT MAX(CAST(code AS INTEGER)) m FROM accounts WHERE code LIKE '$prefix%' AND LENGTH(code)=4");
      final next = ((mx.first['m'] as int?) ?? int.parse('${prefix}00')) + 10;
      final parent = await Acc.id(DB.db, '1000');
      await DB.db.insert('accounts', {'code': '$next', 'name': r['name'], 'type': 'asset', 'parent_id': parent, 'kind': r['kind'], 'cur': r['cur']});
      await DB.audit(DB.db, 'add_account', '$next', '${r['name']}');
    });
  }

  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      search: false,
      load: (_) => Acc.cashAccounts(DB.db),
      onAdd: () => _addAcc(context),
      header: Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            ActionChip(avatar: const Icon(Icons.south_west, size: 16), label: Text(t('قبض|Receive')), onPressed: () => showVoucher(context, 'in')),
            ActionChip(avatar: const Icon(Icons.north_east, size: 16), label: Text(t('صرف|Pay')), onPressed: () => showVoucher(context, 'out')),
            ActionChip(avatar: const Icon(Icons.swap_horiz, size: 16), label: Text(t('تحويل / إيداع / سحب|Transfer / deposit / withdraw')), onPressed: () => _transfer(context)),
          ])),
      item: (c, r, rl) => ListTile(
        leading: Icon(r['kind'] == 'bank' ? Icons.account_balance : Icons.payments),
        title: Text('${r['name']}'),
        subtitle: Text('${r['cur']} · ${r['code']}'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Money(nz(r['fx']), cur: '${r['cur']}', signed: true, style: const TextStyle(fontWeight: FontWeight.bold)),
          if ('${r['cur']}' != Cur.base) Money(nz(r['base']), style: const TextStyle(fontSize: 11)),
        ]),
        onTap: () => go(c, LedgerScreen(r['id'] as int)),
      ),
    );
  }
}

class _Vouchers extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      load: (q) => DB.db.rawQuery("SELECT p.*, pa.name pname, a.name aname FROM payments p JOIN parties pa ON pa.id=p.party_id JOIN accounts a ON a.id=p.account_id WHERE (pa.name LIKE ? OR p.no LIKE ? OR CAST(p.amount AS TEXT) LIKE ?) ORDER BY p.id DESC LIMIT 200", ['%$q%', '%$q%', '%$q%']),
      item: (c, r, rl) => ListTile(
        leading: Icon(r['kind'] == 'in' ? Icons.south_west : Icons.north_east, color: r['kind'] == 'in' ? Colors.green : Colors.red),
        title: Text('${r['pname']}'),
        subtitle: Text('${r['no']} · ${r['date']} · ${r['aname']}'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Money(nz(r['amount']), cur: '${r['cur']}', style: TextStyle(decoration: r['status'] == 'cancelled' ? TextDecoration.lineThrough : null)),
          if (r['status'] == 'cancelled') statusChip(statusName('cancelled'), color: Colors.red),
        ]),
        onLongPress: r['status'] == 'cancelled' || !can('finance')
            ? null
            : () async {
                if (await ask(c, t('إلغاء هذا السند؟ سيتم عكس قيده.|Cancel this voucher? Its entry will be reversed.'))) {
                  if (c.mounted) await run(c, () => DB.db.transaction<void>((x) => Pay.cancel(x, r['id'] as int)), ok: t('تم الإلغاء|Cancelled'));
                  rl();
                }
              },
      ),
    );
  }
}

// ───────────────────────── الديون والأقساط ─────────────────────────
class DebtsScreen extends StatelessWidget {
  const DebtsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(title: Text(t('الديون والأقساط|Debts & installments')), bottom: TabBar(isScrollable: true, tabs: [Tab(text: t('لنا|Owed to us')), Tab(text: t('علينا|We owe')), Tab(text: t('الأعمار|Aging')), Tab(text: t('الأقساط|Installments'))])),
        body: TabBarView(children: [_DebtList(true), _DebtList(false), const _Aging(), _Installments()]),
      ),
    );
  }
}

class _DebtList extends StatelessWidget {
  final bool owed;
  const _DebtList(this.owed);
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      load: (q) => DB.db.rawQuery(
          "SELECT p.id,p.name,p.phone,l.cur, SUM(l.fx) fx, SUM(l.debit-l.credit) base FROM parties p JOIN lines l ON l.party_id=p.id WHERE p.deleted=0 AND p.name LIKE ? GROUP BY p.id,l.cur HAVING ${owed ? 'fx>0.005' : 'fx<-0.005'} ORDER BY ABS(base) DESC",
          ['%$q%']),
      item: (c, r, rl) {
        final amt = nz(r['fx']).abs();
        return ListTile(
          title: Text('${r['name']}'),
          subtitle: Text('${r['phone'] ?? ''}'),
          trailing: Money(amt, cur: '${r['cur']}', style: TextStyle(fontWeight: FontWeight.bold, color: owed ? Colors.green.shade700 : Colors.red.shade700)),
          onTap: () => go(c, PartyDetail(r['id'] as int)),
          onLongPress: () => showModalBottomSheet(
              context: c,
              builder: (ctx) => SafeArea(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(leading: const Icon(Icons.payments), title: Text(owed ? t('تحصيل|Collect') : t('سداد|Pay')), onTap: () async {
                      Navigator.pop(ctx);
                      await showVoucher(c, owed ? 'in' : 'out', partyId: r['id'] as int);
                      rl();
                    }),
                    if (owed)
                      ListTile(leading: const Icon(Icons.chat), title: Text(t('تذكير واتساب|WhatsApp reminder')), onTap: () async {
                        Navigator.pop(ctx);
                        final msg = Wa.fill(Wa.tpl('tpl_debt'), {'name': '${r['name']}', 'amount': fmt(amt), 'cur': '${r['cur']}'});
                        await run(c, () => Wa.send(partyId: r['id'] as int, phoneRaw: '${r['phone'] ?? ''}', body: msg, kind: 'debt'));
                      }),
                  ]))),
        );
      },
    );
  }
}

class _Aging extends StatelessWidget {
  const _Aging();
  @override
  Widget build(BuildContext context) => FutureBuilder<Rpt>(future: Rep.run('aging', '2000-01-01', today()), builder: (_, s) => s.hasData ? RptBody(s.data!) : (s.hasError ? Center(child: Text(errMsg(s.error!))) : const Center(child: CircularProgressIndicator())));
}

class _Installments extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      load: (q) => DB.db.rawQuery("SELECT i.*, p.name, p.phone, inv.no FROM installments i JOIN parties p ON p.id=i.party_id JOIN invoices inv ON inv.id=i.invoice_id WHERE i.status='open' AND p.name LIKE ? ORDER BY i.due", ['%$q%']),
      item: (c, r, rl) {
        final rem = nz(r['amount']) - nz(r['paid']);
        final late = '${r['due']}'.compareTo(today()) < 0;
        return ListTile(
          leading: Icon(Icons.event, color: late ? Colors.red : null),
          title: Text('${r['name']} · ${r['no']}'),
          subtitle: Text('${t('الاستحقاق|Due')}: ${r['due']} · ${r['note'] ?? ''}'),
          trailing: Money(rem, cur: '${r['cur']}'),
          onTap: () => showModalBottomSheet(
              context: c,
              builder: (ctx) => SafeArea(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(leading: const Icon(Icons.payments), title: Text(t('تحصيل القسط|Collect')), onTap: () async {
                      Navigator.pop(ctx);
                      await showVoucher(c, 'in', partyId: r['party_id'] as int, invoiceId: r['invoice_id'] as int, amount: rem);
                      rl();
                    }),
                    ListTile(leading: const Icon(Icons.update), title: Text(t('إعادة جدولة / تأجيل|Reschedule / postpone')), onTap: () async {
                      Navigator.pop(ctx);
                      final f = await formDialog(c, t('موعد جديد|New due date'), [FD('due', t('تاريخ الاستحقاق|Due date'), type: 'date', init: '${r['due']}')]);
                      if (f != null) {
                        await DB.db.update('installments', {'due': f['due']}, where: 'id=?', whereArgs: [r['id']]);
                        await DB.audit(DB.db, 'reschedule', '${r['no']}', '${r['due']} → ${f['due']}');
                        rl();
                      }
                    }),
                    ListTile(leading: const Icon(Icons.chat), title: Text(t('تذكير واتساب|WhatsApp reminder')), onTap: () async {
                      Navigator.pop(ctx);
                      final msg = Wa.fill(Wa.tpl('tpl_due'), {'name': '${r['name']}', 'amount': fmt(rem), 'cur': '${r['cur']}', 'due': '${r['due']}'});
                      await run(c, () => Wa.send(partyId: r['party_id'] as int, phoneRaw: '${r['phone'] ?? ''}', body: msg, kind: 'due'));
                    }),
                  ]))),
        );
      },
    );
  }
}

// ───────────────────────── العملات ─────────────────────────
class CurrenciesScreen extends StatelessWidget {
  const CurrenciesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('العملات وأسعار الصرف|Currencies & rates'),
      search: false,
      load: (_) => DB.db.rawQuery("SELECT c.*, (SELECT rate FROM rates WHERE code=c.code ORDER BY id DESC LIMIT 1) rate, (SELECT buy FROM rates WHERE code=c.code ORDER BY id DESC LIMIT 1) buy, (SELECT sell FROM rates WHERE code=c.code ORDER BY id DESC LIMIT 1) sell, (SELECT date FROM rates WHERE code=c.code ORDER BY id DESC LIMIT 1) rdate FROM currencies c ORDER BY c.code"),
      onAdd: () async {
        final r = await formDialog(context, t('عملة جديدة|New currency'), [FD('code', t('الرمز (مثل QAR)|Code (e.g. QAR)'), req: true), FD('name', t('الاسم|Name'), req: true), FD('symbol', t('الرمز المختصر|Symbol'))]);
        if (r == null) return;
        await DB.db.insert('currencies', {'code': r['code']!.toUpperCase(), 'name': r['name'], 'symbol': r['symbol']}, conflictAlgorithm: ConflictAlgorithm.ignore);
      },
      item: (c, r, rl) {
        final isBase = r['code'] == Cur.base;
        return ListTile(
          leading: CircleAvatar(child: Text('${r['symbol'] ?? r['code']}', style: const TextStyle(fontSize: 12))),
          title: Text('${r['code']} - ${r['name']}'),
          subtitle: Text(isBase ? t('العملة الأساسية|Base currency') : (r['rate'] == null ? t('لا يوجد سعر صرف|No rate set') : '${t('شراء|Buy')} ${fmt(nz(r['buy']), 4)} · ${t('بيع|Sell')} ${fmt(nz(r['sell']), 4)} · ${r['rdate']}')),
          trailing: isBase ? null : Text(r['rate'] == null ? '—' : fmt(nz(r['rate']), 4), style: const TextStyle(fontWeight: FontWeight.bold), textDirection: TextDirection.ltr),
          onTap: isBase
              ? null
              : () async {
                  final f = await formDialog(c, '${t('سعر صرف|Rate')} ${r['code']} (1 ${r['code']} = ? ${Cur.base})', [
                    FD('buy', t('سعر الشراء|Buy rate'), type: 'num', init: sv(r['buy']), req: true),
                    FD('sell', t('سعر البيع|Sell rate'), type: 'num', init: sv(r['sell']), req: true),
                  ]);
                  if (f == null) return;
                  final b = dn(f['buy']!), s = dn(f['sell']!);
                  if (b <= 0 || s <= 0) return toast(c, t('سعر غير صالح|Invalid rate'), err: true);
                  await DB.db.insert('rates', {'code': r['code'], 'rate': (b + s) / 2, 'buy': b, 'sell': s, 'date': today()});
                  await DB.audit(DB.db, 'rate_change', '${r['code']}', '$b / $s');
                  rl();
                },
          onLongPress: () async {
            final h = await DB.db.query('rates', where: 'code=?', whereArgs: [r['code']], orderBy: 'id DESC', limit: 30);
            if (!c.mounted) return;
            showModalBottomSheet(context: c, builder: (_) => ListView(children: [for (final x in h) ListTile(dense: true, title: Text('${x['date']}'), trailing: Text('${fmt(nz(x['buy']), 4)} / ${fmt(nz(x['sell']), 4)}', textDirection: TextDirection.ltr))]));
          },
        );
      },
    );
  }
}

// ───────────────────────── المصروفات والإيرادات ─────────────────────────
class ExpensesScreen extends StatelessWidget {
  const ExpensesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(title: Text(t('المصروفات والإيرادات|Expenses & revenue')), bottom: TabBar(isScrollable: true, tabs: [Tab(text: t('المصروفات|Expenses')), Tab(text: t('الإيرادات|Revenue')), Tab(text: t('المتكررة|Recurring')), Tab(text: t('الميزانيات|Budgets'))])),
        body: TabBarView(children: [_EntryList('expense'), _EntryList('revenue'), _RecurringList(), _Budgets()]),
      ),
    );
  }
}

Future<void> addExpense(BuildContext c, String kind) async {
  final accs = await opts("SELECT id, code||' - '||name FROM accounts WHERE type=? AND parent_id IS NOT NULL AND active=1 ORDER BY code", [kind == 'expense' ? 'expense' : 'revenue']);
  final cash = await cashOpts();
  final proj = await opts("SELECT id, name FROM projects WHERE status='active'");
  if (cash.isEmpty) return;
  final r = await formDialog(c, kind == 'expense' ? t('تسجيل مصروف|Add expense') : t('تسجيل إيراد|Add revenue'), [
    FD('acc', t('البند / الحساب|Category'), type: 'drop', opts: accs),
    FD('pay', kind == 'expense' ? t('يُدفع من|Paid from') : t('يُودَع في|Deposited to'), type: 'drop', opts: cash),
    FD('amt', t('المبلغ (بعملة الحساب)|Amount (account currency)'), type: 'num', req: true),
    FD('date', t('التاريخ|Date'), type: 'date', init: today()),
    FD('memo', t('الوصف|Description'), req: true),
    FD('proj', t('المشروع|Project'), type: 'drop', opts: [['', t('— بدون —|— none —')], ...proj]),
    FD('rec', t('تكرار شهري|Repeat monthly'), type: 'drop', opts: [['0', t('لا|No')], ['1', t('نعم|Yes')]]),
  ]);
  if (r == null || !c.mounted) return;
  await run(c, () async {
    final amt = dn(r['amt']!);
    await Fin.expense(kind: kind, acc: int.parse(r['acc']!), payAcc: int.parse(r['pay']!), amount: amt, date: r['date'], memo: r['memo']!, project: (r['proj'] ?? '').isEmpty ? null : int.parse(r['proj']!));
    if (r['rec'] == '1') {
      final d = DateTime.tryParse(r['date']!) ?? DateTime.now();
      await DB.db.insert('recurring', {'kind': kind, 'acc_id': int.parse(r['acc']!), 'pay_id': int.parse(r['pay']!), 'amount': amt, 'day': d.day > 28 ? 28 : d.day, 'memo': r['memo'], 'last_run': r['date']!.substring(0, 7)});
    }
    if (Trade.warn.isNotEmpty && c.mounted) toast(c, Trade.warn);
  }, ok: t('تم الحفظ|Saved'));
}

class _EntryList extends StatelessWidget {
  final String kind;
  const _EntryList(this.kind);
  @override
  Widget build(BuildContext context) {
    final ty = kind == 'expense' ? 'expense' : 'revenue';
    return Lst(
      title: '',
      embedded: true,
      onAdd: () => addExpense(context, kind),
      load: (q) => DB.db.rawQuery(
          "SELECT e.id,e.date,e.no,e.memo,e.status, (SELECT IFNULL(SUM(CASE WHEN a.type='expense' THEN l.debit-l.credit ELSE l.credit-l.debit END),0) FROM lines l JOIN accounts a ON a.id=l.account_id WHERE l.entry_id=e.id AND a.type=?) amt, (SELECT a.name FROM lines l JOIN accounts a ON a.id=l.account_id WHERE l.entry_id=e.id AND a.type=? LIMIT 1) cat FROM entries e WHERE e.type=? AND (e.memo LIKE ? OR cat LIKE ?) ORDER BY e.date DESC, e.id DESC LIMIT 300",
          [ty, ty, kind, '%$q%', '%$q%']),
      item: (c, r, rl) => ListTile(
        title: Text('${r['cat'] ?? ''} · ${r['memo'] ?? ''}'),
        subtitle: Text('${r['date']} · ${r['no']}'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Money(nz(r['amt']), style: TextStyle(decoration: r['status'] == 'reversed' ? TextDecoration.lineThrough : null)), if (r['status'] == 'reversed') statusChip(t('معكوس|Reversed'), color: Colors.red)]),
        onLongPress: r['status'] == 'reversed' || !can('finance')
            ? null
            : () async {
                if (await ask(c, t('عكس هذه العملية بقيد عكسي؟|Reverse this entry?'))) {
                  if (c.mounted) await run(c, () => DB.db.transaction<void>((x) async {
                        await Acc.reverse(x, r['id'] as int);
                        await DB.audit(x, 'reverse_entry', '${r['no']}', '');
                      }));
                  rl();
                }
              },
      ),
    );
  }
}

class _RecurringList extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      search: false,
      load: (_) => DB.db.rawQuery('SELECT r.*, a.name aname FROM recurring r JOIN accounts a ON a.id=r.acc_id'),
      item: (c, r, rl) => SwitchListTile(
        title: Text('${r['aname']} · ${r['memo'] ?? ''}'),
        subtitle: Text('${fmt(nz(r['amount']))} · ${t('يوم|day')} ${r['day']} · ${t('آخر تنفيذ|last')} ${r['last_run'] ?? '-'}'),
        value: r['active'] == 1,
        onChanged: (v) async {
          await DB.db.update('recurring', {'active': v ? 1 : 0}, where: 'id=?', whereArgs: [r['id']]);
          rl();
        },
      ),
    );
  }
}

class _Budgets extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ms = '${today().substring(0, 8)}01';
    return Lst(
      title: '',
      embedded: true,
      search: false,
      load: (_) async {
        final r = await DB.db.query('accounts', where: "type='expense' AND parent_id IS NOT NULL", orderBy: 'code');
        final out = <Rw>[];
        for (final a in r) {
          out.add({...a, 'spent': await Acc.bal(DB.db, a['id'] as int, from: ms, to: today())});
        }
        return out;
      },
      item: (c, r, rl) {
        final b = nz(r['budget']), s = nz(r['spent']);
        return ListTile(
          title: Text('${r['name']}'),
          subtitle: b > 0 ? LinearProgressIndicator(value: (s / b).clamp(0, 1).toDouble(), color: s > b ? Colors.red : null) : Text(t('بدون ميزانية|No budget')),
          trailing: Text('${fmt(s)} / ${b > 0 ? fmt(b) : '∞'}', textDirection: TextDirection.ltr),
          onTap: () async {
            final f = await formDialog(c, '${t('ميزانية شهرية|Monthly budget')}: ${r['name']}', [FD('b', t('الميزانية الشهرية (0 = بلا حد)|Monthly budget (0 = none)'), type: 'num', init: sv(r['budget']))]);
            if (f == null) return;
            await DB.db.update('accounts', {'budget': dn(f['b']!)}, where: 'id=?', whereArgs: [r['id']]);
            rl();
          },
        );
      },
    );
  }
}

// ───────────────────────── المحاسبة العامة ─────────────────────────
class AccountingScreen extends StatelessWidget {
  const AccountingScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(title: Text(t('المحاسبة العامة|General ledger')), bottom: TabBar(tabs: [Tab(text: t('شجرة الحسابات|Accounts')), Tab(text: t('القيود|Journal')), Tab(text: t('الفترات|Periods'))])),
        body: TabBarView(children: [_Coa(), _Journal(), _Periods()]),
      ),
    );
  }
}

class _Coa extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      load: (q) => DB.db.rawQuery("SELECT a.*, IFNULL((SELECT SUM(debit-credit) FROM lines WHERE account_id=a.id),0) b FROM accounts a WHERE a.name LIKE ? OR a.code LIKE ? ORDER BY a.code", ['%$q%', '%$q%']),
      onAdd: () async {
        final heads = await opts("SELECT id, code||' - '||name FROM accounts ORDER BY code");
        final r = await formDialog(context, t('حساب جديد|New account'), [
          FD('code', t('الكود (فريد)|Code (unique)'), req: true),
          FD('name', t('الاسم|Name'), req: true),
          FD('type', t('النوع|Type'), type: 'drop', opts: [['asset', t('أصول|Asset')], ['liability', t('خصوم|Liability')], ['equity', t('حقوق ملكية|Equity')], ['revenue', t('إيرادات|Revenue')], ['expense', t('مصروفات|Expense')]]),
          FD('parent', t('الحساب الأب|Parent'), type: 'drop', opts: [['', t('— رئيسي —|— root —')], ...heads]),
        ]);
        if (r == null || !context.mounted) return;
        await run(context, () async {
          await DB.db.insert('accounts', {'code': r['code'], 'name': r['name'], 'type': r['type'], 'parent_id': (r['parent'] ?? '').isEmpty ? null : int.parse(r['parent']!)});
          await DB.audit(DB.db, 'add_account', '${r['code']}', '${r['name']}');
        });
      },
      item: (c, r, rl) {
        final head = r['parent_id'] == null;
        return ListTile(
          dense: true,
          contentPadding: EdgeInsetsDirectional.only(start: head ? 12 : 32, end: 12),
          title: Text('${r['code']}  ${r['name']}', style: TextStyle(fontWeight: head ? FontWeight.bold : FontWeight.normal)),
          trailing: Money(nz(r['b']), signed: false),
          onTap: () => go(c, LedgerScreen(r['id'] as int)),
        );
      },
    );
  }
}

class _Journal extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      onAdd: () async {
        await go(context, const JournalForm());
      },
      load: (q) => DB.db.rawQuery("SELECT e.*, (SELECT IFNULL(SUM(debit),0) FROM lines WHERE entry_id=e.id) amt FROM entries e WHERE e.memo LIKE ? OR e.no LIKE ? OR CAST((SELECT SUM(debit) FROM lines WHERE entry_id=e.id) AS TEXT) LIKE ? ORDER BY e.date DESC, e.id DESC LIMIT 300", ['%$q%', '%$q%', '%$q%']),
      item: (c, r, rl) => ListTile(
        title: Text('${r['memo'] ?? ''}'),
        subtitle: Text('${r['no']} · ${r['date']} · ${r['type']}'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Money(nz(r['amt'])), if (r['status'] == 'reversed') statusChip(t('معكوس|Reversed'), color: Colors.red)]),
        onTap: () async {
          final ls = await DB.db.rawQuery('SELECT l.*, a.code, a.name, pa.name pname FROM lines l JOIN accounts a ON a.id=l.account_id LEFT JOIN parties pa ON pa.id=l.party_id WHERE l.entry_id=?', [r['id']]);
          if (!c.mounted) return;
          showModalBottomSheet(
              context: c,
              isScrollControlled: true,
              builder: (ctx) => SafeArea(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(title: Text('${r['no']} · ${r['date']}'), subtitle: Text('${r['memo'] ?? ''}\n${t('بواسطة|By')}: ${r['user']}')),
                    for (final l in ls)
                      ListTile(dense: true, title: Text('${l['code']} ${l['name']}${l['pname'] != null ? ' (${l['pname']})' : ''}'), trailing: Text(nz(l['debit']) > 0 ? '${t('مدين|Dr')} ${fmt(nz(l['debit']))}' : '${t('دائن|Cr')} ${fmt(nz(l['credit']))}', textDirection: TextDirection.ltr)),
                    if (r['status'] == 'posted' && can('finance'))
                      Padding(
                          padding: const EdgeInsets.all(10),
                          child: OutlinedButton.icon(
                              icon: const Icon(Icons.undo),
                              label: Text(t('عكس القيد|Reverse entry')),
                              onPressed: () async {
                                Navigator.pop(ctx);
                                if (await ask(c, t('عكس القيد؟|Reverse this entry?')) && c.mounted) {
                                  await run(c, () => DB.db.transaction<void>((x) async {
                                        await Acc.reverse(x, r['id'] as int);
                                        await DB.audit(x, 'reverse_entry', '${r['no']}', '');
                                      }));
                                  rl();
                                }
                              })),
                  ])));
        },
      ),
    );
  }
}

class JournalForm extends StatefulWidget {
  const JournalForm({super.key});
  @override
  State<JournalForm> createState() => _JournalFormState();
}

class _JLine {
  String? acc;
  Rw? party;
  final dr = TextEditingController(), cr = TextEditingController();
}

class _JournalFormState extends State<JournalForm> {
  final date = TextEditingController(text: today()), memo = TextEditingController();
  List<List<String>> accs = [];
  final ls = [_JLine(), _JLine()];

  @override
  void initState() {
    super.initState();
    opts("SELECT id, code||' - '||name FROM accounts WHERE parent_id IS NOT NULL AND (cur='' OR cur IS NULL OR cur=?) ORDER BY code", [Cur.base]).then((v) {
      if (mounted) setState(() => accs = v);
    });
  }

  double get td => ls.fold(0.0, (a, l) => a + dn(l.dr.text));
  double get tc => ls.fold(0.0, (a, l) => a + dn(l.cr.text));

  Future<void> _save() async {
    final ok = await run(context, () async {
      if (memo.text.trim().isEmpty) throw Exception(t('أدخل البيان|Enter a description'));
      await DB.db.transaction<void>((x) async {
        final eid = await Acc.post(x, date: date.text, type: 'manual', memo: memo.text, lines: [
          for (final l in ls)
            if (l.acc != null && (dn(l.dr.text) > 0 || dn(l.cr.text) > 0)) L(int.parse(l.acc!), dr: dn(l.dr.text), cr: dn(l.cr.text), party: l.party?['id'] as int?)
        ]);
        await DB.audit(x, 'manual_entry', '$eid', memo.text);
      });
    }, ok: t('تم ترحيل القيد|Entry posted'));
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final bal = (td - tc).abs() < 0.005;
    return Scaffold(
      appBar: AppBar(title: Text(t('قيد يومية|Journal entry'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        dateFld(context, date, t('التاريخ|Date')),
        fld(memo, t('البيان|Description'), lines: 2),
        Text(t('القيود اليدوية بالعملة الأساسية، ولحسابات بعملة أساسية فقط. لقيود العملات الأجنبية استخدم السندات والتحويلات.|Manual entries use the base currency and base-currency accounts only. Use vouchers/transfers for foreign currencies.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
        for (var i = 0; i < ls.length; i++)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(children: [
                    drop(t('الحساب|Account'), ls[i].acc, accs, (v) => setState(() => ls[i].acc = v)),
                    Row(children: [
                      Expanded(child: fld(ls[i].dr, t('مدين|Debit'), num: true, onChanged: (_) => setState(() {}))),
                      const SizedBox(width: 8),
                      Expanded(child: fld(ls[i].cr, t('دائن|Credit'), num: true, onChanged: (_) => setState(() {}))),
                      IconButton(
                          icon: Icon(Icons.person, color: ls[i].party != null ? Theme.of(context).colorScheme.primary : null),
                          tooltip: ls[i].party == null ? t('ربط بعميل/مورد|Link party') : '${ls[i].party!['name']}',
                          onPressed: () async {
                            final p = await pick(context, t('الطرف|Party'), (q) => DB.db.query('parties', where: 'deleted=0 AND name LIKE ?', whereArgs: ['%$q%'], limit: 50), (r) => '${r['name']}');
                            setState(() => ls[i].party = p);
                          }),
                    ]),
                  ]))),
        TextButton.icon(onPressed: () => setState(() => ls.add(_JLine())), icon: const Icon(Icons.add), label: Text(t('سطر|Line'))),
        ListTile(title: Text('${t('مدين|Debit')}: ${fmt(td)}   ${t('دائن|Credit')}: ${fmt(tc)}'), trailing: Icon(bal ? Icons.check_circle : Icons.error, color: bal ? Colors.green : Colors.red)),
        FilledButton(onPressed: bal && td > 0 ? _save : null, child: Text(t('ترحيل القيد|Post entry'))),
      ]),
    );
  }
}

class _Periods extends StatefulWidget {
  @override
  State<_Periods> createState() => _PeriodsState();
}

class _PeriodsState extends State<_Periods> {
  @override
  Widget build(BuildContext context) {
    final owner = Session.role == 'owner';
    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(
          child: ListTile(
        leading: const Icon(Icons.lock_clock),
        title: Text(t('تاريخ إقفال الفترة|Period lock date')),
        subtitle: Text(Cfg.get('lock_date').isEmpty ? t('لا توجد فترة مغلقة — يمكن القيد بأي تاريخ|No locked period') : '${t('لا يُسمح بالقيد حتى|No posting up to')} ${Cfg.get('lock_date')}'),
        trailing: const Icon(Icons.edit),
        onTap: !owner
            ? null
            : () async {
                final f = await formDialog(context, t('تاريخ الإقفال (اتركه فارغًا لإعادة فتح الفترات)|Lock date (empty to reopen)'), [FD('d', t('التاريخ|Date'), type: 'date', init: Cfg.get('lock_date'))]);
                if (f == null) return;
                await Cfg.set('lock_date', f['d'] ?? '');
                await DB.audit(DB.db, 'lock_date', f['d'] ?? '', '');
                setState(() {});
              },
      )),
      Card(
          child: ListTile(
        leading: const Icon(Icons.event_available),
        title: Text(t('إقفال سنة مالية|Close fiscal year')),
        subtitle: Text(t('ينقل الأرباح والخسائر إلى الأرباح المحتجزة ثم يقفل الفترة|Moves P&L to retained earnings and locks the period')),
        onTap: !owner
            ? null
            : () async {
                final y = DateTime.now().year - 1;
                final f = await formDialog(context, t('إقفال الفترة|Close period'), [FD('from', t('من|From'), type: 'date', init: '$y-01-01'), FD('to', t('إلى|To'), type: 'date', init: '$y-12-31')]);
                if (f == null || !context.mounted) return;
                if (!await ask(context, t('سيتم إنشاء قيد إقفال وقفل الفترة. متابعة؟|A closing entry will be created and the period locked. Continue?'))) return;
                if (!context.mounted) return;
                await run(context, () async {
                  await Fin.closeYear(f['from']!, f['to']!);
                  await Cfg.set('lock_date', f['to']!);
                }, ok: t('تم الإقفال|Closed'));
                setState(() {});
              },
      )),
      Card(
          child: ListTile(
        leading: const Icon(Icons.start),
        title: Text(t('رصيد افتتاحي لحساب|Account opening balance')),
        subtitle: Text(t('مقابل حساب الأرصدة الافتتاحية 3900|Against opening balances account 3900')),
        onTap: () async {
          final accs = await opts("SELECT id, code||' - '||name FROM accounts WHERE parent_id IS NOT NULL AND (cur='' OR cur=?) AND code NOT IN ('1300','2100') ORDER BY code", [Cur.base]);
          if (!context.mounted) return;
          final f = await formDialog(context, t('رصيد افتتاحي|Opening balance'), [
            FD('acc', t('الحساب|Account'), type: 'drop', opts: accs),
            FD('amt', t('المبلغ|Amount'), type: 'num', req: true),
            FD('side', t('الجانب|Side'), type: 'drop', opts: [['dr', t('مدين|Debit')], ['cr', t('دائن|Credit')]]),
          ]);
          if (f == null || !context.mounted) return;
          await run(context, () async {
            await DB.db.transaction<void>((x) async {
              final amt = dn(f['amt']!);
              final ob = await Acc.id(x, '3900');
              final a = int.parse(f['acc']!);
              await Acc.post(x, date: today(), type: 'opening', memo: t('رصيد افتتاحي|Opening balance'), lines: f['side'] == 'dr' ? [L(a, dr: amt), L(ob, cr: amt)] : [L(a, cr: amt), L(ob, dr: amt)]);
            });
          }, ok: t('تم|Done'));
        },
      )),
      Card(
          child: ListTile(
        leading: const Icon(Icons.point_of_sale),
        title: Text(t('الورديات|Shifts')),
        onTap: () => go(context, const ShiftsScreen()),
      )),
    ]);
  }
}

// ───────────────────────── الورديات ─────────────────────────
Future<void> openShiftDialog(BuildContext c) async {
  final o = await opts("SELECT id, name||' ('||cur||')' FROM accounts WHERE kind='cash' AND cur=? AND active=1", [Cur.base]);
  if (o.isEmpty || !c.mounted) return toast(c, t('أنشئ صندوقًا نقديًا بالعملة الأساسية أولًا|Create a base-currency cash box first'), err: true);
  final f = await formDialog(c, t('فتح وردية|Open shift'), [FD('acc', t('صندوق الكاشير|Cashier box'), type: 'drop', opts: o), FD('open', t('نقد البداية|Opening cash'), type: 'num')]);
  if (f == null) return;
  await Shifts.open(int.parse(f['acc']!), dn(f['open'] ?? '0'));
}

Future<void> closeShiftDialog(BuildContext c, Rw sh) async {
  final exp = await Shifts.expected(sh);
  if (!c.mounted) return;
  final f = await formDialog(c, '${t('إغلاق الوردية|Close shift')} — ${t('المتوقع|Expected')}: ${fmt(exp)}', [FD('cnt', t('النقد الفعلي في الصندوق (جرد)|Counted cash'), type: 'num', req: true)]);
  if (f == null || !c.mounted) return;
  await run(c, () async {
    final d = await Shifts.close(sh, dn(f['cnt']!));
    if (c.mounted) toast(c, '${t('فرق الصندوق|Difference')}: ${fmt(d)}');
  });
}

class ShiftsScreen extends StatelessWidget {
  const ShiftsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('الورديات|Shifts'),
      search: false,
      header: FutureBuilder<Rw?>(
          future: Shifts.current(),
          builder: (c, s) => Padding(
              padding: const EdgeInsets.all(8),
              child: s.data == null
                  ? FilledButton.icon(onPressed: () => openShiftDialog(c), icon: const Icon(Icons.play_arrow), label: Text(t('فتح وردية|Open shift')))
                  : FilledButton.tonalIcon(onPressed: () => closeShiftDialog(c, s.data!), icon: const Icon(Icons.stop), label: Text('${t('إغلاق الوردية المفتوحة|Close open shift')} (${s.data!['opened_at']})')))),
      load: (_) => DB.db.query('shifts', orderBy: 'id DESC', limit: 100),
      item: (c, r, rl) => ListTile(
        title: Text('${r['user']} · ${r['opened_at']}'),
        subtitle: Text(r['status'] == 'open' ? t('مفتوحة|Open') : '${t('المتوقع|Expected')} ${fmt(nz(r['expected']))} · ${t('الفعلي|Counted')} ${fmt(nz(r['counted']))}'),
        trailing: r['status'] == 'open' ? null : Money(nz(r['diff']), signed: true),
      ),
    );
  }
}


// ───────────────────────── التسوية البنكية ─────────────────────────
class ReconScreen extends StatefulWidget {
  const ReconScreen({super.key});
  @override
  State<ReconScreen> createState() => _ReconState();
}

class _ReconState extends State<ReconScreen> {
  List<List<String>> accs = [];
  String? acc;
  List<Rw> rows = [];
  final picked = <int>{};
  double clearedBefore = 0, book = 0;
  String cur = '';
  final stmt = TextEditingController();

  @override
  void initState() {
    super.initState();
    opts("SELECT id, name||' ('||cur||')' FROM accounts WHERE kind='bank' AND active=1 ORDER BY id").then((v) {
      if (!mounted) return;
      setState(() {
        accs = v;
        if (v.isNotEmpty) acc = v.first[0];
      });
      _load();
    });
  }

  Future<void> _load() async {
    if (acc == null) return;
    final d = DB.db;
    final a = await Acc.row(d, int.parse(acc!));
    cur = '${a['cur']}';
    rows = await d.rawQuery('SELECT l.id, e.date, e.no, e.memo, l.fx FROM lines l JOIN entries e ON e.id=l.entry_id WHERE l.account_id=? AND l.id NOT IN (SELECT line_id FROM recon) ORDER BY e.date, l.id', [acc]);
    clearedBefore = nz((await d.rawQuery('SELECT IFNULL(SUM(l.fx),0) s FROM lines l WHERE l.account_id=? AND l.id IN (SELECT line_id FROM recon)', [acc])).first['s']);
    book = nz((await d.rawQuery('SELECT IFNULL(SUM(fx),0) s FROM lines WHERE account_id=?', [acc])).first['s']);
    picked.clear();
    if (mounted) setState(() {});
  }

  double get sel => rows.where((r) => picked.contains(r['id'])).fold(0.0, (a, r) => a + nz(r['fx']));

  @override
  Widget build(BuildContext context) {
    final st = dn(stmt.text);
    final cleared = clearedBefore + sel;
    final diff = st - cleared;
    final ok = stmt.text.trim().isNotEmpty && diff.abs() < 0.005 && picked.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(t('التسوية البنكية|Bank reconciliation'))),
      body: accs.isEmpty
          ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(t('أنشئ حسابًا بنكيًا أولًا من الصناديق والبنوك.|Create a bank account first.'))))
          : Column(children: [
              Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: drop(t('الحساب البنكي|Bank account'), acc, accs, (v) {
                acc = v;
                _load();
              })),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: fld(stmt, '${t('الرصيد الختامي في كشف البنك|Statement closing balance')} ($cur)', num: true, onChanged: (_) => setState(() {}))),
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(children: [
                        kv(t('رصيد الدفاتر|Book balance'), Text('${fmt(book)} $cur')),
                        kv(t('المُطابَق سابقًا|Previously cleared'), Text(fmt(clearedBefore))),
                        kv(t('المحدد الآن|Selected now'), Text(fmt(sel))),
                        kv(t('الفرق مع الكشف|Difference to statement'), Text(fmt(diff), style: TextStyle(fontWeight: FontWeight.bold, color: diff.abs() < 0.005 ? Colors.green : Colors.red))),
                      ]))),
              Expanded(
                  child: rows.isEmpty
                      ? Center(child: Text(t('لا حركات غير مطابقة ✓|No unreconciled lines ✓')))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (_, i) {
                            final r = rows[i];
                            final id = r['id'] as int;
                            return CheckboxListTile(
                              dense: true,
                              value: picked.contains(id),
                              onChanged: (v) => setState(() => v == true ? picked.add(id) : picked.remove(id)),
                              title: Text('${r['memo'] ?? ''}'),
                              subtitle: Text('${r['date']} · ${r['no']}'),
                              secondary: Text(fmt(nz(r['fx'])), style: TextStyle(color: nz(r['fx']) >= 0 ? Colors.green.shade700 : Colors.red.shade700), textDirection: TextDirection.ltr),
                            );
                          })),
              SafeArea(
                  child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: FilledButton.icon(
                          icon: const Icon(Icons.check),
                          label: Text(ok ? t('حفظ المطابقة|Save reconciliation') : t('اختر الحركات حتى يصبح الفرق صفرًا|Select lines until the difference is zero')),
                          onPressed: !ok
                              ? null
                              : () async {
                                  await run(context, () async {
                                    await DB.db.transaction<void>((x) async {
                                      for (final id in picked) {
                                        await x.insert('recon', {'line_id': id, 'at': nowStr(), 'user': Session.name}, conflictAlgorithm: ConflictAlgorithm.replace);
                                      }
                                      await DB.audit(x, 'bank_recon', acc!, '${picked.length} lines, statement ${stmt.text}');
                                    });
                                    stmt.clear();
                                  }, ok: t('تمت المطابقة|Reconciled'));
                                  _load();
                                }))),
            ]),
    );
  }
}
