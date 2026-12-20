"""يولّد lib/ai_kb_data.dart من kb_data.py:  python3 test_ai/gen_kb_dart.py"""
import sys, os
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
import nlu_model as m
from kb_data import KB
q = lambda s: "'" + s.replace("\\", "\\\\").replace("'", "\\'").replace('$', '\\$') + "'"
o = ["// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.",
     "// قاعدة معرفة ASM AI المحلية — مُولَّدة من test_ai/kb_data.py (python3 test_ai/gen_kb_dart.py). لا تعدّلها يدويًا.",
     "// ignore_for_file: prefer_single_quotes", "",
     "class AiKbEntry {", "  final String id, kind, answer;", "  final Map<String, int> words, phrases;", "  const AiKbEntry(this.id, this.kind, this.words, this.phrases, this.answer);", "}", "",
     "class AiKbData {", "  static const entries = <AiKbEntry>["]
j = lambda d: ', '.join(f"{q(m.norm(k))}: {v}" for k, v in d.items())
for id_, kind, w, p, a in KB:
    o.append(f"    AiKbEntry({q(id_)}, {q(kind)}, {{{j(w)}}}, {{{j(p)}}}, {q(a)}),")
o += ["  ];", "}"]
open(os.path.join(here, '..', 'lib', 'ai_kb_data.dart'), 'w', encoding='utf-8').write('\n'.join(o) + '\n')
