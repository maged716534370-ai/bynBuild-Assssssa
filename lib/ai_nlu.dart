// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// طبقة الفهم العربي المحلي (بدون إنترنت). منقولة سطرًا بسطر من test_ai/nlu_model.py الذي اختُبر بـ 13 اختبارًا.
// أي تعديل في الخوارزمية يُجرى في النموذج أولًا ثم يُنقل هنا.
import 'ai_nlu_data.dart';

class AiRange {
  final String from, to, label, prevFrom, prevTo;
  const AiRange(this.from, this.to, this.label, this.prevFrom, this.prevTo);
}

class AiPartyHit {
  final int score;
  final int id;
  final String name;
  const AiPartyHit(this.score, this.id, this.name);
}

class AiNlu {
  static const _arDigits = {'٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9', '٫': '.', '٬': ','};
  static String _digits(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      final c = String.fromCharCode(r);
      b.write(_arDigits[c] ?? c);
    }
    return b.toString();
  }

  static final _diac = RegExp('[\u064B-\u0652\u0640]');
  static final _punct = RegExp(r'[؟?!،;:"()\[\]{}«»]');

  static String norm(String s) {
    s = _digits(s.toLowerCase());
    s = s.replaceAll(_diac, '');
    s = s.replaceAll(RegExp('[أإآ]'), 'ا');
    s = s.replaceAll('ة', 'ه').replaceAll('ى', 'ي').replaceAll('ؤ', 'و').replaceAll('ئ', 'ي');
    s = s.replaceAll(_punct, ' ');
    s = s.replaceAll(RegExp(r'(?<![0-9])[,.](?![0-9])'), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static List<String> rawTokens(String s) {
    s = _digits(s).replaceAll(_diac, '').replaceAll(_punct, ' ');
    return s.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  }

  static Set<String> forms(String tok) {
    final out = <String>{tok};
    final cur = <String>[tok];
    for (final pre in ['و', 'ف']) {
      cur.addAll(cur.where((c) => c.startsWith(pre) && c.length > 3).map((c) => c.substring(1)).toList());
    }
    for (final pre in ['ب', 'ل', 'ك']) {
      cur.addAll(cur.where((c) => c.startsWith(pre) && c.length > 3).map((c) => c.substring(1)).toList());
    }
    cur.addAll(cur.where((c) => c.startsWith('ال') && c.length > 4).map((c) => c.substring(2)).toList());
    cur.addAll(cur.where((c) => c.startsWith('ل') && c.length > 3).map((c) => c.substring(1)).toList());
    cur.addAll(cur.where((c) => c.startsWith('ال') && c.length > 4).map((c) => c.substring(2)).toList());
    out.addAll(cur);
    for (final c in out.toList()) {
      for (final suf in const ['ها', 'هم', 'نا', 'ك', 'ي', 'ه', 'ات', 'ين', 'ون']) {
        if (c.endsWith(suf) && c.length - suf.length >= 3) out.add(c.substring(0, c.length - suf.length));
      }
    }
    return out;
  }

  // ───────── الأعداد ─────────
  static const _suffix = {'k': 1e3, 'm': 1e6, 'الف': 1e3, 'مليون': 1e6};
  static final _numRe = RegExp(r'^[0-9][0-9,]*(\.[0-9]+)?(k|m)?$');
  static final _numParts = RegExp(r'^([0-9][0-9,]*(?:\.[0-9]+)?)(k|m)?$');
  static bool _numtok(String t) => _numRe.hasMatch(t);
  static final _mea = norm('مئه');

  static bool _isNumWord(String w) => AiData.units.containsKey(w) || AiData.hundreds.containsKey(w) || AiData.mult.containsKey(w);

  /// أول مبلغ في الجملة (أرقام أو كلمات) أو null.
  static double? parseAmount(String q) {
    final toks = norm(q).split(' ');
    final n = toks.length;
    var i = 0;
    while (i < n) {
      final t = toks[i];
      final t0 = (t.startsWith('و') && t.length > 2 && _isNumWord(t.substring(1))) ? t.substring(1) : t;
      final start = _numtok(t) || _isNumWord(t0) || ((t0 == 'نصف' || t0 == 'ربع') && i + 1 < n && AiData.mult.containsKey(toks[i + 1]));
      if (!start) {
        i++;
        continue;
      }
      var total = 0.0, cur = 0.0;
      var used = false;
      var half = 0.0;
      var j = i;
      while (j < n) {
        final w = toks[j];
        if (w == 'و' && j + 1 < n) {
          j++;
          continue;
        }
        final w2 = (w.startsWith('و') && w.length > 2 && (_isNumWord(w.substring(1)) || _numtok(w.substring(1)))) ? w.substring(1) : w;
        if (_numtok(w2)) {
          final m = _numParts.firstMatch(w2)!;
          var v = double.parse(m.group(1)!.replaceAll(',', ''));
          if (m.group(2) != null) v *= _suffix[m.group(2)]!;
          cur += v;
          used = true;
        } else if (AiData.units.containsKey(w2)) {
          cur += AiData.units[w2]!;
          used = true;
        } else if (AiData.hundreds.containsKey(w2)) {
          if ((w2 == _mea || w2 == 'ميه' || w2 == 'مايه') && cur >= 2 && cur <= 9 && cur == cur.floorToDouble()) {
            cur = cur * 100;
          } else {
            cur += AiData.hundreds[w2]!;
          }
          used = true;
        } else if (w2 == 'نصف' || w2 == 'ربع') {
          half = w2 == 'نصف' ? 0.5 : 0.25;
          used = true;
        } else if (AiData.mult.containsKey(w2)) {
          final m = AiData.mult[w2]!;
          if (half != 0) {
            total += half * m;
            half = 0;
          } else if (w2 == 'الفين' || w2 == 'مليونين' || w2 == 'مليارين') {
            total += m;
          } else {
            total += (cur != 0 ? cur : 1) * m;
          }
          cur = 0;
          used = true;
        } else if (w2 == _mea || w2 == 'ميه') {
          cur = (cur != 0 ? cur : 1) * 100;
          used = true;
        } else {
          break;
        }
        j++;
      }
      if (used) return total + cur;
      i++;
    }
    return null;
  }

  // ───────── العملات ─────────
  static String? currency(String q) {
    final s = ' ${norm(q)} ';
    for (final kv in AiData.currencies2) {
      if (s.contains(' ${kv[0]} ')) return kv[1];
    }
    final words = <String>{};
    for (final t in s.split(' ')) {
      words.addAll(forms(t));
    }
    for (final kv in AiData.currencies1) {
      final k = kv[0];
      if (k == r'$') {
        if (q.contains(r'$')) return kv[1];
      } else if (words.contains(k) ||
          (s.contains(' $k') && k.length > 3 && !RegExp(r'^[\x00-\x7F]+$').hasMatch(k) && words.any((w) => w.startsWith(k)))) {
        return kv[1];
      }
    }
    return null;
  }

  // ───────── الفترات ─────────
  static String _p2(int n) => n.toString().padLeft(2, '0');
  static String ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_p2(d.month)}-${_p2(d.day)}';
  static DateTime _d(DateTime x) => DateTime(x.year, x.month, x.day);
  static DateTime _eom(int y, int m) => DateTime(y, m + 1, 0);
  static DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
  // الأسبوع يبدأ السبت. Dart: الاثنين=1 … الأحد=7  ⇒  (weekday-6) mod 7
  static DateTime weekStart(DateTime d) => _addDays(d, -((d.weekday - 6) % 7));

  static AiRange? parseRange(String q, DateTime now0) {
    final now = _d(now0);
    final s = ' ${norm(q)} ';
    var m = RegExp(r'(\d{4}-\d{2}-\d{2}).{0,12}?(\d{4}-\d{2}-\d{2})').firstMatch(s);
    if (m != null) {
      var a = m.group(1)!, b = m.group(2)!;
      if (a.compareTo(b) > 0) {
        final t = a;
        a = b;
        b = t;
      }
      final da = DateTime.parse(a), db = DateTime.parse(b);
      final span = db.difference(da).inDays + 1;
      return AiRange(a, b, '$a → $b', ymd(_addDays(da, -span)), ymd(_addDays(da, -1)));
    }
    m = RegExp(r'(?:اخر|الاخير[ةه]?|خلال|منذ)\s+(\d+|[^\s]+)\s+(يوم|ايام|اسبوع|اسابيع|شهر|اشهر|شهور)').firstMatch(s);
    if (m != null) {
      final cnt = parseAmount(m.group(1)!);
      final unit = m.group(2)!;
      if (cnt != null && cnt != 0) {
        final days = cnt.toInt() * ((unit == 'يوم' || unit == 'ايام') ? 1 : (unit == 'اسبوع' || unit == 'اسابيع') ? 7 : 30);
        final f = _addDays(now, -(days - 1));
        return AiRange(ymd(f), ymd(now), 'آخر ${cnt.toInt()} $unit', ymd(_addDays(f, -days)), ymd(_addDays(f, -1)));
      }
    }
    if (s.contains(' قبل امس ')) {
      final d = _addDays(now, -2);
      return AiRange(ymd(d), ymd(d), 'أمس الأول', ymd(_addDays(d, -1)), ymd(_addDays(d, -1)));
    }
    if (s.contains(' امس ') || s.contains(' البارحه ') || s.contains(' مبارح ')) {
      final d = _addDays(now, -1);
      return AiRange(ymd(d), ymd(d), 'أمس', ymd(_addDays(d, -1)), ymd(_addDays(d, -1)));
    }
    if (RegExp(r' (الاسبوع|اسبوع) (الماضي|السابق|اللي فات|الفائت)').hasMatch(s)) {
      final ws = _addDays(weekStart(now), -7), we = _addDays(ws, 6);
      return AiRange(ymd(ws), ymd(we), 'الأسبوع الماضي', ymd(_addDays(ws, -7)), ymd(_addDays(ws, -1)));
    }
    if (RegExp(r' (الشهر|شهر) (الماضي|السابق|اللي فات|الفائت)').hasMatch(s)) {
      final pm = DateTime(now.month == 1 ? now.year - 1 : now.year, now.month == 1 ? 12 : now.month - 1, 1);
      final e = _eom(pm.year, pm.month);
      final ppm = DateTime(pm.month == 1 ? pm.year - 1 : pm.year, pm.month == 1 ? 12 : pm.month - 1, 1);
      return AiRange(ymd(pm), ymd(e), 'الشهر الماضي', ymd(ppm), ymd(_eom(ppm.year, ppm.month)));
    }
    if (RegExp(r' (السنه|العام|سنه) (الماضيه|الماضي|السابقه|السابق|الفائته)').hasMatch(s)) {
      final y = now.year - 1;
      return AiRange('$y-01-01', '$y-12-31', 'سنة $y', '${y - 1}-01-01', '${y - 1}-12-31');
    }
    if (RegExp(r' (الربع|ربع) ').hasMatch(s) && RegExp(r'(الحالي|هذا|هذه|الاخير)').hasMatch(s)) {
      final qs = ((now.month - 1) ~/ 3) * 3 + 1;
      final f = DateTime(now.year, qs, 1);
      var pqs = qs - 3, py = now.year;
      if (pqs < 1) {
        pqs += 12;
        py -= 1;
      }
      return AiRange(ymd(f), ymd(now), 'هذا الربع', ymd(DateTime(py, pqs, 1)), ymd(_eom(py, pqs + 2)));
    }
    final months = AiData.months.entries.toList();
    final order = List<int>.generate(months.length, (i) => i)
      ..sort((a, b) {
        final c = months[b].key.length.compareTo(months[a].key.length);
        return c != 0 ? c : a.compareTo(b);
      });
    for (final idx in order) {
      final name = months[idx].key, mo = months[idx].value;
      if (RegExp(r' (في |شهر |لشهر |بشهر )?' + RegExp.escape(name) + r' ').hasMatch(s) && (name.length > 3 || s.contains(' شهر $name'))) {
        final y = mo <= now.month ? now.year : now.year - 1;
        final e = _eom(y, mo);
        final pm = mo > 1 ? mo - 1 : 12, py = mo > 1 ? y : y - 1;
        return AiRange('$y-${_p2(mo)}-01', ymd(e), '$name $y', '$py-${_p2(pm)}-01', ymd(_eom(py, pm)));
      }
    }
    if (RegExp(r' (هذا|هذه|الحالي|الحاليه) (السنه|العام|سنه)| (السنه|العام) ').hasMatch(s) || s.contains(' منذ بدايه السنه ')) {
      return AiRange('${now.year}-01-01', ymd(now), 'هذه السنة', '${now.year - 1}-01-01',
          ymd(DateTime(now.year - 1, now.month, now.day < 28 ? now.day : 28)));
    }
    if (RegExp(r' (هذا|هذه|الحالي)? ?(الاسبوع|اسبوع) ').hasMatch(s)) {
      final ws = weekStart(now);
      return AiRange(ymd(ws), ymd(now), 'هذا الأسبوع', ymd(_addDays(ws, -7)), ymd(_addDays(ws, -1)));
    }
    if (RegExp(r' (الشهر|شهر) ').hasMatch(s)) {
      final f = DateTime(now.year, now.month, 1);
      final pm = DateTime(now.month == 1 ? now.year - 1 : now.year, now.month == 1 ? 12 : now.month - 1, 1);
      return AiRange(ymd(f), ymd(now), 'هذا الشهر', ymd(pm), ymd(_eom(pm.year, pm.month)));
    }
    if (s.contains(' اليوم ') || s.contains(' الان ') || s.contains(' حاليا ')) {
      return AiRange(ymd(now), ymd(now), 'اليوم', ymd(_addDays(now, -1)), ymd(_addDays(now, -1)));
    }
    return null;
  }

  // ───────── النوايا والأوامر ─────────
  static String nal(String text) {
    return text.split(' ').map((w0) {
      var w = w0;
      if (w.startsWith('ال') && w.length > 4) w = w.substring(2);
      if (w.endsWith('ا') && w.length > 3) w = w.substring(0, w.length - 1);
      return w;
    }).join(' ');
  }

  /// (id, score) — id = null إن لم يُفهم السؤال.
  static (String?, int) classify(String q) {
    final nq = norm(q);
    final s = ' ${nal(nq)} ';
    String? best;
    var bs = 0;
    final tokf = nq.split(' ').map(forms).toList();
    for (final it in AiData.intents) {
      var sc = 0;
      for (final fs in tokf) {
        var mx = 0;
        it.words.forEach((w, wt) {
          if (fs.contains(w) && wt > mx) mx = wt;
        });
        sc += mx;
      }
      it.phrases.forEach((p, wt) {
        if (s.contains(' ${nal(p)} ')) sc += wt;
      });
      if (sc >= it.min && sc > bs) {
        best = it.id;
        bs = sc;
      }
    }
    return (best, bs);
  }

  static String? actionOf(String q) {
    final s = ' ${norm(q)} ';
    for (final a in AiData.actions) {
      for (final tr in a.triggers) {
        final t = norm(tr);
        if (t.endsWith(' ل')) {
          if (RegExp(r'(?<!\S)' + RegExp.escape(t) + r'\s?\S').hasMatch(s)) return a.id;
        } else if (s.contains(' $t ')) {
          return a.id;
        }
      }
    }
    return null;
  }

  static String permOf(String id) {
    for (final it in AiData.intents) {
      if (it.id == id) return it.perm;
    }
    for (final a in AiData.actions) {
      if (a.id == id) return a.perm;
    }
    return 'any';
  }

  // ───────── الأسماء ─────────
  static int lev(String a, String b) {
    if (a == b) return 0;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = <int>[i];
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] != b[j - 1] ? 1 : 0;
        var v = prev[j] + 1;
        if (cur[j - 1] + 1 < v) v = cur[j - 1] + 1;
        if (prev[j - 1] + cost < v) v = prev[j - 1] + cost;
        cur.add(v);
      }
      prev = cur;
    }
    return prev.last;
  }

  static List<String> _nameTokens(String name) {
    final out = <String>[];
    for (var w in norm(name).split(' ')) {
      if (w.startsWith('ال') && w.length > 4) w = w.substring(2);
      if (w.length >= 2) out.add(w);
    }
    return out;
  }

  /// أفضل الأسماء مطابقةً للسؤال؛ التطابق التام للاسم الكامل يغلب الجزئي. تساوي أول نتيجتين = غموض.
  static List<AiPartyHit> matchParties(String q, List<(int, String)> names) {
    final raw = rawTokens(q);
    final qset = <String>{};
    for (final r in raw) {
      if (r == 'على') continue;
      qset.addAll(forms(norm(r)));
    }
    final s = ' ${raw.where((r) => r != 'على').map(norm).join(' ')} ';
    final out = <AiPartyHit>[];
    for (final (pid, name) in names) {
      final nn = norm(name);
      var sc = 0;
      if (nn.length >= 3 && s.contains(' $nn ')) sc += 100 + nn.length;
      for (final w in _nameTokens(name)) {
        if (qset.contains(w)) {
          sc += 10 + w.length;
        } else if (w.length >= 4 &&
            qset.any((x) => (w.length - x.length).abs() <= 1 && x.length >= 4 && lev(w, x) <= (w.length < 7 ? 1 : 2))) {
          sc += 6 + w.length;
        }
      }
      if (sc > 0) out.add(AiPartyHit(sc, pid, name));
    }
    out.sort((a, b) => b.score != a.score ? b.score.compareTo(a.score) : a.name.compareTo(b.name));
    return out;
  }
}
