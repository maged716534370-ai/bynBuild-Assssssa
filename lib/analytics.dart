// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'db.dart';
import 'ai_kb.dart';
import 'ai_nlu.dart';
import 'ai_skills.dart';
import 'engine.dart';

class Rpt {
  final String title;
  final List<String> cols;
  final List<List<Object?>> rows;
  final List<int> sumCols;
  Rpt(this.title, this.cols, this.rows, {this.sumCols = const []});

  String cell(Object? v) {
    if (v == null) return '';
    if (v is num) return fmt(v);
    return '$v';
  }

  List<List<String>> get table {
    final out = [for (final r in rows) [for (final c in r) cell(c)]];
    if (sumCols.isNotEmpty && rows.isNotEmpty) {
      out.add([
        for (var i = 0; i < cols.length; i++)
          i == 0 ? t('الإجمالي|Total') : (sumCols.contains(i) ? fmt(rows.fold<double>(0, (a, r) => a + nz(r[i]))) : '')
      ]);
    }
    return out;
  }

  String csv() {
    String q(String s) => '"${s.replaceAll('"', '""')}"';
    final b = StringBuffer('\uFEFF')..writeln(cols.map(q).join(','));
    for (final r in table) {
      b.writeln(r.map(q).join(','));
    }
    return b.toString();
  }
}

class Rep {
  static String ym(DateTime d) => DateFormat('yyyy-MM', 'en').format(d);
  static String ymd(DateTime d) => DateFormat('yyyy-MM-dd', 'en').format(d);

  static Future<double> _one(String sql, [List<Object?> a = const []]) async => nz((await DB.db.rawQuery(sql, a)).first.values.first);

  static Future<double> profit(String from, String to) => _one(
      "SELECT IFNULL(SUM(CASE a.type WHEN 'revenue' THEN l.credit-l.debit ELSE -(l.debit-l.credit) END),0) FROM lines l JOIN accounts a ON a.id=l.account_id JOIN entries e ON e.id=l.entry_id WHERE a.type IN ('revenue','expense') AND e.type!='closing' AND e.date>=? AND e.date<=?",
      [from, to]);

  static Future<double> accSum(String type, String from, String to) => _one(
      "SELECT IFNULL(SUM(CASE a.type WHEN 'revenue' THEN l.credit-l.debit ELSE l.debit-l.credit END),0) FROM lines l JOIN accounts a ON a.id=l.account_id JOIN entries e ON e.id=l.entry_id WHERE a.type=? AND e.type!='closing' AND e.date>=? AND e.date<=?",
      [type, from, to]);

  static Future<double> salesNet(String from, String to) => _one(
      "SELECT IFNULL(SUM(CASE type WHEN 'sale' THEN (total-tax)*rate ELSE -(total-tax)*rate END),0) FROM invoices WHERE status='posted' AND type IN ('sale','sale_return') AND date>=? AND date<=?", [from, to]);

  static Future<double> purchasesNet(String from, String to) => _one(
      "SELECT IFNULL(SUM(CASE type WHEN 'purchase' THEN (total-tax)*rate ELSE -(total-tax)*rate END),0) FROM invoices WHERE status='posted' AND type IN ('purchase','purchase_return') AND date>=? AND date<=?", [from, to]);

  static Future<Map<String, double>> kpis() async {
    final td = today(), ms = '${td.substring(0, 8)}01';
    final m = <String, double>{};
    m['sales_today'] = await salesNet(td, td);
    m['sales_month'] = await salesNet(ms, td);
    m['purch_month'] = await purchasesNet(ms, td);
    m['profit_month'] = await profit(ms, td);
    m['exp_month'] = await accSum('expense', ms, td);
    m['recv'] = await _one('SELECT IFNULL(SUM(b),0) FROM (SELECT SUM(debit-credit) b FROM lines WHERE party_id IS NOT NULL GROUP BY party_id) WHERE b>0.005');
    m['pay'] = await _one('SELECT IFNULL(-SUM(b),0) FROM (SELECT SUM(debit-credit) b FROM lines WHERE party_id IS NOT NULL GROUP BY party_id) WHERE b<-0.005');
    m['stock'] = await _one("SELECT IFNULL(SUM(m.qty*p.cost),0) FROM moves m JOIN products p ON p.id=m.product_id WHERE p.kind!='service'");
    m['profit_today'] = await profit(td, td);
    m['profit_year'] = await profit('${td.substring(0, 4)}-01-01', td);
    m['overdue'] = await _one("SELECT IFNULL(SUM((total-paid)*rate),0) FROM invoices WHERE type='sale' AND status='posted' AND due!='' AND due<? AND total-paid>0.005", [td]);
    m['cash'] = await _one("SELECT IFNULL(SUM(l.debit-l.credit),0) FROM lines l JOIN accounts a ON a.id=l.account_id WHERE a.kind IN ('cash','bank')");
    return m;
  }

  static Future<List<List<double>>> last7() async {
    final s = <double>[], e = <double>[];
    for (var i = 6; i >= 0; i--) {
      final d = ymd(DateTime.now().subtract(Duration(days: i)));
      s.add(await salesNet(d, d));
      e.add(await accSum('expense', d, d));
    }
    return [s, e];
  }

  static Future<List<List<double>>> last6Months() async {
    final s = <double>[], e = <double>[];
    final now = DateTime.now();
    for (var i = 5; i >= 0; i--) {
      final a = ymd(DateTime(now.year, now.month - i, 1)), b = ymd(DateTime(now.year, now.month - i + 1, 0));
      s.add(await salesNet(a, b));
      e.add(await accSum('expense', a, b));
    }
    return [s, e];
  }

  static List<String> last6Labels() => [for (var i = 5; i >= 0; i--) DateTime(DateTime.now().year, DateTime.now().month - i, 1).month.toString()];

  static List<String> last7Labels() => [for (var i = 6; i >= 0; i--) DateTime.now().subtract(Duration(days: i)).day.toString()];

  static const catalog = <List<String>>[
    ['sales', 'تقرير المبيعات|Sales report'],
    ['purchases', 'تقرير المشتريات|Purchases report'],
    ['profit_product', 'الربح لكل منتج|Profit by product'],
    ['profit_customer', 'الربح لكل عميل|Profit by customer'],
    ['profit_invoice', 'الربح لكل فاتورة|Profit by invoice'],
    ['sales_user', 'المبيعات حسب المستخدم/الكاشير|Sales by user'],
    ['expenses', 'تقرير المصروفات|Expenses report'],
    ['revenues', 'تقرير الإيرادات|Revenue report'],
    ['customers', 'أرصدة العملاء|Customer balances'],
    ['suppliers', 'أرصدة الموردين|Supplier balances'],
    ['aging', 'أعمار الديون|Debt aging'],
    ['stock', 'تقييم المخزون|Inventory valuation'],
    ['lowstock', 'أصناف تحت الحد الأدنى|Low stock'],
    ['dead', 'المخزون الراكد (60 يوم)|Dead stock (60 days)'],
    ['cash', 'الصناديق والبنوك|Cash & banks'],
    ['trial', 'ميزان المراجعة|Trial balance'],
    ['income', 'قائمة الدخل|Income statement'],
    ['balance', 'الميزانية العمومية|Balance sheet'],
    ['cashflow', 'التدفقات النقدية|Cash flow'],
    ['tax', 'تقرير الضريبة|VAT report'],
    ['branches', 'مقارنة الفروع|Branch comparison'],
    ['projects', 'ربحية المشاريع|Project profitability'],
    ['currency', 'التعرض للعملات|Currency exposure'],
    ['payroll', 'تقرير الرواتب|Payroll report'],
    ['assets', 'سجل الأصول|Assets register'],
    ['kpi', 'مؤشرات الأداء KPI|KPI summary'],
    ['journal', 'دفتر اليومية|Journal book'],
    ['agents', 'مبيعات وعمولات المندوبين|Agents sales & commission'],
    ['supplier_spend', 'تحليل الإنفاق على الموردين|Supplier spend'],
    ['inactive', 'العملاء غير النشطين (60 يوم)|Inactive customers'],
    ['top_products', 'أكثر المنتجات مبيعًا|Best-selling products'],
    ['forecast', 'توقع المبيعات والتدفق (الشهر)|Month forecast'],
    ['price_history', 'سجل أسعار الشراء|Purchase price history'],
    ['abc_products', 'تحليل ABC للمنتجات|ABC analysis (products)'],
    ['abc_customers', 'تحليل ABC للعملاء|ABC analysis (customers)'],
    ['sales_category', 'المبيعات حسب التصنيف|Sales by category'],
    ['sales_trend', 'اتجاه 12 شهرًا (مبيعات/مشتريات/مصروفات/ربح)|12-month trend'],
    ['methods', 'المقبوضات والمدفوعات حسب الطريقة|Payments by method'],
  ];

