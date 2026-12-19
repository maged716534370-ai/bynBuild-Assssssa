"""
نموذج مرجعي (Python) لطبقة الفهم العربي المحلي في lib/ai_nlu.dart — نفس الخوارزمية سطرًا بسطر.
يُستخدم لاختبار المنطق لأن بيئة الإعداد لا تملك مترجم Dart.
"""
import re
from datetime import date, timedelta

AR_DIGITS = str.maketrans('٠١٢٣٤٥٦٧٨٩٫٬', '0123456789.,')

def norm(s: str) -> str:
    s = s.lower().translate(AR_DIGITS)
    s = re.sub('[\u064B-\u0652\u0640]', '', s)
    s = re.sub('[أإآ]', 'ا', s)
    s = s.replace('ة', 'ه').replace('ى', 'ي').replace('ؤ', 'و').replace('ئ', 'ي')
    s = re.sub(r'[؟?!،;:"()\[\]{}«»]', ' ', s)
    s = re.sub(r'(?<![0-9])[,.](?![0-9])', ' ', s)
    return re.sub(r'\s+', ' ', s).strip()

def raw_tokens(s):
    s = s.translate(AR_DIGITS)
    s = re.sub('[\u064B-\u0652\u0640]', '', s)
    s = re.sub(r'[؟?!،;:"()\[\]{}«»]', ' ', s)
    return [t for t in re.split(r'\s+', s) if t]

def forms(tok: str):
    """أشكال الكلمة بعد نزع السوابق واللواحق الشائعة (مطابقة متسامحة مع الصرف العربي)"""
    out = {tok}
    cur = [tok]
    for pre in ('و', 'ف'):
        cur += [c[1:] for c in cur if c.startswith(pre) and len(c) > 3]
    for pre in ('ب', 'ل', 'ك'):
        cur += [c[1:] for c in cur if c.startswith(pre) and len(c) > 3]
    cur += [c[2:] for c in cur if c.startswith('ال') and len(c) > 4]
    cur += [c[1:] for c in cur if c.startswith('ل') and len(c) > 3]  # للمدينين -> ل + المدينين
    cur += [c[2:] for c in cur if c.startswith('ال') and len(c) > 4]
    out.update(cur)
    for c in list(out):
        for suf in ('ها', 'هم', 'نا', 'ك', 'ي', 'ه', 'ات', 'ين', 'ون'):
            if c.endswith(suf) and len(c) - len(suf) >= 3:
                out.add(c[:-len(suf)])
    return out

# ───────── الأعداد بالكلمات ─────────
_UNITS = {'صفر': 0, 'واحد': 1, 'واحده': 1, 'اثنين': 2, 'اثنان': 2, 'اثنتين': 2, 'ثلاثه': 3, 'ثلاث': 3, 'اربعه': 4, 'اربع': 4,
          'خمسه': 5, 'خمس': 5, 'سته': 6, 'ست': 6, 'سبعه': 7, 'سبع': 7, 'ثمانيه': 8, 'ثماني': 8, 'ثمان': 8, 'تسعه': 9, 'تسع': 9,
          'عشره': 10, 'عشر': 10, 'احدعشر': 11, 'اثناعشر': 12, 'عشرين': 20, 'عشرون': 20, 'ثلاثين': 30, 'ثلاثون': 30,
          'اربعين': 40, 'اربعون': 40, 'خمسين': 50, 'خمسون': 50, 'ستين': 60, 'ستون': 60, 'سبعين': 70, 'سبعون': 70,
          'ثمانين': 80, 'ثمانون': 80, 'تسعين': 90, 'تسعون': 90}
