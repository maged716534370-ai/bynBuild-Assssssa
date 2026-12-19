// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'db.dart';

final hideBal = ValueNotifier<bool>(false);

class Money extends StatelessWidget {
  final num v;
  final String cur;
  final TextStyle? style;
  final bool signed;
  const Money(this.v, {super.key, this.cur = '', this.style, this.signed = false});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: hideBal,
        builder: (_, h, __) {
          final c = cur.isEmpty ? Cur.base : cur;
          Color? col;
          if (signed) col = v > 0.004 ? Colors.green.shade700 : (v < -0.004 ? Colors.red.shade700 : null);
          return Text(h ? '•••• $c' : '${fmt(v)} $c', style: (style ?? const TextStyle()).copyWith(color: col), textDirection: TextDirection.ltr);
        },
      );
}

/// أصوات واهتزاز النظام (دون ملفات خارجية)
const _soundCh = MethodChannel('asm/sound');

/// نغمات حقيقية عبر ToneGenerator الأصلي في أندرويد: ok / err / click / done، مع رجوع لصوت النقر واللمس إن لم تتوفر.
void sfx({bool err = false, String? kind}) {
  if (!Cfg.on('sounds', true)) return;
  final k = kind ?? (err ? 'err' : 'click');
  _soundCh.invokeMethod<void>(k).catchError((_) {
    SystemSound.play(k == 'err' ? SystemSoundType.alert : SystemSoundType.click);
  });
  if (Cfg.on('haptics', true)) {
    if (k == 'err') {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.lightImpact();
    }
  }
}

void toast(BuildContext c, String m, {bool err = false, bool sound = true}) {
  if (sound) sfx(kind: err ? 'err' : 'ok');
  final s = ScaffoldMessenger.of(c);
  s.hideCurrentSnackBar();
  s.showSnackBar(SnackBar(content: Text(m), backgroundColor: err ? Colors.red.shade700 : null, duration: Duration(seconds: err ? 5 : 3)));
}

String errMsg(Object e) => e.toString().replaceFirst('Exception: ', '');

Future<bool> run(BuildContext c, Future<void> Function() f, {String? ok}) async {
  try {
    await f();
    if (ok != null && c.mounted) toast(c, ok);
    return true;
  } catch (e) {
    if (c.mounted) toast(c, errMsg(e), err: true);
    return false;
  }
}

Future<bool> ask(BuildContext c, String m) async {
  final r = await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(content: Text(m), actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('إلغاء|Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('تأكيد|Confirm'))),
          ]));
  return r == true;
}

Future<T?> go<T>(BuildContext c, Widget w) => Navigator.of(c).push<T>(MaterialPageRoute(builder: (_) => w));

Future<void> shareText(String text, {String? subject}) => Share.share(text, subject: subject);

Future<void> shareFile(String path) => Share.shareXFiles([XFile(path)]);

Future<String> writeTemp(String name, String content) async {
  final f = File('${Directory.systemTemp.path}/$name');
  await f.writeAsString(content);
  return f.path;
}

Widget fld(TextEditingController c, String label, {bool num = false, int lines = 1, bool pass = false, void Function(String)? onChanged, String? hint, bool enabled = true, Widget? suffix, void Function(String)? onSubmit, bool readOnly = false, VoidCallback? onTap}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: TextField(
      controller: c,
      enabled: enabled,
      readOnly: readOnly,
      onTap: onTap,
      obscureText: pass,
      maxLines: pass ? 1 : lines,
      keyboardType: num ? const TextInputType.numberWithOptions(decimal: true) : (pass ? TextInputType.number : TextInputType.text),
      onChanged: onChanged,
      onSubmitted: onSubmit,
      decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))), isDense: true, suffixIcon: suffix),
    ),
  );
}

Widget dateFld(BuildContext context, TextEditingController c, String label, {void Function()? onPick}) {
  return fld(c, label, readOnly: true, suffix: const Icon(Icons.calendar_today, size: 18), onTap: () async {
    final init = DateTime.tryParse(c.text) ?? DateTime.now();
    final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d != null) {
      c.text = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      onPick?.call();
    }
  });
}

