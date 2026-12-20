// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'package:flutter/material.dart';
import 'db.dart';
import 'screens_account.dart';
import 'screens_biz.dart';
import 'screens_extra.dart';
import 'screens_google.dart';
import 'screens_scan.dart';
import 'screens_wa.dart';
import 'screens_fin.dart';
import 'screens_sys.dart';
import 'screens_trade.dart';

class Mod {
  final String id, name, group, perm, reason;
  final IconData icon;
  final Widget Function()? build;
  Mod(this.id, this.name, this.group, this.perm, this.icon, this.build, {this.reason = ''});
}

String modGroupName(String g) {
  switch (g) {
    case 'trade':
      return t('التجارة والمخزون|Trade & inventory');
    case 'fin':
      return t('المالية|Finance');
    case 'biz':
      return t('إدارة الأعمال|Business');
    default:
      return t('أدوات النظام|System & tools');
  }
}

final List<Mod> mods = [
  Mod('pos', 'نقطة البيع|POS', 'trade', 'pos', Icons.point_of_sale, () => const PosScreen()),
  Mod('sales', 'فواتير المبيعات|Sales invoices', 'trade', 'trade', Icons.receipt_long, () => InvoicesScreen(t('فواتير المبيعات|Sales invoices'), const ['sale', 'sale_return'])),
  Mod('purchases', 'فواتير المشتريات|Purchase invoices', 'trade', 'trade', Icons.shopping_cart, () => InvoicesScreen(t('فواتير المشتريات|Purchase invoices'), const ['purchase', 'purchase_return'])),
  Mod('docs', 'عروض الأسعار والطلبات|Quotes & orders', 'trade', 'trade', Icons.request_quote, () => InvoicesScreen(t('عروض الأسعار والطلبات|Quotes & orders'), const ['quote', 'sale_order', 'purchase_order'])),
  Mod('customers', 'العملاء|Customers', 'trade', 'trade', Icons.people, () => const PartiesScreen('customer')),
  Mod('suppliers', 'الموردون|Suppliers', 'trade', 'trade', Icons.local_shipping, () => const PartiesScreen('supplier')),
  Mod('products', 'المنتجات|Products', 'trade', 'inventory', Icons.inventory_2, () => const ProductsScreen()),
  Mod('inventory', 'المخزون والجرد|Inventory & count', 'trade', 'inventory', Icons.warehouse, () => const InventoryScreen()),
  Mod('coupons', 'الكوبونات والعروض|Coupons', 'trade', 'trade', Icons.local_offer, () => const EntityScreen('coupon')),
  Mod('reorder', 'اقتراح إعادة الطلب|Reorder suggestions', 'trade', 'inventory', Icons.auto_graph, () => const ReorderScreen()),
  Mod('dailyclose', 'الإغلاق اليومي|Daily close', 'fin', 'finance', Icons.event_available, () => const DailyCloseScreen()),
  Mod('cash', 'الصناديق والبنوك|Cash & banks', 'fin', 'finance', Icons.account_balance_wallet, () => const CashScreen()),
  Mod('debts', 'الديون والأقساط|Debts & installments', 'fin', 'finance', Icons.hourglass_bottom, () => const DebtsScreen()),
  Mod('expenses', 'المصروفات والإيرادات|Expenses & revenue', 'fin', 'finance', Icons.money_off, () => const ExpensesScreen()),
  Mod('currencies', 'العملات|Currencies', 'fin', 'finance', Icons.currency_exchange, () => const CurrenciesScreen()),
  Mod('accounting', 'المحاسبة العامة|General ledger', 'fin', 'finance', Icons.menu_book, () => const AccountingScreen()),
  Mod('recon', 'التسوية البنكية|Bank reconciliation', 'fin', 'finance', Icons.fact_check, () => const ReconScreen()),
  Mod('shifts', 'الورديات|Shifts', 'fin', 'pos', Icons.lock_clock, () => const ShiftsScreen()),
  Mod('cheques', 'الشيكات|Cheques', 'fin', 'finance', Icons.payments, () => const EntityScreen('cheque')),
  Mod('hr', 'الموظفون والرواتب|Employees & payroll', 'biz', 'biz', Icons.badge, () => const HrScreen()),
  Mod('agents', 'المناديب والموزعون|Sales agents', 'biz', 'biz', Icons.directions_car, () => const AgentsScreen()),
  Mod('assets', 'الأصول الثابتة|Fixed assets', 'biz', 'biz', Icons.business_center, () => const AssetsScreen()),
  Mod('projects', 'المشاريع|Projects', 'biz', 'biz', Icons.work, () => const ProjectsScreen()),
  Mod('mfg', 'التصنيع|Manufacturing', 'biz', 'biz', Icons.precision_manufacturing, () => const MfgScreen()),
  Mod('crm', 'CRM العملاء المحتملون|CRM leads', 'biz', 'trade', Icons.contact_phone, () => const EntityScreen('lead')),
  Mod('service', 'الخدمات والصيانة|Service', 'biz', 'biz', Icons.build, () => const EntityScreen('ticket')),
  Mod('quality', 'الجودة|Quality', 'biz', 'biz', Icons.verified, () => const EntityScreen('quality')),
  Mod('delivery', 'التوصيل|Delivery', 'biz', 'biz', Icons.delivery_dining, () => const EntityScreen('delivery')),
  Mod('campaigns', 'الحملات التسويقية|Campaigns', 'biz', 'biz', Icons.campaign, () => const EntityScreen('campaign')),
  Mod('tasks', 'المهام|Tasks', 'biz', 'biz', Icons.task_alt, () => const EntityScreen('task')),
  Mod('branches', 'الشركة والفروع|Company & branches', 'biz', 'system', Icons.store, () => const BranchesScreen()),
  Mod('reports', 'التقارير|Reports', 'more', 'reports', Icons.assessment, () => const ReportsScreen()),
  Mod('ai', 'ASM AI', 'more', 'ai', Icons.auto_awesome, () => const AiScreen()),
  Mod('whatsapp', 'مركز واتساب ASM|ASM WhatsApp Center', 'more', 'comm', Icons.chat, () => const WaBrand(child: WaCenterScreen())),
  Mod('search', 'بحث شامل|Search', 'more', 'any', Icons.search, () => const SearchScreen()),
  Mod('notif', 'التنبيهات|Alerts', 'more', 'any', Icons.notifications, () => const NotifScreen()),
  Mod('audit', 'سجل التدقيق|Audit log', 'more', 'system', Icons.history, () => const AuditScreen()),
  Mod('backup', 'النسخ الاحتياطي|Backup', 'more', 'system', Icons.backup, () => const BackupScreen()),
  Mod('doctor', 'طبيب النظام|System doctor', 'more', 'system', Icons.health_and_safety, () => const DoctorScreen()),
  Mod('trash', 'سلة المحذوفات|Trash', 'more', 'system', Icons.delete_sweep, () => const TrashScreen()),
  Mod('tools', 'الأدوات والاستيراد|Tools & import', 'more', 'any', Icons.calculate, () => const ToolsScreen()),
  Mod('primo', 'Primo', 'more', 'any', Icons.workspace_premium, () => const PrimoScreen()),
  Mod('about', 'حول التطبيق وحقوق الملكية|About & copyright', 'more', 'any', Icons.info, () => const AboutScreen()),
  Mod('settings', 'الإعدادات|Settings', 'more', 'any', Icons.settings, () => const SettingsScreen()),
  // غير متاحة في هذا الإصدار — تظهر هنا بصدق ولا تُعرض كأنها تعمل
  Mod('ocr', 'قراءة الفواتير بالكاميرا OCR|Invoice OCR', 'more', 'any', Icons.document_scanner, null, reason: 'يحتاج مكتبة OCR وصلاحية الكاميرا|Needs an OCR library and camera permission'),
  Mod('voice', 'الأوامر الصوتية|Voice commands', 'more', 'any', Icons.mic, null, reason: 'يحتاج خدمة تعرّف صوتي|Needs a speech recognition service'),
  Mod('scan', 'ماسح الباركود بالكاميرا|Camera barcode scanner', 'trade', 'trade', Icons.qr_code_scanner, () => const ScanLookupScreen()),
  Mod('account', 'حساب ASM (دخول/تسجيل)|ASM account', 'more', 'any', Icons.account_circle, () => const AccountScreen()),
  Mod('sync', 'حساب Google ونسخ Drive|Google & Drive backup', 'more', 'system', Icons.cloud_sync, () => const GoogleScreen()),
  Mod('bio', 'بصمة الإصبع|Biometrics', 'more', 'any', Icons.fingerprint, null, reason: 'غير مفعّلة في هذا الإصدار (يعمل PIN)|Not enabled in this build (PIN works)'),
  Mod('esign', 'التوقيع الإلكتروني والمستندات|E-signature & documents', 'more', 'any', Icons.draw, null, reason: 'يحتاج منتقي ملفات وتخزين مستندات|Needs file picker and document storage'),
  Mod('expiry', 'تواريخ الصلاحية والتالف|Expiry & damaged stock', 'more', 'any', Icons.event_busy, null, reason: 'غير مضاف بعد|Not added yet'),
];