  static Future<Rpt> run(String id, String from, String to) async {
    if (const ['journal', 'agents', 'supplier_spend', 'inactive', 'top_products', 'forecast', 'sales_category', 'sales_trend', 'methods', 'price_history', 'abc_products', 'abc_customers'].contains(id)) return _extra(id, from, to);
    final d = DB.db;
    switch (id) {
      case 'sales':
      case 'purchases': {
        final r = await d.rawQuery(
            "SELECT i.no,i.date,p.name,i.cur,i.total,i.paid,i.total-i.paid rem,i.total*i.rate base FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type=? AND i.status='posted' AND i.date>=? AND i.date<=? ORDER BY i.date DESC,i.id DESC",
            [id == 'sales' ? 'sale' : 'purchase', from, to]);
        return Rpt(t(id == 'sales' ? 'المبيعات|Sales' : 'المشتريات|Purchases'), [t('الرقم|No'), t('التاريخ|Date'), t('الطرف|Party'), t('العملة|Cur'), t('الإجمالي|Total'), t('المدفوع|Paid'), t('المتبقي|Remaining'), t('بالأساسية|Base')],
            [for (final x in r) [x['no'], x['date'], x['name'], x['cur'], x['total'], x['paid'], x['rem'], x['base']]], sumCols: [7]);
      }
      case 'profit_product': {
        final r = await d.rawQuery(
            "SELECT il.name, SUM(il.qty*il.factor) q, SUM(il.total*i.rate*(i.subtotal-i.discount)/NULLIF(i.subtotal,0)) rev, SUM(il.cost*il.qty*il.factor) cst FROM inv_lines il JOIN invoices i ON i.id=il.invoice_id WHERE i.type='sale' AND i.status='posted' AND i.date>=? AND i.date<=? GROUP BY il.product_id, il.name ORDER BY rev DESC",
            [from, to]);
        return Rpt(t('الربح لكل منتج|Profit by product'), [t('المنتج|Product'), t('الكمية|Qty'), t('الإيراد|Revenue'), t('التكلفة|Cost'), t('الربح|Profit'), t('الهامش %|Margin %')],
            [for (final x in r) [x['name'], x['q'], x['rev'], x['cst'], nz(x['rev']) - nz(x['cst']), nz(x['rev']) == 0 ? 0 : (nz(x['rev']) - nz(x['cst'])) * 100 / nz(x['rev'])]], sumCols: [2, 3, 4]);
      }
      case 'profit_customer': {
        final r = await d.rawQuery(
            "SELECT p.name, SUM(i.total*i.rate) rev, SUM((SELECT IFNULL(SUM(il.cost*il.qty*il.factor),0) FROM inv_lines il WHERE il.invoice_id=i.id)) cst FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='posted' AND i.date>=? AND i.date<=? GROUP BY p.id ORDER BY rev DESC",
            [from, to]);
        return Rpt(t('الربح لكل عميل|Profit by customer'), [t('العميل|Customer'), t('المبيعات|Sales'), t('التكلفة|Cost'), t('الربح|Profit')], [for (final x in r) [x['name'], x['rev'], x['cst'], nz(x['rev']) - nz(x['cst'])]], sumCols: [1, 2, 3]);
      }
      case 'profit_invoice': {
        final r = await d.rawQuery(
            "SELECT i.no,i.date,p.name,(i.total-i.tax)*i.rate rev,(SELECT IFNULL(SUM(il.cost*il.qty*il.factor),0) FROM inv_lines il WHERE il.invoice_id=i.id) cst FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='posted' AND i.date>=? AND i.date<=? ORDER BY i.date DESC",
            [from, to]);
        return Rpt(t('الربح لكل فاتورة|Profit by invoice'), [t('الرقم|No'), t('التاريخ|Date'), t('العميل|Customer'), t('الإيراد|Revenue'), t('التكلفة|Cost'), t('الربح|Profit')],
            [for (final x in r) [x['no'], x['date'], x['name'], x['rev'], x['cst'], nz(x['rev']) - nz(x['cst'])]], sumCols: [3, 4, 5]);
      }
      case 'sales_user': {
        final r = await d.rawQuery("SELECT user, COUNT(*) n, SUM(total*rate) s FROM invoices WHERE type='sale' AND status='posted' AND date>=? AND date<=? GROUP BY user ORDER BY s DESC", [from, to]);
        return Rpt(t('المبيعات حسب المستخدم|Sales by user'), [t('المستخدم|User'), t('عدد الفواتير|Invoices'), t('المبيعات|Sales')], [for (final x in r) [x['user'], x['n'], x['s']]], sumCols: [2]);
      }
      case 'expenses':
      case 'revenues': {
        final ty = id == 'expenses' ? 'expense' : 'revenue';
        final r = await d.rawQuery(
            "SELECT a.code,a.name, SUM(CASE a.type WHEN 'revenue' THEN l.credit-l.debit ELSE l.debit-l.credit END) v FROM lines l JOIN accounts a ON a.id=l.account_id JOIN entries e ON e.id=l.entry_id WHERE a.type=? AND e.type!='closing' AND e.date>=? AND e.date<=? GROUP BY a.id HAVING ABS(v)>0.0001 ORDER BY v DESC",
            [ty, from, to]);
        return Rpt(t(id == 'expenses' ? 'المصروفات|Expenses' : 'الإيرادات|Revenue'), [t('الكود|Code'), t('الحساب|Account'), t('المبلغ|Amount')], [for (final x in r) [x['code'], x['name'], x['v']]], sumCols: [2]);
      }
      case 'customers':
      case 'suppliers': {
        final r = await d.rawQuery('SELECT p.name,p.phone,l.cur, SUM(l.fx) fx, SUM(l.debit-l.credit) base FROM parties p JOIN lines l ON l.party_id=p.id WHERE p.deleted=0 GROUP BY p.id,l.cur HAVING ABS(SUM(l.fx))>0.0001 ORDER BY base DESC');
        final isC = id == 'customers';
        final rows = [for (final x in r) if (isC ? nz(x['fx']) > 0 : nz(x['fx']) < 0) [x['name'], x['phone'], x['cur'], nz(x['fx']).abs(), nz(x['base']).abs()]];
        return Rpt(t(isC ? 'أرصدة العملاء (لنا)|Customers owing us' : 'أرصدة الموردين (علينا)|Suppliers we owe'), [t('الاسم|Name'), t('الهاتف|Phone'), t('العملة|Cur'), t('المبلغ|Amount'), t('بالأساسية|Base')], rows, sumCols: [4]);
      }
      case 'aging': {
        final r = await d.rawQuery(
            "SELECT p.name, i.no, i.cur, i.total-i.paid rem, i.rate, IFNULL(NULLIF(i.due,''),i.date) dd FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='posted' AND i.total-i.paid>0.005 ORDER BY dd");
        final now = DateTime.now();
        final rows = <List<Object?>>[];
        for (final x in r) {
          final dd = DateTime.tryParse('${x['dd']}') ?? now;
          final days = now.difference(dd).inDays;
          final b = nz(x['rem']) * nz(x['rate']);
          rows.add([x['name'], x['no'], x['dd'], days < 0 ? 0 : days, days <= 30 ? b : 0, days > 30 && days <= 60 ? b : 0, days > 60 && days <= 90 ? b : 0, days > 90 ? b : 0]);
        }
        return Rpt(t('أعمار الديون|Debt aging'), [t('العميل|Customer'), t('الفاتورة|Invoice'), t('الاستحقاق|Due'), t('أيام|Days'), '0-30', '31-60', '61-90', '90+'], rows, sumCols: [4, 5, 6, 7]);
      }
      case 'stock': {
        final r = await d.rawQuery("SELECT p.name,p.unit,p.cost, IFNULL(SUM(m.qty),0) q FROM products p LEFT JOIN moves m ON m.product_id=p.id WHERE p.deleted=0 AND p.kind!='service' GROUP BY p.id ORDER BY p.name");
        return Rpt(t('تقييم المخزون|Inventory valuation'), [t('الصنف|Item'), t('الوحدة|Unit'), t('الكمية|Qty'), t('متوسط التكلفة|Avg cost'), t('القيمة|Value')], [for (final x in r) [x['name'], x['unit'], x['q'], x['cost'], nz(x['q']) * nz(x['cost'])]], sumCols: [4]);
      }
      case 'lowstock': {
        final r = await d.rawQuery("SELECT p.name,p.min_qty,p.reorder, IFNULL(SUM(m.qty),0) q FROM products p LEFT JOIN moves m ON m.product_id=p.id WHERE p.deleted=0 AND p.kind!='service' GROUP BY p.id HAVING q<=MAX(p.min_qty,p.reorder) AND MAX(p.min_qty,p.reorder)>0 ORDER BY q");
        return Rpt(t('أصناف تحت الحد|Low stock'), [t('الصنف|Item'), t('الحد الأدنى|Min'), t('نقطة الطلب|Reorder'), t('المتاح|On hand')], [for (final x in r) [x['name'], x['min_qty'], x['reorder'], x['q']]]);
      }
      case 'dead': {
        final cut = ymd(DateTime.now().subtract(const Duration(days: 60)));
        final r = await d.rawQuery(
            "SELECT p.name,p.cost, IFNULL(SUM(m.qty),0) q, (SELECT MAX(date) FROM moves WHERE product_id=p.id AND type='sale') last_sale FROM products p LEFT JOIN moves m ON m.product_id=p.id WHERE p.deleted=0 AND p.kind!='service' GROUP BY p.id HAVING q>0 AND (last_sale IS NULL OR last_sale<?) ORDER BY q*p.cost DESC",
            [cut]);
        return Rpt(t('المخزون الراكد|Dead stock'), [t('الصنف|Item'), t('الكمية|Qty'), t('آخر بيع|Last sale'), t('القيمة المجمدة|Frozen value')], [for (final x in r) [x['name'], x['q'], x['last_sale'] ?? '-', nz(x['q']) * nz(x['cost'])]], sumCols: [3]);
      }
      case 'cash': {
        final r = await Acc.cashAccounts(d);
        return Rpt(t('الصناديق والبنوك|Cash & banks'), [t('الحساب|Account'), t('النوع|Type'), t('العملة|Cur'), t('الرصيد|Balance'), t('بالأساسية|Base')],
            [for (final x in r) [x['name'], x['kind'] == 'bank' ? t('بنك|Bank') : t('صندوق|Cash'), x['cur'], x['fx'], x['base']]], sumCols: [4]);
      }
      case 'trial': {
        final r = await Acc.trial(d, from: null, to: to);
        double td = 0, tc = 0;
        final rows = <List<Object?>>[];
        for (final x in r) {
          if (nz(x['d']) == 0 && nz(x['c']) == 0) continue;
          final b = nz(x['d']) - nz(x['c']);
          rows.add([x['code'], x['name'], b > 0 ? b : 0, b < 0 ? -b : 0]);
          td += b > 0 ? b : 0;
          tc += b < 0 ? -b : 0;
        }
        return Rpt(t('ميزان المراجعة حتى $to|Trial balance up to $to'), [t('الكود|Code'), t('الحساب|Account'), t('مدين|Debit'), t('دائن|Credit')], rows, sumCols: [2, 3]);
      }
      case 'income': {
        final r = await Acc.trial(d, from: from, to: to);
        final rows = <List<Object?>>[];
        double rev = 0, exp = 0;
        rows.add([t('الإيرادات|Revenue'), null]);
        for (final x in r) {
          if (x['type'] == 'revenue' && x['parent_id'] != null) {
            final v = nz(x['c']) - nz(x['d']);
            if (v.abs() > 0.0001) {
              rows.add(['  ${x['name']}', v]);
              rev += v;
            }
          }
        }
        rows.add([t('إجمالي الإيرادات|Total revenue'), rev]);
        rows.add([t('المصروفات|Expenses'), null]);
        for (final x in r) {
          if (x['type'] == 'expense' && x['parent_id'] != null) {
            final v = nz(x['d']) - nz(x['c']);
            if (v.abs() > 0.0001) {
              rows.add(['  ${x['name']}', v]);
              exp += v;
            }
          }
        }
        rows.add([t('إجمالي المصروفات|Total expenses'), exp]);
        rows.add([t('صافي الربح / (الخسارة)|Net profit / (loss)'), rev - exp]);
        return Rpt(t('قائمة الدخل $from → $to|Income statement $from → $to'), [t('البند|Item'), t('المبلغ|Amount')], rows);
      }
      case 'balance': {
        final r = await Acc.trial(d, from: null, to: to);
        final rows = <List<Object?>>[];
        double a = 0, l = 0, e = 0, pl = 0;
        void sect(String title, String type, bool debitNormal, void Function(double) add) {
          rows.add([title, null]);
          double tot = 0;
          for (final x in r) {
            if (x['type'] == type && x['parent_id'] != null) {
              final v = debitNormal ? nz(x['d']) - nz(x['c']) : nz(x['c']) - nz(x['d']);
              if (v.abs() > 0.0001) {
                rows.add(['  ${x['name']}', v]);
                tot += v;
              }
            }
          }
          rows.add([t('الإجمالي|Total'), tot]);
          add(tot);
        }
        for (final x in r) {
          if (x['type'] == 'revenue') pl += nz(x['c']) - nz(x['d']);
          if (x['type'] == 'expense') pl -= nz(x['d']) - nz(x['c']);
        }
        sect(t('الأصول|Assets'), 'asset', true, (v) => a = v);
        sect(t('الخصوم|Liabilities'), 'liability', false, (v) => l = v);
        sect(t('حقوق الملكية|Equity'), 'equity', false, (v) => e = v);
        rows.add([t('أرباح الفترة غير المقفلة|Current period earnings'), pl]);
        rows.add([t('الخصوم + الملكية + الأرباح|Liabilities + Equity + Earnings'), l + e + pl]);
        rows.add([t('فرق التوازن (يجب أن يكون 0)|Imbalance (should be 0)'), a - (l + e + pl)]);
        return Rpt(t('الميزانية العمومية حتى $to|Balance sheet up to $to'), [t('البند|Item'), t('المبلغ|Amount')], rows);
      }
      case 'cashflow': {
        final r = await d.rawQuery(
            "SELECT e.type, SUM(CASE WHEN l.debit>l.credit THEN l.debit-l.credit ELSE 0 END) inflow, SUM(CASE WHEN l.credit>l.debit THEN l.credit-l.debit ELSE 0 END) outflow FROM lines l JOIN accounts a ON a.id=l.account_id JOIN entries e ON e.id=l.entry_id WHERE a.kind IN ('cash','bank') AND e.date>=? AND e.date<=? GROUP BY e.type",
            [from, to]);
        return Rpt(t('التدفقات النقدية|Cash flow'), [t('نوع العملية|Type'), t('وارد|Inflow'), t('صادر|Outflow'), t('الصافي|Net')], [for (final x in r) [x['type'], x['inflow'], x['outflow'], nz(x['inflow']) - nz(x['outflow'])]], sumCols: [1, 2, 3]);
      }
      case 'tax': {
        final o = await _one("SELECT IFNULL(SUM(CASE type WHEN 'sale' THEN tax*rate ELSE -tax*rate END),0) FROM invoices WHERE status='posted' AND type IN ('sale','sale_return') AND date>=? AND date<=?", [from, to]);
        final i = await _one("SELECT IFNULL(SUM(CASE type WHEN 'purchase' THEN tax*rate ELSE -tax*rate END),0) FROM invoices WHERE status='posted' AND type IN ('purchase','purchase_return') AND date>=? AND date<=?", [from, to]);
        return Rpt(t('تقرير الضريبة|VAT report'), [t('البند|Item'), t('المبلغ|Amount')], [
          [t('ضريبة المخرجات (المبيعات)|Output VAT'), o],
          [t('ضريبة المدخلات (المشتريات)|Input VAT'), i],
          [t('الصافي المستحق|Net payable'), o - i]
        ]);
      }
      case 'branches': {
        final r = await d.rawQuery(
            "SELECT b.name, SUM(CASE WHEN a.type='revenue' THEN l.credit-l.debit ELSE 0 END) rev, SUM(CASE WHEN a.type='expense' THEN l.debit-l.credit ELSE 0 END) exp FROM branches b LEFT JOIN entries e ON e.branch_id=b.id AND e.type!='closing' AND e.date>=? AND e.date<=? LEFT JOIN lines l ON l.entry_id=e.id LEFT JOIN accounts a ON a.id=l.account_id GROUP BY b.id",
            [from, to]);
        return Rpt(t('مقارنة الفروع|Branch comparison'), [t('الفرع|Branch'), t('الإيرادات|Revenue'), t('المصروفات|Expenses'), t('الربح|Profit')], [for (final x in r) [x['name'], x['rev'], x['exp'], nz(x['rev']) - nz(x['exp'])]], sumCols: [1, 2, 3]);
      }
      case 'projects': {
        final r = await d.rawQuery(
            "SELECT pr.name, pr.budget, SUM(CASE WHEN a.type='revenue' THEN l.credit-l.debit ELSE 0 END) rev, SUM(CASE WHEN a.type='expense' THEN l.debit-l.credit ELSE 0 END) exp FROM projects pr LEFT JOIN entries e ON e.project_id=pr.id LEFT JOIN lines l ON l.entry_id=e.id LEFT JOIN accounts a ON a.id=l.account_id GROUP BY pr.id");
        return Rpt(t('ربحية المشاريع|Project profitability'), [t('المشروع|Project'), t('الميزانية|Budget'), t('الإيراد|Revenue'), t('التكلفة|Cost'), t('الربح|Profit')], [for (final x in r) [x['name'], x['budget'], x['rev'], x['exp'], nz(x['rev']) - nz(x['exp'])]], sumCols: [2, 3, 4]);
      }
      case 'currency': {
        final r = await d.rawQuery(
            "SELECT l.cur, SUM(CASE WHEN a.kind IN ('cash','bank') THEN l.fx ELSE 0 END) cash, SUM(CASE WHEN l.party_id IS NOT NULL AND l.fx>0 THEN l.fx WHEN l.party_id IS NOT NULL THEN 0 ELSE 0 END) recv, SUM(CASE WHEN l.party_id IS NOT NULL AND l.fx<0 THEN -l.fx ELSE 0 END) pay FROM lines l JOIN accounts a ON a.id=l.account_id GROUP BY l.cur");
        return Rpt(t('التعرض للعملات (صافي القيود)|Currency exposure'), [t('العملة|Cur'), t('نقد وبنوك|Cash & banks'), t('مدين الأطراف|Receivable moves'), t('دائن الأطراف|Payable moves')], [for (final x in r) [x['cur'], x['cash'], x['recv'], x['pay']]]);
      }
      case 'payroll': {
        final r = await d.rawQuery('SELECT pr.month,e.name,pr.base,pr.allow,pr.bonus,pr.overtime,pr.deduct,pr.advance,pr.net,pr.status FROM payroll pr JOIN employees e ON e.id=pr.emp_id WHERE pr.month>=? AND pr.month<=? ORDER BY pr.month DESC,e.name', [from.substring(0, 7), to.substring(0, 7)]);
        return Rpt(t('تقرير الرواتب|Payroll'), [t('الشهر|Month'), t('الموظف|Employee'), t('الأساسي|Base'), t('بدلات|Allow'), t('حوافز|Bonus'), t('إضافي|OT'), t('خصم|Deduct'), t('سلفة|Adv'), t('الصافي|Net'), t('الحالة|Status')],
            [for (final x in r) [x['month'], x['name'], x['base'], x['allow'], x['bonus'], x['overtime'], x['deduct'], x['advance'], x['net'], x['status']]], sumCols: [8]);
      }
      case 'assets': {
        final r = await d.query('assets', orderBy: 'name');
        return Rpt(t('سجل الأصول|Assets register'), [t('الأصل|Asset'), t('التكلفة|Cost'), t('مجمع الإهلاك|Acc. dep.'), t('القيمة الدفترية|Book value'), t('الحالة|Status')],
            [for (final x in r) [x['name'], x['cost'], x['acc_dep'], nz(x['cost']) - nz(x['acc_dep']), x['status']]], sumCols: [1, 2, 3]);
      }
      case 'kpi': {
        final k = await kpis();
        final sm = k['sales_month']!, pm = k['profit_month']!;
        return Rpt(t('مؤشرات الأداء|KPIs'), [t('المؤشر|KPI'), t('القيمة|Value')], [
          [t('مبيعات اليوم|Sales today'), k['sales_today']],
          [t('مبيعات الشهر|Sales this month'), sm],
          [t('مشتريات الشهر|Purchases this month'), k['purch_month']],
          [t('مصروفات الشهر|Expenses this month'), k['exp_month']],
          [t('ربح الشهر|Profit this month'), pm],
          [t('هامش الربح %|Profit margin %'), sm == 0 ? 0 : pm * 100 / sm],
          [t('لنا عند الناس|Receivable'), k['recv']],
          [t('علينا للموردين|Payable'), k['pay']],
          [t('قيمة المخزون|Stock value'), k['stock']],
          [t('النقد والبنوك|Cash & banks'), k['cash']],
          [t('نسبة السيولة (نقد ÷ التزامات)|Liquidity (cash ÷ payables)'), (k['pay'] ?? 0) == 0 ? 0 : (k['cash'] ?? 0) / k['pay']!],
        ]);
      }
    }
    throw Exception('Unknown report');
  }

