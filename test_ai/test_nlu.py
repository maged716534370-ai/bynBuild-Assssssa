import unittest
from datetime import date
from nlu_model import *

NOW = date(2026, 12, 18)   # جمعة
PARTIES = [(1, 'محمد علي'), (2, 'أحمد صالح'), (3, 'علي'), (4, 'مؤسسة النور'), (5, 'عصام المليكي'), (6, 'محمد صالح'), (7, 'سعيد الحداد')]

class Amount(unittest.TestCase):
    def test(self):
        cases = {
            'أضف على محمد 5000': 5000, 'اضف على محمد ٥٠ ألف': 50000, 'سجل 1.5 مليون': 1500000, '50k': 50000, 'مبلغ 50,000 ريال': 50000,
            'خمسين ألف': 50000, 'ثلاثة آلاف': 3000, 'مئة وخمسون': 150, 'ألفين': 2000, 'نصف مليون': 500000, 'ثلاثة آلاف ومئتين': 3200,
            'مليون ومئتين ألف': 1200000, 'عشرين ألف دولار': 20000, 'مئة ألف': 100000, 'خمسمئة': 500, 'ثلاثمائة وخمسين ألف': 350000, '٢٥٠٠٠': 25000,
            'مليونين': 2000000, 'ثلاثة مئة ألف': 300000, 'أربع مئة': 400, 'اقبض من أحمد عشرة آلاف': 10000,
        }
        for q, v in cases.items():
            self.assertEqual(parse_amount(q), v, q)
        for q in ['كم مبيعاتي اليوم', 'من أكثر عميل عليه دين']:
            self.assertIsNone(parse_amount(q), q)

class Cur(unittest.TestCase):
    def test(self):
        cases = {'50 ألف دولار': 'USD', 'ريال سعودي 300': 'SAR', 'بالريال اليمني': 'YER', '100 يورو': 'EUR', '5 دينار كويتي': 'KWD', '20$': 'USD',
                 'درهم اماراتي': 'AED', 'جنيه مصري': 'EGP', 'جنيه استرليني': 'GBP', 'دينار اردني': 'JOD', 'ليرة سورية': 'SYP', 'خمسين الف': None, 'ريال': None}
        for q, v in cases.items():
            self.assertEqual(currency(q), v, q)

class Rng(unittest.TestCase):
    def r(self, q): return parse_range(q, NOW)
    def test_basic(self):
        self.assertEqual(self.r('مبيعات اليوم')[:2], ('2026-12-18', '2026-12-18'))
        self.assertEqual(self.r('مبيعات أمس')[:2], ('2026-12-17', '2026-12-17'))
        self.assertEqual(self.r('مبيعات هذا الشهر')[:2], ('2026-12-01', '2026-12-18'))
        self.assertEqual(self.r('مبيعات الشهر الماضي')[:2], ('2026-11-01', '2026-11-30'))
        self.assertEqual(self.r('مبيعات السنة الماضية')[:2], ('2025-01-01', '2025-12-31'))
        self.assertEqual(self.r('مبيعات هذه السنة')[:2], ('2026-01-01', '2026-12-18'))
        self.assertEqual(self.r('الأسبوع الماضي')[:2], ('2026-12-05', '2026-12-11'))  # السبت→الجمعة
        self.assertEqual(self.r('هذا الأسبوع')[:2], ('2026-12-12', '2026-12-18'))
        self.assertEqual(self.r('آخر 7 أيام')[:2], ('2026-12-12', '2026-12-18'))
        self.assertEqual(self.r('خلال آخر ثلاثين يوم')[:2], ('2026-11-19', '2026-12-18'))
        self.assertEqual(self.r('من 2026-01-01 إلى 2026-03-31')[:2], ('2026-01-01', '2026-03-31'))
        self.assertEqual(self.r('مبيعات شهر مارس')[:2], ('2026-03-01', '2026-03-31'))
        self.assertEqual(self.r('مصروفات في ديسمبر')[:2], ('2026-12-01', '2026-12-31'))
        self.assertEqual(self.r('مبيعات في كانون الثاني')[:2], ('2026-01-01', '2026-01-31'))
        self.assertEqual(self.r('الربع الحالي')[:2], ('2026-10-01', '2026-12-18'))
        self.assertIsNone(self.r('رصيد محمد'))
    def test_prev(self):
        self.assertEqual(self.r('مبيعات هذا الشهر')[3:], ('2026-11-01', '2026-11-30'))
        self.assertEqual(self.r('مبيعات اليوم')[3:], ('2026-12-17', '2026-12-17'))
        self.assertEqual(self.r('الشهر الماضي')[3:], ('2026-10-01', '2026-10-31'))
    def test_jan_prev_year(self):
        r = parse_range('الشهر الماضي', date(2026, 1, 10))
        self.assertEqual(r[:2], ('2025-12-01', '2025-12-31'))

