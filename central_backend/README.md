# ASM Central Backend — الحسابات ولوحة المطوّر
© 2026 عصام ماجد رشاد حمود المليكي – ASM Arabic Accountant. جميع الحقوق محفوظة.

خادم Node.js بلا اعتماديات (node:sqlite) لـ: تسجيل العملاء (Google/بريد)، استعادة كلمة المرور/PIN، الإشعارات، الإحصاءات المجهولة بموافقة، ولوحة المطوّر (إحصاءات، بحث، إيقاف/تفعيل، رموز استعادة، سجل تدقيق، تصدير CSV).

## التشغيل
```bash
cd central_backend
export ASM_ADMIN_INIT_PASSWORD='ضع-كلمة-مرور-أولية'   # أول تشغيل فقط؛ تُجبَر على تغييرها من البوابة
export ASM_GOOGLE_CLIENT_IDS='<Web client id>.apps.googleusercontent.com'  # يتحقق من id_token
export ASM_TRUST_PROXY=1   # إن كنت خلف Nginx/Cloud
node server.js             # المنفذ 8787 (PORT) وقاعدة asm_central.db (ASM_DB)
npm test                   # 13 اختبارًا
```
انشره خلف HTTPS (التطبيق يقبل https فقط)، ثم ابنِ التطبيق بـ:
`flutter build apk --dart-define=ASM_CENTRAL_URL=https://your-host --dart-define=ASM_GOOGLE_SERVER_CLIENT_ID=<Web client id>`

## أمان
- كلمات المرور scrypt بملح؛ لا مسار يعرض كلمة مرور. الإدارة: إعادة تعيين برمز مؤقت (15 دقيقة، مرة واحدة) فقط.
- رمز المطوّر الأولي يُقرأ من متغير بيئة ولا يوجد في الكود؛ يُفرض تغييره، وتنتهي جلسات الإدارة بعده.
- قفل بعد محاولات خاطئة، جلسة إدارة تنتهي بالخمول (900ث)، تدقيق لكل عملية إدارية.
- **إرسال البريد غير مُنفَّذ**: رموز «نسيت كلمة المرور» تُحفظ في جدول outbox حتى تصِل بـ SMTP/مزوّد بريد (مرّر `mailer` إلى createApp). بدون ذلك لا يصل الرمز للعميل؛ يمكن للمطوّر إصدار رمز يدوي من البوابة.
- لا يوجد وسيط للذكاء الاصطناعي السحابي بعد.
