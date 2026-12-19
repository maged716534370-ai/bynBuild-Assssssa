"""
نموذج مرجعي (Python/SQLite) لمنطق المزامنة المطبّق في lib/sync.dart.
يستخدم مخطط قاعدة البيانات الحقيقي المستخرج من lib/db.dart، ويختبر نفس SQL للـ triggers ونفس خوارزمية
الدفع/السحب/الدمج على جهازين وDrive وهمي. (لا يستبدل اختبار Flutter الفعلي — راجع docs/TEST_REPORT.md)
"""
import re, json, sqlite3, uuid, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def load_ddl():
    s = open(os.path.join(ROOT, 'lib/db.dart'), encoding='utf-8').read()
    body = s.split('static const _ddl = <String>[')[1].split('];')[0]
    out = []
    for m in re.finditer(r"""^\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"),\s*$""", body, re.M):
        out.append(m.group(1) if m.group(1) is not None else m.group(2))
    return out

# ---- المواصفة: مطابقة لـ SyncSpec في sync.dart ----
SPEC = [
  ('branches', {}),
  ('accounts', {'parent_id': 'accounts'}),
  ('rates', {}),
  ('parties', {}),
  ('products', {}),
  ('warehouses', {'branch_id': 'branches'}),
  ('agents', {'branch_id': 'branches'}),
  ('projects', {'client_id': 'parties'}),
  ('employees', {'branch_id': 'branches'}),
  ('shifts', {'account_id': 'accounts'}),
  ('invoices', {'party_id': 'parties', 'wh_id': 'warehouses', 'entry_id': 'entries', 'branch_id': 'branches', 'project_id': 'projects', 'ref_inv': 'invoices', 'agent_id': 'agents'}),
  ('payments', {'party_id': 'parties', 'account_id': 'accounts', 'entry_id': 'entries', 'shift_id': 'shifts'}),
  ('entries', {'branch_id': 'branches', 'project_id': 'projects', 'reversed_of': 'entries', 'ref_id': '@ref'}),
  ('lines', {'entry_id': 'entries', 'account_id': 'accounts', 'party_id': 'parties'}),
  ('moves', {'product_id': 'products', 'wh_id': 'warehouses', 'ref_id': '@ref'}),
  ('inv_lines', {'invoice_id': 'invoices', 'product_id': 'products'}),
  ('allocs', {'payment_id': 'payments', 'invoice_id': 'invoices'}),
  ('installments', {'party_id': 'parties', 'invoice_id': 'invoices'}),
  ('attendance', {'emp_id': 'employees'}),
  ('advances', {'emp_id': 'employees', 'entry_id': 'entries'}),
  ('payroll', {'emp_id': 'employees', 'entry_id': 'entries'}),
  ('assets', {}),
  ('boms', {'product_id': 'products'}),
  ('bom_items', {'bom_id': 'boms', 'product_id': 'products'}),
  ('prod_orders', {'bom_id': 'boms', 'product_id': 'products', 'wh_id': 'warehouses', 'entry_id': 'entries'}),
  ('recurring', {'acc_id': 'accounts', 'pay_id': 'accounts'}),
  ('entities', {}),
  ('special_prices', {'party_id': 'parties', 'product_id': 'products'}),
  ('audit', {}),
]
SPECD = dict(SPEC)
DERIVED = {'invoices': {'paid'}, 'installments': {'paid', 'status'}}
REFMAP = {'invoice': 'invoices', 'payment': 'payments', 'prod': 'prod_orders'}