Widget drop(String label, String? value, List<List<String>> opts, void Function(String?) on) {
  final v = opts.any((o) => o[0] == value) ? value : null;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: DropdownButtonFormField<String>(
      value: v,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))), isDense: true),
      items: [for (final o in opts) DropdownMenuItem(value: o[0], child: Text(o[1], overflow: TextOverflow.ellipsis))],
      onChanged: on,
    ),
  );
}

Widget section(BuildContext c, String title, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Row(children: [Expanded(child: Text(title, style: Theme.of(c).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold))), if (trailing != null) trailing]),
    );

Widget kv(String k, Widget v) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [Expanded(child: Text(k)), v]));

class Pick {
  final Future<List<Rw>> Function(String) load;
  Pick(this.load);
}

Future<Rw?> pick(BuildContext c, String title, Future<List<Rw>> Function(String q) load, String Function(Rw) label, {String Function(Rw)? sub}) {
  return showModalBottomSheet<Rw>(context: c, isScrollControlled: true, builder: (ctx) => _Picker(title, load, label, sub));
}

class _Picker extends StatefulWidget {
  final String title;
  final Future<List<Rw>> Function(String) load;
  final String Function(Rw) label;
  final String Function(Rw)? sub;
  const _Picker(this.title, this.load, this.label, this.sub);
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  List<Rw> rows = [];
  bool busy = true;
  @override
  void initState() {
    super.initState();
    _go('');
  }

  Future<void> _go(String q) async {
    final r = await widget.load(q);
    if (mounted) {
      setState(() {
        rows = r;
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium)),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(autofocus: false, onChanged: _go, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('بحث|Search'), isDense: true, border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)))))),
          Expanded(
              child: busy
                  ? const Center(child: CircularProgressIndicator())
                  : rows.isEmpty
                      ? Center(child: Text(t('لا نتائج|No results')))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (_, i) => ListTile(title: Text(widget.label(rows[i])), subtitle: widget.sub == null ? null : Text(widget.sub!(rows[i])), onTap: () => Navigator.pop(context, rows[i])))),
        ]),
      ),
    );
  }
}

class FD {
  final String k, label, type, init;
  final List<List<String>> opts;
  final bool req;
  const FD(this.k, this.label, {this.type = 'text', this.init = '', this.opts = const [], this.req = false});
}

Future<Map<String, String>?> formDialog(BuildContext c, String title, List<FD> fs) {
  final ctl = {for (final f in fs) f.k: TextEditingController(text: f.init)};
  for (final f in fs) {
    if (f.type == 'drop' && !f.opts.any((o) => o[0] == f.init) && f.opts.isNotEmpty) ctl[f.k]!.text = f.opts.first[0];
  }
  return showModalBottomSheet<Map<String, String>>(
    context: c,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final kids = <Widget>[Text(title, style: Theme.of(ctx).textTheme.titleMedium), const SizedBox(height: 8)];
      for (final f in fs) {
        final cc = ctl[f.k]!;
        if (f.type == 'drop') {
          kids.add(drop(f.label, cc.text, f.opts, (v) => setS(() => cc.text = v ?? '')));
        } else if (f.type == 'date') {
          kids.add(dateFld(ctx, cc, f.label));
        } else {
          kids.add(fld(cc, f.label, num: f.type == 'num', lines: f.type == 'area' ? 3 : 1, pass: f.type == 'pass'));
        }
      }
      kids.add(const SizedBox(height: 10));
      kids.add(Row(children: [
        Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx), child: Text(t('إلغاء|Cancel')))),
        const SizedBox(width: 10),
        Expanded(
            child: FilledButton(
                onPressed: () {
                  for (final f in fs) {
                    if (f.req && ctl[f.k]!.text.trim().isEmpty) {
                      toast(ctx, '${f.label} ${t('مطلوب|required')}', err: true);
                      return;
                    }
                  }
                  Navigator.pop(ctx, {for (final f in fs) f.k: ctl[f.k]!.text.trim()});
                },
                child: Text(t('حفظ|Save')))),
      ]));
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [...kids, const SizedBox(height: 16)])),
      );
    }),
  );
}

class Lst extends StatefulWidget {
  final String title;
  final Future<List<Rw>> Function(String q) load;
  final Widget Function(BuildContext, Rw, VoidCallback) item;
  final Future<void> Function()? onAdd;
  final List<Widget> actions;
  final bool search, embedded;
  final Widget? header;
  const Lst({super.key, required this.title, required this.load, required this.item, this.onAdd, this.actions = const [], this.search = true, this.embedded = false, this.header});
  @override
  State<Lst> createState() => _LstState();
}

