// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// نقطة ربط تفصل engine.dart عن sync.dart (تجنب الاستيراد الدائري): يُسجّل المحرك المعالج عند الإقلاع.
class SyncAfterRestore {
  static Future<void> Function() handler = () async {};
  static Future<void> hook() => handler();
}
