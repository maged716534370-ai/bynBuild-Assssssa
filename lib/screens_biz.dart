// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'db.dart';
import 'engine.dart';
import 'screens_fin.dart';
import 'screens_trade.dart';
import 'ui_kit.dart';

// ───────────────────────── الموارد البشرية ─────────────────────────
class HrScreen extends StatelessWidget {
  const HrScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(title: Text(t('الموظفون والرواتب|Employees & payroll')), bottom: TabBar(isScrollable: true, tabs: [Tab(text: t('الموظفون|Employees')), Tab(text: t('الحضور|Attendance')), Tab(text: t('السلف|Advances')), Tab(text: t('الرواتب|Payroll'))])),
        body: const TabBarView(children: [_Employees(), _Attendance(), _Advances(), _Payroll()]),
      ),
    );
  }
}

class _Employees extends StatelessWidget {
  const _Employees();
  Future<void> _edit(BuildContext c, Rw? e) async {
    final br = await opts('SELECT id, name FROM branches WHERE active=1');
    if (!c.mounted) return;
    final r = await formDialog(c, e == null ? t('موظف جديد|New employee') : t('تعديل موظف|Edit employee'), [
      FD('name', t('الاسم|Name'), req: true, init: '${e?['name'] ?? ''}'),
      FD('job', t('الوظيفة|Job'), init: '${e?['job'] ?? ''}'),
      FD('dept', t('القسم|Department'), init: '${e?['dept'] ?? ''}'),
      FD('branch', t('الفرع|Branch'), type: 'drop', opts: br, init: '${e?['branch_id'] ?? ''}'),
      FD('phone', t('الهاتف|Phone'), init: '${e?['phone'] ?? ''}'),
      FD('hire', t('تاريخ التوظيف|Hire date'), type: 'date', init: '${e?['hire_date'] ?? today()}'),
      FD('salary', t('الراتب الأساسي (بالأساسية)|Base salary (base currency)'), type: 'num', init: sv(e?['salary']), req: true),
      FD('allow', t('البدلات الثابتة|Fixed allowances'), type: 'num', init: sv(e?['allowance'])),
      FD('notes', t('ملاحظات|Notes'), type: 'area', init: '${e?['notes'] ?? ''}'),
    ]);
    if (r == null || !c.mounted) return;
    await run(c, () async {
      final data = {'name': r['name'], 'job': r['job'], 'dept': r['dept'], 'branch_id': int.tryParse(r['branch'] ?? ''), 'phone': r['phone'], 'hire_date': r['hire'], 'salary': dn(r['salary']!), 'allowance': dn(r['allow']!), 'notes': r['notes']};
      if (e == null) {
        await DB.db.insert('employees', data);
      } else {
        await DB.db.update('employees', data, where: 'id=?', whereArgs: [e['id']]);
      }
      await DB.audit(DB.db, 'employee', '${r['name']}', '');
    });
  }

  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      onAdd: () => _edit(context, null),
      load: (q) => DB.db.rawQuery('SELECT e.*, b.name bname FROM employees e LEFT JOIN branches b ON b.id=e.branch_id WHERE e.name LIKE ? OR e.job LIKE ? ORDER BY e.active DESC, e.name', ['%$q%', '%$q%']),
      item: (c, r, rl) => ListTile(
        leading: CircleAvatar(child: Text('${r['name']}'.substring(0, 1))),
        title: Text('${r['name']}'),
        subtitle: Text('${r['job'] ?? ''} · ${r['dept'] ?? ''} ${r['bname'] != null ? '· ${r['bname']}' : ''}'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Money(nz(r['salary']) + nz(r['allowance'])), if (r['active'] != 1) statusChip(t('مؤرشف|Archived'), color: Colors.grey)]),
        onTap: () async {
          await _edit(c, r);
          rl();
        },
        onLongPress: () async {
          await DB.db.update('employees', {'active': r['active'] == 1 ? 0 : 1}, where: 'id=?', whereArgs: [r['id']]);
          rl();
        },
      ),
    );
  }
}

class _Attendance extends StatefulWidget {
  const _Attendance();
  @override
  State<_Attendance> createState() => _AttendanceState();
}

class _AttendanceState extends State<_Attendance> {
  final date = TextEditingController(text: today());
  int tick = 0;

