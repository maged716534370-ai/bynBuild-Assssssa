import unittest, nlu_model as m
from kb_data import KB
def match(q, min_score=4):
    nq = m.norm(q); s = ' ' + m.nal(nq) + ' '; tokf = [m.forms(t) for t in nq.split(' ')]
    scored = []
    for (id_, kind, words, phrases, ans) in KB:
        words = {m.norm(k): v for k, v in words.items()}; phrases = {m.norm(k): v for k, v in phrases.items()}
        sc = sum(max([wt for w, wt in words.items() if w in fs] or [0]) for fs in tokf)
        for p, wt in phrases.items():
            if (' ' + m.nal(p) + ' ') in s: sc += wt
        if sc >= min_score: scored.append((sc, id_))
    scored.sort(reverse=True)
    return scored
class T(unittest.TestCase):
    def top(self, q):
        r = match(q); return r[0][1] if r else None
    def test_chat(self):
        for q, e in [('السلام عليكم', 'hello'), ('مرحبا', 'hello'), ('شكرا جزيلا', 'thanks'), ('من انت؟', 'who'), ('ماذا تستطيع ان تفعل', 'can_you'), ('كيف حالك', 'how_are_you')]:
            self.assertEqual(self.top(q), e, q)
    def test_accounting(self):
        for q, e in [('ما هو الفرق بين المدين والدائن؟', 'debit_credit'), ('اشرح لي القيد المزدوج', 'double_entry'), ('ما هي قائمة الدخل', 'income_stmt'),
                     ('ما هو ميزان المراجعة', 'trial_balance'), ('ما الفرق بين الربح الاجمالي والصافي', 'gross_net'), ('كيف تحسب الضريبة', 'vat'),
                     ('ما هي طرق تقييم المخزون', 'inventory_val'), ('ما هو الاهلاك', 'depreciation'), ('ما هي نقطة التعادل', 'break_even'), ('اعمار الديون', 'aging')]:
            self.assertEqual(self.top(q), e, q)
    def test_app(self):
        for q, e in [('كيف اضيف عميل جديد', 'app_customer'), ('كيف اعمل فاتورة', 'app_invoice'), ('كيف اخذ نسخة احتياطية', 'app_backup'), ('كيف استرجع بياناتي بعد تغيير الهاتف', 'app_restore'),
                     ('كيف اغير رمز الدخول', 'app_pin'), ('كيف اربط جهازين', 'app_sync'), ('كيف اسجل مصروف', 'app_expense')]:
            self.assertEqual(self.top(q), e, q)
    def test_fix(self):
        for q, e in [('عندي مخزون سالب', 'fix_negative'), ('فشل النسخ', 'fix_backup'), ('تعارض المزامنة', 'fix_conflict')]:
            self.assertEqual(self.top(q), e, q)
    def test_unknown_not_invented(self):
        for q in ['ما هي عاصمة فرنسا', 'كم سعر البيتكوين اليوم', 'من فاز بكأس العالم', 'اشرح نظرية النسبية']:
            self.assertEqual(match(q), [], q)
    def test_ids_unique_and_answers_nonempty(self):
        ids = [k[0] for k in KB]; self.assertEqual(len(ids), len(set(ids)))
        self.assertTrue(all(len(k[4]) > 20 for k in KB))
if __name__ == '__main__': unittest.main()
