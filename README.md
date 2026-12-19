# ASM المحاسب العربي — ASM Arabic Accountant (ASM 2026)
تطبيق Android (Flutter + SQLite محلي) يعمل دون إنترنت. المطور وصاحب الحقوق: عصام ماجد رشاد حمود المليكي — واتساب 711040694 — maged716534370@gmail.com

## البناء
ارفع المحتوى إلى جذر مستودع GitHub؛ يعمل `.github/workflows/build.yml` عند push ويخرج APK في Artifacts (`asm-accountant-apk`).

## جدول التوافق (الحالة الفعلية)
| الوحدة | الحالة | الملفات |
|---|---|---|
| المحاسبة والقيود والتقارير | ready | engine.dart, analytics.dart, screens_fin.dart |
| المبيعات/المشتريات/POS | ready | engine.dart, screens_trade.dart |
| المخزون والمستودعات والجرد | ready | engine.dart, screens_trade.dart |
| الصناديق/البنوك/العملات/الديون | ready | engine.dart, screens_fin.dart |
| الموظفون/الأصول/المشاريع/التصنيع | ready | engine.dart, screens_biz.dart |
| ASM AI (محلي) / واتساب (wa.me) | ready | analytics.dart, screens_sys.dart |
| المناديب والعمولات / نقاط الولاء / إتلاف المخزون | ready | screens_biz.dart, engine.dart, screens_trade.dart |
| الإغلاق اليومي / اقتراح إعادة الطلب / استيراد CSV / درجة المخاطر | ready | screens_extra.dart, engine.dart, screens_trade.dart |
| الشيكات | ready (متابعة فقط دون قيد محاسبي) | screens_biz.dart |
| نسخ Google Drive المشفر | needs-config (OAuth) — لم يُبنَ بعد | google_sync.dart, drive_api.dart |
| المزامنة بين الأجهزة | needs-config (OAuth) — المنطق مختبر على نموذج، Dart لم يُبنَ | sync.dart, sync_schema.dart |
| OCR / الصوت / كاميرا الباركود / البصمة / التوقيع الإلكتروني / صور المنتجات / الصلاحية والتالف / المتجر الإلكتروني / WMS / مناديب | planned | — |

## الاختبار
اختبارات المزامنة: `python3 test_sync/test_sync.py` (22). التقرير الكامل: docs/TEST_REPORT.md وdocs/STATUS_REPORT.md. قائمة الاختبار اليدوي: إنشاء الشركة، إضافة عميل/منتج، بيع نقدي وآجل، سداد جزئي، مرتجع، تحويل مخزني، جرد، سند قبض/صرف، تحويل عملات، قيد يدوي، منع قيد غير متوازن، إقفال فترة، تقرير، PDF، نسخة مشفرة واستعادة، فحص طبيب النظام.

## المراجع
- docs/WHATSAPP_SETUP.md · docs/WHATSAPP_COVERAGE.md · docs/WHATSAPP_TESTING.md · docs/GOOGLE_SETUP.md · docs/COVERAGE.md