  Future<void> _mark(Rw e, String status) async {
    var mins = 0;
    if (status == 'late' || status == 'overtime') {
      final r = await formDialog(context, status == 'late' ? t('دقائق التأخير|Late minutes') : t('دقائق العمل الإضافي|Overtime minutes'), [FD('m', t('الدقائق|Minutes'), type: 'num', req: true)]);
      if (r == null) return;
      mins = dn(r['m']!).toInt();
    }
    await DB.db.delete('attendance', where: 'emp_id=? AND date=?', whereArgs: [e['id'], date.text]);
    await DB.db.insert('attendance', {'emp_id': e['id'], 'date': date.text, 'status': status, 'minutes': mins});
    setState(() => tick++);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(padding: const EdgeInsets.all(8), child: dateFld(context, date, t('التاريخ|Date'), onPick: () => setState(() => tick++))),
      Expanded(
          child: FutureBuilder<List<Rw>>(
              key: ValueKey('$tick${date.text}'),
              future: DB.db.rawQuery("SELECT e.id,e.name,a.status,a.minutes FROM employees e LEFT JOIN attendance a ON a.emp_id=e.id AND a.date=? WHERE e.active=1 ORDER BY e.name", [date.text]),
              builder: (c, s) {
                final rows = s.data ?? const <Rw>[];
                if (rows.isEmpty) return Center(child: Text(t('لا موظفين|No employees')));
                return ListView(children: [
                  for (final e in rows)
                    ListTile(
                      title: Text('${e['name']}'),
                      subtitle: e['status'] == null ? Text(t('لم يُسجَّل|Not recorded')) : Text('${e['status']}${nz(e['minutes']) > 0 ? ' (${e['minutes']} ${t('د|min')})' : ''}'),
                      trailing: PopupMenuButton<String>(
                          onSelected: (v) => _mark(e, v),
                          itemBuilder: (_) => [
                                PopupMenuItem(value: 'present', child: Text(t('حاضر|Present'))),
                                PopupMenuItem(value: 'absent', child: Text(t('غائب|Absent'))),
                                PopupMenuItem(value: 'late', child: Text(t('متأخر|Late'))),
                                PopupMenuItem(value: 'overtime', child: Text(t('إضافي|Overtime'))),
                                PopupMenuItem(value: 'leave', child: Text(t('إجازة|Leave'))),
                              ]),
                    ),
                ]);
              })),
    ]);
  }
}

class _Advances extends StatelessWidget {
  const _Advances();
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      onAdd: () async {
        final emps = await opts('SELECT id, name FROM employees WHERE active=1');
        final cash = await opts("SELECT id, name||' ('||cur||')' FROM accounts WHERE kind IN ('cash','bank') AND cur=? AND active=1", [Cur.base]);
        if (!context.mounted || emps.isEmpty || cash.isEmpty) return;
        final r = await formDialog(context, t('سلفة موظف|Employee advance'), [FD('e', t('الموظف|Employee'), type: 'drop', opts: emps), FD('a', t('المبلغ|Amount'), type: 'num', req: true), FD('acc', t('تُدفع من|Paid from'), type: 'drop', opts: cash), FD('n', t('ملاحظة|Note'))]);
        if (r == null || !context.mounted) return;
        await run(context, () => Hr.advance(int.parse(r['e']!), dn(r['a']!), int.parse(r['acc']!), r['n'] ?? ''), ok: t('تم|Done'));
      },
      load: (q) => DB.db.rawQuery('SELECT a.*, e.name FROM advances a JOIN employees e ON e.id=a.emp_id WHERE e.name LIKE ? ORDER BY a.id DESC', ['%$q%']),
      item: (c, r, rl) => ListTile(title: Text('${r['name']}'), subtitle: Text('${r['date']} · ${t('المُسدَّد|Settled')} ${fmt(nz(r['settled']))}'), trailing: Money(nz(r['amount']))),
    );
  }
}

class _Payroll extends StatefulWidget {
  const _Payroll();
  @override
  State<_Payroll> createState() => _PayrollState();
}

class _PayrollState extends State<_Payroll> {
  final month = TextEditingController(text: today().substring(0, 7));
  int tick = 0;

  Future<int?> _pickAcc() async {
    final cash = await opts("SELECT id, name||' ('||cur||')' FROM accounts WHERE kind IN ('cash','bank') AND active=1");
    if (cash.isEmpty || !mounted) return null;
    final r = await formDialog(context, t('الدفع من|Pay from'), [FD('acc', t('الصندوق/البنك|Cash/bank'), type: 'drop', opts: cash)]);
    return r == null ? null : int.parse(r['acc']!);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(child: fld(month, t('الشهر (YYYY-MM)|Month (YYYY-MM)'), onChanged: (_) => setState(() => tick++))),
            const SizedBox(width: 8),
            FilledButton(
                onPressed: () async {
                  if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(month.text)) return toast(context, t('صيغة الشهر غير صحيحة|Invalid month'), err: true);
                  await run(context, () async {
                    final n = await Hr.prepare(month.text);
                    if (mounted) toast(context, t('تم تجهيز $n مسير|$n payroll rows prepared'));
                  });
                  setState(() => tick++);
                },
                child: Text(t('تجهيز الكشف|Prepare'))),
          ])),
      Expanded(
          child: FutureBuilder<List<Rw>>(
              key: ValueKey('$tick${month.text}'),
              future: DB.db.rawQuery('SELECT p.*, e.name FROM payroll p JOIN employees e ON e.id=p.emp_id WHERE p.month=? ORDER BY e.name', [month.text]),
              builder: (c, s) {
                final rows = s.data ?? const <Rw>[];
                if (rows.isEmpty) return Center(child: Text(t('اضغط "تجهيز الكشف" لإنشاء مسير الشهر|Tap Prepare to create this month')));
                return ListView(children: [
                  for (final r in rows)
                    ListTile(
                      title: Text('${r['name']}'),
                      subtitle: Text('${t('أساسي|Base')} ${fmt(nz(r['base']))} + ${fmt(nz(r['allow']))} + ${fmt(nz(r['bonus']) + nz(r['overtime']))} − ${fmt(nz(r['deduct']))} − ${t('سلفة|adv')} ${fmt(nz(r['advance']))}'),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Money(nz(r['net']), style: const TextStyle(fontWeight: FontWeight.bold)), statusChip(r['status'] == 'paid' ? t('مدفوع|Paid') : t('مسودة|Draft'), color: r['status'] == 'paid' ? Colors.green : Colors.orange)]),
                      onTap: r['status'] == 'paid'
                          ? null
                          : () async {
                              final f = await formDialog(c, '${r['name']}', [
                                FD('bonus', t('حوافز|Bonus'), type: 'num', init: sv(r['bonus'])),
                                FD('ot', t('إضافي|Overtime'), type: 'num', init: sv(r['overtime'])),
                                FD('ded', t('خصومات|Deductions'), type: 'num', init: sv(r['deduct'])),
                                FD('adv', t('استقطاع سلفة|Advance recovery'), type: 'num', init: sv(r['advance'])),
                              ]);
                              if (f == null) return;
                              await Hr.updateRow(r['id'] as int, bonus: dn(f['bonus']!), overtime: dn(f['ot']!), deduct: dn(f['ded']!), advance: dn(f['adv']!));
                              setState(() => tick++);
                            },
                      onLongPress: r['status'] == 'paid' || !can('finance')
                          ? null
                          : () async {
                              final acc = await _pickAcc();
                              if (acc == null || !mounted) return;
                              await run(context, () => Hr.pay(r['id'] as int, acc), ok: t('تم دفع الراتب|Salary paid'));
                              setState(() => tick++);
                            },
                    ),
                  Padding(padding: const EdgeInsets.all(12), child: Text(t('اضغط مطولًا على الموظف لدفع راتبه وترحيل القيد.|Long-press an employee to pay the salary and post the entry.'), style: TextStyle(color: Theme.of(context).hintColor))),
                ]);
              })),
    ]);
  }
}