  static Future<Rpt> _extra(String id, String from, String to) async {
    final d = DB.db;
    switch (id) {
      case 'journal':
        {
          final r = await d.rawQuery('SELECT e.date,e.no,e.memo,a.code,a.name,l.debit,l.credit FROM lines l JOIN entries e ON e.id=l.entry_id JOIN accounts a ON a.id=l.account_id WHERE e.date>=? AND e.date<=? ORDER BY e.date,e.id,l.id LIMIT 2000', [from, to]);
          return Rpt(t('دفتر اليومية|Journal'), [t('التاريخ|Date'), t('القيد|Entry'), t('البيان|Memo'), t('الحساب|Account'), t('مدين|Debit'), t('دائن|Credit')], [for (final x in r) [x['date'], x['no'], x['memo'], '${x['code']} ${x['name']}', x['debit'], x['credit']]], sumCols: [4, 5]);
        }
      case 'agents':
        {
          final r = await d.rawQuery("SELECT a.name,a.commission, COUNT(i.id) n, IFNULL(SUM(i.total*i.rate),0) s FROM agents a LEFT JOIN invoices i ON i.agent_id=a.id AND i.type='sale' AND i.status='posted' AND i.date>=? AND i.date<=? GROUP BY a.id", [from, to]);
          return Rpt(t('المندوبون|Agents'), [t('المندوب|Agent'), t('الفواتير|Invoices'), t('المبيعات|Sales'), t('العمولة %|Comm %'), t('العمولة|Commission')], [for (final x in r) [x['name'], x['n'], x['s'], x['commission'], nz(x['s']) * nz(x['commission']) / 100]], sumCols: [2, 4]);
        }
      case 'supplier_spend':
        {
          final r = await d.rawQuery("SELECT p.name, COUNT(i.id) n, SUM(i.total*i.rate) s, AVG(i.total*i.rate) av, MAX(i.date) last FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='purchase' AND i.status='posted' AND i.date>=? AND i.date<=? GROUP BY p.id ORDER BY s DESC", [from, to]);
          return Rpt(t('الإنفاق على الموردين|Supplier spend'), [t('المورد|Supplier'), t('عدد الفواتير|Invoices'), t('الإجمالي|Total'), t('المتوسط|Average'), t('آخر شراء|Last purchase')], [for (final x in r) [x['name'], x['n'], x['s'], x['av'], x['last']]], sumCols: [2]);
        }
      case 'inactive':
        {
          final cut = ymd(DateTime.now().subtract(const Duration(days: 60)));
          final r = await d.rawQuery("SELECT p.name,p.phone, MAX(i.date) last, SUM(i.total*i.rate) s FROM parties p JOIN invoices i ON i.party_id=p.id AND i.type='sale' AND i.status='posted' WHERE p.deleted=0 AND p.id!=1 GROUP BY p.id HAVING last<? ORDER BY last", [cut]);
          return Rpt(t('عملاء غير نشطين|Inactive customers'), [t('العميل|Customer'), t('الهاتف|Phone'), t('آخر شراء|Last purchase'), t('إجمالي مشترياته|Lifetime sales')], [for (final x in r) [x['name'], x['phone'], x['last'], x['s']]], sumCols: [3]);
        }
      case 'top_products':
        {
          final r = await d.rawQuery("SELECT il.name, SUM(il.qty*il.factor) q, SUM(il.total*i.rate) rev FROM inv_lines il JOIN invoices i ON i.id=il.invoice_id WHERE i.type='sale' AND i.status='posted' AND i.date>=? AND i.date<=? GROUP BY il.product_id, il.name ORDER BY q DESC LIMIT 50", [from, to]);
          return Rpt(t('الأكثر مبيعًا|Best sellers'), [t('المنتج|Product'), t('الكمية|Qty'), t('الإيراد|Revenue')], [for (final x in r) [x['name'], x['q'], x['rev']]], sumCols: [2]);
        }
      case 'sales_category':
        {
          final r = await d.rawQuery("SELECT IFNULL(NULLIF(p.category,''),'-') cat, SUM(il.qty*il.factor) q, SUM(il.total*i.rate) rev FROM inv_lines il JOIN invoices i ON i.id=il.invoice_id LEFT JOIN products p ON p.id=il.product_id WHERE i.type='sale' AND i.status='posted' AND i.date>=? AND i.date<=? GROUP BY cat ORDER BY rev DESC", [from, to]);
          return Rpt(t('المبيعات حسب التصنيف|Sales by category'), [t('التصنيف|Category'), t('الكمية|Qty'), t('الإيراد|Revenue')], [for (final x in r) [x['cat'], x['q'], x['rev']]], sumCols: [2]);
        }
      case 'sales_trend':
        {
          final now = DateTime.now();
          final rows = <List<Object?>>[];
          for (var i = 11; i >= 0; i--) {
            final a = ymd(DateTime(now.year, now.month - i, 1)), b = ymd(DateTime(now.year, now.month - i + 1, 0));
            rows.add([a.substring(0, 7), await salesNet(a, b), await purchasesNet(a, b), await accSum('expense', a, b), await profit(a, b)]);
          }
          return Rpt(t('اتجاه 12 شهرًا|12-month trend'), [t('الشهر|Month'), t('المبيعات|Sales'), t('المشتريات|Purchases'), t('المصروفات|Expenses'), t('الربح|Profit')], rows, sumCols: [1, 2, 3, 4]);
        }
      case 'methods':
        {
          final r = await d.rawQuery("SELECT method, kind, COUNT(*) n, SUM(amount*rate) s FROM payments WHERE status='posted' AND date>=? AND date<=? GROUP BY method, kind ORDER BY kind, s DESC", [from, to]);
          return Rpt(t('المقبوضات والمدفوعات|Payments by method'), [t('الطريقة|Method'), t('النوع|Type'), t('العدد|Count'), t('الإجمالي (أساسية)|Total (base)')], [for (final x in r) [x['method'], x['kind'] == 'in' ? t('قبض|Receipt') : t('صرف|Payment'), x['n'], x['s']]], sumCols: [3]);
        }
      case 'abc_products':
      case 'abc_customers':
        {
          final prod = id == 'abc_products';
          final r = await d.rawQuery(
              prod
                  ? "SELECT il.name n, SUM(il.total*i.rate) v FROM inv_lines il JOIN invoices i ON i.id=il.invoice_id WHERE i.type='sale' AND i.status='posted' AND i.date>=? AND i.date<=? GROUP BY il.product_id, il.name ORDER BY v DESC"
                  : "SELECT p.name n, SUM(i.total*i.rate) v FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='posted' AND i.party_id!=1 AND i.date>=? AND i.date<=? GROUP BY p.id ORDER BY v DESC",
              [from, to]);
          final total = r.fold<double>(0, (a, x) => a + nz(x['v']));
          var cum = 0.0;
          final rows = <List<Object?>>[];
          for (final x in r) {
            final v = nz(x['v']);
            final before = total == 0 ? 0.0 : cum * 100 / total;
            cum += v;
            rows.add([x['n'], v, total == 0 ? 0 : v * 100 / total, total == 0 ? 0 : cum * 100 / total, before < 80 ? 'A' : (before < 95 ? 'B' : 'C')]);
          }
          return Rpt(prod ? t('تحليل ABC للمنتجات|ABC (products)') : t('تحليل ABC للعملاء|ABC (customers)'), [prod ? t('المنتج|Product') : t('العميل|Customer'), t('المبيعات|Sales'), t('النسبة %|Share %'), t('التراكمي %|Cumulative %'), t('الفئة|Class')], rows, sumCols: [1]);
        }
      case 'price_history':
        {
          final r = await d.rawQuery("SELECT il.name, p.name sup, i.date, il.price/il.factor*i.rate u FROM inv_lines il JOIN invoices i ON i.id=il.invoice_id JOIN parties p ON p.id=i.party_id WHERE i.type='purchase' AND i.status='posted' AND i.date>=? AND i.date<=? ORDER BY il.name, i.date, i.id", [from, to]);
          final last = <String, double>{};
          final rows = <List<Object?>>[];
          for (final x in r) {
            final k = '${x['name']}';
            final u = nz(x['u']);
            final prev = last[k];
            rows.add([x['name'], x['sup'], x['date'], u, prev == null || prev == 0 ? null : (u - prev) * 100 / prev]);
            last[k] = u;
          }
          return Rpt(t('سجل أسعار الشراء (التغير % عن الشراء السابق)|Purchase price history'), [t('الصنف|Item'), t('المورد|Supplier'), t('التاريخ|Date'), t('سعر الوحدة|Unit price'), t('التغير %|Change %')], rows);
        }
      case 'forecast':
        {
          final now = DateTime.now();
          final ms = ymd(DateTime(now.year, now.month, 1)), td = ymd(now);
          final dim = DateTime(now.year, now.month + 1, 0).day;
          final s = await salesNet(ms, td), e = await accSum('expense', ms, td), p = await profit(ms, td);
          final f = s / now.day * dim, fe = e / now.day * dim;
          final k = await kpis();
          return Rpt(t('توقع الشهر (تقديري من متوسط الأيام المنقضية)|Month forecast (estimate)'), [t('البند|Item'), t('الفعلي حتى اليوم|So far'), t('المتوقع للشهر|Forecast')], [
            [t('المبيعات|Sales'), s, f],
            [t('المصروفات|Expenses'), e, fe],
            [t('الربح|Profit'), p, p / now.day * dim],
            [t('النقد المتوقع نهاية الشهر|Cash at month end'), k['cash'], (k['cash'] ?? 0) + (f - s) - (fe - e)],
          ]);
        }
    }
    throw Exception('Unknown report');
  }
}