_HUND = {'مئه': 100, 'ميه': 100, 'مايه': 100, 'مئتين': 200, 'مئتان': 200, 'ميتين': 200, 'مايتين': 200,
         'ثلاثمئه': 300, 'ثلاثمايه': 300, 'ثلثمئه': 300, 'اربعمئه': 400, 'اربعمايه': 400, 'خمسمئه': 500, 'خمسمايه': 500,
         'ستمئه': 600, 'ستمايه': 600, 'سبعمئه': 700, 'سبعمايه': 700, 'ثمانمئه': 800, 'ثمانمايه': 800, 'تسعمئه': 900, 'تسعمايه': 900}
_MULT = {'الف': 1e3, 'الاف': 1e3, 'الفين': 2e3, 'مليون': 1e6, 'ملايين': 1e6, 'مليونين': 2e6, 'مليار': 1e9, 'مليارين': 2e9}
_UNITS = {norm(k): v for k, v in _UNITS.items()}
_HUND = {norm(k): v for k, v in _HUND.items()}
_MULT = {norm(k): v for k, v in _MULT.items()}
_SUFFIX = {'k': 1e3, 'm': 1e6, 'الف': 1e3, 'مليون': 1e6}

def _numtok(t):
    return re.fullmatch(r'[0-9][0-9,]*(\.[0-9]+)?(k|m)?', t) is not None

def parse_amount(q: str):
    """أول مبلغ في الجملة: أرقام (٥٠ ألف، 1.5 مليون، 50k، 50,000) أو كلمات (خمسين ألف، ثلاثة آلاف ومئتين). None إن لم يوجد."""
    toks = norm(q).split(' ')
    n = len(toks)
    i = 0
    while i < n:
        t = toks[i]
        t0 = t[1:] if t.startswith('و') and len(t) > 2 and (t[1:] in _UNITS or t[1:] in _HUND or t[1:] in _MULT) else t
        start = _numtok(t) or t0 in _UNITS or t0 in _HUND or t0 in _MULT or (t0 in ('نصف', 'ربع') and i + 1 < n and toks[i + 1] in _MULT)
        if not start:
            i += 1; continue
        total = 0.0; cur = 0.0; used = False; half = False; j = i
        while j < n:
            w = toks[j]
            if w == 'و' and j + 1 < n:  # "و" منفصلة
                j += 1; continue
            w2 = w[1:] if w.startswith('و') and len(w) > 2 and (w[1:] in _UNITS or w[1:] in _HUND or w[1:] in _MULT or _numtok(w[1:])) else w
            if _numtok(w2):
                m = re.fullmatch(r'([0-9][0-9,]*(?:\.[0-9]+)?)(k|m)?', w2)
                v = float(m.group(1).replace(',', ''))
                if m.group(2): v *= _SUFFIX[m.group(2)]
                cur += v; used = True
            elif w2 in _UNITS:
                cur += _UNITS[w2]; used = True
            elif w2 in _HUND:
                if w2 in (norm('مئه'), 'ميه', 'مايه') and 2 <= cur <= 9 and cur == int(cur):
                    cur = cur * 100      # «ثلاثة مئة» بكلمتين
                else:
                    cur += _HUND[w2]
                used = True
            elif w2 in ('نصف', 'ربع'):
                half = 0.5 if w2 == 'نصف' else 0.25; used = True
            elif w2 in _MULT:
                m = _MULT[w2]
                if half: total += half * m; half = False
                elif w2 in ('الفين', 'مليونين', 'مليارين'): total += m
                else: total += (cur if cur else 1) * m
                cur = 0; used = True
            elif w2 in (norm('مئه'), 'ميه'):
                cur = (cur or 1) * 100; used = True
            else:
                break
            j += 1
        if used:
            return total + cur
        i += 1
    return None

# ───────── العملات ─────────
_CUR2 = [('ريال سعودي', 'SAR'), ('ريال يمني', 'YER'), ('دينار كويتي', 'KWD'), ('دينار اردني', 'JOD'), ('جنيه مصري', 'EGP'),
         ('جنيه استرليني', 'GBP'), ('ليره سوريه', 'SYP'), ('درهم اماراتي', 'AED')]
