# دليل إعداد مركز واتساب ASM — ASM WhatsApp Center
© 2026 ASM Arabic Accountant — Developed by: عصام ماجد رشاد حمود المليكي. All Rights Reserved.

## الفكرة
- **واتساب ويب**: يُفتح في متصفح خارجي. لا يقرأ ASM رسائله ولا يحفظها.
- **Meta Cloud API (الرسمي)**: التطبيق لا يحمل أي سر من Meta. يتحدث مع **خادمك الخلفي** (`whatsapp_backend/`) بمفتاح `API_KEY` فقط، والخادم هو الذي يحمل رمز Meta ويستقبل Webhook.

## 1) إعداد Meta
1. developers.facebook.com ← إنشاء تطبيق من نوع **Business** وإضافة منتج **WhatsApp**.
2. احصل على: **Phone Number ID** و**WhatsApp Business Account ID**.
3. أنشئ **System User** في Business Settings وأعطه صلاحيتي `whatsapp_business_messaging` و`whatsapp_business_management` وولّد **رمز وصول دائمًا**.
4. خذ **App Secret** من App Settings ← Basic.
5. القوالب الرسمية (Templates) تُنشأ وتُعتمد من Meta، وتُرسل من ASM باسمها (قائمة المحادثة ← «قالب Meta معتمد»). الرسائل النصية الحرة تعمل فقط خلال 24 ساعة من آخر رسالة للعميل (قاعدة Meta).

## 2) تشغيل الخادم (Node 22.13 أو أحدث، بلا حزم خارجية)
```bash
cd whatsapp_backend
cp .env.example .env      # املأ القيم
export $(grep -v '^#' .env | xargs)
node server.js
```
أو Docker: `docker build -t asm-wa . && docker run -p 8080:8080 --env-file .env -v $(pwd)/data:/app/data asm-wa`

يجب أن يكون الخادم خلف **HTTPS** (Render / Railway / VPS مع Caddy أو Nginx). التطبيق يرفض العناوين غير الآمنة.

## 3) Webhook في Meta
- Callback URL: `https://خادمك/webhook` — Verify token: نفس `WEBHOOK_VERIFY_TOKEN`.
- اشترك في الحقل **messages**.
- الخادم يتحقق من توقيع `X-Hub-Signature-256` ويرفض أي طلب غير موقّع.

## 4) في تطبيق ASM
مركز واتساب ← الربط الرسمي Meta ← أدخل عنوان الخادم و`API_KEY` ← **اختبار الاتصال الفعلي**. لا تظهر علامة النجاح إلا إذا أجاب الخادم فعليًا وردّت Meta على استعلام رقمك.
ثم «مزامنة الرسائل» لجلب الواردات وحالات التسليم (التطبيق لا يعمل في الخلفية؛ تتم المزامنة عند الضغط أو عند فتح المركز).

## الخصوصية والأمان
- أسرار Meta في الخادم فقط. `API_KEY` في إعدادات التطبيق (قاعدة بياناته المحلية؛ النسخة الاحتياطية المشفرة تحميه).
- الإرسال المكرر يُمنع بمرجع `client_ref` فريد. الرسائل المعلقة (دون اتصال) لا تُرسل إلا بعد موافقتك.
- الحملات للموافقين على التسويق فقط، وكلمة «إلغاء الاشتراك/STOP» تُسجَّل وتُطبَّق.
- التزم بسياسات WhatsApp Business وحدود الإرسال.

## اختبار الخادم
`cd whatsapp_backend && node test.js` — 23 اختبارًا آليًا مع خادم Graph وهمي (لا يتصل بـ Meta).