class Finding {
  final int level; // 0 ok, 1 warn, 2 error
  final String title, detail;
  final Future<void> Function()? fix;
  Finding(this.level, this.title, this.detail, {this.fix});
}

class Doctor {
  static Future<List<Finding>> scan() async {
    final d = DB.db;
    final out = <Finding>[];
    final ub = await d.rawQuery('SELECT e.no, SUM(l.debit)-SUM(l.credit) df FROM entries e JOIN lines l ON l.entry_id=e.id GROUP BY e.id HAVING ABS(df)>0.01');
    out.add(ub.isEmpty ? Finding(0, t('توازن القيود|Entry balance'), t('كل القيود متوازنة|All entries are balanced')) : Finding(2, t('قيود غير متوازنة|Unbalanced entries'), ub.map((e) => e['no']).join(', ')));
    final tb = await d.rawQuery('SELECT IFNULL(SUM(debit),0) d, IFNULL(SUM(credit),0) c FROM lines');
    final diff = nz(tb.first['d']) - nz(tb.first['c']);
    out.add(diff.abs() < 0.01 ? Finding(0, t('ميزان المراجعة|Trial balance'), t('المدين = الدائن|Debit = Credit')) : Finding(2, t('ميزان المراجعة غير متوازن|Trial balance mismatch'), fmt(diff)));
    final neg = await d.rawQuery("SELECT p.name, SUM(m.qty) q FROM products p JOIN moves m ON m.product_id=p.id WHERE p.kind!='service' GROUP BY p.id HAVING q<-0.0001");
    out.add(neg.isEmpty ? Finding(0, t('المخزون|Stock'), t('لا كميات سالبة|No negative quantities')) : Finding(1, t('أصناف بكمية سالبة|Negative stock'), neg.map((e) => '${e['name']} (${fmt(nz(e['q']))})').join(', ')));
    final noEntry = await d.rawQuery("SELECT no FROM invoices WHERE status='posted' AND (entry_id IS NULL OR entry_id NOT IN (SELECT id FROM entries))");
    out.add(noEntry.isEmpty ? Finding(0, t('ربط الفواتير|Invoice links'), t('كل الفواتير مرتبطة بقيود|All invoices have entries')) : Finding(2, t('فواتير بلا قيد|Invoices without entry'), noEntry.map((e) => e['no']).join(', ')));
    final payNo = await d.rawQuery("SELECT no FROM payments WHERE status='posted' AND (entry_id IS NULL OR entry_id NOT IN (SELECT id FROM entries))");
    out.add(payNo.isEmpty ? Finding(0, t('ربط السندات|Voucher links'), t('كل السندات مرتبطة بقيود|All vouchers have entries')) : Finding(2, t('سندات بلا قيد|Vouchers without entry'), payNo.map((e) => e['no']).join(', ')));
    final mis = await d.rawQuery("SELECT i.id,i.no FROM invoices i WHERE i.status='posted' AND ABS(i.paid-IFNULL((SELECT SUM(amount) FROM allocs WHERE invoice_id=i.id),0))>0.005");
    out.add(mis.isEmpty
        ? Finding(0, t('المدفوع في الفواتير|Invoice paid amounts'), t('متطابق مع التخصيصات|Matches allocations'))
        : Finding(1, t('فروقات في المدفوع|Paid mismatch'), mis.map((e) => e['no']).join(', '), fix: () async {
            for (final m in mis) {
              await Pay.recalc(DB.db, m['id'] as int);
            }
          }));
    final orph = await d.rawQuery('SELECT COUNT(*) n FROM lines WHERE account_id NOT IN (SELECT id FROM accounts)');
    out.add(nz(orph.first['n']) == 0 ? Finding(0, t('الحسابات|Accounts'), t('كل القيود تشير لحسابات موجودة|All lines reference valid accounts')) : Finding(2, t('بنود قيود بحساب غير موجود|Lines with missing account'), '${orph.first['n']}'));
    final dup = await d.rawQuery("SELECT phone, COUNT(*) n FROM parties WHERE deleted=0 AND phone IS NOT NULL AND phone!='' GROUP BY phone HAVING n>1");
    out.add(dup.isEmpty ? Finding(0, t('تكرار الأطراف|Duplicate parties'), t('لا أرقام هواتف مكررة|No duplicate phones')) : Finding(1, t('أرقام هواتف مكررة|Duplicate phones'), dup.map((e) => e['phone']).join(', ')));
    final np = await d.rawQuery("SELECT COUNT(*) n FROM products WHERE deleted=0 AND kind!='service' AND price<=0");
    out.add(nz(np.first['n']) == 0 ? Finding(0, t('أسعار المنتجات|Product prices'), t('كل المنتجات لها سعر بيع|All products have a price')) : Finding(1, t('منتجات بدون سعر بيع|Products without price'), '${np.first['n']}'));
    final rt = await d.rawQuery("SELECT code FROM currencies c WHERE active=1 AND code!=? AND NOT EXISTS (SELECT 1 FROM rates r WHERE r.code=c.code)", [Cur.base]);
    out.add(rt.isEmpty ? Finding(0, t('أسعار الصرف|Exchange rates'), t('كل العملات لها سعر|All currencies have rates')) : Finding(1, t('عملات بلا سعر صرف|Currencies without rate'), rt.map((e) => e['code']).join(', ')));
    final dupInv = await d.rawQuery("SELECT COUNT(*) n FROM (SELECT 1 FROM invoices WHERE status='posted' AND type='sale' AND party_id!=1 GROUP BY party_id,date,total HAVING COUNT(*)>1)");
    out.add(nz(dupInv.first['n']) == 0 ? Finding(0, t('فواتير مكررة|Duplicate invoices'), t('لا فواتير مشتبه بتكرارها|No suspected duplicates')) : Finding(1, t('فواتير مشتبه بتكرارها|Suspected duplicate invoices'), '${dupInv.first['n']} ${t('مجموعة (نفس العميل والتاريخ والمبلغ)|groups (same party/date/amount)')}'));
    final unusual = <String>[];
    for (final ty in ['expense', 'payment', 'receipt']) {
      final es = await d.rawQuery("SELECT e.no, (SELECT IFNULL(SUM(debit),0) FROM lines WHERE entry_id=e.id) a FROM entries e WHERE e.type=? AND e.status='posted'", [ty]);
      if (es.length < 5) continue;
      final avg = es.fold<double>(0, (a, b) => a + nz(b['a'])) / es.length;
      for (final x in es) {
        if (avg > 0 && nz(x['a']) > avg * 5) unusual.add('${x['no']} (${fmt(nz(x['a']))})');
      }
    }
    out.add(unusual.isEmpty ? Finding(0, t('عمليات غير معتادة|Unusual operations'), t('لا مبالغ شاذة|No outliers')) : Finding(1, t('عمليات بمبالغ غير معتادة (أكبر من 5× المتوسط)|Unusually large operations'), unusual.take(8).join(', ')));
    final ic = await d.rawQuery('PRAGMA integrity_check');
    out.add(ic.first.values.first == 'ok' ? Finding(0, t('سلامة قاعدة البيانات|Database integrity'), 'OK') : Finding(2, t('سلامة قاعدة البيانات|Database integrity'), '${ic.first.values.first}'));
    return out;
  }
}

class Alert {
  final int level;
  final String text;
  Alert(this.level, this.text);
}

