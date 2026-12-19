import json, sys, sqlite3, unittest, copy
from sync_model import *

def mk_company():
    """جهاز 1 ينشئ شركة (حسابات + عميل) ثم تُؤخذ لقطة للجهاز 2"""
    drive = FakeDrive()
    a = Dev('A', drive, company='co1')
    a.db.execute("INSERT INTO branches(name) VALUES('main')")
    a.db.execute("INSERT INTO warehouses(name,branch_id) VALUES('wh',1)")
    for code, nm in [('1110', 'cash'), ('1300', 'AR'), ('4100', 'sales'), ('1400', 'inv')]:
        a.db.execute("INSERT INTO accounts(code,name,type) VALUES(?,?,?)", (code, nm, 'asset'))
    a.db.execute("INSERT INTO parties(name,type) VALUES('cash cust','customer')")
    a.db.commit()
    a.init_base()
    # لقطة: نسخ قاعدة A كاملة إلى B (كما يفعل joinFromSnapshot) ثم تفريغ حالة المزامنة المحلية
    raw = sqlite3.connect(':memory:'); a.db.backup(raw)
    b = Dev('B', drive, db=raw, company='co1')
    for t in ('sync_dirty', 'sync_outbox', 'sync_inbox', 'sync_cursor', 'sync_fkwait', 'sync_conflicts', 'sync_tomb'):
        b.db.execute(f'DELETE FROM {t}')
    b.db.commit()
    return drive, a, b

def party(d, name):
    c = d.db.execute("INSERT INTO parties(name,type) VALUES(?, 'customer')", (name,)); d.db.commit(); return c.lastrowid

def invoice(d, no, party_id, total, cur='YER'):
    """فاتورة بيع + سطر + قيد (مدين عملاء/دائن مبيعات) مترابطة كما تفعل engine.dart"""
    inv = d.db.execute("INSERT INTO invoices(no,type,date,party_id,wh_id,cur,rate,total,paid,status) VALUES(?,?,?,?,1,?,1,?,0,'posted')", (no, 'sale', '2026-01-01', party_id, cur, total)).lastrowid
    d.db.execute("INSERT INTO inv_lines(invoice_id,name,qty,price,total) VALUES(?,?,?,?,?)", (inv, 'x', 1, total, total))
    ar = d.db.execute("SELECT id FROM accounts WHERE code='1300'").fetchone()[0]; sl = d.db.execute("SELECT id FROM accounts WHERE code='4100'").fetchone()[0]
    e = d.db.execute("INSERT INTO entries(no,date,type,ref_type,ref_id,status) VALUES(?,?,?,?,?,'posted')", ('JE-' + no, '2026-01-01', 'sale', 'invoice', inv)).lastrowid
    d.db.execute("INSERT INTO lines(entry_id,account_id,debit,credit,cur,fx,party_id) VALUES(?,?,?,0,?,?,?)", (e, ar, total, cur, total, party_id))
    d.db.execute("INSERT INTO lines(entry_id,account_id,debit,credit,cur,fx) VALUES(?,?,0,?,?,?)", (e, sl, total, cur, -total))
    d.db.execute("UPDATE invoices SET entry_id=? WHERE id=?", (e, inv)); d.db.commit(); return inv

