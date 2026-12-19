"""يولّد lib/ai_nlu_data.dart من nlu_model.py:  python3 test_ai/gen_dart_data.py"""
import sys, os
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
import nlu_model as m
q = lambda s: "'" + s.replace("\\", "\\\\").replace("'", "\\'").replace('$', '\\$') + "'"
o = ["// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.",
     "// ملف مُولَّد آليًا من test_ai/nlu_model.py (python3 test_ai/gen_dart_data.py) — لا تعدّله يدويًا.",
     "// ignore_for_file: prefer_single_quotes", "",
     "class AiIntentDef {", "  final String id, perm;", "  final Map<String, int> words, phrases;", "  final int min;",
     "  const AiIntentDef(this.id, this.perm, this.words, this.phrases, this.min);", "}", "",
     "class AiActionDef {", "  final String id, perm;", "  final List<String> triggers;", "  const AiActionDef(this.id, this.perm, this.triggers);", "}", "", "class AiData {"]
j = lambda d, f=lambda v: v: ', '.join(f"{q(k)}: {f(v)}" for k, v in d.items())
o += ["  static const units = <String, int>{" + j(m._UNITS) + "};",
      "  static const hundreds = <String, int>{" + j(m._HUND) + "};",
      "  static const mult = <String, double>{" + j(m._MULT, lambda v: float(v)) + "};",
      "  static const currencies2 = <List<String>>[" + ', '.join(f"[{q(k)}, {q(v)}]" for k, v in m._CUR2) + "];",
      "  static const currencies1 = <List<String>>[" + ', '.join(f"[{q(k)}, {q(v)}]" for k, v in m._CUR1) + "];",
      "  static const months = <String, int>{" + ', '.join(f"{q(m.norm(k))}: {v}" for k, v in m._MONTHS.items()) + "};",
      "  static const intents = <AiIntentDef>["]
for it in m.INTENTS:
    o.append(f"    AiIntentDef({q(it.id)}, {q(it.perm)}, {{{j(it.words)}}}, {{{j(it.phrases)}}}, {it.min}),")
o += ["  ];", "  static const actions = <AiActionDef>["]
for a, p, tr in m.ACTIONS:
    o.append(f"    AiActionDef({q(a)}, {q(p)}, [" + ', '.join(q(m.norm(x)) for x in tr) + "]),")
o += ["  ];", "}"]
open(os.path.join(here, '..', 'lib', 'ai_nlu_data.dart'), 'w', encoding='utf-8').write('\n'.join(o) + '\n')