class _LstState extends State<Lst> {
  List<Rw> rows = [];
  bool busy = true;
  String q = '';
  String? err;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final r = await widget.load(q);
      if (mounted) {
        setState(() {
          rows = r;
          busy = false;
          err = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          err = errMsg(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = Column(children: [
      if (widget.search)
        Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: TextField(
                onChanged: (v) {
                  q = v;
                  reload();
                },
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('بحث|Search'), isDense: true, border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)))))),
      if (widget.header != null) widget.header!,
      Expanded(
          child: busy
              ? const Center(child: CircularProgressIndicator())
              : err != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(err!, style: const TextStyle(color: Colors.red))))
                  : rows.isEmpty
                      ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.inbox_outlined, size: 56, color: Theme.of(context).hintColor), const SizedBox(height: 8), Text(t('لا توجد بيانات بعد — اضغط + للإضافة|Nothing here yet — tap + to add'), style: TextStyle(color: Theme.of(context).hintColor))]))
                      : RefreshIndicator(onRefresh: reload, child: ListView.builder(padding: const EdgeInsets.only(bottom: 90), itemCount: rows.length, itemBuilder: (c, i) => widget.item(c, rows[i], reload)))),
    ]);
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: Text(widget.title), actions: widget.actions),
      body: body,
      floatingActionButton: widget.onAdd == null
          ? null
          : FloatingActionButton(
              onPressed: () async {
                await widget.onAdd!();
                reload();
              },
              child: const Icon(Icons.add)),
    );
  }
}

class Bars extends StatelessWidget {
  final List<String> labels;
  final List<double> a, b;
  const Bars(this.labels, this.a, this.b, {super.key});
  @override
  Widget build(BuildContext context) {
    double mx = 1;
    for (final v in [...a, ...b]) {
      if (v > mx) mx = v;
    }
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
            Expanded(
                child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              FractionallySizedBox(heightFactor: (a[i] / mx).clamp(0.02, 1.0), child: Container(width: 9, color: cs.primary)),
              const SizedBox(width: 2),
              FractionallySizedBox(heightFactor: (b[i] / mx).clamp(0.02, 1.0), child: Container(width: 9, color: cs.tertiary)),
            ])),
            const SizedBox(height: 4),
            Text(labels[i], style: const TextStyle(fontSize: 11)),
          ])),
      ]),
    );
  }
}

Widget statusChip(String s, {Color? color}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: (color ?? Colors.blueGrey).withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
      child: Text(s, style: TextStyle(fontSize: 11, color: color ?? Colors.blueGrey)),
    );

Future<List<Rw>> accountsOf(String where, [List<Object?> args = const []]) => DB.db.query('accounts', where: where, whereArgs: args, orderBy: 'code');

Future<List<List<String>>> opts(String sql, [List<Object?> args = const []]) async {
  final r = await DB.db.rawQuery(sql, args);
  return [for (final x in r) ['${x.values.first}', '${x.values.last}']];
}

String sv(Object? v) {
  if (v == null) return '';
  if (v is num) return v == 0 ? '' : '$v';
  return '$v';
}

String typeName(String type) {
  switch (type) {
    case 'sale':
      return t('فاتورة بيع|Sales invoice');
    case 'purchase':
      return t('فاتورة شراء|Purchase invoice');
    case 'sale_return':
      return t('مرتجع مبيعات|Sales return');
    case 'purchase_return':
      return t('مرتجع مشتريات|Purchase return');
    case 'quote':
      return t('عرض سعر|Quotation');
    case 'sale_order':
      return t('أمر بيع|Sales order');
    case 'purchase_order':
      return t('أمر شراء|Purchase order');
  }
  return type;
}

String statusName(String s) {
  switch (s) {
    case 'posted':
      return t('معتمدة|Posted');
    case 'draft':
      return t('معلقة|Held');
    case 'cancelled':
      return t('ملغاة|Cancelled');
    case 'open':
      return t('مفتوح|Open');
    case 'converted':
      return t('تم التحويل|Converted');
  }
  return s;
}

final appTick = ValueNotifier<int>(0);