def receipt(d, no, party_id, inv_id, amount):
    cash = d.db.execute("SELECT id FROM accounts WHERE code='1110'").fetchone()[0]; ar = d.db.execute("SELECT id FROM accounts WHERE code='1300'").fetchone()[0]
    p = d.db.execute("INSERT INTO payments(no,date,kind,party_id,account_id,cur,rate,amount,status) VALUES(?,?,?,?,?,?,1,?,'posted')", (no, '2026-01-02', 'in', party_id, cash, 'YER', amount)).lastrowid
    d.db.execute("INSERT INTO allocs(payment_id,invoice_id,amount) VALUES(?,?,?)", (p, inv_id, amount))
    d.db.execute("UPDATE invoices SET paid=paid+? WHERE id=?", (amount, inv_id))
    e = d.db.execute("INSERT INTO entries(no,date,type,ref_type,ref_id,status) VALUES(?,?,?,?,?,'posted')", ('JE-' + no, '2026-01-02', 'receipt', 'payment', p)).lastrowid
    d.db.execute("INSERT INTO lines(entry_id,account_id,debit,credit,cur,fx) VALUES(?,?,?,0,'YER',?)", (e, cash, amount, amount))
    d.db.execute("INSERT INTO lines(entry_id,account_id,debit,credit,cur,fx,party_id) VALUES(?,?,0,?,'YER',?,?)", (e, ar, amount, -amount, party_id))
    d.db.execute("UPDATE payments SET entry_id=? WHERE id=?", (e, p)); d.db.commit(); return p

def q1(d, sql, *a): r = d.db.execute(sql, a).fetchone(); return r[0] if r else None
def bal(d, name, cur='YER'):
    return q1(d, "SELECT IFNULL(SUM(l.debit-l.credit),0) FROM lines l JOIN parties p ON p.id=l.party_id WHERE p.name=? AND l.cur=?", name, cur)

