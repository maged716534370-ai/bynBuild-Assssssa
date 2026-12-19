"""يختبر استعلامات مهارات ASM AI (ai_skills.dart) على SQLite حقيقي بنفس الـ SQL: لا خلط عملات، ورصيد الطرف، والحدود، والمتأخرات."""
import sqlite3, unittest
class T(unittest.TestCase):
    def setUp(self):
        d = self.d = sqlite3.connect(':memory:')
        d.executescript("""
        CREATE TABLE parties(id INTEGER PRIMARY KEY, name TEXT, deleted INT DEFAULT 0);
        CREATE TABLE lines(id INTEGER PRIMARY KEY, party_id INT, cur TEXT, fx REAL);
        CREATE TABLE products(id INTEGER PRIMARY KEY, name TEXT, kind TEXT, min_qty REAL, deleted INT DEFAULT 0, cost REAL);
        CREATE TABLE moves(id INTEGER PRIMARY KEY, product_id INT, qty REAL);
        CREATE TABLE invoices(id INTEGER PRIMARY KEY, no TEXT, type TEXT, due TEXT, party_id INT, cur TEXT, total REAL, paid REAL, status TEXT);
        INSERT INTO parties VALUES(1,'أحمد',0),(2,'علي',0),(3,'محذوف',1);
        INSERT INTO lines VALUES(1,1,'USD',100),(2,1,'USD',-40),(3,1,'YER',50000),(4,2,'USD',-10),(5,3,'USD',999);
        INSERT INTO products VALUES(1,'قلم','stock',10,0,2),(2,'خدمة','service',5,0,0),(3,'دفتر','stock',5,0,3);
        INSERT INTO moves VALUES(1,1,4),(2,1,3),(3,3,20);
        INSERT INTO invoices VALUES(1,'S1','sale','2020-01-01',1,'USD',100,30,'posted'),(2,'S2','sale','2999-01-01',1,'USD',100,0,'posted'),(3,'S3','sale','2020-01-01',2,'USD',50,50,'posted');
        """)
    def test_party_balance_per_currency(self):
        r = dict(self.d.execute("SELECT cur, IFNULL(SUM(fx),0) b FROM lines WHERE party_id=1 GROUP BY cur HAVING ABS(b)>0.005").fetchall())
        self.assertEqual(r, {'USD': 60, 'YER': 50000})
    def test_top_debtors_excludes_deleted_and_creditors(self):
        r = self.d.execute("SELECT p.name, l.cur, SUM(l.fx) b FROM lines l JOIN parties p ON p.id=l.party_id WHERE p.deleted=0 GROUP BY l.party_id, l.cur HAVING b>0.005 ORDER BY b DESC LIMIT 10").fetchall()
        self.assertEqual([(a, c) for a, c, _ in r], [('أحمد', 'YER'), ('أحمد', 'USD')])
    def test_overdue(self):
        r = self.d.execute("SELECT p.name, i.no, (i.total-i.paid) FROM invoices i JOIN parties p ON p.id=i.party_id WHERE i.type='sale' AND i.status='posted' AND i.due!='' AND i.due<'2026-12-19' AND i.total-i.paid>0.005").fetchall()
        self.assertEqual(r, [('أحمد', 'S1', 70)])
    def test_lowstock(self):
        r = self.d.execute("SELECT p.name, IFNULL(SUM(m.qty),0) q FROM products p LEFT JOIN moves m ON m.product_id=p.id WHERE p.kind='stock' AND p.deleted=0 AND p.min_qty>0 GROUP BY p.id HAVING q<=p.min_qty").fetchall()
        self.assertEqual(r, [('قلم', 7.0)])
if __name__ == '__main__': unittest.main()