class Notify {
  static Future<List<Alert>> compute() async {
    final d = DB.db;
    final out = <Alert>[];
    final td = today();
    for (final r in await d.rawQuery("SELECT p.name, IFNULL(SUM(m.qty),0) q, MAX(p.min_qty,p.reorder) lim FROM products p LEFT JOIN moves m ON m.product_id=p.id WHERE p.deleted=0 AND p.kind!='service' GROUP BY p.id HAVING lim>0 AND q<=lim LIMIT 20")) {
      out.add(Alert(nz(r['q']) <= 0 ? 2 : 1, '${t('مخزون منخفض|Low stock')}: ${r['name']} (${fmt(nz(r['q']))})'));
    }
    for (final r in await d.rawQuery("SELECT p.name, i.due, i.amount-i.paid rem, i.cur FROM installments i JOIN parties p ON p.id=i.party_id WHERE i.status='open' AND i.due<=? ORDER BY i.due LIMIT 20", [DateFormat('yyyy-MM-dd', 'en').format(DateTime.now().add(const Duration(days: 3)))])) {
      out.add(Alert(r['due'].toString().compareTo(td) < 0 ? 2 : 1, '${t('قسط مستحق|Installment due')}: ${r['name']} ${fmt(nz(r['rem']))} ${r['cur']} (${r['due']})'));
    }
    for (final r in await d.rawQuery("SELECT p.name, i.no, i.total-i.paid rem, i.cur, i.due FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='posted' AND i.due!='' AND i.due<? AND i.total-i.paid>0.005 ORDER BY i.due LIMIT 20", [td])) {
      out.add(Alert(2, '${t('فاتورة متأخرة|Overdue invoice')} ${r['no']}: ${r['name']} ${fmt(nz(r['rem']))} ${r['cur']}'));
    }
    for (final r in await d.rawQuery("SELECT p.name, p.credit_limit lim, (SELECT SUM(debit-credit) FROM lines WHERE party_id=p.id) b FROM parties p WHERE p.deleted=0 AND p.credit_limit>0 AND b>p.credit_limit")) {
      out.add(Alert(2, '${t('تجاوز الحد الائتماني|Credit limit exceeded')}: ${r['name']} (${fmt(nz(r['b']))} / ${fmt(nz(r['lim']))})'));
    }
    final ms = '${td.substring(0, 8)}01';
    for (final r in await d.rawQuery('SELECT id,name,budget FROM accounts WHERE budget>0')) {
      final s = await Acc.bal(d, r['id'] as int, from: ms, to: td);
      if (s > nz(r['budget'])) out.add(Alert(1, '${t('تجاوز الميزانية|Budget exceeded')}: ${r['name']} (${fmt(s)} / ${fmt(nz(r['budget']))})'));
    }
    for (final r in await Acc.cashAccounts(d)) {
      if (nz(r['fx']) < -0.005) out.add(Alert(2, '${t('رصيد سالب|Negative balance')}: ${r['name']} (${fmt(nz(r['fx']))} ${r['cur']})'));
    }
    final soon = DateFormat('yyyy-MM-dd', 'en').format(DateTime.now().add(const Duration(days: 30)));
    for (final r in await d.rawQuery("SELECT name, warranty FROM assets WHERE status='active' AND warranty IS NOT NULL AND warranty!='' AND warranty<=?", [soon])) {
      out.add(Alert(1, '${t('انتهاء ضمان أصل|Asset warranty ending')}: ${r['name']} (${r['warranty']})'));
    }
    for (final r in await d.query('entities', where: "type='task' AND deleted=0 AND status!='done'")) {
      try {
        final j = jsonDecode('${r['data']}') as Map<String, dynamic>;
        final due = '${j['due'] ?? ''}';
        if (due.isNotEmpty && due.compareTo(td) <= 0) out.add(Alert(due.compareTo(td) < 0 ? 2 : 1, '${t('مهمة مستحقة|Task due')}: ${j['title']} ($due)'));
      } catch (_) {}
    }
    if (Cfg.on('wa_notif', true)) {
      final un = nz((await d.rawQuery('SELECT IFNULL(SUM(unread),0) n FROM wa_conv WHERE archived=0')).first['n']).toInt();
      if (un > 0) out.add(Alert(1, t('واتساب: $un رسالة غير مقروءة|WhatsApp: $un unread messages')));
      final fl = nz((await d.rawQuery("SELECT COUNT(*) n FROM wa_msgs WHERE status='failed' AND at>=?", [DateTime.now().subtract(const Duration(days: 3)).toString().substring(0, 19)])).first['n']).toInt();
      if (fl > 0) out.add(Alert(2, t('واتساب: $fl رسالة فشل إرسالها|WhatsApp: $fl messages failed')));
      final pn = nz((await d.rawQuery("SELECT COUNT(*) n FROM wa_msgs WHERE status='pending'")).first['n']).toInt();
      if (pn > 0) out.add(Alert(1, t('واتساب: $pn رسالة معلّقة بانتظار موافقتك على إعادة الإرسال|WhatsApp: $pn pending messages awaiting your resend approval')));
      final cut = DateTime.now().subtract(const Duration(hours: 24)).toString().substring(0, 19);
      final un2 = nz((await d.rawQuery("SELECT COUNT(*) n FROM wa_conv c WHERE c.archived=0 AND (SELECT direction FROM wa_msgs WHERE phone=c.phone ORDER BY id DESC LIMIT 1)='in' AND c.last_at<?", [cut])).first['n']).toInt();
      if (un2 > 0) out.add(Alert(1, t('واتساب: $un2 عميل لم تتم متابعته منذ أكثر من 24 ساعة|WhatsApp: $un2 customers not followed up for 24h+')));
    }
    final lb = Cfg.get('last_backup');
    if (lb.isEmpty || (DateTime.tryParse(lb)?.difference(DateTime.now()).inDays ?? -99) < -7) {
      out.add(Alert(1, t('لم يتم أخذ نسخة احتياطية منذ أكثر من 7 أيام|No backup in the last 7 days')));
    }
    out.sort((a, b) => b.level.compareTo(a.level));
    return out;
  }
}

// ───────────────────────── واتساب (روابط wa.me الرسمية) ─────────────────────────
class Wa {
  static String phone(String raw) {
    var s = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (s.startsWith('+')) return s.substring(1);
    if (s.startsWith('00')) return s.substring(2);
    final cc = Cfg.get('country_code');
    if (s.startsWith('0') && cc.isNotEmpty) s = s.substring(1);
    return s.startsWith(cc) || cc.isEmpty ? s : '$cc$s';
  }

  static const defaults = {
    'tpl_debt': 'مرحبًا {name}، نذكّركم بأن المتبقي عليكم {amount} {cur}. نرجو السداد في أقرب وقت. شكرًا.|Hello {name}, a gentle reminder that the outstanding balance is {amount} {cur}. Thank you.',
    'tpl_invoice': 'مرحبًا {name}، فاتورتكم رقم {no} بإجمالي {total} {cur}، المتبقي {remaining}. شكرًا لتعاملكم.|Hello {name}, your invoice {no} total {total} {cur}, remaining {remaining}. Thank you.',
    'tpl_due': 'مرحبًا {name}، نذكّركم بموعد استحقاق {amount} {cur} بتاريخ {due}.|Hello {name}, reminder: {amount} {cur} is due on {due}.',
    'tpl_paid': 'مرحبًا {name}، استلمنا دفعتكم {amount} {cur}. شكرًا لكم.|Hello {name}, we received your payment of {amount} {cur}. Thank you.',
  };

  static String tpl(String k) => Cfg.get(k).isNotEmpty ? Cfg.get(k) : t(defaults[k] ?? '');

  static String fill(String tmpl, Map<String, String> v) {
    var s = tmpl;
    v.forEach((k, val) => s = s.replaceAll('{$k}', val));
    return s;
  }

  static Future<bool> send({required int? partyId, required String phoneRaw, required String body, required String kind}) async {
    final ph = phone(phoneRaw);
    if (ph.isEmpty) throw Exception(t('لا يوجد رقم هاتف|No phone number'));
    final uri = Uri.parse('https://wa.me/$ph?text=${Uri.encodeComponent(body)}');
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    await DB.db.insert('msgs', {'at': nowStr(), 'party_id': partyId, 'phone': ph, 'kind': kind, 'body': body, 'status': ok ? 'opened' : 'failed'});
    return ok;
  }
}

// ───────────────────────── مساعد ASM AI المحلي (قواعد على بياناتك) ─────────────────────────
class AiAction {
  final String title;
  final List<String> details;
  final String perm;
  final Future<void> Function() _fn;
  bool _used = false;
  AiAction(this.title, this.details, this._fn, {this.perm = 'finance'});

  /// تنفيذ مرة واحدة فقط، مع إعادة فحص الصلاحية لحظة التنفيذ وتسجيل أثر تدقيق؛ لا يتجاوز الصلاحيات أبدًا.
  Future<void> run() async {
    if (_used) throw Exception(t('نُفِّذت هذه العملية سابقًا.|This action was already executed.'));
    if (!can('ai') || !can(perm)) throw Exception(t('ليست لديك صلاحية تنفيذ هذه العملية.|You are not allowed to execute this action.'));
    _used = true;
    try {
      await _fn();
    } catch (_) {
      _used = false; // فشل التنفيذ: يُسمح بإعادة المحاولة (العملية داخل transaction فلا أثر جزئي)
      rethrow;
    }
    await DB.audit(DB.db, 'ai_confirmed', title, details.join(' | '));
  }
}

class AiReply {
  final String text;
  final AiAction? action;
  final String? nav;
  final bool fallback;
  AiReply(this.text, {this.action, this.nav, this.fallback = false});
}

/// ذكاء خارجي اختياري عند توفر الإنترنت. يردّ بنص فقط ولا ينفذ أي عملية.
class AiOnline {
  /// الذكاء الخارجي معطّل افتراضيًا. لا يُرسل شيء إلا بعد: (1) موافقة صريحة من المالك، (2) عنوان خدمة يحدده المستخدم، (3) تفعيل الخيار.
  static bool get allowed => Cfg.on('ai_online', false) && Cfg.on('ai_consent', false) && Cfg.get('ai_url').startsWith('https://');

  static const _sys = 'You are ASM AI, an accounting assistant inside a small-business app. Answer in the same language as the user, briefly and practically. Use only the figures in CONTEXT; if a figure is missing say you do not have it. Never claim you executed any action; you can only advise.';

  static Future<String> _ctx() async {
    final k = await Rep.kpis();
    String f(String n) => fmt(k[n] ?? 0);
    return 'CONTEXT (aggregates only, currency ${Cur.base}): sales_today=${f('sales_today')}, sales_month=${f('sales_month')}, purchases_month=${f('purch_month')}, expenses_month=${f('exp_month')}, profit_month=${f('profit_month')}, profit_year=${f('profit_year')}, receivable=${f('recv')}, overdue_receivable=${f('overdue')}, payable=${f('pay')}, stock_value=${f('stock')}, cash_and_banks=${f('cash')}';
  }

  /// سؤال مخصص (مثل تلخيص محادثة) بنص نظام ونص مستخدم من المستدعي، دون ملخص KPI.
  static Future<String?> askWith(String system, String user) async {
    if (!allowed) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final url = Cfg.get('ai_url');
      HttpClientRequest req;
      if (url.isNotEmpty) {
        req = await client.postUrl(Uri.parse(url));
        req.headers.contentType = ContentType.json;
        final key = Cfg.get('ai_key');
        if (key.isNotEmpty) req.headers.set('Authorization', 'Bearer $key');
        req.write(jsonEncode({
          'model': Cfg.get('ai_model', 'gpt-4o-mini'),
          'messages': [
            {'role': 'system', 'content': system},
            {'role': 'user', 'content': user}
          ]
        }));
      } else {
        return null;
      }
      final resp = await req.close().timeout(const Duration(seconds: 30));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200 || body.trim().isEmpty) return null;
      if (url.isNotEmpty) {
        final j = jsonDecode(body);
        return (j['choices'][0]['message']['content'] as String).trim();
      }
      return body.trim();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<String?> ask(String q) async {
    if (!allowed) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final ctx = Cfg.on('ai_share_ctx', false) && can('finance') ? await _ctx() : '';
      final url = Cfg.get('ai_url');
      HttpClientRequest req;
      if (url.isNotEmpty) {
        req = await client.postUrl(Uri.parse(url));
        req.headers.contentType = ContentType.json;
        final key = Cfg.get('ai_key');
        if (key.isNotEmpty) req.headers.set('Authorization', 'Bearer $key');
        req.write(jsonEncode({
          'model': Cfg.get('ai_model', 'gpt-4o-mini'),
          'messages': [
            {'role': 'system', 'content': _sys},
            {'role': 'user', 'content': '$ctx\n\nQuestion: $q'}
          ]
        }));
      } else {
        return null;
      }
      final resp = await req.close().timeout(const Duration(seconds: 25));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200 || body.trim().isEmpty) return null;
      if (url.isNotEmpty) {
        final j = jsonDecode(body);
        return (j['choices'][0]['message']['content'] as String).trim();
      }
      return body.trim();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

class AiEngine {
  static String norm(String s) => s.toLowerCase().replaceAll(RegExp('[\u064B-\u0652\u0640]'), '').replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ة', 'ه').replaceAll('ى', 'ي');
  static bool has(String q, List<String> ks) => ks.any((k) => q.contains(norm(k)));

  static double? amount(String q) {
    final m = RegExp(r'([0-9٠-٩][0-9٠-٩,\.]*)\s*(الف|k|مليون|m)?').firstMatch(q);
    if (m == null) return null;
    var v = dn(m.group(1)!);
    final u = m.group(2);
    if (u == 'الف' || u == 'k') v *= 1000;
    if (u == 'مليون' || u == 'm') v *= 1000000;
    return v;
  }

  static String? currency(String q) {
    const map = {'دولار': 'USD', 'usd': 'USD', 'سعودي': 'SAR', 'sar': 'SAR', 'يمني': 'YER', 'yer': 'YER', 'يورو': 'EUR', 'eur': 'EUR', 'درهم': 'AED', 'aed': 'AED'};
    for (final e in map.entries) {
      if (q.contains(e.key)) return e.value;
    }
    return null;
  }

  static Future<Rw?> findParty(String q) async {
    Rw? best;
    int bl = 0;
    for (final p in await DB.db.query('parties', where: 'deleted=0')) {
      final n = norm('${p['name']}');
      if (n.length >= 2 && q.contains(n) && n.length > bl) {
        best = p;
        bl = n.length;
      }
    }
    if (best != null) return best;
    for (final p in await DB.db.query('parties', where: 'deleted=0')) {
      for (final w in norm('${p['name']}').split(' ')) {
        if (w.length >= 3 && q.contains(w) && w.length > bl) {
          best = p;
          bl = w.length;
        }
      }
    }
    return best;
  }