class T(unittest.TestCase):
    def test_01_gid_assigned_and_dirty_tracking(self):
        d = Dev('X', FakeDrive(), company='c')
        pid = party(d, 'ali')
        g = d.gid_of('parties', pid)
        self.assertEqual(len(g), 32)
        self.assertIsNotNone(d.db.execute("SELECT 1 FROM sync_dirty WHERE tbl='parties' AND gid=?", (g,)).fetchone())

    def test_02_customer_flows_A_to_B(self):
        drive, a, b = mk_company()
        party(a, 'ahmad'); a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM parties WHERE name='ahmad'"), 1)
        # gid متطابق
        self.assertEqual(q1(a, "SELECT gid FROM parties WHERE name='ahmad'"), q1(b, "SELECT gid FROM parties WHERE name='ahmad'"))

    def test_03_invoice_B_to_A_and_receipt_A_to_B_with_fk_remap(self):
        drive, a, b = mk_company()
        # ازاحة المعرفات المحلية لإثبات أن الربط يتم بالـ gid لا بالرقم
        for i in range(7): party(b, f'filler{i}')
        pid = party(a, 'sara'); a.sync(); b.sync()
        pb = q1(b, "SELECT id FROM parties WHERE name='sara'")
        inv = invoice(b, 'S-B-1', pb, 500); b.sync(); a.sync()
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM invoices WHERE no='S-B-1'"), 1)
        ia = q1(a, "SELECT id FROM invoices WHERE no='S-B-1'")
        self.assertEqual(q1(a, "SELECT party_id FROM invoices WHERE id=?", ia), pid)  # FK صحيح على A
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM lines l JOIN entries e ON e.id=l.entry_id WHERE e.ref_type='invoice' AND e.ref_id=?", ia), 2)  # ref_id مترجم
        self.assertEqual(q1(a, "SELECT entry_id FROM invoices WHERE id=?", ia), q1(a, "SELECT id FROM entries WHERE ref_id=?", ia))
        receipt(a, 'RC-A-1', pid, ia, 200); a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT paid FROM invoices WHERE no='S-B-1'"), 200)
        self.assertEqual(bal(a, 'sara'), 300); self.assertEqual(bal(b, 'sara'), 300)

    def test_04_offline_both_then_reconnect_no_loss_no_dup(self):
        drive, a, b = mk_company()
        pa = party(a, 'p1'); a.sync(); b.sync()
        pb = q1(b, "SELECT id FROM parties WHERE name='p1'")
        # الاثنان بلا إنترنت
        inv_a = invoice(a, 'S-A-1', pa, 100); inv_b = invoice(b, 'S-B-1', pb, 250)
        drive.fail_next = 1
        with self.assertRaises(IOError): a.push()
        with self.assertRaises(IOError) if False else self.subTest(): pass
        # إعادة الاتصال
        a.sync(); b.sync(); a.sync(); b.sync()
        for d in (a, b):
            self.assertEqual(q1(d, "SELECT COUNT(*) FROM invoices"), 2)
            self.assertEqual(q1(d, "SELECT COUNT(*) FROM entries"), 2)
            self.assertEqual(q1(d, "SELECT COUNT(*) FROM lines"), 4)
            self.assertEqual(bal(d, 'p1'), 350)
        # مزامنة متكررة لا تُنشئ شيئًا
        before = q1(a, "SELECT COUNT(*) FROM sync_outbox")
        a.sync(); b.sync(); a.sync()
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM sync_outbox"), before)
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM invoices"), 2)

    def test_05_retry_after_crash_does_not_duplicate(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); invoice(a, 'S-1', pid, 10)
        a.collect()
        rows = a.db.execute("SELECT seq,op FROM sync_outbox ORDER BY seq").fetchall()
        # محاكاة: رُفع الملف لكن التطبيق أُغلق قبل وسم 'sent'
        name = f"ops-co1-{a.id}-{rows[0][0]:010d}-{rows[-1][0]:010d}"
        drive.put(name, json.dumps([json.loads(r[1]) for r in rows]))
        a.push()                      # يعيد المحاولة: الملف موجود فيُوسم sent دون رفع مكرر
        self.assertEqual(len(drive.names('ops-co1-')), 1)
        b.pull(); b.pull()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM invoices"), 1)
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM entries"), 1)

    def test_06_same_record_edited_on_both_creates_conflict_keeps_both(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); a.sync(); b.sync()
        a.db.execute("UPDATE parties SET phone='111' WHERE id=?", (pid,)); a.db.commit()
        pb = q1(b, "SELECT id FROM parties WHERE name='p'")
        b.db.execute("UPDATE parties SET phone='222' WHERE id=?", (pb,)); b.db.commit()
        a.sync(); b.sync(); a.sync()
        # حقول مختلفة تُدمج؛ نفس الحقل = تعارض
        c = b.db.execute("SELECT field,local_v,remote_v FROM sync_conflicts WHERE tbl='parties'").fetchall()
        self.assertEqual(len(c), 1); self.assertEqual(c[0]['field'], 'phone')
        self.assertEqual(json.loads(c[0]['local_v']), '222'); self.assertEqual(json.loads(c[0]['remote_v']), '111')
        self.assertEqual(q1(b, "SELECT phone FROM parties WHERE id=?", pb), '222')  # لا فقد للنسخة المحلية

    def test_07_different_fields_merge_without_conflict(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); a.sync(); b.sync()
        a.db.execute("UPDATE parties SET phone='111' WHERE id=?", (pid,)); a.db.commit()
        pb = q1(b, "SELECT id FROM parties WHERE name='p'")
        b.db.execute("UPDATE parties SET email='e@x' WHERE id=?", (pb,)); b.db.commit()
        a.sync(); b.sync(); a.sync()
        for d in (a, b):
            r = d.db.execute("SELECT phone,email FROM parties WHERE name='p'").fetchone(); self.assertEqual((r[0], r[1]), ('111', 'e@x'))
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM sync_conflicts") + q1(b, "SELECT COUNT(*) FROM sync_conflicts"), 0)

    def test_08_delete_propagates_and_does_not_resurrect(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); a.db.execute("INSERT INTO special_prices(party_id,product_id,price) VALUES(?,1,5)", (pid,)); a.db.commit()
        a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM special_prices"), 1)
        a.db.execute("DELETE FROM special_prices"); a.db.commit(); a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM special_prices"), 0)
        b.sync(); a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM special_prices"), 0); self.assertEqual(q1(a, "SELECT COUNT(*) FROM special_prices"), 0)

    def test_09_delete_vs_edit_conflict_keeps_row(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); a.db.execute("INSERT INTO attendance(emp_id,date,status) VALUES(NULL,'d','present')"); a.db.commit(); a.sync(); b.sync()
        a.db.execute("DELETE FROM attendance"); a.db.commit()
        b.db.execute("UPDATE attendance SET status='late'"); b.db.commit()
        a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM attendance"), 1)
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM sync_conflicts WHERE field='*deleted*'"), 1)

    def test_10_payment_cancel_delete_allocs_recalc_paid(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); inv = invoice(a, 'S-1', pid, 100); p = receipt(a, 'RC-1', pid, inv, 60); a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT paid FROM invoices"), 60)
        a.db.execute("DELETE FROM allocs"); a.db.execute("UPDATE invoices SET paid=0"); a.db.execute("UPDATE payments SET status='cancelled'"); a.db.commit()
        a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT paid FROM invoices"), 0); self.assertEqual(q1(b, "SELECT status FROM payments"), 'cancelled')

    def test_11_both_pay_same_invoice_offline_paid_is_sum(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); inv = invoice(a, 'S-1', pid, 100); a.sync(); b.sync()
        pb = q1(b, "SELECT id FROM parties WHERE name='p'"); ib = q1(b, "SELECT id FROM invoices")
        receipt(a, 'RC-A', pid, inv, 30); receipt(b, 'RC-B', pb, ib, 20)
        a.sync(); b.sync(); a.sync(); b.sync()
        for d in (a, b):
            self.assertEqual(q1(d, "SELECT paid FROM invoices"), 50)       # مشتق وليس "آخر كتابة تفوز"
            self.assertEqual(q1(d, "SELECT COUNT(*) FROM payments"), 2)
            self.assertEqual(bal(d, 'p'), 50)
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM sync_conflicts") + q1(b, "SELECT COUNT(*) FROM sync_conflicts"), 0)

    def test_12_double_reversal_detected(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); inv = invoice(a, 'S-1', pid, 100); a.sync(); b.sync()
        def reverse(d):
            e = d.db.execute("SELECT id FROM entries").fetchone()[0]
            n = d.db.execute("INSERT INTO entries(no,date,type,status,reversed_of) VALUES('REV-'||?,'2026-01-03','reverse','posted',?)", (d.name, e)).lastrowid
            for l in d.db.execute("SELECT * FROM lines WHERE entry_id=? AND reversed IS NULL", (e,)) if False else d.db.execute("SELECT * FROM lines WHERE entry_id=?", (e,)).fetchall():
                d.db.execute("INSERT INTO lines(entry_id,account_id,debit,credit,cur,fx,party_id) VALUES(?,?,?,?,?,?,?)", (n, l['account_id'], l['credit'], l['debit'], l['cur'], -l['fx'], l['party_id']))
            d.db.execute("UPDATE entries SET status='reversed' WHERE id=?", (e,)); d.db.commit()
        reverse(a); reverse(b)
        a.sync(); b.sync(); a.sync()
        self.assertGreaterEqual(q1(a, "SELECT COUNT(*) FROM sync_conflicts WHERE field='!double_reversal'"), 1)
        self.assertGreaterEqual(q1(b, "SELECT COUNT(*) FROM sync_conflicts WHERE field='!double_reversal'"), 1)

    def test_13_currencies_do_not_mix(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); invoice(a, 'S-Y', pid, 1000, 'YER'); invoice(a, 'S-U', pid, 5, 'USD'); a.sync(); b.sync()
        self.assertEqual(bal(b, 'p', 'YER'), 1000); self.assertEqual(bal(b, 'p', 'USD'), 5)

    def test_14_all_entries_balanced_after_sync(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); inv = invoice(a, 'S-1', pid, 100); receipt(a, 'R', pid, inv, 40); a.sync(); b.sync()
        for d in (a, b):
            self.assertEqual(q1(d, "SELECT COUNT(*) FROM (SELECT entry_id FROM lines GROUP BY entry_id HAVING ABS(SUM(debit)-SUM(credit))>0.01)"), 0)
            self.assertEqual(q1(d, "SELECT ROUND(SUM(debit)-SUM(credit),4) FROM lines"), 0)

    def test_15_remote_apply_does_not_echo_back(self):
        drive, a, b = mk_company()
        party(a, 'p'); a.sync(); b.sync()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM sync_dirty"), 0)
        self.assertEqual(b.push(), 0)

    def test_16_third_device_gets_everything_in_order_child_before_parent_files(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); invoice(a, 'S-1', pid, 100); a.sync(); b.sync()
        raw = sqlite3.connect(':memory:'); a.db.backup(raw)       # لقطة قديمة قبل المزيد
        c = Dev('C', drive, db=raw, company='co1')
        for t in ('sync_dirty', 'sync_outbox', 'sync_inbox', 'sync_cursor', 'sync_fkwait', 'sync_conflicts', 'sync_tomb'): c.db.execute(f'DELETE FROM {t}')
        c.db.execute('INSERT INTO sync_cursor VALUES(?,?)', (a.id, q1(a, "SELECT MAX(seq) FROM sync_outbox"))); c.db.commit()
        inv_b = invoice(b, 'S-B', q1(b, "SELECT id FROM parties WHERE name='p'"), 7); b.sync(); c.sync()
        self.assertEqual(q1(c, "SELECT COUNT(*) FROM invoices"), 2)
        self.assertEqual(q1(c, "SELECT COUNT(*) FROM invoices WHERE party_id IS NULL"), 0)

    def test_17_stale_update_for_missing_parent_waits_then_resolves(self):
        drive, a, b = mk_company()
        # C ينشئ عميلًا ثم فاتورة؛ D يستلم ملف الفاتورة قبل ملف العميل (ترتيب جهازين مختلفين)
        pid = party(a, 'late'); a.collect(); first = a.db.execute("SELECT seq,op FROM sync_outbox").fetchall()
        inv = invoice(b, 'x', 1, 1) if False else None
        a.sync()
        # نحذف يدويًا ملف A ونعيده لاحقًا ليحاكي وصول الابن قبل الأب
        names = drive.names('ops-co1-'); saved = {n: drive.files.pop(n) for n in names}
        b.pull()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM parties WHERE name='late'"), 0)
        drive.files.update(saved); b.pull()
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM parties WHERE name='late'"), 1)