// ───────────────────────── الأصول ─────────────────────────
class AssetsScreen extends StatelessWidget {
  const AssetsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: t('الأصول الثابتة|Fixed assets'),
      actions: [
        IconButton(
            tooltip: t('احتساب الإهلاك حتى هذا الشهر|Run depreciation'),
            icon: const Icon(Icons.trending_down),
            onPressed: () => run(context, () async {
                  final n = await Assets.depreciate(today().substring(0, 7));
                  if (context.mounted) toast(context, t('تم ترحيل $n قيد إهلاك|$n depreciation entries posted'));
                })),
      ],
      onAdd: () async {
        final cash = await opts("SELECT id, name||' ('||cur||')' FROM accounts WHERE kind IN ('cash','bank') AND active=1");
        if (!context.mounted || cash.isEmpty) return;
        final r = await formDialog(context, t('أصل جديد|New asset'), [
          FD('name', t('الاسم|Name'), req: true),
          FD('code', t('رقم الأصل|Asset code')),
          FD('category', t('التصنيف|Category')),
          FD('date', t('تاريخ الشراء|Purchase date'), type: 'date', init: today()),
          FD('cost', t('التكلفة (بالأساسية)|Cost (base currency)'), type: 'num', req: true),
          FD('life', t('العمر الإنتاجي بالأشهر|Useful life (months)'), type: 'num', req: true),
          FD('salvage', t('القيمة المتبقية|Salvage value'), type: 'num'),
          FD('method', t('طريقة الإهلاك|Method'), type: 'drop', opts: [['sl', t('قسط ثابت|Straight line')], ['db', t('متناقص|Declining balance')]]),
          FD('location', t('الموقع|Location')),
          FD('custodian', t('المسؤول/العهدة|Custodian')),
          FD('warranty', t('انتهاء الضمان|Warranty until'), type: 'date'),
          FD('acc', t('يُدفع من|Paid from'), type: 'drop', opts: cash),
        ]);
        if (r == null || !context.mounted) return;
        await run(context, () => Assets.add(payAcc: int.parse(r['acc']!), data: {
              'name': r['name'], 'code': r['code'], 'category': r['category'], 'buy_date': r['date'], 'cost': dn(r['cost']!), 'life_months': dn(r['life']!).toInt(), 'salvage': dn(r['salvage']!),
              'method': r['method'], 'location': r['location'], 'custodian': r['custodian'], 'warranty': r['warranty'], 'status': 'active', 'acc_dep': 0
            }));
      },
      load: (q) => DB.db.rawQuery('SELECT * FROM assets WHERE name LIKE ? OR code LIKE ? OR custodian LIKE ? ORDER BY status, name', ['%$q%', '%$q%', '%$q%']),
      item: (c, r, rl) {
        final book = nz(r['cost']) - nz(r['acc_dep']);
        return ListTile(
          leading: const CircleAvatar(child: Icon(Icons.business_center, size: 18)),
          title: Text('${r['name']}'),
          subtitle: Text('${r['code'] ?? ''} · ${t('إهلاك شهري|Monthly dep.')} ${fmt(Assets.monthly(r))}${'${r['custodian'] ?? ''}'.isEmpty ? '' : ' · ${r['custodian']}'}'),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Money(book, style: const TextStyle(fontWeight: FontWeight.bold)), if (r['status'] != 'active') statusChip('${r['status']}', color: Colors.grey)]),
          onTap: r['status'] != 'active'
              ? null
              : () => showModalBottomSheet(
                  context: c,
                  builder: (ctx) => SafeArea(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(leading: const Icon(Icons.sell), title: Text(t('بيع الأصل|Sell asset')), onTap: () async {
                          Navigator.pop(ctx);
                          final cash = await opts("SELECT id, name||' ('||cur||')' FROM accounts WHERE kind IN ('cash','bank') AND cur=? AND active=1", [Cur.base]);
                          if (!c.mounted) return;
                          final f = await formDialog(c, t('بيع الأصل|Sell asset'), [FD('p', t('سعر البيع|Sale price'), type: 'num', req: true), FD('acc', t('يُودَع في|Deposit to'), type: 'drop', opts: cash)]);
                          if (f == null || !c.mounted) return;
                          await run(c, () => Assets.dispose(r['id'] as int, dn(f['p']!), (f['acc'] ?? '').isEmpty ? null : int.parse(f['acc']!), 'sold'));
                          rl();
                        }),
                        ListTile(leading: const Icon(Icons.delete_forever), title: Text(t('إتلاف الأصل|Dispose asset')), onTap: () async {
                          Navigator.pop(ctx);
                          if (await ask(c, t('إتلاف الأصل وترحيل الخسارة؟|Dispose and post the loss?')) && c.mounted) {
                            await run(c, () => Assets.dispose(r['id'] as int, 0, null, 'disposed'));
                            rl();
                          }
                        }),
                        ListTile(leading: const Icon(Icons.edit_location_alt), title: Text(t('تعديل الموقع/المسؤول|Edit location/custodian')), onTap: () async {
                          Navigator.pop(ctx);
                          final f = await formDialog(c, '${r['name']}', [FD('loc', t('الموقع|Location'), init: '${r['location'] ?? ''}'), FD('cus', t('المسؤول|Custodian'), init: '${r['custodian'] ?? ''}')]);
                          if (f == null) return;
                          await DB.db.update('assets', {'location': f['loc'], 'custodian': f['cus']}, where: 'id=?', whereArgs: [r['id']]);
                          rl();
                        }),
                      ]))),
        );
      },
    );
  }
}

