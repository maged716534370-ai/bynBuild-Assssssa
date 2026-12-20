// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// مطابقة قاعدة المعرفة المحلية (منقولة من test_ai/test_kb.py). لا تخترع إجابة: لا مطابقة = null.
import 'ai_kb_data.dart';
import 'ai_nlu.dart';

class AiKbHit {
  final AiKbEntry entry;
  final int score;
  const AiKbHit(this.entry, this.score);
}

class AiKb {
  static const minScore = 4;

  /// علامات سؤال مفاهيمي (شرح/تعريف/كيفية) — تُقدَّم القاعدة على استعلامات البيانات عند وجودها.
  static bool isConceptual(String raw) {
    final s = ' ${AiNlu.norm(raw)} ';
    const marks = [' ما هو ', ' ما هي ', ' ماذا يعني ', ' ما معني ', ' اشرح ', ' شرح ', ' ما الفرق ', ' عرف ', ' تعريف ', ' كيف ', ' لماذا يجب ', ' ما المقصود '];
    return marks.any(s.contains);
  }

  static List<AiKbHit> match(String q) {
    final nq = AiNlu.norm(q);
    final s = ' ${AiNlu.nal(nq)} ';
    final tokf = nq.split(' ').map(AiNlu.forms).toList();
    final out = <AiKbHit>[];
    for (final e in AiKbData.entries) {
      var sc = 0;
      for (final fs in tokf) {
        var mx = 0;
        e.words.forEach((w, wt) {
          if (fs.contains(w) && wt > mx) mx = wt;
        });
        sc += mx;
      }
      e.phrases.forEach((p, wt) {
        if (s.contains(' ${AiNlu.nal(p)} ')) sc += wt;
      });
      if (sc >= minScore) out.add(AiKbHit(e, sc));
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out;
  }

  static const topics = 'القيد المزدوج، ميزان المراجعة، قائمة الدخل، الميزانية، الضريبة، تقييم المخزون، الإهلاك، أعمار الديون، التسوية البنكية، وكيف تستخدم العملاء والفواتير والنسخ الاحتياطي والمزامنة وPIN والصلاحيات';
}