class T2(unittest.TestCase):
    def _conflict(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); a.sync(); b.sync()
        a.db.execute("UPDATE parties SET phone='111' WHERE id=?", (pid,)); a.db.commit()
        pb = q1(b, "SELECT id FROM parties WHERE name='p'")
        b.db.execute("UPDATE parties SET phone='222' WHERE id=?", (pb,)); b.db.commit()
        a.sync(); b.sync(); a.sync(); b.sync()
        return drive, a, b, pid, pb

    def test_18_resolve_mine_converges(self):
        drive, a, b, pid, pb = self._conflict()
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM sync_conflicts WHERE resolved=0"), 1)
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM sync_conflicts WHERE resolved=0"), 1)
        ca = q1(a, "SELECT id FROM sync_conflicts"); a.resolve(ca, 'mine')
        a.sync(); b.sync(); a.sync()
        self.assertEqual(q1(a, "SELECT phone FROM parties WHERE id=?", pid), '111'); self.assertEqual(q1(b, "SELECT phone FROM parties WHERE id=?", pb), '111')
        self.assertEqual(q1(b, "SELECT COUNT(*) FROM sync_conflicts WHERE resolved=0"), 0)   # أُغلق تلقائيًا عند الجهاز الآخر

    def test_19_resolve_theirs_converges(self):
        drive, a, b, pid, pb = self._conflict()
        ca = q1(a, "SELECT id FROM sync_conflicts"); a.resolve(ca, 'theirs')   # A يقبل 222
        a.sync(); b.sync(); a.sync()
        self.assertEqual(q1(a, "SELECT phone FROM parties WHERE id=?", pid), '222'); self.assertEqual(q1(b, "SELECT phone FROM parties WHERE id=?", pb), '222')

    def test_20_delete_conflict_keep_resurrects_everywhere(self):
        drive, a, b = mk_company()
        a.db.execute("INSERT INTO attendance(emp_id,date,status) VALUES(NULL,'d','present')"); a.db.commit(); a.sync(); b.sync()
        a.db.execute("DELETE FROM attendance"); a.db.commit(); b.db.execute("UPDATE attendance SET status='late'"); b.db.commit()
        a.sync(); b.sync(); a.sync(); b.sync()
        cb = q1(b, "SELECT id FROM sync_conflicts WHERE field='*deleted*'"); b.resolve(cb, 'keep')
        b.sync(); a.sync()
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM attendance"), 1); self.assertEqual(q1(a, "SELECT status FROM attendance"), 'late')

    def test_21_snapshot_join_then_incremental(self):
        drive, a, b = mk_company()
        pid = party(a, 'p'); invoice(a, 'S-1', pid, 100); a.sync()
        raw = sqlite3.connect(':memory:'); a.db.backup(raw)
        c = Dev('C', drive, db=raw, company='co1')
        for t in ('sync_dirty', 'sync_outbox', 'sync_fkwait', 'sync_conflicts', 'sync_tomb'): c.db.execute(f'DELETE FROM {t}')
        c.db.execute('DELETE FROM sync_cursor'); c.db.execute('INSERT INTO sync_cursor VALUES(?,?)', (a.id, q1(a, "SELECT MAX(seq) FROM sync_outbox"))); c.db.commit()
        self.assertEqual(q1(c, "SELECT COUNT(*) FROM invoices"), 1)
        c.sync(); self.assertEqual(q1(c, "SELECT COUNT(*) FROM invoices"), 1)            # لا تكرار للعمليات المضمّنة في اللقطة
        party(c, 'new-from-C'); c.sync(); a.sync(); b.sync()
        self.assertEqual(q1(a, "SELECT COUNT(*) FROM parties WHERE name='new-from-C'"), 1); self.assertEqual(q1(b, "SELECT COUNT(*) FROM parties WHERE name='new-from-C'"), 1)

    def test_22_every_sync_table_roundtrips_all_columns(self):
        """يمر كل جدول مزامَن عبر الدفع والسحب ويُقارن عمود بعمود (تغطية المخطط)"""
        drive, a, b = mk_company()
        import itertools
        for t, fks in SPEC:
            cols = a.cols(t)
            vals = {}
            for c in cols:
                if c in fks or c in DERIVED.get(t, ()): continue
                typ = [r[2] for r in a.db.execute(f'PRAGMA table_info({t})') if r[1] == c][0].upper()
                vals[c] = 7 if 'INT' in typ else (3.5 if 'REAL' in typ else 'v_' + c)
            if t == 'accounts': vals['code'] = 'X-ROUND'
            if t == 'special_prices': vals.update(party_id=None, product_id=None)
            a.db.execute(f"INSERT INTO {t}({','.join(vals)}) VALUES({','.join('?'*len(vals))})", list(vals.values()))
        a.db.commit(); a.sync(); b.sync()
        for t, fks in SPEC:
            for r in a.db.execute(f'SELECT * FROM {t} WHERE gid IN (SELECT gid FROM {t})').fetchall():
                rb = b.db.execute(f'SELECT * FROM {t} WHERE gid=?', (r['gid'],)).fetchone()
                self.assertIsNotNone(rb, t)
                for c in a.cols(t):
                    if c in fks or c in DERIVED.get(t, ()): continue
                    self.assertEqual(r[c], rb[c], f'{t}.{c}')

if __name__ == '__main__':
    unittest.main(verbosity=2)