// ───────────────────────── المشاريع ─────────────────────────
class ProjectsScreen extends StatelessWidget {
  const ProjectsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Future<void> edit(BuildContext c, Rw? p) async {
      final cl = await opts("SELECT id, name FROM parties WHERE deleted=0 AND type IN ('customer','both')");
      if (!c.mounted) return;
      final r = await formDialog(c, p == null ? t('مشروع جديد|New project') : t('تعديل مشروع|Edit project'), [
        FD('name', t('الاسم|Name'), req: true, init: '${p?['name'] ?? ''}'),
        FD('client', t('العميل|Client'), type: 'drop', opts: [['', t('— بدون —|— none —')], ...cl], init: '${p?['client_id'] ?? ''}'),
        FD('budget', t('الميزانية|Budget'), type: 'num', init: sv(p?['budget'])),
        FD('start', t('البداية|Start'), type: 'date', init: '${p?['start_d'] ?? today()}'),
        FD('end', t('النهاية|End'), type: 'date', init: '${p?['end_d'] ?? ''}'),
        FD('status', t('الحالة|Status'), type: 'drop', init: '${p?['status'] ?? 'active'}', opts: [['active', t('نشط|Active')], ['hold', t('متوقف|On hold')], ['done', t('منتهي|Done')]]),
        FD('progress', t('نسبة الإنجاز %|Progress %'), type: 'num', init: sv(p?['progress'])),
        FD('notes', t('ملاحظات|Notes'), type: 'area', init: '${p?['notes'] ?? ''}'),
      ]);
      if (r == null) return;
      final data = {'name': r['name'], 'client_id': int.tryParse(r['client'] ?? ''), 'budget': dn(r['budget']!), 'start_d': r['start'], 'end_d': r['end'], 'status': r['status'], 'progress': dn(r['progress']!).toInt(), 'notes': r['notes']};
      if (p == null) {
        await DB.db.insert('projects', data);
      } else {
        await DB.db.update('projects', data, where: 'id=?', whereArgs: [p['id']]);
      }
    }

    return Lst(
      title: t('المشاريع|Projects'),
      onAdd: () => edit(context, null),
      load: (q) => DB.db.rawQuery(
          "SELECT pr.*, c.name cname, (SELECT IFNULL(SUM(l.credit-l.debit),0) FROM lines l JOIN accounts a ON a.id=l.account_id JOIN entries e ON e.id=l.entry_id WHERE e.project_id=pr.id AND a.type='revenue') rev, (SELECT IFNULL(SUM(l.debit-l.credit),0) FROM lines l JOIN accounts a ON a.id=l.account_id JOIN entries e ON e.id=l.entry_id WHERE e.project_id=pr.id AND a.type='expense') exp FROM projects pr LEFT JOIN parties c ON c.id=pr.client_id WHERE pr.name LIKE ? ORDER BY pr.status, pr.id DESC",
          ['%$q%']),
      item: (c, r, rl) {
        final profit = nz(r['rev']) - nz(r['exp']);
        final b = nz(r['budget']);
        return ListTile(
          title: Text('${r['name']}'),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r['cname'] ?? ''} · ${t('الإنجاز|Progress')} ${r['progress']}%'),
            LinearProgressIndicator(value: ((nz(r['progress'])) / 100).clamp(0, 1).toDouble()),
            if (b > 0) Text('${t('التكلفة/الميزانية|Cost/Budget')}: ${fmt(nz(r['exp']))} / ${fmt(b)}', style: TextStyle(fontSize: 12, color: nz(r['exp']) > b ? Colors.red : null)),
          ]),
          trailing: Money(profit, signed: true),
          onTap: () async {
            await edit(c, r);
            rl();
          },
        );
      },
    );
  }
}