_CUR1 = [('دولار', 'USD'), ('usd', 'USD'), ('$', 'USD'), ('سعودي', 'SAR'), ('سعوديه', 'SAR'), ('sar', 'SAR'), ('يمني', 'YER'), ('yer', 'YER'),
         ('يورو', 'EUR'), ('eur', 'EUR'), ('استرليني', 'GBP'), ('gbp', 'GBP'), ('درهم', 'AED'), ('اماراتي', 'AED'), ('aed', 'AED'),
         ('كويتي', 'KWD'), ('kwd', 'KWD'), ('اردني', 'JOD'), ('jod', 'JOD'), ('مصري', 'EGP'), ('egp', 'EGP'), ('سوري', 'SYP'), ('ليره', 'SYP'), ('syp', 'SYP')]

def currency(q: str):
    s = ' ' + norm(q) + ' '
    for k, v in _CUR2:
        if ' ' + k + ' ' in s or (' ' + k) in s: return v
    words = set()
    for t in s.split(' '):
        words |= forms(t)
    for k, v in _CUR1:
        if k == '$':
            if '$' in q: return v
        elif k in words or (' ' + k) in s and len(k) > 3 and k.isascii() is False and any(w.startswith(k) for w in words): return v
    return None

# ───────── الفترات ─────────
_MONTHS = {'يناير': 1, 'كانون الثاني': 1, 'فبراير': 2, 'شباط': 2, 'مارس': 3, 'اذار': 3, 'ابريل': 4, 'نيسان': 4, 'مايو': 5, 'ايار': 5,
           'يونيو': 6, 'حزيران': 6, 'يوليو': 7, 'تموز': 7, 'اغسطس': 8, 'اب': 8, 'سبتمبر': 9, 'ايلول': 9, 'اكتوبر': 10, 'تشرين الاول': 10,
           'نوفمبر': 11, 'تشرين الثاني': 11, 'ديسمبر': 12, 'كانون الاول': 12}

def _ymd(d): return d.strftime('%Y-%m-%d')
def _eom(y, m):
    return (date(y + (m == 12), (m % 12) + 1, 1) - timedelta(days=1))

def week_start(d):
    # الأسبوع يبدأ السبت (weekday(): Mon=0 .. Sat=5)
    return d - timedelta(days=(d.weekday() - 5) % 7)