SYNC_DDL = [
  'CREATE TABLE IF NOT EXISTS sync_ctl(k TEXT PRIMARY KEY, v TEXT)',
  "INSERT OR IGNORE INTO sync_ctl(k,v) VALUES('applying','0')",
  'CREATE TABLE IF NOT EXISTS sync_dirty(tbl TEXT, gid TEXT, k TEXT, PRIMARY KEY(tbl,gid))',
  'CREATE TABLE IF NOT EXISTS sync_base(tbl TEXT, gid TEXT, j TEXT, PRIMARY KEY(tbl,gid))',
  "CREATE TABLE IF NOT EXISTS sync_outbox(seq INTEGER PRIMARY KEY AUTOINCREMENT, op TEXT, state TEXT DEFAULT 'pending', err TEXT, tries INTEGER DEFAULT 0, at TEXT)",
  'CREATE TABLE IF NOT EXISTS sync_inbox(op_id TEXT PRIMARY KEY, at TEXT, dev TEXT, sq INTEGER)',
  'CREATE TABLE IF NOT EXISTS sync_cursor(dev TEXT PRIMARY KEY, seq INTEGER)',
  'CREATE TABLE IF NOT EXISTS sync_tomb(tbl TEXT, gid TEXT, at TEXT, PRIMARY KEY(tbl,gid))',
  'CREATE TABLE IF NOT EXISTS sync_fkwait(tbl TEXT, gid TEXT, col TEXT, refgid TEXT, PRIMARY KEY(tbl,gid,col))',
  "CREATE TABLE IF NOT EXISTS sync_conflicts(id INTEGER PRIMARY KEY AUTOINCREMENT, tbl TEXT, gid TEXT, field TEXT, local_v TEXT, remote_v TEXT, base_v TEXT, op_id TEXT, dev TEXT, at TEXT, resolved INTEGER DEFAULT 0)",
]

def install(db):
    for s in SYNC_DDL: db.execute(s)
    _idx(db)
    for t, _ in SPEC:
        cols = [r[1] for r in db.execute(f'PRAGMA table_info({t})')]
        if 'gid' not in cols: db.execute(f'ALTER TABLE {t} ADD COLUMN gid TEXT')
        db.execute(f"UPDATE {t} SET gid=lower(hex(randomblob(16))) WHERE gid IS NULL")
        db.execute(f'CREATE UNIQUE INDEX IF NOT EXISTS i_{t}_gid ON {t}(gid)')
        W = "(SELECT v FROM sync_ctl WHERE k='applying')='0'"
        db.execute(f'DROP TRIGGER IF EXISTS sy_{t}_ai'); db.execute(f'DROP TRIGGER IF EXISTS sy_{t}_au'); db.execute(f'DROP TRIGGER IF EXISTS sy_{t}_bd')
        db.execute(f"""CREATE TRIGGER sy_{t}_ai AFTER INSERT ON {t} WHEN {W} BEGIN
          UPDATE {t} SET gid=lower(hex(randomblob(16))) WHERE rowid=NEW.rowid AND gid IS NULL;
          INSERT OR REPLACE INTO sync_dirty(tbl,gid,k) SELECT '{t}', gid, 'u' FROM {t} WHERE rowid=NEW.rowid;
        END""")
        db.execute(f"""CREATE TRIGGER sy_{t}_au AFTER UPDATE ON {t} WHEN {W} AND NEW.gid IS NOT NULL BEGIN
          INSERT OR REPLACE INTO sync_dirty(tbl,gid,k) VALUES('{t}', NEW.gid, 'u');
        END""")
        db.execute(f"""CREATE TRIGGER sy_{t}_bd BEFORE DELETE ON {t} WHEN {W} AND OLD.gid IS NOT NULL BEGIN
          INSERT OR REPLACE INTO sync_dirty(tbl,gid,k) VALUES('{t}', OLD.gid, 'd');
        END""")

def _idx(db):
    db.execute('CREATE INDEX IF NOT EXISTS i_allocs_inv ON allocs(invoice_id)')

def newdb():
    d = sqlite3.connect(':memory:'); d.row_factory = sqlite3.Row
    for s in load_ddl(): d.execute(s)
    return d

class FakeDrive:
    def __init__(self): self.files = {}; self.fail_next = 0
    def put(self, name, data):
        if self.fail_next:
            self.fail_next -= 1; raise IOError('network down')
        self.files[name] = data
    def names(self, prefix): return sorted(n for n in self.files if n.startswith(prefix))

