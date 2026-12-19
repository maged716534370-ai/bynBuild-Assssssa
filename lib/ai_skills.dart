// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// مهارات ASM AI المحلية (بدون إنترنت): كل جواب رقمي يذكر مصدره وفترته وعملته، والصلاحيات تُفحص قبل أي قراءة.
// ملاحظة: لم يُبنَ هذا الملف في بيئة الإعداد (لا يوجد Dart SDK)؛ المنطق الأساسي (الفهم/الفترات/الأسماء) اختُبر عبر نموذج بايثون.
import 'ai_nlu.dart';
import 'analytics.dart';
import 'db.dart';
import 'engine.dart';

class AiSkills {
  /// سياق المتابعة (آخر نية/فترة/طرف) لأسئلة مثل «وأمس؟» أو «وماذا عن علي؟».
  static String? _lastIntent;
  static AiRange? _lastRange;
  static AiPartyHit? _lastParty;
  static Map<String, String> _lastSrc = {};

  static void reset() {
    _lastIntent = null;
    _lastRange = null;
    _lastParty = null;
    _lastSrc = {};
  }

  static String _src(String what, AiRange r, {String? cur}) {
    _lastSrc = {'what': what, 'range': '${r.from} → ${r.to}'};
    return '\n\n📎 ${t('المصدر|Source')}: $what\n🗓 ${t('الفترة|Period')}: ${r.label} (${r.from} → ${r.to})\n💱 ${t('العملة|Currency')}: ${cur ?? Cur.base}';
  }

  static String _pct(double a, double b) {
    if (b.abs() < 0.005) return a.abs() < 0.005 ? '0%' : t('لا مقارنة (الفترة السابقة صفر)|n/a (previous is zero)');
    final p = (a - b) / b.abs() * 100;
    return '${p >= 0 ? '+' : ''}${p.toStringAsFixed(1)}%';
  }

  static AiReply deny(String perm) => AiReply(t(
      'ليست لديك صلاحية لهذا السؤال، فهو يعرض بيانات تحتاج صلاحية «$perm». اطلب من المالك تعديل دورك.|You do not have permission for this question (needs "$perm"). Ask the owner to adjust your role.'));

  static const _helpAr = 'أفهم الأسئلة العربية دون إنترنت، مثل:\n'
      '• «كم مبيعات هذا الشهر؟» «مصروفات الأسبوع الماضي» «ربح آخر 30 يوم» «السيولة الآن»\n'
      '• «كم على أحمد؟» «كشف حساب محمد» «أكبر المدينين» «الفواتير المتأخرة»\n'
      '• «قارن مبيعات هذا الشهر بالماضي» «ملخص اليوم» «ضريبة هذا الربع» «النواقص»\n'
      '• أوامر بمعاينة وتأكيد: «أضف على أحمد 50 ألف» «اقبض من علي 20000 دولار» «سجل مصروف 3 آلاف كهرباء» «ادفع للمورد…»\n'
      'لا أنفذ أي عملية مالية دون معاينة وموافقتك الصريحة، ولا أتجاوز صلاحياتك، وأذكر مصدر كل رقم وفترته.';

