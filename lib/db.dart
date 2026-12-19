// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'sync_schema.dart';

typedef Rw = Map<String, Object?>;

String lang = 'ar';

/// نص ثنائي اللغة: "عربي|English"
String t(String s) {
  final i = s.indexOf('|');
  if (i < 0) return s;
  return lang == 'ar' ? s.substring(0, i) : s.substring(i + 1);
}

String today() => DateFormat('yyyy-MM-dd', 'en').format(DateTime.now());
String nowStr() => DateFormat('yyyy-MM-dd HH:mm:ss', 'en').format(DateTime.now());
double nz(Object? v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
double r4(double v) => (v * 10000).round() / 10000;
String hashPin(String pin) => pin.isEmpty ? '' : sha256.convert(utf8.encode('asm|$pin')).toString();

String fmt(num v, [int? d]) {
  d ??= Cfg.num('decimals', 2).toInt();
  return NumberFormat('#,##0${d > 0 ? '.${'0' * d}' : ''}', 'en').format(v);
}

double dn(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  var o = '';
  for (final ch in s.split('')) {
    final i = ar.indexOf(ch);
    o += i >= 0 ? '$i' : ch;
  }
  return double.tryParse(o.replaceAll(',', '').replaceAll('٫', '.').trim()) ?? 0;
}

class Session {
  static Rw? user;
  static String get name => (user?['name'] as String?) ?? 'system';
  static String get role => (user?['role'] as String?) ?? 'owner';
}

bool can(String perm) {
  final r = Session.role;
  if (r == 'owner' || perm == 'any') return true;
  const m = {
    'manager': ['trade', 'pos', 'inventory', 'finance', 'biz', 'reports', 'ai', 'comm'],
    'accountant': ['trade', 'inventory', 'finance', 'reports', 'ai', 'comm'],
    'sales': ['trade', 'pos', 'reports', 'ai', 'comm'],
    'cashier': ['pos'],
    'warehouse': ['inventory'],
  };
  return (m[r] ?? const <String>[]).contains(perm);
}

class Cfg {
  static final Map<String, String> _m = {};
  static String get(String k, [String d = '']) => _m[k] ?? d;
  static double num(String k, [double d = 0]) => double.tryParse(_m[k] ?? '') ?? d;
  static bool on(String k, [bool d = false]) => (_m[k] ?? (d ? '1' : '0')) == '1';
  static Future<void> load() async {
    _m.clear();
    for (final r in await DB.db.query('settings')) {
      _m[r['k'] as String] = (r['v'] as String?) ?? '';
    }
  }

  static Future<void> set(String k, String v) async {
    _m[k] = v;
    await DB.db.insert('settings', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

class Cur {
  static String get base => Cfg.get('base', 'YER');
  static Future<double> rate(DatabaseExecutor x, String code) async {
    if (code.isEmpty || code == base) return 1;
    final r = await x.query('rates', where: 'code=?', whereArgs: [code], orderBy: 'id DESC', limit: 1);
    if (r.isEmpty || nz(r.first['rate']) <= 0) {
      throw Exception(t('أدخل سعر صرف $code أولًا من شاشة العملات|Set the exchange rate for $code first (Currencies)'));
    }
    return nz(r.first['rate']);
  }
}

class DB {
  static late Database db;
  static late String path;

  static const _ddl = <String>[
    'CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)',
    'CREATE TABLE seq(k TEXT PRIMARY KEY, n INTEGER)',
    'CREATE TABLE users(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, pin TEXT, role TEXT, active INTEGER DEFAULT 1)',
    'CREATE TABLE branches(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, address TEXT, active INTEGER DEFAULT 1)',
    'CREATE TABLE currencies(code TEXT PRIMARY KEY, name TEXT, symbol TEXT, active INTEGER DEFAULT 1)',
    'CREATE TABLE rates(id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT, rate REAL, buy REAL, sell REAL, date TEXT)',
    "CREATE TABLE accounts(id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT UNIQUE, name TEXT, type TEXT, parent_id INTEGER, kind TEXT DEFAULT '', cur TEXT DEFAULT '', budget REAL DEFAULT 0, active INTEGER DEFAULT 1, sys INTEGER DEFAULT 0)",
    "CREATE TABLE entries(id INTEGER PRIMARY KEY AUTOINCREMENT, no TEXT, date TEXT, type TEXT, ref_type TEXT, ref_id INTEGER, memo TEXT, branch_id INTEGER, project_id INTEGER, status TEXT DEFAULT 'posted', reversed_of INTEGER, user TEXT, created_at TEXT)",
    'CREATE TABLE lines(id INTEGER PRIMARY KEY AUTOINCREMENT, entry_id INTEGER, account_id INTEGER, debit REAL DEFAULT 0, credit REAL DEFAULT 0, cur TEXT, fx REAL DEFAULT 0, party_id INTEGER, note TEXT)',
    "CREATE TABLE parties(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, type TEXT, phone TEXT, email TEXT, address TEXT, category TEXT, credit_limit REAL DEFAULT 0, terms_days INTEGER DEFAULT 0, tier TEXT DEFAULT 'retail', disc REAL DEFAULT 0, rating INTEGER DEFAULT 0, notes TEXT, deleted INTEGER DEFAULT 0, created_at TEXT, points_used REAL DEFAULT 0)",
    "CREATE TABLE products(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, sku TEXT, barcode TEXT, category TEXT, unit TEXT, unit2 TEXT, factor2 REAL DEFAULT 1, cost REAL DEFAULT 0, price REAL DEFAULT 0, price2 REAL DEFAULT 0, min_qty REAL DEFAULT 0, reorder REAL DEFAULT 0, tax_free INTEGER DEFAULT 0, kind TEXT DEFAULT 'stock', notes TEXT, deleted INTEGER DEFAULT 0, created_at TEXT)",
    'CREATE TABLE warehouses(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, branch_id INTEGER, active INTEGER DEFAULT 1)',
    'CREATE TABLE moves(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, product_id INTEGER, wh_id INTEGER, qty REAL, cost REAL, type TEXT, ref_type TEXT, ref_id INTEGER, note TEXT)',
    'CREATE TABLE invoices(id INTEGER PRIMARY KEY AUTOINCREMENT, no TEXT, type TEXT, date TEXT, due TEXT, party_id INTEGER, wh_id INTEGER, cur TEXT, rate REAL, subtotal REAL, discount REAL, tax_pct REAL, tax REAL, shipping REAL, total REAL, paid REAL DEFAULT 0, status TEXT, note TEXT, entry_id INTEGER, branch_id INTEGER, project_id INTEGER, coupon TEXT, ref_inv INTEGER, user TEXT, created_at TEXT, agent_id INTEGER)',
    'CREATE TABLE inv_lines(id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_id INTEGER, product_id INTEGER, name TEXT, qty REAL, unit_idx INTEGER DEFAULT 1, factor REAL DEFAULT 1, price REAL, disc REAL DEFAULT 0, cost REAL DEFAULT 0, total REAL)',
    "CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT, no TEXT, date TEXT, kind TEXT, party_id INTEGER, account_id INTEGER, cur TEXT, rate REAL, amount REAL, method TEXT, note TEXT, entry_id INTEGER, status TEXT DEFAULT 'posted', user TEXT, shift_id INTEGER, created_at TEXT)",
    'CREATE TABLE allocs(id INTEGER PRIMARY KEY AUTOINCREMENT, payment_id INTEGER, invoice_id INTEGER, amount REAL)',
    "CREATE TABLE installments(id INTEGER PRIMARY KEY AUTOINCREMENT, party_id INTEGER, invoice_id INTEGER, cur TEXT, due TEXT, amount REAL, paid REAL DEFAULT 0, note TEXT, status TEXT DEFAULT 'open')",
    'CREATE TABLE employees(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, job TEXT, dept TEXT, branch_id INTEGER, phone TEXT, hire_date TEXT, salary REAL DEFAULT 0, allowance REAL DEFAULT 0, active INTEGER DEFAULT 1, notes TEXT)',
    'CREATE TABLE attendance(id INTEGER PRIMARY KEY AUTOINCREMENT, emp_id INTEGER, date TEXT, status TEXT, minutes INTEGER DEFAULT 0)',
    'CREATE TABLE advances(id INTEGER PRIMARY KEY AUTOINCREMENT, emp_id INTEGER, date TEXT, amount REAL, settled REAL DEFAULT 0, entry_id INTEGER, note TEXT)',
    "CREATE TABLE payroll(id INTEGER PRIMARY KEY AUTOINCREMENT, month TEXT, emp_id INTEGER, base REAL, allow REAL, bonus REAL DEFAULT 0, overtime REAL DEFAULT 0, deduct REAL DEFAULT 0, advance REAL DEFAULT 0, net REAL, status TEXT DEFAULT 'draft', entry_id INTEGER)",
    "CREATE TABLE assets(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, code TEXT, category TEXT, buy_date TEXT, cost REAL, life_months INTEGER, salvage REAL DEFAULT 0, method TEXT DEFAULT 'sl', location TEXT, custodian TEXT, warranty TEXT, status TEXT DEFAULT 'active', acc_dep REAL DEFAULT 0, last_dep TEXT, notes TEXT)",
    "CREATE TABLE projects(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, client_id INTEGER, budget REAL DEFAULT 0, start_d TEXT, end_d TEXT, status TEXT DEFAULT 'active', progress INTEGER DEFAULT 0, notes TEXT)",
    'CREATE TABLE boms(id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER, qty REAL DEFAULT 1, notes TEXT)',
    'CREATE TABLE bom_items(id INTEGER PRIMARY KEY AUTOINCREMENT, bom_id INTEGER, product_id INTEGER, qty REAL)',
    'CREATE TABLE prod_orders(id INTEGER PRIMARY KEY AUTOINCREMENT, no TEXT, date TEXT, bom_id INTEGER, product_id INTEGER, qty REAL, wh_id INTEGER, labor REAL DEFAULT 0, overhead REAL DEFAULT 0, scrap REAL DEFAULT 0, unit_cost REAL DEFAULT 0, status TEXT, entry_id INTEGER)',
    "CREATE TABLE shifts(id INTEGER PRIMARY KEY AUTOINCREMENT, user TEXT, account_id INTEGER, opened_at TEXT, opening REAL DEFAULT 0, closed_at TEXT, counted REAL, expected REAL, diff REAL, status TEXT DEFAULT 'open')",
    'CREATE TABLE recurring(id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT, acc_id INTEGER, pay_id INTEGER, amount REAL, day INTEGER, memo TEXT, last_run TEXT, active INTEGER DEFAULT 1)',
    "CREATE TABLE entities(id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT, data TEXT, status TEXT DEFAULT '', created_at TEXT, deleted INTEGER DEFAULT 0)",
    'CREATE TABLE agents(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, commission REAL DEFAULT 0, branch_id INTEGER, active INTEGER DEFAULT 1, notes TEXT)',
    'CREATE TABLE recon(line_id INTEGER PRIMARY KEY, at TEXT, user TEXT)',
    'CREATE TABLE special_prices(id INTEGER PRIMARY KEY AUTOINCREMENT, party_id INTEGER, product_id INTEGER, price REAL, UNIQUE(party_id, product_id))',
    'CREATE TABLE wa_conv(phone TEXT PRIMARY KEY, party_id INTEGER, name TEXT, source TEXT, pinned INTEGER DEFAULT 0, archived INTEGER DEFAULT 0, unread INTEGER DEFAULT 0, note TEXT, label TEXT, last_at TEXT, last_text TEXT, created INTEGER DEFAULT 0)',
    'CREATE TABLE wa_msgs(id INTEGER PRIMARY KEY AUTOINCREMENT, phone TEXT, party_id INTEGER, direction TEXT, source TEXT, kind TEXT, body TEXT, filename TEXT, media_id TEXT, status TEXT, error TEXT, wa_id TEXT UNIQUE, ref TEXT UNIQUE, rev INTEGER DEFAULT 0, at TEXT, user TEXT)',
    'CREATE TABLE wa_templates(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, category TEXT, lang TEXT, body TEXT, builtin INTEGER DEFAULT 0)',
    'CREATE TABLE wa_campaigns(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, kind TEXT, body TEXT, audience TEXT, status TEXT, created_at TEXT, user TEXT)',
    'CREATE TABLE wa_rcpt(id INTEGER PRIMARY KEY AUTOINCREMENT, campaign_id INTEGER, party_id INTEGER, phone TEXT, status TEXT, error TEXT, UNIQUE(campaign_id, phone))',
    'CREATE TABLE wa_optin(party_id INTEGER PRIMARY KEY, marketing INTEGER DEFAULT 0, at TEXT, source TEXT)',
    'CREATE TABLE wa_links(id INTEGER PRIMARY KEY AUTOINCREMENT, phone TEXT, invoice_id INTEGER, at TEXT, user TEXT, UNIQUE(phone, invoice_id))',
    'CREATE INDEX i_wamsgs_phone ON wa_msgs(phone, id)',
    'CREATE TABLE audit(id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT, user TEXT, action TEXT, ref TEXT, detail TEXT)',
    'CREATE TABLE msgs(id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT, party_id INTEGER, phone TEXT, kind TEXT, body TEXT, status TEXT)',
    'CREATE INDEX i_lines_acc ON lines(account_id)',
    'CREATE INDEX i_lines_party ON lines(party_id)',
    'CREATE INDEX i_lines_entry ON lines(entry_id)',
    'CREATE INDEX i_moves_prod ON moves(product_id)',
    'CREATE INDEX i_inv_party ON invoices(party_id)',
    'CREATE INDEX i_invl_inv ON inv_lines(invoice_id)',
    'CREATE INDEX i_entries_date ON entries(date)',
  ];

  static Future<void> open() async {
    path = p.join(await getDatabasesPath(), 'asm.db');
    db = await openDatabase(path, version: 5, onCreate: (d, v) async {
      for (final s in _ddl) {
        await d.execute(s);
      }
      await SyncSpec.install(d);
    }, onUpgrade: (d, o, n) async {
      if (o < 2) {
        await d.execute('ALTER TABLE invoices ADD COLUMN agent_id INTEGER');
        await d.execute('ALTER TABLE parties ADD COLUMN points_used REAL DEFAULT 0');
        await d.execute('CREATE TABLE IF NOT EXISTS agents(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, commission REAL DEFAULT 0, branch_id INTEGER, active INTEGER DEFAULT 1, notes TEXT)');
      }
      if (o < 4) {
        await d.execute('CREATE TABLE IF NOT EXISTS wa_conv(phone TEXT PRIMARY KEY, party_id INTEGER, name TEXT, source TEXT, pinned INTEGER DEFAULT 0, archived INTEGER DEFAULT 0, unread INTEGER DEFAULT 0, note TEXT, label TEXT, last_at TEXT, last_text TEXT, created INTEGER DEFAULT 0)');
        await d.execute('CREATE TABLE IF NOT EXISTS wa_msgs(id INTEGER PRIMARY KEY AUTOINCREMENT, phone TEXT, party_id INTEGER, direction TEXT, source TEXT, kind TEXT, body TEXT, filename TEXT, media_id TEXT, status TEXT, error TEXT, wa_id TEXT UNIQUE, ref TEXT UNIQUE, rev INTEGER DEFAULT 0, at TEXT, user TEXT)');
        await d.execute('CREATE TABLE IF NOT EXISTS wa_templates(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, category TEXT, lang TEXT, body TEXT, builtin INTEGER DEFAULT 0)');
        await d.execute('CREATE TABLE IF NOT EXISTS wa_campaigns(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, kind TEXT, body TEXT, audience TEXT, status TEXT, created_at TEXT, user TEXT)');
        await d.execute('CREATE TABLE IF NOT EXISTS wa_rcpt(id INTEGER PRIMARY KEY AUTOINCREMENT, campaign_id INTEGER, party_id INTEGER, phone TEXT, status TEXT, error TEXT, UNIQUE(campaign_id, phone))');
        await d.execute('CREATE TABLE IF NOT EXISTS wa_optin(party_id INTEGER PRIMARY KEY, marketing INTEGER DEFAULT 0, at TEXT, source TEXT)');
        await d.execute('CREATE TABLE IF NOT EXISTS wa_links(id INTEGER PRIMARY KEY AUTOINCREMENT, phone TEXT, invoice_id INTEGER, at TEXT, user TEXT, UNIQUE(phone, invoice_id))');
        await d.execute('CREATE INDEX IF NOT EXISTS i_wamsgs_phone ON wa_msgs(phone, id)');
      }
      if (o < 3) {
        await d.execute('CREATE TABLE IF NOT EXISTS recon(line_id INTEGER PRIMARY KEY, at TEXT, user TEXT)');
        await d.execute('CREATE TABLE IF NOT EXISTS special_prices(id INTEGER PRIMARY KEY AUTOINCREMENT, party_id INTEGER, product_id INTEGER, price REAL, UNIQUE(party_id, product_id))');
      }
      if (o < 5) {
        // الإصدار 5: معرفات المزامنة gid + triggers تتبع التغييرات (لا يغيّر أي بيانات قائمة)
        await SyncSpec.install(d);
      }
    });
  }

  static Future<void> close() async => db.close();

  static Future<String> nextNo(DatabaseExecutor x, String key, String prefix) async {
    final r = await x.query('seq', where: 'k=?', whereArgs: [key]);
    int n = 1;
    if (r.isEmpty) {
      await x.insert('seq', {'k': key, 'n': 1});
    } else {
      n = (r.first['n'] as int) + 1;
      await x.update('seq', {'n': n}, where: 'k=?', whereArgs: [key]);
    }
    final yy = DateTime.now().year % 100;
    // مع المزامنة: رمز الجهاز يمنع تكرار أرقام الفواتير والسندات والقيود بين الأجهزة
    final dv = Cfg.get('sync_dev');
    final dc = (Cfg.on('sync_on') && dv.length >= 3) ? '${dv.substring(0, 3).toUpperCase()}-' : '';
    return '$prefix$yy-$dc${n.toString().padLeft(5, '0')}';
  }

  static Future<void> audit(DatabaseExecutor x, String action, String ref, String detail) async {
    await x.insert('audit', {'at': nowStr(), 'user': Session.name, 'action': action, 'ref': ref, 'detail': detail});
  }

  static const _coa = <List<String>>[
    ['1000', 'الأصول|Assets', 'asset', '', ''],
    ['1110', 'الصندوق الرئيسي|Main cash', 'asset', '1000', 'cash'],
    ['1210', 'البنك الرئيسي|Main bank', 'asset', '1000', 'bank'],
    ['1300', 'العملاء (حسابات مدينة)|Receivables', 'asset', '1000', ''],
    ['1400', 'المخزون|Inventory', 'asset', '1000', ''],
    ['1500', 'الأصول الثابتة|Fixed assets', 'asset', '1000', ''],
    ['1590', 'مجمع الإهلاك|Accumulated depreciation', 'asset', '1000', ''],
    ['1600', 'ضريبة مدخلات|VAT input', 'asset', '1000', ''],
    ['1700', 'سلف الموظفين|Employee advances', 'asset', '1000', ''],
    ['2000', 'الخصوم|Liabilities', 'liability', '', ''],
    ['2100', 'الموردون (حسابات دائنة)|Payables', 'liability', '2000', ''],
    ['2200', 'ضريبة مخرجات|VAT output', 'liability', '2000', ''],
    ['3000', 'حقوق الملكية|Equity', 'equity', '', ''],
    ['3100', 'رأس المال|Capital', 'equity', '3000', ''],
    ['3200', 'الأرباح المحتجزة|Retained earnings', 'equity', '3000', ''],
    ['3900', 'أرصدة افتتاحية|Opening balances', 'equity', '3000', ''],
    ['4000', 'الإيرادات|Revenue', 'revenue', '', ''],
    ['4100', 'المبيعات|Sales', 'revenue', '4000', ''],
    ['4200', 'مردودات المبيعات|Sales returns', 'revenue', '4000', ''],
    ['4300', 'إيرادات أخرى|Other revenue', 'revenue', '4000', ''],
    ['4400', 'أرباح فروقات العملة|FX gain', 'revenue', '4000', ''],
    ['5000', 'المصروفات|Expenses', 'expense', '', ''],
    ['5100', 'تكلفة البضاعة المباعة|Cost of goods sold', 'expense', '5000', ''],
    ['5200', 'الرواتب والأجور|Salaries', 'expense', '5000', ''],
    ['5300', 'الإيجار|Rent', 'expense', '5000', ''],
    ['5400', 'كهرباء وماء واتصالات|Utilities', 'expense', '5000', ''],
    ['5500', 'نقل ووقود|Transport & fuel', 'expense', '5000', ''],
    ['5600', 'التسويق والإعلان|Marketing', 'expense', '5000', ''],
    ['5700', 'الصيانة|Maintenance', 'expense', '5000', ''],
    ['5800', 'مصروف الإهلاك|Depreciation expense', 'expense', '5000', ''],
    ['5900', 'مصروفات عامة|General expenses', 'expense', '5000', ''],
    ['5950', 'خسائر فروقات العملة|FX loss', 'expense', '5000', ''],
    ['5970', 'فروقات المخزون|Inventory differences', 'expense', '5000', ''],
    ['5990', 'زيادة/عجز الصندوق|Cash over/short', 'expense', '5000', ''],
  ];

  static const _curs = <List<String>>[
    ['YER', 'ريال يمني|Yemeni Rial', 'ر.ي'],
    ['USD', 'دولار أمريكي|US Dollar', '\$'],
    ['SAR', 'ريال سعودي|Saudi Riyal', 'ر.س'],
    ['EUR', 'يورو|Euro', '€'],
    ['GBP', 'جنيه إسترليني|Pound Sterling', '£'],
    ['AED', 'درهم إماراتي|UAE Dirham', 'د.إ'],
    ['KWD', 'دينار كويتي|Kuwaiti Dinar', 'د.ك'],
    ['JOD', 'دينار أردني|Jordanian Dinar', 'د.أ'],
    ['EGP', 'جنيه مصري|Egyptian Pound', 'ج.م'],
    ['SYP', 'ليرة سورية|Syrian Pound', 'ل.س'],
  ];

  static Future<void> seed({required String base, required String company, required String owner, required String pin, required String language}) async {
    lang = language;
    await db.transaction((x) async {
      final ids = <String, int>{};
      for (final a in _coa) {
        final id = await x.insert('accounts', {
          'code': a[0],
          'name': t(a[1]),
          'type': a[2],
          'parent_id': a[3].isEmpty ? null : ids[a[3]],
          'kind': a[4],
          'cur': (a[4] == 'cash' || a[4] == 'bank') ? base : '',
          'sys': 1,
        });
        ids[a[0]] = id;
      }
      for (final c in _curs) {
        await x.insert('currencies', {'code': c[0], 'name': t(c[1]), 'symbol': c[2]});
      }
      await x.insert('rates', {'code': base, 'rate': 1, 'buy': 1, 'sell': 1, 'date': today()});
      await x.insert('branches', {'name': t('الفرع الرئيسي|Main branch')});
      await x.insert('warehouses', {'name': t('المستودع الرئيسي|Main warehouse'), 'branch_id': 1});
      await x.insert('parties', {'name': t('عميل نقدي|Cash customer'), 'type': 'customer', 'created_at': nowStr()});
      await x.insert('users', {'name': owner, 'pin': hashPin(pin), 'role': 'owner'});
      final cfg = {
        'setup': '1',
        'base': base,
        'company': company,
        'lang': language,
        'decimals': '2',
        'tax_pct': '0',
        'branch': '1',
        'neg_stock': '0',
        'lock_secs': '30',
        'autolock': '1',
        'auto_backup': '1',
      };
      for (final e in cfg.entries) {
        await x.insert('settings', {'k': e.key, 'v': e.value}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await audit(x, 'setup', company, 'init');
    });
    await Cfg.load();
    Session.user = (await db.query('users', limit: 1)).first;
  }
}
