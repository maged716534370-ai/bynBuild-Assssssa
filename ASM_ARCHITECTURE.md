# ASM_ARCHITECTURE
© 2026 عصام ماجد رشاد حمود المليكي – ASM Arabic Accountant. جميع الحقوق محفوظة.

- Flutter/Dart، قاعدة SQLite محلية واحدة مركزية (`db.dart`) ودفتر قيود مزدوج مصدراً للحقيقة.
- المزامنة: Drive appDataFolder بلا خادم خاص (`sync*.dart`, docs/SYNC_DESIGN.md). الوثيقة طلبت خادماً مركزياً؛ الخيار الحالي يتجنب أسرار خادم داخل التطبيق ويحتاج مراجعتك.
- التشفير: `crypto_box.dart` (AES-256-GCM, PBKDF2) + `Vault` (Keystore).
- ASM AI: `ai_nlu*.dart` (فهم) → `ai_skills.dart` (مهارات بمصدر) → `analytics.dart` AiEngine (قديم + أوامر) → `screens_sys.dart` (واجهة).
- واتساب: `wa_api.dart`, `screens_wa.dart`, `whatsapp_backend/`.
