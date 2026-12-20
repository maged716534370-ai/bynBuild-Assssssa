// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// سجل محادثة ASM AI: يبقى في الذاكرة بين الشاشات ويُحفظ محليًا فقط. لا تُحفظ كلمات المرور/المفاتيح.
// ملاحظة: المحادثة السابقة ليست دليلًا على عملية مالية؛ العمليات تُثبَت بقيود قاعدة البيانات فقط.
import 'analytics.dart';
import 'db.dart';

class AiMsg {
  final bool me;
  final String text;
  final AiAction? action;
  bool done = false;
  AiMsg(this.me, this.text, {this.action});
}

class AiChat {
  static final List<AiMsg> msgs = [];
  static bool _loaded = false;

  static final _secret = RegExp(r'(password|passwd|pin|token|secret|key|كلمة\s*(ال)?مرور|رمز|مفتاح|باسورد)\s*[:=\-]?\s*\S+', caseSensitive: false);
  static String redact(String s) => s.replaceAllMapped(_secret, (m) => '[${t('محجوب|hidden')}]');

  static Future<void> _ensure() async {
    await DB.db.execute('CREATE TABLE IF NOT EXISTS ai_chat(id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT, me INTEGER, text TEXT)');
  }

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      await _ensure();
      final rows = await DB.db.query('ai_chat', orderBy: 'id DESC', limit: 100);
      msgs
        ..clear()
        ..addAll(rows.reversed.map((r) => AiMsg(r['me'] == 1, '${r['text']}')..done = true));
    } catch (e) {
      _loaded = false; // نعيد المحاولة لاحقًا؛ المحادثة تعمل في الذاكرة بلا حفظ
    }
  }

  static Future<void> add(AiMsg m) async {
    msgs.add(m);
    try {
      await _ensure();
      await DB.db.insert('ai_chat', {'at': nowStr(), 'me': m.me ? 1 : 0, 'text': redact(m.text)});
    } catch (e) {
      // الحفظ المحلي فشل: تبقى الرسالة في الذاكرة فقط
    }
  }

  /// حذف المحادثات (بدء محادثة جديدة).
  static Future<void> clear() async {
    msgs.clear();
    try {
      await _ensure();
      await DB.db.delete('ai_chat');
    } catch (e) {
      // لا شيء محفوظ لحذفه
    }
  }
}