// ───────────────────────── التصنيع ─────────────────────────
class MfgScreen extends StatelessWidget {
  const MfgScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: Text(t('التصنيع|Manufacturing')), bottom: TabBar(tabs: [Tab(text: t('قوائم المواد BOM|BOM')), Tab(text: t('أوامر الإنتاج|Production orders'))])),
        body: const TabBarView(children: [_Boms(), _ProdOrders()]),
      ),
    );
  }
}

class _Boms extends StatelessWidget {
  const _Boms();
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      onAdd: () async {
        await go(context, const BomForm());
      },
      load: (q) => DB.db.rawQuery("SELECT b.*, p.name pname, (SELECT COUNT(*) FROM bom_items WHERE bom_id=b.id) n FROM boms b JOIN products p ON p.id=b.product_id WHERE p.name LIKE ? ORDER BY b.id DESC", ['%$q%']),
      item: (c, r, rl) => ListTile(
        leading: const Icon(Icons.account_tree),
        title: Text('${r['pname']}'),
        subtitle: Text('${t('ينتج|Yields')} ${fmt(nz(r['qty']))} · ${r['n']} ${t('مادة|materials')}'),
        onTap: () async {
          final its = await DB.db.rawQuery('SELECT bi.qty, p.name FROM bom_items bi JOIN products p ON p.id=bi.product_id WHERE bi.bom_id=?', [r['id']]);
          if (!c.mounted) return;
          showModalBottomSheet(context: c, builder: (_) => ListView(children: [for (final i in its) ListTile(dense: true, title: Text('${i['name']}'), trailing: Text(fmt(nz(i['qty']))))]));
        },
        onLongPress: () async {
          final wh = await opts('SELECT id, name FROM warehouses WHERE active=1');
          final cash = await opts("SELECT id, name||' ('||cur||')' FROM accounts WHERE kind IN ('cash','bank') AND active=1");
          if (!c.mounted) return;
          final f = await formDialog(c, '${t('أمر إنتاج|Production order')} - ${r['pname']}', [
            FD('qty', t('الكمية المطلوب إنتاجها|Quantity to produce'), type: 'num', req: true),
            FD('wh', t('المستودع|Warehouse'), type: 'drop', opts: wh),
            FD('labor', t('تكلفة العمالة (بالأساسية)|Labor cost'), type: 'num'),
            FD('over', t('تكاليف غير مباشرة (كهرباء/آلات)|Overhead'), type: 'num'),
            FD('scrap', t('هالك (كمية)|Scrap qty'), type: 'num'),
            FD('acc', t('تُدفع التكاليف من|Costs paid from'), type: 'drop', opts: cash),
          ]);
          if (f == null || !c.mounted) return;
          final ok = await run(c, () => Mfg.produce(bomId: r['id'] as int, qty: dn(f['qty']!), whId: int.parse(f['wh']!), labor: dn(f['labor']!), overhead: dn(f['over']!), scrap: dn(f['scrap']!), payAcc: (f['acc'] ?? '').isEmpty ? null : int.parse(f['acc']!)), ok: t('تم الإنتاج وتحديث المخزون والتكلفة|Produced; stock and cost updated'));
          if (ok) rl();
        },
      ),
    );
  }
}

class BomForm extends StatefulWidget {
  const BomForm({super.key});
  @override
  State<BomForm> createState() => _BomFormState();
}

class _BomFormState extends State<BomForm> {
  Rw? product;
  final qty = TextEditingController(text: '1');
  final items = <Rw>[];
  final qtys = <TextEditingController>[];

  @override
  Widget build(BuildContext context) {
    Future<Rw?> prodPick() => pick(context, t('الصنف|Item'), (q) => DB.db.query('products', where: "deleted=0 AND kind!='service' AND name LIKE ?", whereArgs: ['%$q%'], limit: 50), (r) => '${r['name']}');
    return Scaffold(
      appBar: AppBar(title: Text(t('قائمة مواد جديدة|New BOM'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(child: ListTile(leading: const Icon(Icons.precision_manufacturing), title: Text(product == null ? t('اختر المنتج النهائي|Choose finished product') : '${product!['name']}'), onTap: () async {
          final r = await prodPick();
          if (r != null) setState(() => product = r);
        })),
        fld(qty, t('الكمية الناتجة من هذه القائمة|Output quantity'), num: true),
        section(context, t('المواد الخام|Raw materials'), trailing: TextButton.icon(icon: const Icon(Icons.add), label: Text(t('مادة|Material')), onPressed: () async {
          final r = await prodPick();
          if (r != null) {
            setState(() {
              items.add(r);
              qtys.add(TextEditingController(text: '1'));
            });
          }
        })),
        for (var i = 0; i < items.length; i++)
          ListTile(title: Text('${items[i]['name']}'), trailing: SizedBox(width: 100, child: fld(qtys[i], t('الكمية|Qty'), num: true))),
        const SizedBox(height: 12),
        FilledButton(
            onPressed: () async {
              if (product == null || items.isEmpty) return toast(context, t('أكمل البيانات|Complete the form'), err: true);
              final ok = await run(context, () async {
                await DB.db.transaction<void>((x) async {
                  final id = await x.insert('boms', {'product_id': product!['id'], 'qty': dn(qty.text) <= 0 ? 1 : dn(qty.text)});
                  for (var i = 0; i < items.length; i++) {
                    await x.insert('bom_items', {'bom_id': id, 'product_id': items[i]['id'], 'qty': dn(qtys[i].text)});
                  }
                  await DB.audit(x, 'add_bom', '${product!['name']}', '');
                });
              });
              if (ok && mounted) Navigator.pop(context);
            },
            child: Text(t('حفظ|Save'))),
      ]),
    );
  }
}

class _ProdOrders extends StatelessWidget {
  const _ProdOrders();
  @override
  Widget build(BuildContext context) {
    return Lst(
      title: '',
      embedded: true,
      load: (q) => DB.db.rawQuery('SELECT o.*, p.name pname FROM prod_orders o JOIN products p ON p.id=o.product_id WHERE p.name LIKE ? OR o.no LIKE ? ORDER BY o.id DESC', ['%$q%', '%$q%']),
      item: (c, r, rl) => ListTile(title: Text('${r['pname']} × ${fmt(nz(r['qty']))}'), subtitle: Text('${r['no']} · ${r['date']} · ${t('هالك|scrap')} ${fmt(nz(r['scrap']))}'), trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text(t('تكلفة الوحدة|Unit cost'), style: const TextStyle(fontSize: 11)), Money(nz(r['unit_cost']))])),
    );
  }
}