def parse_range(q: str, now: date):
    """يعيد (from, to, label, prev_from, prev_to) أو None"""
    s = ' ' + norm(q) + ' '
    m = re.search(r'(\d{4}-\d{2}-\d{2}).{0,12}?(\d{4}-\d{2}-\d{2})', s)
    if m:
        a, b = m.group(1), m.group(2)
        if a > b: a, b = b, a
        da, db = date.fromisoformat(a), date.fromisoformat(b)
        span = (db - da).days + 1
        return (a, b, f'{a} → {b}', _ymd(da - timedelta(days=span)), _ymd(da - timedelta(days=1)))
    m = re.search(r'(?:اخر|الاخير[ةه]?|خلال|منذ)\s+(\d+|[^\s]+)\s+(يوم|ايام|اسبوع|اسابيع|شهر|اشهر|شهور)', s)
    if m:
        cnt = parse_amount(m.group(1)) or None
        unit = m.group(2)
        if cnt:
            days = int(cnt) * (1 if unit in ('يوم', 'ايام') else 7 if unit in ('اسبوع', 'اسابيع') else 30)
            f = now - timedelta(days=days - 1)
            return (_ymd(f), _ymd(now), f'آخر {int(cnt)} {unit}', _ymd(f - timedelta(days=days)), _ymd(f - timedelta(days=1)))
    if ' قبل امس ' in s:
        d = now - timedelta(days=2); return (_ymd(d), _ymd(d), 'أمس الأول', _ymd(d - timedelta(days=1)), _ymd(d - timedelta(days=1)))
    if ' امس ' in s or ' البارحه ' in s or ' مبارح ' in s:
        d = now - timedelta(days=1); return (_ymd(d), _ymd(d), 'أمس', _ymd(d - timedelta(days=1)), _ymd(d - timedelta(days=1)))
    if re.search(r' (الاسبوع|اسبوع) (الماضي|السابق|اللي فات|الفائت)', s):
        ws = week_start(now) - timedelta(days=7); we = ws + timedelta(days=6)
        return (_ymd(ws), _ymd(we), 'الأسبوع الماضي', _ymd(ws - timedelta(days=7)), _ymd(ws - timedelta(days=1)))
    if re.search(r' (الشهر|شهر) (الماضي|السابق|اللي فات|الفائت)', s):
        pm = date(now.year - (now.month == 1), 12 if now.month == 1 else now.month - 1, 1)
        e = _eom(pm.year, pm.month)
        ppm = date(pm.year - (pm.month == 1), 12 if pm.month == 1 else pm.month - 1, 1)
        return (_ymd(pm), _ymd(e), 'الشهر الماضي', _ymd(ppm), _ymd(_eom(ppm.year, ppm.month)))
    if re.search(r' (السنه|العام|سنه) (الماضيه|الماضي|السابقه|السابق|الفائته)', s):
        y = now.year - 1
        return (f'{y}-01-01', f'{y}-12-31', f'سنة {y}', f'{y-1}-01-01', f'{y-1}-12-31')
    if re.search(r' (الربع|ربع) ', s) and re.search(r'(الحالي|هذا|هذه|الاخير)', s):
        qs = ((now.month - 1) // 3) * 3 + 1
        f = date(now.year, qs, 1)
        pqs = qs - 3; py = now.year
        if pqs < 1: pqs += 12; py -= 1
        return (_ymd(f), _ymd(now), 'هذا الربع', _ymd(date(py, pqs, 1)), _ymd(_eom(py, pqs + 2)))
    for name, mo in sorted(_MONTHS.items(), key=lambda kv: -len(kv[0])):
        if re.search(r' (في |شهر |لشهر |بشهر )?' + re.escape(name) + r' ', s) and (len(name) > 3 or ' شهر ' + name in s):
            y = now.year if mo <= now.month else now.year - 1
            e = _eom(y, mo)
            pm, py = (mo - 1, y) if mo > 1 else (12, y - 1)
            return (f'{y}-{mo:02d}-01', _ymd(e), f'{name} {y}', f'{py}-{pm:02d}-01', _ymd(_eom(py, pm)))
    if re.search(r' (هذا|هذه|الحالي|الحاليه) (السنه|العام|سنه)| (السنه|العام) ', s) or ' منذ بدايه السنه ' in s:
        return (f'{now.year}-01-01', _ymd(now), 'هذه السنة', f'{now.year-1}-01-01', _ymd(date(now.year - 1, now.month, min(now.day, 28))))
    if re.search(r' (هذا|هذه|الحالي)? ?(الاسبوع|اسبوع) ', s):
        ws = week_start(now)
        return (_ymd(ws), _ymd(now), 'هذا الأسبوع', _ymd(ws - timedelta(days=7)), _ymd(ws - timedelta(days=1)))
    if re.search(r' (الشهر|شهر) ', s):
        f = now.replace(day=1)
        pm = date(now.year - (now.month == 1), 12 if now.month == 1 else now.month - 1, 1)
        return (_ymd(f), _ymd(now), 'هذا الشهر', _ymd(pm), _ymd(_eom(pm.year, pm.month)))
    if ' اليوم ' in s or ' الان ' in s or ' حاليا ' in s:
        return (_ymd(now), _ymd(now), 'اليوم', _ymd(now - timedelta(days=1)), _ymd(now - timedelta(days=1)))
    return None

# ───────── النوايا ─────────
class Intent:
    def __init__(self, id, perm, words=None, phrases=None, minscore=2):
        self.id, self.perm = id, perm
        self.words = {norm(k): v for k, v in (words or {}).items()}
        self.phrases = {norm(k): v for k, v in (phrases or {}).items()}
        self.min = minscore

INTENTS = [
    Intent('sales', 'trade', {'مبيعات': 2, 'مبيع': 2, 'بيع': 1, 'ايرادات': 2, 'ايراد': 2}, {'كم بعت': 3, 'كم بيع': 3, 'كم بعنا': 3}),
    Intent('purchases', 'trade', {'مشتريات': 2, 'شراء': 1}, {'كم اشتريت': 3, 'كم اشترينا': 3}),
    Intent('expenses', 'finance', {'مصروف': 2, 'مصروفات': 2, 'مصاريف': 2, 'نفقات': 2, 'مصروفاتي': 2}, {'كم صرفت': 3, 'كم صرفنا': 3}),
    Intent('profit', 'finance', {'ربح': 2, 'ارباح': 2, 'صافي': 1, 'خساره': 1, 'مكسب': 2}, {'كم ربحت': 3, 'كم ربحنا': 3}),
    Intent('cash', 'finance', {'سيوله': 2, 'صندوق': 2, 'الصندوق': 2, 'نقد': 2, 'نقديه': 2, 'بنك': 1, 'بنوك': 1, 'صناديق': 2}, {'كم في الصندوق': 3, 'كم نقد': 3}),
    Intent('stockvalue', 'inventory', {'مخزون': 1, 'بضاعه': 1}, {'قيمه المخزون': 3, 'قيمه البضاعه': 3, 'اجمالي المخزون': 3}),
    Intent('stockitem', 'inventory', {'كميه': 2, 'متوفر': 2, 'متوفره': 2, 'مخزون': 1, 'باقي': 1, 'موجود': 1, 'سعر': 1, 'تكلفه': 1}, {'كم باقي': 3, 'كم عندي من': 3, 'كم متوفر': 3, 'كم لدي من': 3, 'بكم': 1}),
    Intent('party_balance', 'trade', {'رصيد': 2, 'مديونيه': 2, 'دين': 1}, {'كم علي': 3, 'كم عليه': 3, 'كم عليها': 3, 'كم له': 3, 'كم لها': 3, 'كم لي عند': 3, 'كم يدين': 3, 'كم عليهم': 2, 'كم على': 3, 'كم عنده': 2}),
    Intent('statement', 'trade', {'كشف': 3}, {'كشف حساب': 4}),
    Intent('activity', 'trade', {'حركات': 2, 'عمليات': 2}, {'اخر عمليات': 3, 'اخر حركات': 3, 'اعرض عمليات': 3}),
    Intent('top_debtors', 'trade', {'مدينين': 3, 'المدينين': 3, 'مدينون': 3}, {'عليهم دين': 3, 'اكثر عميل عليه': 4, 'اكثر من عليه دين': 4, 'من عليه دين': 3, 'اكبر دين': 3, 'اكبر مدين': 3}),
    Intent('overdue', 'trade', {'متاخر': 2, 'متاخرات': 3, 'متاخره': 2, 'استحقاق': 2, 'مستحق': 1}, {'لم يسدد': 3, 'لم يدفع': 3, 'ما سدد': 3, 'لم يسددوا': 3, 'تاخر في السداد': 3, 'تجاوز موعد': 3, 'من لم يسدد': 4}),
    Intent('top_customers', 'trade', {}, {'افضل عملاء': 4, 'اكثر عميل شراء': 4, 'اكبر عميل': 3, 'اكثر العملاء': 3, 'افضل زبائن': 4, 'اكبر العملاء': 3, 'اكثر عميل يشتري': 4, 'اكثر زبون': 3}),
    Intent('top_products', 'trade', {}, {'اكثر منتج مبيعا': 4, 'الاكثر مبيعا': 4, 'اكثر الاصناف مبيعا': 4, 'اكثر منتج بيعا': 4, 'اكثر المنتجات مبيعا': 4, 'افضل المنتجات': 3}),
    Intent('profit_products', 'finance', {}, {'اكثر منتج ربح': 4, 'اربح منتج': 4, 'اكثر المنتجات ربح': 4, 'المنتجات الذهبيه': 3}),
    Intent('loss_products', 'finance', {'خاسر': 3, 'خاسره': 3}, {'بخساره': 3, 'منتجات خاسره': 4}),
    Intent('runout', 'inventory', {'ستنفد': 3, 'نفاد': 3, 'ينفد': 3, 'تنفد': 3}, {'اعاده طلب': 3, 'ماذا اشتري': 3, 'احتاج شراء': 3, 'ما الذي ساينفد': 3}),
    Intent('lowstock', 'inventory', {'نواقص': 3, 'ناقص': 2, 'ناقصه': 2}, {'تحت الحد': 3, 'اقل من الحد': 3, 'وصل للحد': 3}),
    Intent('inactive', 'trade', {'خامل': 3, 'خاملين': 3}, {'لم يشتروا': 3, 'عملاء غير نشطين': 4, 'عملاء متوقفين': 4, 'توقفوا عن الشراء': 4, 'لم يشتري': 3}),
    Intent('cashflow', 'finance', {'تدفق': 3, 'تدفقات': 3}, {'داخل وخارج': 3, 'وارد ومنصرف': 3, 'قبض ودفع': 2}),
    Intent('today_summary', 'trade', {'ملخص': 2, 'تجارتي': 2}, {'كيف كانت تجارتي': 4, 'كيف الحال': 1, 'كيف المبيعات': 2}),
    Intent('compare', 'finance', {'قارن': 3, 'مقارنه': 3}, {'لماذا انخفض': 4, 'لماذا زاد': 4, 'لماذا ارتفع': 4, 'ليش نزل': 4, 'لماذا قل': 4, 'ماذا تغير': 3}),
    Intent('trend', 'trade', {'اتجاه': 2, 'تطور': 2, 'يوميا': 2}, {'يوم بيوم': 4, 'يوما بيوم': 4, 'حسب اليوم': 3}),
    Intent('tax', 'finance', {'ضريبه': 3, 'الضريبه': 3}, {'القيمه المضافه': 3, 'ضريبه المبيعات': 3}),
    Intent('installments', 'trade', {'اقساط': 3, 'الاقساط': 3, 'قسط': 2}, {'اقساط مستحقه': 4}),
    Intent('errors', 'finance', {'اخطاء': 3, 'فحص': 2}, {'راجع الحسابات': 3, 'ابحث عن الاخطاء': 4, 'ما الخطا': 3}),
    Intent('suggest', 'any', {'اقترح': 3, 'اقتراحات': 3, 'نصيحه': 3, 'نصائح': 3}, {'ماذا تقترح': 4}),
    Intent('help', 'any', {'مساعده': 3, 'قدراتك': 3}, {'ماذا تستطيع': 4, 'ماذا تفعل': 4, 'ماذا يمكنك': 4, 'كيف استخدمك': 3, 'ما هي اوامرك': 4}),
    Intent('why', 'any', {'مصدر': 2}, {'من اين الرقم': 4, 'كيف حسبت': 4, 'من اين جاء': 4, 'ما مصدر': 4, 'وضح الرقم': 4, 'اشرح الرقم': 4, 'كيف وصلت': 3}),
    Intent('account_balance', 'finance', {}, {'رصيد حساب': 4, 'رصيد الحساب': 4, 'دفتر الاستاذ': 4, 'حركه حساب': 4, 'كشف حساب رقم': 4}),
]

# أوامر تنفيذية — تُطلب دائمًا مع معاينة وتأكيد
ACTIONS = [
    ('add_debt', 'finance', ['اضف على', 'اضيف على', 'سجل على', 'دين على', 'اضافه دين', 'سجل دين على']),
    ('receipt', 'trade', ['اقبض من', 'قبض من', 'استلمت من', 'استلمنا من', 'سند قبض من', 'سدد', 'دفع لي', 'دفع لنا']),
    ('pay_supplier', 'finance', ['ادفع ل', 'سند صرف ل', 'سددت ل', 'سدد ل', 'ادفع للمورد', 'صرف ل']),
    ('expense', 'finance', ['سجل مصروف', 'اضف مصروف', 'اضيف مصروف', 'مصروف جديد', 'صرفت على']),
]

def nal(text: str) -> str:
    """تطبيع للمطابقة بالعبارات: نزع «ال» من أول كل كلمة وألف التنوين الأخيرة"""
    out = []
    for w in text.split(' '):
        if w.startswith('ال') and len(w) > 4: w = w[2:]
        if w.endswith('ا') and len(w) > 3: w = w[:-1]
        out.append(w)
    return ' '.join(out)

def classify(q: str):
    """(intent_id, score) أو (None, 0). كل كلمة في السؤال تُحتسب مرة واحدة لكل نية (أعلى وزن بين أشكالها)."""
    nq = norm(q)
    s = ' ' + nal(nq) + ' '
    best, bs = None, 0
    tokf = [forms(t) for t in nq.split(' ')]
    for it in INTENTS:
        sc = 0
        for fs in tokf:
            sc += max([wt for w, wt in it.words.items() if w in fs] or [0])
        for p, wt in it.phrases.items():
            if (' ' + nal(p) + ' ') in s: sc += wt
        if sc >= it.min and sc > bs: best, bs = it, sc
    return (best.id if best else None, bs)

def action_of(q: str):
    s = ' ' + norm(q) + ' '
    for aid, perm, trig in ACTIONS:
        for tr in trig:
            t = norm(tr)
            if t.endswith(' ل'):
                if re.search(r'(?<!\S)' + re.escape(t) + r'\s?\S', s): return aid
            elif (' ' + t + ' ') in s: return aid
    return None

def perm_of(intent_id):
    for it in INTENTS:
        if it.id == intent_id: return it.perm
    for a, p, _ in ACTIONS:
        if a == intent_id: return p
    return 'any'

# ───────── مطابقة الأسماء التقريبية ─────────
def lev(a: str, b: str) -> int:
    if a == b: return 0
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]

