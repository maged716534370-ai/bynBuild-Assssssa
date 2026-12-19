// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'db.dart';
import 'screens_trade.dart';
import 'ui_kit.dart';

/// يفتح الكاميرا ويعيد نص الباركود/QR أو null عند الإلغاء.
Future<String?> scanBarcode(BuildContext c) => go<String>(c, const ScanScreen());

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanState();
}

class _ScanState extends State<ScanScreen> {
  final ctl = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates, facing: CameraFacing.back);
  bool done = false;

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('امسح الباركود أو QR|Scan barcode or QR')), actions: [
        IconButton(icon: const Icon(Icons.flash_on), onPressed: () => ctl.toggleTorch()),
        IconButton(icon: const Icon(Icons.cameraswitch), onPressed: () => ctl.switchCamera()),
      ]),
      body: Stack(children: [
        MobileScanner(
          controller: ctl,
          onDetect: (cap) {
            if (done) return;
            final v = cap.barcodes.isEmpty ? null : cap.barcodes.first.rawValue;
            if (v != null && v.isNotEmpty) {
              done = true;
              sfx(kind: 'ok');
              Navigator.pop(context, v);
            }
          },
          errorBuilder: (c, e, w) => Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(t('تعذر فتح الكاميرا — اسمح للتطبيق باستخدام الكاميرا من إعدادات الهاتف.|Camera error — allow camera permission in phone settings.'), textAlign: TextAlign.center))),
        ),
        Center(child: Container(width: 280, height: 170, decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2.5), borderRadius: BorderRadius.circular(14)))),
        Align(alignment: Alignment.bottomCenter, child: Padding(padding: const EdgeInsets.all(18), child: Text(t('ضع الباركود داخل الإطار|Place the barcode inside the frame'), style: const TextStyle(color: Colors.white, fontSize: 15, shadows: [Shadow(blurRadius: 6)])))),
      ]),
    );
  }
}

/// شاشة بحث بالكاميرا: امسح فيظهر المنتج وسعره ومخزونه.
class ScanLookupScreen extends StatefulWidget {
  const ScanLookupScreen({super.key});
  @override
  State<ScanLookupScreen> createState() => _ScanLookupState();
}

class _ScanLookupState extends State<ScanLookupScreen> {
  String? code;
  Rw? prod;
  double qty = 0;

  Future<void> _scan() async {
    final c = await scanBarcode(context);
    if (c == null) return;
    final r = await DB.db.query('products', where: 'deleted=0 AND (barcode=? OR sku=?)', whereArgs: [c, c], limit: 1);
    double q = 0;
    if (r.isNotEmpty) q = nz((await DB.db.rawQuery('SELECT IFNULL(SUM(qty),0) q FROM moves WHERE product_id=?', [r.first['id']])).first['q']);
    if (!mounted) return;
    setState(() {
      code = c;
      prod = r.isEmpty ? null : r.first;
      qty = q;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('ماسح الباركود|Barcode scanner'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        FilledButton.icon(icon: const Icon(Icons.qr_code_scanner), label: Text(t('مسح بالكاميرا|Scan with camera')), onPressed: _scan),
        const SizedBox(height: 16),
        if (code != null && prod == null)
          Card(child: ListTile(leading: const Icon(Icons.search_off), title: Text(t('لا يوجد منتج بهذا الباركود|No product with this barcode')), subtitle: Text(code!, textDirection: TextDirection.ltr))),
        if (prod != null)
          Card(
              child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.inventory_2)),
            title: Text('${prod!['name']}'),
            subtitle: Text('${t('المتاح|On hand')}: ${fmt(qty)} ${prod!['unit'] ?? ''}'),
            trailing: Money(nz(prod!['price'])),
            onTap: () => go(context, ProductDetail(prod!['id'] as int)),
          )),
      ]),
    );
  }
}