// ───────────────────────── سجلات الأعمال (CRM/خدمات/جودة/توصيل/تسويق/مهام) ─────────────────────────
class EC {
  final String type, title, main;
  final List<String> sub, statuses;
  final List<FD> fields;
  const EC(this.type, this.title, this.main, this.sub, this.statuses, this.fields);
}

List<List<String>> _st(List<String> v) => [for (final x in v) [x, x]];

final entityConfigs = <String, EC>{
  'lead': EC('lead', 'العملاء المحتملون (CRM)|Leads (CRM)', 'name', ['phone', 'value', 'next_follow'], ['new', 'contacted', 'qualified', 'proposal', 'won', 'lost'], [
    FD('name', 'الاسم|Name', req: true),
    FD('phone', 'الهاتف|Phone'),
    FD('source', 'المصدر|Source', type: 'drop', opts: [['ad', 'إعلان|Ad'], ['referral', 'إحالة|Referral'], ['visit', 'زيارة|Visit'], ['social', 'تواصل اجتماعي|Social'], ['other', 'آخر|Other']]),
    FD('value', 'قيمة الفرصة|Deal value', type: 'num'),
    FD('next_follow', 'موعد المتابعة|Next follow-up', type: 'date'),
    FD('notes', 'ملاحظات|Notes', type: 'area'),
  ]),
  'ticket': EC('ticket', 'الخدمات والصيانة|Service & maintenance', 'issue', ['customer', 'device', 'tech', 'cost'], ['open', 'in_progress', 'waiting_parts', 'done', 'delivered'], [
    FD('customer', 'العميل|Customer', req: true),
    FD('device', 'الجهاز|Device'),
    FD('serial', 'الرقم التسلسلي|Serial'),
    FD('issue', 'العطل|Issue', req: true),
    FD('tech', 'الفني المسؤول|Technician'),
    FD('cost', 'تكلفة الإصلاح|Repair cost', type: 'num'),
    FD('due', 'موعد التسليم|Due', type: 'date'),
    FD('warranty_until', 'ضمان الإصلاح حتى|Warranty until', type: 'date'),
  ]),
  'quality': EC('quality', 'فحوصات الجودة|Quality inspections', 'item', ['batch', 'inspector', 'defect'], ['pending', 'accepted', 'rejected'], [
    FD('item', 'الصنف / الدفعة|Item', req: true),
    FD('batch', 'رقم الدفعة|Batch'),
    FD('inspector', 'المفتش|Inspector'),
    FD('defect', 'العيب (إن وجد)|Defect'),
    FD('notes', 'ملاحظات|Notes', type: 'area'),
  ]),
  'delivery': EC('delivery', 'التوصيل واللوجستيات|Delivery & logistics', 'customer', ['order_no', 'driver', 'vehicle', 'cost'], ['preparing', 'ready', 'out', 'delivered', 'failed'], [
    FD('customer', 'العميل|Customer', req: true),
    FD('order_no', 'رقم الفاتورة/الطلب|Order no'),
    FD('address', 'العنوان|Address'),
    FD('driver', 'السائق|Driver'),
    FD('vehicle', 'المركبة|Vehicle'),
    FD('cost', 'تكلفة التوصيل|Delivery cost', type: 'num'),
  ]),
  'campaign': EC('campaign', 'الحملات التسويقية|Marketing campaigns', 'name', ['channel', 'budget', 'start'], ['draft', 'active', 'done'], [
    FD('name', 'اسم الحملة|Campaign', req: true),
    FD('channel', 'القناة|Channel'),
    FD('budget', 'الميزانية|Budget', type: 'num'),
    FD('start', 'البداية|Start', type: 'date'),
    FD('end', 'النهاية|End', type: 'date'),
    FD('notes', 'النتائج/ملاحظات|Results/notes', type: 'area'),
  ]),
  'coupon': EC('coupon', 'الكوبونات|Coupons', 'code', ['percent', 'min_total', 'expires', 'uses'], ['active', 'off'], [
    FD('code', 'كود الكوبون|Code', req: true),
    FD('percent', 'نسبة الخصم %|Discount %', type: 'num', req: true),
    FD('min_total', 'حد أدنى للفاتورة|Min total', type: 'num'),
    FD('expires', 'ينتهي في|Expires', type: 'date'),
  ]),
  'cheque': EC('cheque', 'الشيكات (متابعة)|Cheques (tracking)', 'number', ['party', 'bank', 'amount', 'due'], ['pending', 'deposited', 'cleared', 'bounced', 'deferred'], [
    FD('number', 'رقم الشيك|Cheque no', req: true),
    FD('direction', 'النوع|Direction', type: 'drop', opts: [['in', 'مستلم|Received'], ['out', 'صادر|Issued']]),
    FD('party', 'الطرف|Party'),
    FD('bank', 'البنك|Bank'),
    FD('amount', 'المبلغ|Amount', type: 'num'),
    FD('due', 'تاريخ الاستحقاق|Due date', type: 'date'),
    FD('notes', 'ملاحظات|Notes', type: 'area'),
  ]),
  'task': EC('task', 'المهام الإدارية|Admin tasks', 'title', ['assignee', 'due', 'priority'], ['todo', 'doing', 'done'], [
    FD('title', 'المهمة|Task', req: true),
    FD('assignee', 'المسؤول|Assignee'),
    FD('due', 'الموعد|Due', type: 'date'),
    FD('priority', 'الأولوية|Priority', type: 'drop', opts: [['high', 'عالية|High'], ['mid', 'متوسطة|Medium'], ['low', 'منخفضة|Low']]),
  ]),
};