  /// محلي أولًا؛ إن لم يفهم المساعد المحلي السؤال وكان الإنترنت متاحًا يُسأل الذكاء الخارجي، وعند تعذره يبقى الرد المحلي.
  static Future<AiReply> ask(String raw) async {
    if (!can('ai')) return AiSkills.deny('ai');
    // 0) أسئلة المفاهيم/الدردشة/الاستخدام من قاعدة المعرفة المحلية (لا اختراع: لا مطابقة = ننتقل للبيانات)
    final kb = AiKb.match(raw);
    if (kb.isNotEmpty && AiNlu.actionOf(raw) == null && (AiKb.isConceptual(raw) || kb.first.entry.kind == 'chat' || AiNlu.classify(raw).$1 == null)) {
      final k = kb.first.entry;
      return AiReply('${k.answer}\n\n📚 ${t('المصدر: قاعدة معرفة ASM المحلية (لا بيانات شركتك)|Source: ASM local knowledge base (not your company data)')}');
    }
    // 1) مهارات محلية جديدة (فهم عربي + صلاحيات + مصدر وفترة)
    final sk = await AiSkills.answer(raw);
    if (sk != null) return sk;
    // 2) أوامر تنفيذية: فحص الصلاحية قبل بناء المعاينة
    final act = AiNlu.actionOf(raw);
    if (act != null && !can(AiNlu.permOf(act))) return AiSkills.deny(AiNlu.permOf(act));
    final qn = norm(raw);
    if (!can('finance') && has(qn, ['ربح', 'ارباح', 'الصندوق', 'الصناديق', 'البنك', 'السيوله', 'profit', 'cash'])) return AiSkills.deny('finance');
    // 3) المساعد المحلي القديم (يحفظ كل المزايا السابقة)
    final r = await _local(raw);
    if (r.fallback && !AiOnline.allowed) {
      return AiReply('${t('لا أعرف إجابة هذا السؤال، ولن أخترع معلومة. جرّب صياغة أخرى أو اسألني عن|I do not know this and will not make something up. Try rephrasing, or ask about')}: ${AiKb.topics}.\n\n${r.text}', fallback: true);
    }
    if (!r.fallback || !AiOnline.allowed) return r;
    final o = await AiOnline.ask(raw);
    if (o == null) return AiReply('${r.text}\n\n${t('(تعذر الاتصال بالذكاء الخارجي — هذا رد المساعد المحلي)|(External AI unreachable — local assistant reply)')}');
    return AiReply('🌐 $o\n\n${t('— رد ذكاء خارجي: راجع الأرقام قبل الاعتماد عليها، ولا يُنفَّذ منه أي شيء تلقائيًا.|— External AI reply: verify figures; nothing is executed automatically.')}');
  }