class Dev:
    def __init__(self, name, drive, db=None, company=None):
        self.name = name; self.drive = drive
        self.db = db or newdb()
        self.db.row_factory = sqlite3.Row
        install(self.db)
        self.company = company; self.id = uuid.uuid4().hex[:8]
        self.online = True

    CLOCK = [0]
    def clock(self):
        Dev.CLOCK[0] += 1; return Dev.CLOCK[0]

    # --- helpers
    def cols(self, t): return [r[1] for r in self.db.execute(f'PRAGMA table_info({t})') if r[1] not in ('id', 'gid')]
    def gid_of(self, t, id_):
        if id_ is None: return None
        r = self.db.execute(f'SELECT gid FROM {t} WHERE id=?', (id_,)).fetchone()
        return r[0] if r else None
    def id_of(self, t, gid):
        if gid is None: return None
        r = self.db.execute(f'SELECT id FROM {t} WHERE gid=?', (gid,)).fetchone()
        return r[0] if r else None
    def ref_table(self, t, row, col):
        spec = SPECD[t][col]
        if spec == '@ref': return REFMAP.get(row['ref_type'])
        return spec
    def portable(self, t, row):
        out = {}
        for c in self.cols(t):
            if c in DERIVED.get(t, ()): continue
            v = row[c]
            if c in SPECD[t]:
                rt = self.ref_table(t, row, c)
                if rt and v is not None:
                    g = self.gid_of(rt, v); v = g if g else None
            out[c] = v
        return out
    def base(self, t, g):
        r = self.db.execute('SELECT j FROM sync_base WHERE tbl=? AND gid=?', (t, g)).fetchone()
        return json.loads(r[0]) if r else None
    def set_base(self, t, g, d): self.db.execute('INSERT OR REPLACE INTO sync_base VALUES(?,?,?)', (t, g, json.dumps(d, sort_keys=True)))

    def init_base(self):
        self.db.execute('DELETE FROM sync_base'); self.db.execute('DELETE FROM sync_dirty')
        for t, _ in SPEC:
            for r in self.db.execute(f'SELECT * FROM {t}').fetchall():
                self.set_base(t, r['gid'], self.portable(t, r))
        self.db.commit()

    # --- push
    def collect(self):
        n = 0
        self.db.execute("UPDATE sync_ctl SET v='1' WHERE k='applying'")  # لا نُطلق triggers أثناء بناء السجل
        try:
            for t, g, k in self.db.execute('SELECT tbl,gid,k FROM sync_dirty ORDER BY rowid').fetchall():
                op = None
                if k == 'd':
                    if self.base(t, g) is not None:
                        op = {'t': t, 'g': g, 'k': 'd', 'ob': self.base(t, g)}
                        self.db.execute('DELETE FROM sync_base WHERE tbl=? AND gid=?', (t, g))
                else:
                    r = self.db.execute(f'SELECT * FROM {t} WHERE gid=?', (g,)).fetchone()
                    if r is not None:
                        cur = self.portable(t, r); b = self.base(t, g)
                        patch = cur if b is None else {c: v for c, v in cur.items() if b.get(c) != v}
                        if patch or b is None:
                            op = {'t': t, 'g': g, 'k': 'u', 'v': patch}
                            if b is not None: op['o'] = {c: b.get(c) for c in patch}
                            self.set_base(t, g, cur)
                if op:
                    cur_ = self.db.execute('INSERT INTO sync_outbox(op,at) VALUES(?, ?)', (json.dumps(op), 'now'))
                    op['id'] = f'{self.id}:{cur_.lastrowid}'; op['dv'] = self.id; op['sq'] = cur_.lastrowid; op['ts'] = self.clock()
                    self.db.execute('UPDATE sync_outbox SET op=? WHERE seq=?', (json.dumps(op), cur_.lastrowid)); n += 1
                self.db.execute('DELETE FROM sync_dirty WHERE tbl=? AND gid=?', (t, g))
        finally:
            self.db.execute("UPDATE sync_ctl SET v='0' WHERE k='applying'")
        self.db.commit(); return n

    def push(self):
        self.collect()
        rows = self.db.execute("SELECT seq,op FROM sync_outbox WHERE state='pending' ORDER BY seq LIMIT 500").fetchall()
        if not rows: return 0
        a, b = rows[0][0], rows[-1][0]
        name = f'ops-{self.company}-{self.id}-{a:010d}-{b:010d}'
        try:
            if name not in self.drive.files: self.drive.put(name, json.dumps([json.loads(r[1]) for r in rows]))
        except IOError as e:
            self.db.execute("UPDATE sync_outbox SET tries=tries+1, err=? WHERE state='pending'", (str(e),)); self.db.commit(); raise
        self.db.execute("UPDATE sync_outbox SET state='sent' WHERE seq BETWEEN ? AND ?", (a, b)); self.db.commit()
        return len(rows)

    # --- pull
    def cursor(self, dev):
        r = self.db.execute('SELECT seq FROM sync_cursor WHERE dev=?', (dev,)).fetchone(); return r[0] if r else 0

    def pull(self):
        files = []
        for n in self.drive.names(f'ops-{self.company}-'):
            _, _, dev, a, b = n.split('-')
            if dev == self.id or int(b) <= self.cursor(dev): continue
            files.append((dev, int(a), int(b), n))
        files.sort(key=lambda x: (x[0], x[1]))
        ops = []
        for dev, a, b, n in files:
            ops += [o for o in json.loads(self.drive.files[n]) if o['sq'] > self.cursor(dev)]
        ops.sort(key=lambda o: (o['ts'], o['dv'], o['sq']))
        applied = 0
        self.db.execute("UPDATE sync_ctl SET v='1' WHERE k='applying'")
        try:
            retry = []
            for op in ops:
                if self.db.execute('SELECT 1 FROM sync_inbox WHERE op_id=?', (op['id'],)).fetchone(): continue
                if self.apply(op, defer=True) == 'defer': retry.append(op)
                else: self.mark(op)
                applied += 1
            self.resolve_fk()
            for op in retry:                    # الإعادة بعد تطبيق بقية الدفعة: قد يكون السابق السببي قد وصل
                self.apply(op, defer=False); self.mark(op)
            for dev, a, b, n in files:
                self.db.execute('INSERT OR REPLACE INTO sync_cursor VALUES(?,?)', (dev, max(b, self.cursor(dev))))
            self.resolve_fk()
            self.db.execute("DELETE FROM sync_inbox WHERE sq<=IFNULL((SELECT seq FROM sync_cursor c WHERE c.dev=sync_inbox.dev),0)")
            self.integrity()
        finally:
            self.db.execute("UPDATE sync_ctl SET v='0' WHERE k='applying'")
        self.db.commit(); return applied

    def mark(self, op):
        self.db.execute('INSERT OR IGNORE INTO sync_inbox(op_id,at,dev,sq) VALUES(?,?,?,?)', (op['id'], 'now', op['dv'], op['sq']))

    def conflict(self, t, g, f, lv, rv, bv, op):
        self.db.execute('INSERT INTO sync_conflicts(tbl,gid,field,local_v,remote_v,base_v,op_id,dev,at) VALUES(?,?,?,?,?,?,?,?,?)',
                        (t, g, f, json.dumps(lv), json.dumps(rv), json.dumps(bv), op['id'], op['dv'], 'now'))

    def apply(self, op, defer):
        t, g = op['t'], op['g']; force = op.get('f')
        if op['k'] == 'd':
            r = self.db.execute(f'SELECT * FROM {t} WHERE gid=?', (g,)).fetchone()
            if r is not None:
                if not force and self.portable(t, r) != op.get('ob', self.portable(t, r)):
                    if defer: return 'defer'
                    self.conflict(t, g, '*deleted*', 'edited-locally', 'deleted', None, op); return
                self.db.execute(f'DELETE FROM {t} WHERE gid=?', (g,))
            self.db.execute('DELETE FROM sync_base WHERE tbl=? AND gid=?', (t, g))
            self.db.execute('DELETE FROM sync_dirty WHERE tbl=? AND gid=?', (t, g))
            self.db.execute('INSERT OR REPLACE INTO sync_tomb VALUES(?,?,?)', (t, g, 'now'))
            self.db.execute("UPDATE sync_conflicts SET resolved=1 WHERE tbl=? AND gid=? AND resolved=0", (t, g)); return
        if force: self.db.execute('DELETE FROM sync_tomb WHERE tbl=? AND gid=?', (t, g))
        elif self.db.execute('SELECT 1 FROM sync_tomb WHERE tbl=? AND gid=?', (t, g)).fetchone(): return
        patch = op['v']; fks = SPECD[t]; olds = op.get('o')
        r = self.db.execute(f'SELECT * FROM {t} WHERE gid=?', (g,)).fetchone()
        if r is None:
            scal = {c: v for c, v in patch.items() if c not in fks}
            cols = ['gid'] + list(scal); vals = [g] + list(scal.values())
            self.db.execute(f"INSERT INTO {t}({','.join(cols)}) VALUES({','.join('?'*len(cols))})", vals)
            for c, v in patch.items():
                if c in fks and v is not None: self.db.execute('INSERT OR REPLACE INTO sync_fkwait VALUES(?,?,?,?)', (t, g, c, v))
            b = dict(patch)
            self.set_base(t, g, b); return
        lp = self.portable(t, r); b = self.base(t, g) or {}; nb = dict(b); sets = {}; pending = False
        for c, rv in patch.items():
            lv = lp.get(c)
            ov = olds.get(c) if olds is not None else None
            if lv == rv: nb[c] = rv; continue
            if force or lv == ov:
                nb[c] = rv
                if c in fks: self.db.execute('INSERT OR REPLACE INTO sync_fkwait VALUES(?,?,?,?)', (t, g, c, rv))
                else: sets[c] = rv
                if force: self.db.execute("UPDATE sync_conflicts SET resolved=1 WHERE tbl=? AND gid=? AND field=? AND resolved=0", (t, g, c))
            else:
                if defer: pending = True; continue
                self.conflict(t, g, c, lv, rv, ov, op)
        if pending: return 'defer'
        if sets: self.db.execute(f"UPDATE {t} SET {','.join(c+'=?' for c in sets)} WHERE gid=?", list(sets.values()) + [g])
        self.set_base(t, g, nb)

    def resolve_fk(self):
        for t, g, c, rg in self.db.execute('SELECT * FROM sync_fkwait').fetchall():
            row = self.db.execute(f'SELECT * FROM {t} WHERE gid=?', (g,)).fetchone()
            if row is None: self.db.execute('DELETE FROM sync_fkwait WHERE tbl=? AND gid=? AND col=?', (t, g, c)); continue
            if rg is None:
                self.db.execute(f'UPDATE {t} SET {c}=NULL WHERE gid=?', (g,)); self.db.execute('DELETE FROM sync_fkwait WHERE tbl=? AND gid=? AND col=?', (t, g, c)); continue
            rt = self.ref_table(t, row, c)
            if rt is None: self.db.execute('DELETE FROM sync_fkwait WHERE tbl=? AND gid=? AND col=?', (t, g, c)); continue
            lid = self.id_of(rt, rg)
            if lid is not None:
                self.db.execute(f'UPDATE {t} SET {c}=? WHERE gid=?', (lid, g))
                self.db.execute('DELETE FROM sync_fkwait WHERE tbl=? AND gid=? AND col=?', (t, g, c))
        # '*' => أعد حساب كل الفواتير ذات التخصيصات
        self.db.execute('UPDATE invoices SET paid=IFNULL((SELECT SUM(amount) FROM allocs WHERE invoice_id=invoices.id),0) WHERE paid>0 OR id IN (SELECT invoice_id FROM allocs)')

    def integrity(self):
        for (eid, g, d, c) in self.db.execute('SELECT e.id,e.gid,SUM(l.debit),SUM(l.credit) FROM entries e JOIN lines l ON l.entry_id=e.id GROUP BY e.id HAVING ABS(SUM(l.debit)-SUM(l.credit))>0.01').fetchall():
            if not self.db.execute("SELECT 1 FROM sync_conflicts WHERE tbl='entries' AND gid=? AND field='!unbalanced' AND resolved=0", (g,)).fetchone():
                self.db.execute("INSERT INTO sync_conflicts(tbl,gid,field,local_v,remote_v,at) VALUES('entries',?,'!unbalanced',?,?,'now')", (g, str(d), str(c)))
        for (rev, n) in self.db.execute('SELECT reversed_of, COUNT(*) FROM entries WHERE reversed_of IS NOT NULL GROUP BY reversed_of HAVING COUNT(*)>1').fetchall():
            g = self.gid_of('entries', rev)
            if not self.db.execute("SELECT 1 FROM sync_conflicts WHERE tbl='entries' AND gid=? AND field='!double_reversal' AND resolved=0", (g,)).fetchone():
                self.db.execute("INSERT INTO sync_conflicts(tbl,gid,field,local_v,at) VALUES('entries',?,'!double_reversal',?,'now')", (g, str(n)))

    def _emit(self, op):
        cur_ = self.db.execute('INSERT INTO sync_outbox(op,at) VALUES(?, ?)', ('{}', 'now'))
        op.update({'id': f'{self.id}:{cur_.lastrowid}', 'dv': self.id, 'sq': cur_.lastrowid, 'ts': self.clock(), 'f': 1})
        self.db.execute('UPDATE sync_outbox SET op=? WHERE seq=?', (json.dumps(op), cur_.lastrowid))

    def resolve(self, cid, choice):
        """choice: 'mine' | 'theirs' (حقل) ، أو 'keep' | 'delete' لتعارض الحذف"""
        c = self.db.execute('SELECT * FROM sync_conflicts WHERE id=?', (cid,)).fetchone(); t, g, f = c['tbl'], c['gid'], c['field']
        self.db.execute("UPDATE sync_ctl SET v='1' WHERE k='applying'")
        try:
            if f == '*deleted*':
                if choice == 'keep':
                    r = self.db.execute(f'SELECT * FROM {t} WHERE gid=?', (g,)).fetchone(); cur = self.portable(t, r)
                    self.db.execute('DELETE FROM sync_tomb WHERE tbl=? AND gid=?', (t, g))
                    self.set_base(t, g, cur); self._emit({'t': t, 'g': g, 'k': 'u', 'v': cur})
                else:
                    self.db.execute(f'DELETE FROM {t} WHERE gid=?', (g,)); self.db.execute('DELETE FROM sync_base WHERE tbl=? AND gid=?', (t, g))
                    self.db.execute('INSERT OR REPLACE INTO sync_tomb VALUES(?,?,?)', (t, g, 'now')); self._emit({'t': t, 'g': g, 'k': 'd'})
            else:
                val = json.loads(c['local_v'] if choice == 'mine' else c['remote_v'])
                if choice == 'theirs': self.db.execute(f'UPDATE {t} SET {f}=? WHERE gid=?', (val, g))
                b = self.base(t, g) or {}; b[f] = val; self.set_base(t, g, b)
                self._emit({'t': t, 'g': g, 'k': 'u', 'v': {f: val}})
            self.db.execute('UPDATE sync_conflicts SET resolved=1 WHERE id=?', (cid,))
        finally:
            self.db.execute("UPDATE sync_ctl SET v='0' WHERE k='applying'")
        self.db.commit()

    def sync(self):
        self.push(); self.pull(); self.push()