class EntityScreen extends StatelessWidget {
  final String type;
  const EntityScreen(this.type, {super.key});

  List<FD> _fields(EC cfg, Map<String, dynamic> d) => [
        for (final f in cfg.fields) FD(f.k, t(f.label), type: f.type, req: f.req, init: '${d[f.k] ?? ''}', opts: [for (final o in f.opts) [o[0], t(o[1])]]),
      ];

  Future<void> _edit(BuildContext c, EC cfg, Rw? r) async {
    final d = r == null ? <String, dynamic>{} : (jsonDecode('${r['data']}') as Map<String, dynamic>);
    final f = await formDialog(c, t(cfg.title), _fields(cfg, d));
    if (f == null) return;
    final data = {...d, ...f};
    if (r == null) {
      await DB.db.insert('entities', {'type': cfg.type, 'data': jsonEncode(data), 'status': cfg.statuses.first, 'created_at': nowStr()});
    } else {
      await DB.db.update('entities', {'data': jsonEncode(data)}, where: 'id=?', whereArgs: [r['id']]);
    }
    await DB.audit(DB.db, 'record_${cfg.type}', '${data[cfg.main]}', '');
  }

  @override
  Widget build(BuildContext context) {
    final cfg = entityConfigs[type]!;
    return Lst(
      title: t(cfg.title),
      onAdd: () => _edit(context, cfg, null),
      load: (q) => DB.db.query('entities', where: 'type=? AND deleted=0 AND data LIKE ?', whereArgs: [type, '%$q%'], orderBy: 'id DESC', limit: 300),
      item: (c, r, rl) {
        final d = jsonDecode('${r['data']}') as Map<String, dynamic>;
        return ListTile(
          title: Text('${d[cfg.main] ?? ''}'),
          subtitle: Text([for (final k in cfg.sub) if ('${d[k] ?? ''}'.isNotEmpty) '${d[k]}'].join(' · ')),
          trailing: statusChip('${r['status']}', color: Theme.of(c).colorScheme.primary),
          onTap: () async {
            await _edit(c, cfg, r);
            rl();
          },
          onLongPress: () => showModalBottomSheet(
              context: c,
              builder: (ctx) => SafeArea(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final s in cfg.statuses)
                      ListTile(
                          dense: true,
                          leading: Icon(r['status'] == s ? Icons.radio_button_checked : Icons.radio_button_off),
                          title: Text(s),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await DB.db.update('entities', {'status': s}, where: 'id=?', whereArgs: [r['id']]);
                            rl();
                          }),
                    if (type == 'lead')
                      ListTile(
                          leading: const Icon(Icons.person_add),
                          title: Text(t('تحويل إلى عميل|Convert to customer')),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await DB.db.insert('parties', {'name': d['name'], 'type': 'customer', 'phone': d['phone'], 'notes': d['notes'], 'created_at': nowStr()});
                            await DB.db.update('entities', {'status': 'won'}, where: 'id=?', whereArgs: [r['id']]);
                            await DB.audit(DB.db, 'lead_to_customer', '${d['name']}', '');
                            if (c.mounted) toast(c, t('تم إنشاء العميل|Customer created'));
                            rl();
                          }),
                    ListTile(
                        leading: const Icon(Icons.delete_outline, color: Colors.red),
                        title: Text(t('حذف (إلى السلة)|Delete (to trash)'), style: const TextStyle(color: Colors.red)),
                        onTap: () async {
                          Navigator.pop(ctx);
                          await DB.db.update('entities', {'deleted': 1}, where: 'id=?', whereArgs: [r['id']]);
                          rl();
                        }),
                  ]))),
        );
      },
    );
  }
}

// ───────────────────────── الشركة والفروع ─────────────────────────
class BranchesScreen extends StatefulWidget {
  const BranchesScreen({super.key});
  @override
  State<BranchesScreen> createState() => _BranchesState();
}