class Intents(unittest.TestCase):
    def test_reads(self):
        cases = {
            'كم مبيعاتي اليوم؟': 'sales', 'كم بعت هذا الشهر': 'sales', 'المبيعات أمس': 'sales', 'كم مشترياتنا الشهر الماضي': 'purchases',
            'كم اشتريت هذا الأسبوع': 'purchases', 'كم مصروفاتي هذا الشهر': 'expenses', 'كم صرفنا على الإيجار': 'expenses',
            'كم ربحت هذا الشهر': 'profit', 'ما صافي الأرباح': 'profit', 'كم في الصندوق': 'cash', 'ما السيولة عندي': 'cash',
            'ما قيمة المخزون': 'stockvalue', 'كم باقي من الأرز': 'stockitem', 'كم متوفر من السكر': 'stockitem',
            'كم على محمد': 'party_balance', 'رصيد أحمد صالح': 'party_balance', 'كم له عندي': 'party_balance',
            'كشف حساب سعيد': 'statement', 'آخر عمليات أحمد': 'activity', 'من أكثر عميل عليه دين': 'top_debtors', 'اعرض المدينين': 'top_debtors',
            'من لم يسدد': 'overdue', 'الفواتير المتأخرة': 'overdue', 'متأخرات العملاء': 'overdue', 'أفضل العملاء هذا العام': 'top_customers',
            'من أكبر عميل': 'top_customers', 'ما أكثر منتج مبيعا': 'top_products', 'ما أكثر منتج ربحا': 'profit_products', 'المنتجات الخاسرة': 'loss_products',
            'ما الأصناف التي ستنفد': 'runout', 'ماذا أشتري': 'runout', 'النواقص': 'lowstock', 'الأصناف تحت الحد': 'lowstock',
            'عملاء غير نشطين': 'inactive', 'من توقف عن الشراء': None, 'التدفقات النقدية هذا الشهر': 'cashflow', 'كيف كانت تجارتي اليوم': 'today_summary',
            'قارن بالشهر السابق': 'compare', 'لماذا انخفض الربح': 'compare', 'مبيعات يوم بيوم': 'trend', 'تقرير الضريبة': 'tax',
            'الأقساط المستحقة': 'installments', 'ابحث عن الأخطاء': 'errors', 'ماذا تقترح': 'suggest', 'ماذا تستطيع أن تفعل': 'help',
            'كيف حسبت هذا الرقم': 'why', 'من أين الرقم': 'why', 'رصيد حساب الصندوق': 'account_balance',
        }
        bad = []
        for q, v in cases.items():
            got = classify(q)[0]
            if got != v: bad.append((q, v, got))
        self.assertEqual(bad, [])
    def test_unknown(self):
        for q in ['مرحبا', 'ما هو الطقس', 'احكي لي نكتة', 'كيف حالك']:
            self.assertIsNone(classify(q)[0], q)

class Actions(unittest.TestCase):
    def test(self):
        cases = {'أضف على محمد 5000': 'add_debt', 'سجل على أحمد خمسين ألف': 'add_debt', 'اقبض من علي 20000': 'receipt', 'استلمت من سعيد 3000': 'receipt',
                 'ادفع لسعيد 10000': 'pay_supplier', 'سجل مصروف 5000 وقود': 'expense', 'أضف مصروف 300': 'expense', 'كم على محمد': None, 'من أكثر عميل عليه دين': None}
        for q, v in cases.items():
            self.assertEqual(action_of(q), v, q)

class Parties(unittest.TestCase):
    def top(self, q): 
        r = match_parties(q, PARTIES); return r[0][2] if r else None
    def test_exact_and_partial(self):
        self.assertEqual(self.top('كم على محمد علي'), 'محمد علي')
        self.assertEqual(self.top('رصيد عصام'), 'عصام المليكي')
        self.assertEqual(self.top('كشف حساب مؤسسة النور'), 'مؤسسة النور')
        self.assertEqual(self.top('كشف حساب النور'), 'مؤسسة النور')
        self.assertEqual(self.top('كم على سعيد'), 'سعيد الحداد')
    def test_typo(self):
        self.assertEqual(self.top('رصيد عصام المليكى'), 'عصام المليكي')
        self.assertEqual(self.top('رصيد سعيد الحدااد'), 'سعيد الحداد')
    def test_preposition_not_name(self):
        self.assertIsNone(self.top('كم على العملاء'))   # "على" حرف جر لا الاسم "علي"
        self.assertEqual(self.top('كم على علي'), 'علي')
    def test_ambiguous(self):
        r = match_parties('رصيد محمد', PARTIES)
        self.assertGreaterEqual(len(r), 2)
        self.assertEqual(r[0][0], r[1][0])   # تعادل → يجب أن يسأل المساعد أي واحد
    def test_full_beats_partial(self):
        r = match_parties('رصيد محمد صالح', PARTIES)
        self.assertEqual(r[0][2], 'محمد صالح'); self.assertGreater(r[0][0], r[1][0])

if __name__ == '__main__':
    unittest.main(verbosity=1)