  /// يعيد null إذا لم تغطِّ المهارات الجديدة السؤال (فيُترك للمساعد القديم حتى لا تضيع أي ميزة).
  static Future<AiReply?> answer(String raw) async {
    final now = DateTime.now();
    var (id, score) = AiNlu.classify(raw);
    final range = AiNlu.parseRange(raw, now);
    final d = DB.db;

    // متابعة: لا نية واضحة لكن فترة/طرف جديد ⇒ أعد النية السابقة
    if (id == null && _lastIntent != null && (range != null || raw.trim().length < 25)) {
      if (range != null) id = _lastIntent;
    }
    if (id == null) return null;
    final perm = AiNlu.permOf(id);
    if (!can(perm)) return deny(perm);
    if (!can('ai')) return deny('ai');

    final r = range ?? (id == 'compare' ? AiNlu.parseRange('هذا الشهر', now)! : (_lastRange != null && raw.contains('؟') ? _lastRange! : AiNlu.parseRange('هذا الشهر', now)!));
    _lastIntent = id;
    _lastRange = r;

    switch (id) {
      case 'help':
        return AiReply(t(_helpAr));
      case 'why':
        if (_lastSrc.isEmpty) return AiReply(t('لم أذكر رقمًا بعد في هذه المحادثة.|I have not quoted a number yet.'));
        return AiReply('${t('آخر رقم ذكرته مأخوذ من|My last figure came from')}: ${_lastSrc['what']}\n${t('الفترة|Period')}: ${_lastSrc['range']}\n${t('لا أُقدِّر ولا أخترع أرقامًا؛ كل رقم يُحسب مباشرة من قيودك وفواتيرك المرحّلة.|I never estimate; every figure is computed from your posted entries and invoices.')}');
      case 'sales':
        final v = await Rep.salesNet(r.from, r.to);
        return AiReply('${t('صافي المبيعات (بعد المرتجعات وقبل الضريبة)|Net sales (after returns, before tax)')}: ${fmt(v)} ${Cur.base}${_src(t('الفواتير المرحّلة (بيع − مرتجع بيع)|Posted invoices (sales − returns)'), r)}');
      case 'purchases':
        final v = await Rep.purchasesNet(r.from, r.to);
        return AiReply('${t('صافي المشتريات|Net purchases')}: ${fmt(v)} ${Cur.base}${_src(t('الفواتير المرحّلة (شراء − مرتجع شراء)|Posted invoices (purchases − returns)'), r)}');
      case 'expenses':
        final v = await Rep.accSum('expense', r.from, r.to);
        return AiReply('${t('إجمالي المصروفات|Total expenses')}: ${fmt(v)} ${Cur.base}${_src(t('قيود حسابات المصروفات|Expense account entries'), r)}');
      case 'profit':
        final v = await Rep.profit(r.from, r.to);
        return AiReply('${v >= 0 ? t('صافي الربح|Net profit') : t('صافي الخسارة|Net loss')}: ${fmt(v)} ${Cur.base}${_src(t('قيود الإيرادات − المصروفات (دون قيود الإقفال)|Revenue − expense entries (excl. closing)'), r)}');
      case 'cash':
        final rows = await d.rawQuery("SELECT a.name, a.cur, IFNULL(SUM(l.fx),0) fx FROM accounts a LEFT JOIN lines l ON l.account_id=a.id WHERE a.kind IN ('cash','bank') AND a.active=1 GROUP BY a.id ORDER BY a.cur, a.name");
        if (rows.isEmpty) return AiReply(t('لا توجد صناديق أو بنوك مسجلة.|No cash or bank accounts.'));
        // لا نجمع عملات مختلفة معًا
        final byCur = <String, double>{};
        for (final x in rows) {
          byCur['${x['cur']}'] = (byCur['${x['cur']}'] ?? 0) + nz(x['fx']);
        }
        final lines = rows.map((x) => '• ${x['name']}: ${fmt(nz(x['fx']))} ${x['cur']}').join('\n');
        final tot = byCur.entries.map((e) => '${fmt(e.value)} ${e.key}').join(' | ');
        return AiReply('${t('أرصدة الصناديق والبنوك حتى الآن|Cash & bank balances to date')}:\n$lines\n\n${t('الإجمالي لكل عملة|Total per currency')}: $tot${_src(t('قيود الصناديق والبنوك (المبلغ بعملة الحساب)|Cash/bank entries (account currency)'), AiRange(r.from, today(), t('حتى اليوم|To date'), '', ''), cur: byCur.keys.join(','))}');
      case 'stockvalue':
        final v = (await d.rawQuery("SELECT IFNULL(SUM(m.qty*p.cost),0) v FROM moves m JOIN products p ON p.id=m.product_id WHERE p.kind!='service'")).first['v'];
        return AiReply('${t('قيمة المخزون بسعر التكلفة|Inventory value at cost')}: ${fmt(nz(v))} ${Cur.base}${_src(t('حركات المخزون × تكلفة المنتج الحالية|Stock moves × current product cost'), AiRange(r.from, today(), t('حتى اليوم|To date'), '', ''))}');
      case 'tax':
        final v = (await d.rawQuery("SELECT IFNULL(SUM(CASE type WHEN 'sale' THEN tax*rate WHEN 'sale_return' THEN -tax*rate ELSE 0 END),0) o, IFNULL(SUM(CASE type WHEN 'purchase' THEN tax*rate WHEN 'purchase_return' THEN -tax*rate ELSE 0 END),0) i FROM invoices WHERE status='posted' AND date>=? AND date<=?", [r.from, r.to])).first;
        final o = nz(v['o']), i = nz(v['i']);
        return AiReply('${t('ضريبة المبيعات (مخرجات)|Output tax')}: ${fmt(o)}\n${t('ضريبة المشتريات (مدخلات)|Input tax')}: ${fmt(i)}\n${t('الصافي المستحق|Net payable')}: ${fmt(o - i)} ${Cur.base}${_src(t('الفواتير المرحّلة|Posted invoices'), r)}');
      case 'compare':
        final a = await Rep.salesNet(r.from, r.to), b = await Rep.salesNet(r.prevFrom, r.prevTo);
        final ea = await Rep.accSum('expense', r.from, r.to), eb = await Rep.accSum('expense', r.prevFrom, r.prevTo);
        final pa = await Rep.profit(r.from, r.to), pb = await Rep.profit(r.prevFrom, r.prevTo);
        return AiReply('${r.label} ${t('مقابل الفترة السابقة|vs previous period')} (${r.prevFrom} → ${r.prevTo}):\n'
            '• ${t('المبيعات|Sales')}: ${fmt(a)} ${t('مقابل|vs')} ${fmt(b)}  (${_pct(a, b)})\n'
            '• ${t('المصروفات|Expenses')}: ${fmt(ea)} ${t('مقابل|vs')} ${fmt(eb)}  (${_pct(ea, eb)})\n'
            '• ${t('الربح|Profit')}: ${fmt(pa)} ${t('مقابل|vs')} ${fmt(pb)}  (${_pct(pa, pb)})'
            '${_src(t('الفواتير المرحّلة وقيود الإيرادات/المصروفات|Posted invoices and revenue/expense entries'), r)}');
      case 'party_balance':
      case 'statement':
        final names = <(int, String)>[
          for (final p in await d.query('parties', columns: ['id', 'name'], where: 'deleted=0')) (p['id'] as int, '${p['name']}')
        ];
        final hits = AiNlu.matchParties(raw, names);
        if (hits.isEmpty) {
          if (_lastParty != null && id == 'party_balance' && range != null) {
            return _partyBalance(_lastParty!, r);
          }
          return AiReply(t('لم أتعرف على اسم العميل/المورد. اكتب الاسم كما هو مسجل.|I could not find that customer/supplier name. Type it as registered.'));
        }
        if (hits.length > 1 && hits[0].score == hits[1].score) {
          final top = hits.where((h) => h.score == hits[0].score).take(5).map((h) => h.name).join('، ');
          return AiReply('${t('وجدت أكثر من اسم متطابق، حدّد أيهم تقصد|Several names match, which one?')}: $top');
        }
        _lastParty = hits.first;
        if (id == 'statement') {
          return AiReply(t('لعرض كشف الحساب الرسمي افتح شاشة الطرف.|Open the party screen for the full statement.'), nav: 'party:${hits.first.id}');
        }
        return _partyBalance(hits.first, r);
      case 'top_debtors':
        final rows = await d.rawQuery("SELECT p.name, l.cur, SUM(l.fx) b FROM lines l JOIN parties p ON p.id=l.party_id WHERE p.deleted=0 GROUP BY l.party_id, l.cur HAVING b>0.005 ORDER BY b DESC LIMIT 10");
        if (rows.isEmpty) return AiReply(t('لا توجد ديون مستحقة على العملاء.|No outstanding receivables.'));
        return AiReply('${t('أكبر المدينين (لكل عملة على حدة)|Top debtors (per currency)')}:\n${rows.map((x) => '• ${x['name']}: ${fmt(nz(x['b']))} ${x['cur']}').join('\n')}${_src(t('أرصدة قيود الأطراف|Party ledger balances'), AiRange(r.from, today(), t('حتى اليوم|To date'), '', ''), cur: t('كل عملة منفصلة|per currency'))}');
      case 'overdue':
        final rows = await d.rawQuery("SELECT p.name, i.no, i.due, (i.total-i.paid) rem, i.cur FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='posted' AND i.due!='' AND i.due<? AND i.total-i.paid>0.005 ORDER BY i.due LIMIT 15", [today()]);
        if (rows.isEmpty) return AiReply(t('لا توجد فواتير متأخرة السداد.|No overdue invoices.'));
        return AiReply('${t('فواتير بيع متأخرة السداد|Overdue sales invoices')}:\n${rows.map((x) => '• ${x['name']} — ${x['no']} — ${t('استحقاق|due')} ${x['due']} — ${fmt(nz(x['rem']))} ${x['cur']}').join('\n')}${_src(t('الفواتير المرحّلة غير المسددة|Unpaid posted invoices'), AiRange(r.from, today(), t('حتى اليوم|To date'), '', ''), cur: t('عملة كل فاتورة|each invoice currency'))}');
      case 'lowstock':
        final rows = await d.rawQuery("SELECT p.name, p.min_qty, IFNULL(SUM(m.qty),0) q FROM products p LEFT JOIN moves m ON m.product_id=p.id WHERE p.kind='stock' AND p.deleted=0 AND p.min_qty>0 GROUP BY p.id HAVING q<=p.min_qty ORDER BY q LIMIT 20");
        if (rows.isEmpty) return AiReply(t('لا أصناف تحت الحد الأدنى.|No items below minimum.'));
        return AiReply('${t('أصناف وصلت للحد الأدنى أو أقل|Items at/below minimum')}:\n${rows.map((x) => '• ${x['name']}: ${fmt(nz(x['q']))} / ${t('الحد|min')} ${fmt(nz(x['min_qty']))}').join('\n')}${_src(t('حركات المخزون والحد الأدنى للمنتج|Stock moves and product minimum'), AiRange(r.from, today(), t('حتى اليوم|To date'), '', ''), cur: '-')}');
      case 'today_summary':
        final td = today();
        final s = await Rep.salesNet(td, td), e = await Rep.accSum('expense', td, td);
        return AiReply('${t('ملخص اليوم|Today summary')} ($td):\n• ${t('المبيعات|Sales')}: ${fmt(s)}\n• ${t('المصروفات|Expenses')}: ${fmt(e)}${can('finance') ? '\n• ${t('الربح|Profit')}: ${fmt(await Rep.profit(td, td))}' : ''}${_src(t('الفواتير المرحّلة والقيود|Posted invoices and entries'), AiRange(td, td, t('اليوم|Today'), '', ''))}');
      default:
        return null; // بقية النوايا يعالجها المساعد القديم
    }
  }

  static Future<AiReply> _partyBalance(AiPartyHit p, AiRange r) async {
    final rows = await DB.db.rawQuery('SELECT cur, IFNULL(SUM(fx),0) b FROM lines WHERE party_id=? GROUP BY cur HAVING ABS(b)>0.005', [p.id]);
    if (rows.isEmpty) return AiReply('${p.name}: ${t('الرصيد صفر.|balance is zero.')}');
    final body = rows.map((x) {
      final b = nz(x['b']);
      return '• ${fmt(b.abs())} ${x['cur']} ${b > 0 ? t('(عليه لنا)|(owes us)') : t('(له علينا)|(we owe)')}';
    }).join('\n');
    return AiReply('${p.name}:\n$body${_src(t('قيود حساب الطرف (لكل عملة على حدة)|Party ledger (per currency)'), AiRange(r.from, today(), t('حتى اليوم|To date'), '', ''), cur: t('كل عملة منفصلة|per currency'))}');
  }
}