class _BranchesState extends State<BranchesScreen> {
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: Text(t('الشركة والفروع|Company & branches')), bottom: TabBar(tabs: [Tab(text: t('بيانات الشركة|Company')), Tab(text: t('الفروع|Branches'))])),
        body: TabBarView(children: [
          ListView(padding: const EdgeInsets.all(12), children: [
            for (final e in [
              ['company', t('اسم الشركة|Company name')],
              ['company_phone', t('الهاتف|Phone')],
              ['company_address', t('العنوان|Address')],
              ['tax_no', t('الرقم الضريبي|Tax number')],
              ['country_code', t('رمز الدولة للواتساب (مثل 967)|WhatsApp country code (e.g. 967)')],
            ])
              Card(
                  child: ListTile(
                title: Text(e[1]),
                subtitle: Text(Cfg.get(e[0]).isEmpty ? '—' : Cfg.get(e[0])),
                trailing: const Icon(Icons.edit),
                onTap: () async {
                  final r = await formDialog(context, e[1], [FD('v', e[1], init: Cfg.get(e[0]))]);
                  if (r == null) return;
                  await Cfg.set(e[0], r['v'] ?? '');
                  setState(() {});
                },
              )),
            ListTile(title: Text(t('العملة الأساسية|Base currency')), subtitle: Text(Cur.base), trailing: const Icon(Icons.lock, size: 16)),
          ]),
          Lst(
            title: '',
            embedded: true,
            search: false,
            onAdd: () async {
              final r = await formDialog(context, t('فرع جديد|New branch'), [FD('name', t('الاسم|Name'), req: true), FD('phone', t('الهاتف|Phone')), FD('address', t('العنوان|Address'))]);
              if (r == null) return;
              await DB.db.insert('branches', {'name': r['name'], 'phone': r['phone'], 'address': r['address']});
              await DB.audit(DB.db, 'add_branch', '${r['name']}', '');
            },
            load: (_) => DB.db.query('branches', orderBy: 'id'),
            item: (c, r, rl) => ListTile(
              leading: Icon(Cfg.get('branch', '1') == '${r['id']}' ? Icons.radio_button_checked : Icons.store),
              title: Text('${r['name']}'),
              subtitle: Text('${r['phone'] ?? ''} ${r['address'] ?? ''}'),
              trailing: r['active'] == 1 ? null : statusChip(t('مؤرشف|Archived'), color: Colors.grey),
              onTap: () async {
                await Cfg.set('branch', '${r['id']}');
                if (c.mounted) toast(c, t('الفرع الحالي: |Current branch: ') + '${r['name']}');
                rl();
              },
              onLongPress: () async {
                await DB.db.update('branches', {'active': r['active'] == 1 ? 0 : 1}, where: 'id=?', whereArgs: [r['id']]);
                rl();
              },
            ),
          ),
        ]),
      ),
    );
  }
}


// ───────────────────────── المناديب والموزعون ─────────────────────────
class AgentsScreen extends StatelessWidget {
  const AgentsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Future<void> edit(Rw? a) async {
      final br = await opts('SELECT id, name FROM branches WHERE active=1');
      if (!context.mounted) return;
      final r = await formDialog(context, a == null ? t('مندوب جديد|New agent') : t('تعديل مندوب|Edit agent'), [
        FD('name', t('الاسم|Name'), req: true, init: '${a?['name'] ?? ''}'),
        FD('phone', t('الهاتف|Phone'), init: '${a?['phone'] ?? ''}'),
        FD('comm', t('نسبة العمولة % من المبيعات|Commission % of sales'), type: 'num', init: sv(a?['commission'])),
        FD('branch', t('الفرع|Branch'), type: 'drop', opts: br, init: '${a?['branch_id'] ?? ''}'),
        FD('notes', t('ملاحظات|Notes'), type: 'area', init: '${a?['notes'] ?? ''}'),
      ]);
      if (r == null) return;
      final data = {'name': r['name'], 'phone': r['phone'], 'commission': dn(r['comm']!), 'branch_id': int.tryParse(r['branch'] ?? ''), 'notes': r['notes']};
      if (a == null) {
        await DB.db.insert('agents', data);
      } else {
        await DB.db.update('agents', data, where: 'id=?', whereArgs: [a['id']]);
      }
      await DB.audit(DB.db, 'agent', '${r['name']}', '');
    }

    return Lst(
      title: t('المناديب والموزعون|Sales agents'),
      onAdd: () => edit(null),
      load: (q) => DB.db.rawQuery("SELECT a.*, (SELECT COUNT(*) FROM invoices WHERE agent_id=a.id AND type='sale' AND status='posted') n, (SELECT IFNULL(SUM(total*rate),0) FROM invoices WHERE agent_id=a.id AND type='sale' AND status='posted') s FROM agents a WHERE a.name LIKE ? ORDER BY a.active DESC, a.name", ['%$q%']),
      item: (c, r, rl) => ListTile(
        leading: const CircleAvatar(child: Icon(Icons.directions_car, size: 18)),
        title: Text('${r['name']}'),
        subtitle: Text('${r['n']} ${t('فاتورة|invoices')} · ${t('مبيعات|sales')} ${fmt(nz(r['s']))} · ${fmt(nz(r['commission']), 1)}%'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Text(t('العمولة|Commission'), style: const TextStyle(fontSize: 11)), Money(nz(r['s']) * nz(r['commission']) / 100), if (r['active'] != 1) statusChip(t('موقوف|Inactive'), color: Colors.grey)]),
        onTap: () async {
          await edit(r);
          rl();
        },
        onLongPress: () async {
          await DB.db.update('agents', {'active': r['active'] == 1 ? 0 : 1}, where: 'id=?', whereArgs: [r['id']]);
          rl();
        },
      ),
    );
  }
}