  static Future<AiReply> _local(String raw) async {
    final q = norm(raw);
    final d = DB.db;
    final td = today();
    final ms = '${td.substring(0, 8)}01';
    final amt = amount(q);

    // ── أوامر تنفيذية: دائمًا معاينة ثم تأكيد ──
    if (amt != null && has(q, ['اضف على', 'سجل على', 'دين على', 'add debt'])) {
      final p = await findParty(q);
      if (p == null) return AiReply(t('لم أجد العميل في الأسماء المسجلة. اكتب الاسم كما هو مسجل.|Customer not found. Use the registered name.'));
      final cur = currency(q) ?? Cur.base;
      final before = await d.rawQuery('SELECT IFNULL(SUM(fx),0) b FROM lines WHERE party_id=? AND cur=?', [p['id'], cur]);
      final b0 = nz(before.first['b']);
      return AiReply(t('هذه معاينة العملية، لن يتم الحفظ قبل التأكيد:|Preview only, nothing is saved until you confirm:'),
          action: AiAction(t('تأكيد إضافة دين|Confirm debt'), [
            '${t('العميل|Customer')}: ${p['name']}',
            '${t('المبلغ|Amount')}: ${fmt(amt)}',
            '${t('نوع العملية|Type')}: ${t('دين (مدين العميل)|Debt (customer debit)')}',
            '${t('العملة|Currency')}: $cur',
            '${t('الحساب المقابل|Counter account')}: ${t('المبيعات 4100|Sales 4100')}',
            '${t('الرصيد السابق|Previous balance')}: ${fmt(b0)}',
            '${t('الرصيد الجديد|New balance')}: ${fmt(b0 + amt)}',
          ], () async {
            await d.transaction((x) async {
              final rt = await Cur.rate(x, cur);
              final b = r4(amt * rt);
              final ar = await Acc.id(x, '1300'), sl = await Acc.id(x, '4100');
              await Acc.post(x, date: today(), type: 'manual', memo: '${t('دين مضاف عبر ASM AI|Debt added via ASM AI')} - ${p['name']}', lines: [L(ar, dr: b, cur: cur, fx: amt, party: p['id'] as int), L(sl, cr: b)]);
              await DB.audit(x, 'ai_debt', '${p['name']}', '${fmt(amt)} $cur');
            });
          }));
    }
    if (amt != null && has(q, ['اقبض من', 'قبض من', 'استلمت من', 'receive from'])) {
      final p = await findParty(q);
      if (p == null) return AiReply(t('لم أجد الطرف في الأسماء المسجلة.|Party not found.'));
      final acc = (await d.query('accounts', where: "kind='cash' AND cur=? AND active=1", whereArgs: [currency(q) ?? Cur.base], limit: 1));
      if (acc.isEmpty) return AiReply(t('لا يوجد صندوق بهذه العملة.|No cash account in this currency.'));
      return AiReply(t('هذه معاينة سند القبض:|Receipt preview:'),
          action: AiAction(t('تأكيد سند القبض|Confirm receipt'), [
            '${t('من|From')}: ${p['name']}',
            '${t('المبلغ|Amount')}: ${fmt(amt)} ${acc.first['cur']}',
            '${t('إلى|Into')}: ${acc.first['name']}',
            '${t('يُسوّى تلقائيًا على أقدم الفواتير المفتوحة|Allocated to the oldest open invoices')}',
          ], () async {
            await d.transaction((x) async {
              await Pay.save(x, kind: 'in', partyId: p['id'] as int, accountId: acc.first['id'] as int, amount: amt, note: 'ASM AI');
            });
          }, perm: 'trade'));
    }
    if (amt != null && has(q, ['سجل مصروف', 'اضف مصروف', 'add expense'])) {
      final accs = await d.query('accounts', where: "type='expense' AND parent_id IS NOT NULL AND active=1");
      Rw? ex;
      for (final a in accs) {
        for (final w in norm('${a['name']}').split(' ')) {
          if (w.length >= 3 && q.contains(w)) ex = a;
        }
      }
      ex ??= accs.firstWhere((a) => a['code'] == '5900');
      final cash = await d.query('accounts', where: "kind='cash' AND cur=? AND active=1", whereArgs: [currency(q) ?? Cur.base], limit: 1);
      if (cash.isEmpty) return AiReply(t('لا يوجد صندوق بهذه العملة.|No cash account in this currency.'));
      final exAcc = ex;
      return AiReply(t('هذه معاينة المصروف:|Expense preview:'),
          action: AiAction(t('تأكيد المصروف|Confirm expense'), [
            '${t('البند|Category')}: ${exAcc['name']}',
            '${t('المبلغ|Amount')}: ${fmt(amt)} ${cash.first['cur']}',
            '${t('يُدفع من|Paid from')}: ${cash.first['name']}',
          ], () async {
            await Fin.expense(kind: 'expense', acc: exAcc['id'] as int, payAcc: cash.first['id'] as int, amount: amt, memo: 'ASM AI: $raw');
          }));
    }

    // ── تنقل وتحكم في التطبيق ──
    const navMap = {
      'نقطه البيع': 'pos', 'المبيعات': 'sales', 'المشتريات': 'purchases', 'العملاء': 'customers', 'الموردين': 'suppliers', 'المنتجات': 'products', 'المخزون': 'inventory',
      'الصناديق': 'cash', 'البنوك': 'cash', 'الديون': 'debts', 'المصروفات': 'expenses', 'العملات': 'currencies', 'المحاسبه': 'accounting', 'القيود': 'accounting',
      'الموظفين': 'hr', 'الرواتب': 'hr', 'الاصول': 'assets', 'المشاريع': 'projects', 'التصنيع': 'mfg', 'التقارير': 'reports', 'الاعدادات': 'settings', 'النسخ': 'backup',
      'الشيكات': 'cheques', 'المناديب': 'agents', 'المندوبين': 'agents', 'واتساب': 'whatsapp', 'التنبيهات': 'notif', 'الورديات': 'shifts', 'الفروع': 'branches', 'حول': 'about',
      'الادوات': 'tools', 'الاستيراد': 'tools', 'الاغلاق اليومي': 'dailyclose',
      'الديانه': 'screen:religion', 'الدينيه': 'screen:religion', 'القران': 'screen:religion', 'المصحف': 'screen:religion', 'الاذكار': 'screen:religion',
      'المسبحه': 'screen:tasbih', 'التسبيح': 'screen:tasbih',
    };
    if (has(q, ['ماذا تقترح', 'اقتراحات', 'اقترح', 'نصيحه', 'نصائح', 'suggest', 'tips'])) {
      final tips = await Suggest.compute();
      return AiReply('${t('اقتراحات ASM من بياناتك|ASM suggestions from your data')}:\n${tips.map((e) => '${e.level == 2 ? '🔴' : (e.level == 1 ? '🟠' : '🔵')} ${e.text}').join('\n')}');
    }
    if (has(q, ['افتح', 'اذهب الى', 'روح الى', 'اعرض', 'ادخل'])) {
      String? target;
      for (final e in navMap.entries) {
        if (q.contains(e.key)) {
          target = e.value;
          break;
        }
      }
      final p = await findParty(q);
      if (p != null && (target == null || has(q, ['حساب', 'كشف', 'ملف', 'بطاقه']))) {
        final stmt = has(q, ['كشف']);
        return AiReply('${stmt ? t('جارٍ فتح كشف حساب|Opening statement of') : t('جارٍ فتح حساب|Opening account of')} ${p['name']}...', nav: '${stmt ? 'stmt' : 'party'}:${p['id']}');
      }
      if (target != null) return AiReply(t('جارٍ الفتح...|Opening...'), nav: target.startsWith('screen:') ? target : 'mod:$target');
    }
    if (amt == null && has(q, ['اضف على', 'سجل على', 'دين على', 'اضافه دين'])) {
      final p = await findParty(q);
      if (p == null) return AiReply(t('على من تريد إضافة الدين؟ اكتب الاسم والمبلغ، مثل: أضف على عصام 5000|Who is the debt for? Write name and amount, e.g. add 5000 on Essam'));
      return AiReply('${t('فتحت حساب|Opened the account of')} ${p['name']}. ${t('لإضافة دين اكتب المبلغ، مثل «أضف على ... 5000»، أو استخدم زرّي «دين لك / دين عليك» في الحساب.|To add a debt write the amount, or use the "Debt to you / Debt on you" buttons.')}', nav: 'party:${p['id']}');
    }
    if (has(q, ['رصيد', 'كم على', 'كم عليه', 'كم له', 'كم لدي', 'كم يدين']) && !has(q, ['اضف', 'سجل'])) {
      final p = await findParty(q);
      if (p != null) {
        final pb = await d.rawQuery('SELECT cur, SUM(fx) fx FROM lines WHERE party_id=? GROUP BY cur HAVING ABS(SUM(fx))>0.0001', [p['id']]);
        if (pb.isEmpty) return AiReply('${p['name']}: ${t('الحساب مسوّى (لا رصيد).|settled (no balance).')}', nav: 'party:${p['id']}');
        return AiReply('${t('رصيد|Balance of')} ${p['name']}:\n${pb.map((x) => '• ${nz(x['fx']) > 0 ? t('لك عنده|He owes you') : t('عليك له|You owe him')}: ${fmt(nz(x['fx']).abs())} ${x['cur']}').join('\n')}', nav: 'party:${p['id']}');
      }
    }
    if (has(q, ['غير الثيم', 'غير الثيمات', 'تغيير الثيم', 'تغيير الثيمات', 'غير اللون', 'تغيير اللون', 'لون التطبيق', 'الوضع الداكن', 'الوضع الفاتح', 'وضع داكن', 'وضع فاتح', 'ثيم'])) {
      if (has(q, ['داكن'])) return AiReply(t('تم تفعيل الوضع الداكن.|Dark mode on.'), nav: 'mode:dark');
      if (has(q, ['فاتح'])) return AiReply(t('تم تفعيل الوضع الفاتح.|Light mode on.'), nav: 'mode:light');
      const colors = {
        'بنفسجي': 0xFF6A1B9A, 'ازرق': 0xFF1565C0, 'اخضر': 0xFF2E7D32, 'احمر': 0xFFC62828, 'برتقالي': 0xFFEF6C00, 'ذهبي': 0xFFB8860B, 'اسود': 0xFF212121, 'رمادي': 0xFF607D8B,
        'وردي': 0xFFAD1457, 'بني': 0xFF5D4037, 'سماوي': 0xFF00838F, 'ملكي': 0xFF0D47A1, 'ليموني': 0xFF9E9D24, 'عنبري': 0xFFFF8F00, 'نيلي': 0xFF283593, 'تركوازي': 0xFF00695C,
      };
      for (final e in colors.entries) {
        if (q.contains(e.key)) return AiReply('${t('تم تغيير الثيم إلى|Theme changed to')} ${e.key}.', nav: 'seed:${e.value}');
      }
      final list = colors.entries.toList()..shuffle();
      return AiReply('${t('غيّرت الثيم إلى|Theme changed to')} ${list.first.key}. ${t('قل «غيّر الثيم إلى الأخضر» لاختيار لون محدد.|Say a color name to choose one.')}', nav: 'seed:${list.first.value}');
    }
    if (has(q, ['تقرير المدير', 'ملخص الاسبوع', 'ملخص الشهر', 'ملخص السنه', 'ملخص العام', 'ceo', 'brief'])) {
      String from = td;
      String label = t('اليوم|Today');
      if (has(q, ['الاسبوع'])) {
        from = Rep.ymd(DateTime.now().subtract(const Duration(days: 6)));
        label = t('آخر 7 أيام|Last 7 days');
      } else if (has(q, ['الشهر', 'المدير'])) {
        from = ms;
        label = t('هذا الشهر|This month');
      } else if (has(q, ['السنه', 'العام'])) {
        from = '${td.substring(0, 4)}-01-01';
        label = t('هذه السنة|This year');
      }
      final k = await Rep.kpis();
      final s = await Rep.salesNet(from, td), pu = await Rep.purchasesNet(from, td), ex = await Rep.accSum('expense', from, td), pf = await Rep.profit(from, td);
      final debtors = await d.rawQuery('SELECT p.name, SUM(l.debit-l.credit) b FROM parties p JOIN lines l ON l.party_id=p.id WHERE p.deleted=0 GROUP BY p.id HAVING b>0.005 ORDER BY b DESC LIMIT 3');
      final top = (await Rep.run('top_products', from, td)).rows.take(3).toList();
      final al = await Notify.compute();
      final b = StringBuffer('${t('تقرير المدير|Manager brief')} — $label ($from → $td)\n');
      b.writeln('• ${t('المبيعات|Sales')}: ${fmt(s)} | ${t('المشتريات|Purchases')}: ${fmt(pu)}');
      b.writeln('• ${t('المصروفات|Expenses')}: ${fmt(ex)} | ${t('صافي الربح|Net profit')}: ${fmt(pf)}${s == 0 ? '' : ' (${fmt(pf * 100 / s, 1)}%)'}');
      b.writeln('• ${t('النقد والبنوك|Cash & banks')}: ${fmt(k['cash']!)} | ${t('المخزون|Stock')}: ${fmt(k['stock']!)}');
      b.writeln('• ${t('لنا|Owed to us')}: ${fmt(k['recv']!)} (${t('متأخر|overdue')} ${fmt(k['overdue']!)}) | ${t('علينا|We owe')}: ${fmt(k['pay']!)}');
      if (debtors.isNotEmpty) b.writeln('• ${t('أكبر المدينين|Top debtors')}: ${debtors.map((e) => '${e['name']} ${fmt(nz(e['b']))}').join('، ')}');
      if (top.isNotEmpty) b.writeln('• ${t('الأكثر مبيعًا|Best sellers')}: ${top.map((e) => '${e[0]}').join('، ')}');
      b.writeln('• ${t('تنبيهات|Alerts')}: ${al.length}${al.isEmpty ? '' : ' — ${al.first.text}'}');
      if (pf < 0) b.writeln('⚠ ${t('الفترة بخسارة؛ راجع المصروفات والمنتجات الخاسرة.|Period is at a loss; review expenses and loss-making products.')}');
      return AiReply(b.toString());
    }
    if (has(q, ['كم لي', 'لي عند العملاء', 'كم عندي عند'])) {
      final k = await Rep.kpis();
      return AiReply('${t('لك عند العملاء|Owed to you')}: ${fmt(k['recv']!)} ${Cur.base}\n${t('منها متأخر|Overdue')}: ${fmt(k['overdue']!)}');
    }
    if (has(q, ['للموردين']) && has(q, ['كم'])) {
      final k = await Rep.kpis();
      return AiReply('${t('عليك للموردين|You owe suppliers')}: ${fmt(k['pay']!)} ${Cur.base}');
    }
    if (has(q, ['راجع المخزون'])) {
      final low = await Rep.run('lowstock', '2000-01-01', td), dead = await Rep.run('dead', '2000-01-01', td);
      return AiReply('${t('مراجعة المخزون|Stock review')}:\n• ${t('تحت الحد|Low')}: ${low.rows.length}${low.rows.isEmpty ? '' : ' (${low.rows.take(4).map((e) => e[0]).join('، ')})'}\n• ${t('راكد 60 يوم|Dead 60d')}: ${dead.rows.length}${dead.rows.isEmpty ? '' : ' (${dead.rows.take(4).map((e) => e[0]).join('، ')})'}');
    }
    if (has(q, ['راجع الديون'])) {
      final ag = await Rep.run('aging', '2000-01-01', td);
      final old = ag.rows.where((r) => nz(r[3]) > 60).toList();
      final k = await Rep.kpis();
      return AiReply('${t('مراجعة الديون|Debt review')}:\n• ${t('لك|Owed to you')}: ${fmt(k['recv']!)} | ${t('متأخر|Overdue')}: ${fmt(k['overdue']!)}\n• ${t('فواتير أقدم من 60 يومًا|Older than 60 days')}: ${old.length}${old.isEmpty ? '' : '\n${old.take(5).map((r) => '  - ${r[0]} (${r[1]}): ${fmt(nz(r[4]) + nz(r[5]) + nz(r[6]) + nz(r[7]))}').join('\n')}'}');
    }
    if (has(q, ['راجع المصروفات'])) {
      final ex = await Rep.run('expenses', ms, td);
      final al = (await Notify.compute()).where((a) => a.text.contains(t('الميزانية|Budget'))).toList();
      return AiReply('${t('مراجعة المصروفات (هذا الشهر)|Expense review (month)')}:\n${ex.rows.take(6).map((r) => '• ${r[1]}: ${fmt(nz(r[2]))}').join('\n')}${al.isEmpty ? '' : '\n⚠ ${al.map((a) => a.text).join('\n⚠ ')}'}');
    }
    if (has(q, ['اكثر المنتجات مبيعا', 'الاكثر مبيعا', 'اكثر منتج مبيعا'])) {
      final rp = await Rep.run('top_products', Rep.ymd(DateTime.now().subtract(const Duration(days: 30))), td);
      if (rp.rows.isEmpty) return AiReply(t('لا مبيعات في آخر 30 يومًا.|No sales in the last 30 days.'));
      return AiReply('${t('الأكثر مبيعًا (آخر 30 يومًا)|Best sellers (30 days)')}:\n${[for (var i = 0; i < rp.rows.length && i < 5; i++) '${i + 1}. ${rp.rows[i][0]}: ${fmt(nz(rp.rows[i][1]))}'].join('\n')}');
    }
    if (has(q, ['اخر عمليات', 'اخر حركات', 'اعرض عمليات'])) {
      final p = await findParty(q);
      if (p == null) return AiReply(t('اذكر اسم العميل أو المورد.|Mention the party name.'));
      final r = await d.rawQuery('SELECT e.date,e.memo,l.cur,l.fx FROM lines l JOIN entries e ON e.id=l.entry_id WHERE l.party_id=? ORDER BY e.id DESC LIMIT 8', [p['id']]);
      if (r.isEmpty) return AiReply(t('لا عمليات لهذا الطرف.|No activity for this party.'));
      return AiReply('${t('آخر عمليات|Latest activity')} ${p['name']}:\n${r.map((x) => '• ${x['date']} ${x['memo'] ?? ''}: ${fmt(nz(x['fx']))} ${x['cur']}').join('\n')}');
    }
    if (has(q, ['هذا الشهر', 'هذا الاسبوع', 'هذه السنه', 'هذا العام']) && has(q, ['مبيعات', 'ربح', 'ارباح', 'مصروفات']) && !has(q, ['لماذا', 'قارن'])) {
      String from = ms;
      String label = t('هذا الشهر|This month');
      if (has(q, ['الاسبوع'])) {
        from = Rep.ymd(DateTime.now().subtract(const Duration(days: 6)));
        label = t('آخر 7 أيام|Last 7 days');
      } else if (has(q, ['السنه', 'العام'])) {
        from = '${td.substring(0, 4)}-01-01';
        label = t('هذه السنة|This year');
      }
      final s = await Rep.salesNet(from, td), ex = await Rep.accSum('expense', from, td), pf = await Rep.profit(from, td);
      return AiReply('$label:\n• ${t('المبيعات|Sales')}: ${fmt(s)}\n• ${t('المصروفات|Expenses')}: ${fmt(ex)}\n• ${t('صافي الربح|Net profit')}: ${fmt(pf)}');
    }

    // ── أسئلة وتحليلات (قراءة فقط) ──
    if (has(q, ['اليوم', 'ملخص', 'كيف كانت', 'تجارتي', 'today', 'summary'])) {
      final s = await Rep.salesNet(td, td), pu = await Rep.purchasesNet(td, td), ex = await Rep.accSum('expense', td, td), pf = await Rep.profit(td, td);
      final k = await Rep.kpis();
      final n = nz((await d.rawQuery("SELECT COUNT(*) n FROM invoices WHERE type='sale' AND status='posted' AND date=?", [td])).first['n']);
      return AiReply('${t('ملخص اليوم|Today summary')} ($td):\n• ${t('مبيعات|Sales')}: ${fmt(s)} (${n.toInt()} ${t('فاتورة|invoices')})\n• ${t('مشتريات|Purchases')}: ${fmt(pu)}\n• ${t('مصروفات|Expenses')}: ${fmt(ex)}\n• ${t('صافي ربح اليوم|Net profit today')}: ${fmt(pf)}\n• ${t('النقد والبنوك|Cash & banks')}: ${fmt(k['cash']!)}\n• ${t('لنا عند الناس|Receivable')}: ${fmt(k['recv']!)} | ${t('علينا|Payable')}: ${fmt(k['pay']!)}');
    }
    if (has(q, ['اكثر عميل عليه دين', 'عليهم اكثر', 'من عليه دين', 'المدينين', 'من اتابع', 'debtor'])) {
      final min = amt ?? 0;
      final r = await d.rawQuery('SELECT p.name, SUM(l.debit-l.credit) b FROM parties p JOIN lines l ON l.party_id=p.id WHERE p.deleted=0 GROUP BY p.id HAVING b>? ORDER BY b DESC LIMIT 10', [min]);
      if (r.isEmpty) return AiReply(t('لا يوجد عملاء عليهم أرصدة مطابقة.|No matching debtors.'));
      return AiReply('${t('أعلى المدينين (بالعملة الأساسية)|Top debtors (base currency)')}:\n${[for (var i = 0; i < r.length; i++) '${i + 1}. ${r[i]['name']}: ${fmt(nz(r[i]['b']))}'].join('\n')}');
    }
    if (has(q, ['اكثر منتج ربح', 'المنتجات الذهبيه', 'اربح منتج', 'best product', 'most profitable'])) {
      final rp = await Rep.run('profit_product', '2000-01-01', td);
      final rows = rp.rows.take(5).toList();
      if (rows.isEmpty) return AiReply(t('لا توجد مبيعات بعد.|No sales yet.'));
      return AiReply('${t('أكثر المنتجات ربحًا|Most profitable products')}:\n${[for (var i = 0; i < rows.length; i++) '${i + 1}. ${rows[i][0]}: ${fmt(nz(rows[i][4]))}'].join('\n')}');
    }
    if (has(q, ['خاسر', 'بخساره', 'losing'])) {
      final rp = await Rep.run('profit_product', '2000-01-01', td);
      final rows = rp.rows.where((r) => nz(r[4]) < 0).toList();
      return AiReply(rows.isEmpty ? t('لا توجد منتجات مباعة بخسارة.|No products sold at a loss.') : '${t('منتجات بخسارة|Loss-making products')}:\n${rows.map((r) => '• ${r[0]}: ${fmt(nz(r[4]))}').join('\n')}');
    }
    if (has(q, ['ستنفد', 'نفاد', 'ينفد', 'run out', 'اشتري', 'ماذا اشتري'])) {
      final from30 = Rep.ymd(DateTime.now().subtract(const Duration(days: 30)));
      final r = await d.rawQuery(
          "SELECT p.name, IFNULL((SELECT SUM(qty) FROM moves WHERE product_id=p.id),0) q, IFNULL((SELECT -SUM(qty) FROM moves WHERE product_id=p.id AND type='sale' AND date>=?),0) sold FROM products p WHERE p.deleted=0 AND p.kind!='service'",
          [from30]);
      final lines = <String>[];
      for (final x in r) {
        final daily = nz(x['sold']) / 30;
        final qn = nz(x['q']);
        if (daily > 0) {
          final days = qn / daily;
          if (days <= 14) lines.add('• ${x['name']}: ${t('يكفي ${days.floor()} يوم (المتاح ${fmt(qn)})|Lasts ${days.floor()} days (on hand ${fmt(qn)})')}');
        }
      }
      return AiReply(lines.isEmpty ? t('لا توجد أصناف متوقع نفادها خلال 14 يومًا حسب مبيعات آخر 30 يومًا.|No items expected to run out within 14 days based on the last 30 days.') : '${t('أصناف متوقع نفادها خلال 14 يومًا|Items likely to run out in 14 days')}:\n${lines.join('\n')}');
    }
    if (has(q, ['لماذا انخفض', 'ليش انخفض', 'قارن', 'الشهر السابق', 'why', 'compare'])) {
      final now = DateTime.now();
      final pm = DateTime(now.year, now.month - 1, 1);
      final pe = DateTime(now.year, now.month, 0);
      final cs = await Rep.salesNet(ms, td), ps = await Rep.salesNet(Rep.ymd(pm), Rep.ymd(pe));
      final ce = await Rep.accSum('expense', ms, td), pe2 = await Rep.accSum('expense', Rep.ymd(pm), Rep.ymd(pe));
      final cp = await Rep.profit(ms, td), pp = await Rep.profit(Rep.ymd(pm), Rep.ymd(pe));
      final top = await d.rawQuery(
          "SELECT a.name, SUM(CASE WHEN e.date>=? THEN l.debit-l.credit ELSE 0 END) cur, SUM(CASE WHEN e.date<? THEN l.debit-l.credit ELSE 0 END) prev FROM lines l JOIN accounts a ON a.id=l.account_id JOIN entries e ON e.id=l.entry_id WHERE a.type='expense' AND e.type!='closing' AND e.date>=? AND e.date<=? GROUP BY a.id ORDER BY (cur-prev) DESC LIMIT 3",
          [ms, ms, Rep.ymd(pm), td]);
      return AiReply('${t('مقارنة هذا الشهر بالسابق (حتى اليوم)|This month vs last month')}:\n• ${t('المبيعات|Sales')}: ${fmt(cs)} ${t('مقابل|vs')} ${fmt(ps)}\n• ${t('المصروفات|Expenses')}: ${fmt(ce)} ${t('مقابل|vs')} ${fmt(pe2)}\n• ${t('الربح|Profit')}: ${fmt(cp)} ${t('مقابل|vs')} ${fmt(pp)}\n${top.isEmpty ? '' : '${t('أكثر بنود المصروف زيادة|Biggest expense increases')}:\n${top.map((x) => '• ${x['name']}: ${fmt(nz(x['cur']) - nz(x['prev']))}').join('\n')}'}');
    }
    if (has(q, ['اكثر مصروف', 'اين يذهب', 'top expense'])) {
      final rp = await Rep.run('expenses', ms, td);
      if (rp.rows.isEmpty) return AiReply(t('لا مصروفات هذا الشهر.|No expenses this month.'));
      return AiReply('${t('أعلى المصروفات هذا الشهر|Top expenses this month')}:\n${rp.rows.take(5).map((r) => '• ${r[1]}: ${fmt(nz(r[2]))}').join('\n')}');
    }
    if (has(q, ['اخطاء', 'راجع الحسابات', 'ابحث عن الاخطاء', 'ما الخطا', 'audit', 'errors'])) {
      final f = await Doctor.scan();
      final bad = f.where((e) => e.level > 0).toList();
      return AiReply(bad.isEmpty ? t('تم فحص النظام: لا توجد أخطاء.|System checked: no problems found.') : '${t('نتائج الفحص|Scan results')}:\n${bad.map((e) => '• ${e.title}: ${e.detail}').join('\n')}');
    }
    if (has(q, ['السيوله', 'النقد', 'الصندوق', 'cash'])) {
      final k = await Rep.kpis();
      final r = await Acc.cashAccounts(d);
      return AiReply('${t('السيولة|Liquidity')}: ${fmt(k['cash']!)} ${Cur.base}\n${r.map((x) => '• ${x['name']}: ${fmt(nz(x['fx']))} ${x['cur']}').join('\n')}');
    }
    if (has(q, ['المخزون', 'قيمه المخزون', 'stock'])) {
      final k = await Rep.kpis();
      return AiReply('${t('قيمة المخزون بمتوسط التكلفة|Stock value at avg cost')}: ${fmt(k['stock']!)} ${Cur.base}');
    }
    return AiReply(fallback: true, t('أستطيع الإجابة من بياناتك الفعلية عن: ملخص اليوم، أكثر مدين، أكثر منتج ربحًا، المنتجات الخاسرة، ما سينفد، المقارنة بالشهر السابق وسبب تغير الربح، أعلى المصروفات، السيولة، المخزون، فحص الأخطاء. وأنفّذ بعد معاينة وتأكيد: "أضف على محمد 50 ألف"، "اقبض من أحمد 20000"، "سجل مصروف 5000 وقود".|I can answer from your real data: today summary, top debtors, most profitable product, loss makers, items running out, month comparison, top expenses, liquidity, stock, error scan. I execute after preview and confirm: "add 50k debt on Mohammed", "receive 20000 from Ahmed", "add expense 5000 fuel".'));
  }
}


// ───────────────────────── اقتراحات تلقائية ذكية من بياناتك ─────────────────────────
class Tip {
  final String text;
  final String? mod;
  final int level; // 0 معلومة، 1 تنبيه، 2 مهم
  Tip(this.text, {this.mod, this.level = 0});
}

class Suggest {
  static Future<List<Tip>> compute() async {
    final d = DB.db;
    final td = today();
    final out = <Tip>[];
    final now = DateTime.now();
    final ms = '${td.substring(0, 8)}01';

    final od = await d.rawQuery("SELECT COUNT(DISTINCT party_id) n, IFNULL(SUM((total-paid)*rate),0) s FROM invoices WHERE type='sale' AND status='posted' AND due!='' AND due<? AND total-paid>0.005", [td]);
    if (nz(od.first['n']) > 0) out.add(Tip(t('${nz(od.first['n']).toInt()} عميل متأخر بإجمالي ${fmt(nz(od.first['s']))} — أرسل تذكيرات واتساب الآن|${nz(od.first['n']).toInt()} customers overdue (${fmt(nz(od.first['s']))}) — send WhatsApp reminders'), mod: 'whatsapp', level: 2));

    final low = await Rep.run('lowstock', '2000-01-01', td);
    if (low.rows.isNotEmpty) out.add(Tip(t('${low.rows.length} صنف تحت الحد الأدنى — راجع اقتراح إعادة الطلب|${low.rows.length} items below minimum — review reorder suggestions'), mod: 'reorder', level: 2));

    final dead = await Rep.run('dead', '2000-01-01', td);
    if (dead.rows.isNotEmpty) {
      final v = dead.rows.fold<double>(0, (a, r) => a + nz(r[3]));
      out.add(Tip(t('${dead.rows.length} صنف راكد 60 يومًا بقيمة ${fmt(v)} — فكّر بعرض أو خصم لتحريكه|${dead.rows.length} dead-stock items worth ${fmt(v)} — consider a promotion'), mod: 'reports', level: 1));
    }

    final prevStart = DateTime(now.year, now.month - 1, 1);
    final prevSame = DateTime(now.year, now.month - 1, now.day);
    final curE = await Rep.accSum('expense', ms, td);
    final prevE = await Rep.accSum('expense', Rep.ymd(prevStart), Rep.ymd(prevSame));
    if (prevE > 0 && curE > prevE * 1.25) out.add(Tip(t('المصروفات هذا الشهر أعلى بـ ${fmt((curE - prevE) * 100 / prevE, 0)}% من نفس الفترة الماضية — راجع التفاصيل|Expenses are ${fmt((curE - prevE) * 100 / prevE, 0)}% above the same period last month'), mod: 'expenses', level: 1));

    final target = Cfg.num('sales_target');
    if (target > 0) {
      final dim = DateTime(now.year, now.month + 1, 0).day;
      final s = await Rep.salesNet(ms, td);
      final pace = target * now.day / dim;
      if (s < pace * 0.8) out.add(Tip(t('مبيعات الشهر ${fmt(s)} أقل من وتيرة الهدف (${fmt(pace)}) — ركّز على العملاء الأكثر شراءً|Sales ${fmt(s)} are behind target pace (${fmt(pace)})'), mod: 'crm', level: 1));
    }

    final from90 = Rep.ymd(now.subtract(const Duration(days: 90)));
    final tot = nz((await d.rawQuery("SELECT IFNULL(SUM(total*rate),0) s FROM invoices WHERE type='sale' AND status='posted' AND party_id!=1 AND date>=?", [from90])).first['s']);
    if (tot > 0) {
      final top = await d.rawQuery("SELECT p.name, SUM(i.total*i.rate) s FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='posted' AND i.party_id!=1 AND i.date>=? GROUP BY p.id ORDER BY s DESC LIMIT 1", [from90]);
      if (top.isNotEmpty && nz(top.first['s']) / tot > 0.4) out.add(Tip(t('${top.first['name']} يمثل ${fmt(nz(top.first['s']) * 100 / tot, 0)}% من مبيعات آخر 90 يومًا — خطر الاعتماد على عميل واحد|${top.first['name']} is ${fmt(nz(top.first['s']) * 100 / tot, 0)}% of 90-day sales — concentration risk'), mod: 'reports', level: 1));
    }

    final inactive = await Rep.run('inactive', '2000-01-01', td);
    if (inactive.rows.length >= 3) out.add(Tip(t('${inactive.rows.length} عملاء لم يشتروا منذ 60 يومًا — أرسل لهم عرضًا أو تواصل معهم|${inactive.rows.length} customers have not bought in 60 days — reach out'), mod: 'whatsapp', level: 0));

    final k = await Rep.kpis();
    if ((k['pay'] ?? 0) > 0 && (k['cash'] ?? 0) < (k['pay'] ?? 0) * 0.5) out.add(Tip(t('النقد (${fmt(k['cash'] ?? 0)}) أقل من نصف ما عليك للموردين (${fmt(k['pay'] ?? 0)}) — خطط للتحصيل قبل السداد|Cash is under half of payables — plan collections first'), mod: 'debts', level: 2));
    if ((k['profit_month'] ?? 0) < 0) out.add(Tip(t('الشهر الحالي بخسارة ${fmt(k['profit_month'] ?? 0)} — راجع المنتجات الخاسرة والمصروفات|This month is at a loss — review loss-making products and expenses'), mod: 'reports', level: 2));

    final stale = await d.rawQuery("SELECT DISTINCT a.cur FROM accounts a WHERE a.kind IN ('cash','bank') AND a.cur!=? AND a.cur!='' AND IFNULL((SELECT MAX(date) FROM rates WHERE code=a.cur),'0000-00-00') < ?", [Cur.base, Rep.ymd(now.subtract(const Duration(days: 7)))]);
    if (stale.isNotEmpty) out.add(Tip(t('أسعار صرف قديمة (أكثر من أسبوع): ${stale.map((e) => e['cur']).join('، ')} — حدّثها|Stale exchange rates: ${stale.map((e) => e['cur']).join(', ')}'), mod: 'currencies', level: 1));

    final lb = Cfg.get('last_backup');
    if (lb.isEmpty || (DateTime.tryParse(lb)?.difference(now).inDays ?? -99) < -3) out.add(Tip(t('لم تأخذ نسخة احتياطية منذ أيام — خذ نسخة الآن|No recent backup — take one now'), mod: 'backup', level: 1));

    if (out.isEmpty) out.add(Tip(t('كل شيء جيد ✓ لا توجد اقتراحات الآن|All good ✓ nothing to suggest right now')));
    out.sort((a, b) => b.level.compareTo(a.level));
    return out.take(8).toList();
  }
}
