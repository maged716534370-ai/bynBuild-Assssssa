// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// مخطط المزامنة: معرف عالمي gid لكل سجل + triggers تسجّل التغييرات محليًا (دون تعديل أي كود محاسبي).
// المنطق مطابق للنموذج المختبَر في test_sync/sync_model.py
import 'package:sqflite/sqflite.dart';

/// مرجع عمود: اسم الجدول المرجعي، أو '@ref' للمرجع متعدد الأنواع (ref_type + ref_id).
class SyncSpec {
  static const tables = <String, Map<String, String>>{
    'branches': {},
    'accounts': {'parent_id': 'accounts'},
    'rates': {},
    'parties': {},
    'products': {},
    'warehouses': {'branch_id': 'branches'},
    'agents': {'branch_id': 'branches'},
    'projects': {'client_id': 'parties'},
    'employees': {'branch_id': 'branches'},
    'shifts': {'account_id': 'accounts'},
    'invoices': {'party_id': 'parties', 'wh_id': 'warehouses', 'entry_id': 'entries', 'branch_id': 'branches', 'project_id': 'projects', 'ref_inv': 'invoices', 'agent_id': 'agents'},
    'payments': {'party_id': 'parties', 'account_id': 'accounts', 'entry_id': 'entries', 'shift_id': 'shifts'},
    'entries': {'branch_id': 'branches', 'project_id': 'projects', 'reversed_of': 'entries', 'ref_id': '@ref'},
    'lines': {'entry_id': 'entries', 'account_id': 'accounts', 'party_id': 'parties'},
    'moves': {'product_id': 'products', 'wh_id': 'warehouses', 'ref_id': '@ref'},
    'inv_lines': {'invoice_id': 'invoices', 'product_id': 'products'},
    'allocs': {'payment_id': 'payments', 'invoice_id': 'invoices'},
    'installments': {'party_id': 'parties', 'invoice_id': 'invoices'},
    'attendance': {'emp_id': 'employees'},
    'advances': {'emp_id': 'employees', 'entry_id': 'entries'},
    'payroll': {'emp_id': 'employees', 'entry_id': 'entries'},
    'assets': {},
    'boms': {'product_id': 'products'},
    'bom_items': {'bom_id': 'boms', 'product_id': 'products'},
    'prod_orders': {'bom_id': 'boms', 'product_id': 'products', 'wh_id': 'warehouses', 'entry_id': 'entries'},
    'recurring': {'acc_id': 'accounts', 'pay_id': 'accounts'},
    'entities': {},
    'special_prices': {'party_id': 'parties', 'product_id': 'products'},
    'audit': {},
  };

  /// أعمدة مشتقة تُعاد من البيانات الأصلية ولا تُزامَن (حتى لا يفوز "آخر تعديل" في المبالغ المدفوعة)
  static const derived = <String, Set<String>>{
    'invoices': {'paid'},
    'installments': {'paid', 'status'},
  };

  /// ref_type -> الجدول الذي يشير إليه ref_id
  static const refMap = <String, String>{'invoice': 'invoices', 'payment': 'payments', 'prod': 'prod_orders'};

  static const _ddl = <String>[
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
    'CREATE INDEX IF NOT EXISTS i_allocs_inv ON allocs(invoice_id)',
  ];

  /// يُنفَّذ عند إنشاء القاعدة وعند الترحيل إلى الإصدار 5. آمن عند التكرار ولا يمس بيانات المستخدم.
  static Future<void> install(DatabaseExecutor d) async {
    for (final s in _ddl) {
      await d.execute(s);
    }
    const w = "(SELECT v FROM sync_ctl WHERE k='applying')='0'";
    for (final t in tables.keys) {
      final cols = [for (final r in await d.rawQuery('PRAGMA table_info($t)')) '${r['name']}'];
      if (!cols.contains('gid')) await d.execute('ALTER TABLE $t ADD COLUMN gid TEXT');
      await d.execute("UPDATE $t SET gid=lower(hex(randomblob(16))) WHERE gid IS NULL");
      await d.execute('CREATE UNIQUE INDEX IF NOT EXISTS i_${t}_gid ON $t(gid)');
      for (final s in ['ai', 'au', 'bd']) {
        await d.execute('DROP TRIGGER IF EXISTS sy_${t}_$s');
      }
      await d.execute('''CREATE TRIGGER sy_${t}_ai AFTER INSERT ON $t WHEN $w BEGIN
        UPDATE $t SET gid=lower(hex(randomblob(16))) WHERE rowid=NEW.rowid AND gid IS NULL;
        INSERT OR REPLACE INTO sync_dirty(tbl,gid,k) SELECT '$t', gid, 'u' FROM $t WHERE rowid=NEW.rowid;
      END''');
      await d.execute('''CREATE TRIGGER sy_${t}_au AFTER UPDATE ON $t WHEN $w AND NEW.gid IS NOT NULL BEGIN
        INSERT OR REPLACE INTO sync_dirty(tbl,gid,k) VALUES('$t', NEW.gid, 'u');
      END''');
      await d.execute('''CREATE TRIGGER sy_${t}_bd BEFORE DELETE ON $t WHEN $w AND OLD.gid IS NOT NULL BEGIN
        INSERT OR REPLACE INTO sync_dirty(tbl,gid,k) VALUES('$t', OLD.gid, 'd');
      END''');
    }
  }
}