def _name_tokens(name: str):
    out = []
    for w in norm(name).split(' '):
        if w.startswith('ال') and len(w) > 4: w = w[2:]
        if len(w) >= 2: out.append(w)
    return out

def match_parties(q: str, names):
    """names: [(id, name)] → [(score, id, name)] مرتبة تنازليًا؛ التطابق التام للاسم الكامل يغلب الجزئي، وتسامح مع خطأ إملائي واحد."""
    raw = raw_tokens(q)
    qt = []
    for r in raw:
        n = norm(r)
        if r == 'على': continue   # حرف الجر "على" (بألف مقصورة) ليس اسمًا؛ "علي" بالياء قد يكون اسمًا
        for f in forms(n):
            qt.append(f)
    qset = set(qt)
    s = ' ' + ' '.join(norm(r) for r in raw if r != 'على') + ' '
    out = []
    for pid, name in names:
        nn = norm(name)
        sc = 0
        if len(nn) >= 3 and (' ' + nn + ' ') in s: sc += 100 + len(nn)
        for w in _name_tokens(name):
            if w in qset: sc += 10 + len(w)
            elif len(w) >= 4 and any(abs(len(w) - len(x)) <= 1 and len(x) >= 4 and lev(w, x) <= (1 if len(w) < 7 else 2) for x in qset): sc += 6 + len(w)
        if sc > 0: out.append((sc, pid, name))
    out.sort(key=lambda r: (-r[0], r[2]))
    return out
