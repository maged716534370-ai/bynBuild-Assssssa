// © 2026 ASM Arabic Accountant — Developed by: عصام ماجد رشاد حمود المليكي. All Rights Reserved.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'analytics.dart';
import 'db.dart';
import 'engine.dart';

/// عميل خادم ASM WhatsApp الخلفي (جسر Meta Cloud API). لا يحمل أي سر من Meta؛ فقط عنوان الخادم ومفتاح التطبيق.
class WaApi {
  static String get base => Cfg.get('wa_url').trim().replaceAll(RegExp(r'/+$'), '');
  static bool get configured => Cfg.on('wa_api_on', true) && base.isNotEmpty && Cfg.get('wa_key').isNotEmpty;

  static Future<Map<String, dynamic>> _call(String method, String path, {Object? body, int secs = 40}) async {
    if (!base.startsWith('https://') && !base.startsWith('http://localhost') && !base.startsWith('http://127.0.0.1')) {
      throw Exception(t('عنوان الخادم يجب أن يبدأ بـ https://|Server URL must start with https://'));
    }
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final r = await c.openUrl(method, Uri.parse('$base$path'));
      r.headers.set('x-api-key', Cfg.get('wa_key'));
      r.headers.set('Accept', 'application/json');
      if (body != null) {
        final b = utf8.encode(jsonEncode(body));
        r.headers.contentType = ContentType.json;
        r.headers.contentLength = b.length;
        r.add(b);
      }
      final resp = await r.close().timeout(Duration(seconds: secs));
      final text = await resp.transform(utf8.decoder).join();
      Map<String, dynamic> j;
      try {
        j = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {
        j = {'raw': text};
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) throw Exception('${resp.statusCode}: ${j['error'] ?? text}');
      return j;
    } finally {
      c.close(force: true);
    }
  }

  static Future<Map<String, dynamic>> health() => _call('GET', '/health', secs: 15);
  static Future<Map<String, dynamic>> status() => _call('GET', '/status', secs: 25);

  // ── مساعدات محلية ──
  static String digits(String p) => Wa.phone(p);

  static Future<int?> partyFor(String phone) async {
    final tail = phone.length > 8 ? phone.substring(phone.length - 8) : phone;
    for (final p in await DB.db.query('parties', columns: ['id', 'phone'], where: "deleted=0 AND phone IS NOT NULL AND phone!=''")) {
      final d = digits('${p['phone']}');
      if (d == phone || (d.length >= 8 && d.endsWith(tail))) return p['id'] as int;
    }
    return null;
  }

  static Future<void> touchConv(String phone, {String? name, int? partyId, String? text, String? at, bool unread = false, String source = 'api'}) async {
    final db = DB.db;
    final r = await db.query('wa_conv', where: 'phone=?', whereArgs: [phone]);
    final pid = partyId ?? await partyFor(phone);
    final when = at ?? nowStr();
    if (r.isEmpty) {
      await db.insert('wa_conv', {'phone': phone, 'party_id': pid, 'name': name, 'source': source, 'unread': unread ? 1 : 0, 'last_at': when, 'last_text': text ?? ''});
    } else {
      final cur = r.first;
      await db.update(
          'wa_conv',
          {
            if (pid != null && cur['party_id'] == null) 'party_id': pid,
            if (name != null && '${cur['name'] ?? ''}'.isEmpty) 'name': name,
            'unread': nz(cur['unread']).toInt() + (unread ? 1 : 0),
            if (text != null) 'last_text': text,
            'last_at': when,
          },
          where: 'phone=?',
          whereArgs: [phone]);
    }
  }

  static Future<Rw> _row(int id) async => (await DB.db.query('wa_msgs', where: 'id=?', whereArgs: [id])).first;

  static Future<Rw> _deliver(int id, Future<Map<String, dynamic>> Function() f) async {
    try {
      final j = await f();
      final m = j['message'] as Map<String, dynamic>;
      await DB.db.update('wa_msgs', {'status': m['status'], 'error': m['error'], 'wa_id': m['wa_id'], 'rev': m['rev']}, where: 'id=?', whereArgs: [id]);
    } catch (e) {
      await DB.db.update('wa_msgs', {'status': 'pending', 'error': e.toString().replaceFirst('Exception: ', '')}, where: 'id=?', whereArgs: [id]);
    }
    return _row(id);
  }

  static Future<int> _queue(String ph, String kind, String body, {int? partyId, String? filename, String? ref0}) async {
    final ref = ref0 ?? 'a${DateTime.now().microsecondsSinceEpoch}';
    final id = await DB.db.insert('wa_msgs', {
      'phone': ph, 'party_id': partyId ?? await partyFor(ph), 'direction': 'out', 'source': 'api', 'kind': kind, 'body': body, 'filename': filename,
      'status': 'queued', 'ref': ref, 'at': nowStr(), 'user': Session.name,
    });
    await touchConv(ph, text: body.isEmpty ? '[$kind]' : body, partyId: partyId);
    return id;
  }

  static Future<Rw> sendText(String phone, String text, {int? partyId, String? ref}) async {
    final ph = digits(phone);
    if (ph.isEmpty) throw Exception(t('لا يوجد رقم هاتف|No phone number'));
    if (ref != null) {
      final ex = await DB.db.query('wa_msgs', where: 'ref=?', whereArgs: [ref]);
      if (ex.isNotEmpty) return ex.first; // نفس المرجع أُرسل/وُضع في الطابور سابقًا: منع التكرار
    }
    final id = await _queue(ph, 'text', text, partyId: partyId, ref0: ref);
    final msgRef = '${(await _row(id))['ref']}';
    return _deliver(id, () => _call('POST', '/send', body: {'to': ph, 'text': text, 'client_ref': msgRef}));
  }

  static Future<Rw> sendMedia(String phone, String filename, String mime, Uint8List bytes, {String caption = '', int? partyId}) async {
    final ph = digits(phone);
    if (ph.isEmpty) throw Exception(t('لا يوجد رقم هاتف|No phone number'));
    final id = await _queue(ph, mime.startsWith('image/') ? 'image' : 'document', caption, partyId: partyId, filename: filename);
    final ref = '${(await _row(id))['ref']}';
    return _deliver(id, () => _call('POST', '/send-media', secs: 120, body: {'to': ph, 'filename': filename, 'mime': mime, 'base64': base64Encode(bytes), 'caption': caption, 'client_ref': ref}));
  }

  static Future<Rw> sendTemplate(String phone, String template, String lang, List<String> params, {int? partyId}) async {
    final ph = digits(phone);
    if (ph.isEmpty) throw Exception(t('لا يوجد رقم هاتف|No phone number'));
    final id = await _queue(ph, 'template', '[template:$template]', partyId: partyId);
    final ref = '${(await _row(id))['ref']}';
    return _deliver(
        id,
        () => _call('POST', '/send-template', body: {
              'to': ph, 'template': template, 'language': lang, 'client_ref': ref,
              if (params.isNotEmpty) 'components': [{'type': 'body', 'parameters': [for (final p in params) {'type': 'text', 'text': p}]}],
            }));
  }

  /// إعادة محاولة رسالة معلقة/فاشلة بعد موافقة المستخدم. المعلقة تُعاد بنفس المرجع (آمن ضد التكرار)، والفاشلة بمرجع جديد.
  static Future<Rw> resend(int id) async {
    final m = await _row(id);
    final failed = m['status'] == 'failed';
    final ref = failed ? 'r${DateTime.now().microsecondsSinceEpoch}' : '${m['ref']}';
    if (failed) await DB.db.update('wa_msgs', {'ref': ref, 'status': 'queued', 'error': null}, where: 'id=?', whereArgs: [id]);
    final ph = '${m['phone']}';
    if (m['kind'] != 'text') throw Exception(t('أعد إرسال المستند من شاشته الأصلية (الفاتورة/الكشف)|Re-send documents from their original screen'));
    return _deliver(id, () => _call('POST', '/send', body: {'to': ph, 'text': '${m['body']}', 'client_ref': ref}));
  }

  /// يوثّق إرسالًا عبر رابط wa.me (يفتح واتساب والمستخدم يضغط إرسال)
  static Future<void> logLink(String phone, String text, {int? partyId, String kind = 'text'}) async {
    final ph = digits(phone);
    await DB.db.insert('wa_msgs', {'phone': ph, 'party_id': partyId ?? await partyFor(ph), 'direction': 'out', 'source': 'link', 'kind': kind, 'body': text, 'status': 'opened', 'at': nowStr(), 'user': Session.name});
    await touchConv(ph, text: text, partyId: partyId, source: 'link');
  }

  static Future<int> pull() async {
    var rev = Cfg.num('wa_rev', 0).toInt();
    var n = 0;
    for (var guard = 0; guard < 20; guard++) {
      final j = await _call('GET', '/messages?after_rev=$rev&limit=200');
      final list = ((j['messages'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (list.isEmpty) break;
      for (final m in list) {
        await _apply(m);
        final r = (m['rev'] as num).toInt();
        if (r > rev) rev = r;
        n++;
      }
      if (list.length < 200) break;
    }
    await Cfg.set('wa_rev', '$rev');
    await Cfg.set('wa_last_sync', nowStr());
    return n;
  }

  static Future<void> _apply(Map<String, dynamic> m) async {
    final db = DB.db;
    final ph = '${m['phone']}';
    final wa = m['wa_id'];
    final ref = m['client_ref'];
    List<Rw> ex = [];
    if (wa != null) ex = await db.query('wa_msgs', where: 'wa_id=?', whereArgs: [wa]);
    if (ex.isEmpty && ref != null) ex = await db.query('wa_msgs', where: 'ref=?', whereArgs: [ref]);
    final data = {'status': m['status'], 'error': m['error'], 'wa_id': wa, 'rev': m['rev']};
    if (ex.isNotEmpty) {
      await db.update('wa_msgs', data, where: 'id=?', whereArgs: [ex.first['id']]);
      return;
    }
    final isIn = m['direction'] == 'in';
    final at = DateTime.fromMillisecondsSinceEpoch((m['ts'] as num).toInt() * 1000).toString().substring(0, 19);
    await db.insert('wa_msgs', {...data, 'phone': ph, 'party_id': await partyFor(ph), 'direction': m['direction'], 'source': 'api', 'kind': m['kind'], 'body': m['body'], 'filename': m['filename'], 'media_id': m['media_id'], 'ref': ref, 'at': at, 'user': isIn ? '' : 'api'}, conflictAlgorithm: ConflictAlgorithm.ignore);
    await touchConv(ph, name: m['name'] as String?, text: '${m['body'] ?? ''}'.isEmpty ? '[${m['kind']}]' : '${m['body']}', at: at, unread: isIn);
  }

  /// يطبّق قائمة إلغاء الاشتراك القادمة من الخادم (كلمة STOP/إلغاء الاشتراك) على موافقات التسويق
  static Future<int> applyOptOuts() async {
    final j = await _call('GET', '/optouts', secs: 20);
    var n = 0;
    for (final o in ((j['optouts'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      final pid = await partyFor('${o['phone']}');
      if (pid != null) {
        await setOptIn(pid, false, source: 'stop-keyword');
        n++;
      }
    }
    return n;
  }

  static Future<int> purgeOld() async {
    final days = Cfg.num('wa_retention', 0).toInt();
    if (days <= 0) return 0;
    final cut = DateTime.now().subtract(Duration(days: days)).toString().substring(0, 19);
    return DB.db.delete('wa_msgs', where: 'at<?', whereArgs: [cut]);
  }

  static Future<void> wipe() async {
    for (final tb in ['wa_msgs', 'wa_conv', 'wa_rcpt', 'wa_campaigns', 'wa_links']) {
      await DB.db.delete(tb);
    }
    await Cfg.set('wa_rev', '0');
    await DB.audit(DB.db, 'wa_wipe', 'all', '');
  }

  static Future<bool> optedIn(int partyId) async {
    final r = await DB.db.query('wa_optin', where: 'party_id=?', whereArgs: [partyId]);
    return r.isNotEmpty && r.first['marketing'] == 1;
  }

  static Future<void> setOptIn(int partyId, bool on, {String source = 'manual'}) async {
    await DB.db.insert('wa_optin', {'party_id': partyId, 'marketing': on ? 1 : 0, 'at': nowStr(), 'source': source}, conflictAlgorithm: ConflictAlgorithm.replace);
    await DB.audit(DB.db, 'wa_optin', '$partyId', '${on ? 'on' : 'off'} ($source)');
  }
}

// ───────────────────────── القوالب الداخلية ─────────────────────────
class WaTpl {
  static const vars = ['customer_name', 'business_name', 'invoice_number', 'amount', 'currency', 'date', 'due_date', 'remaining_balance', 'product_name', 'product_price'];

  static String fill(String text, Map<String, String> v) {
    var s = text;
    v.forEach((k, val) => s = s.replaceAll('{$k}', val));
    return s;
  }

  static Map<String, String> base({String name = '', String invoice = '', String amount = '', String cur = '', String due = '', String remaining = '', String product = '', String price = ''}) => {
        'customer_name': name, 'business_name': Cfg.get('company'), 'invoice_number': invoice, 'amount': amount, 'currency': cur.isEmpty ? Cur.base : cur,
        'date': today(), 'due_date': due, 'remaining_balance': remaining, 'product_name': product, 'product_price': price,
      };

  static const seeds = <List<String>>[
    ['ترحيب|Welcome', 'general', 'مرحبًا {customer_name}، أهلًا بك في {business_name}. يسعدنا خدمتك.', 'Hello {customer_name}, welcome to {business_name}. We are happy to serve you.'],
    ['شكر بعد الشراء|Thank you', 'general', 'شكرًا لك {customer_name} على الشراء من {business_name}. نتمنى لك تجربة ممتازة.', 'Thank you {customer_name} for shopping at {business_name}.'],
    ['تأكيد طلب|Order confirmation', 'order', 'تم تأكيد طلبك يا {customer_name}. سنوافيك بالتفاصيل قريبًا. {business_name}', 'Your order is confirmed, {customer_name}. {business_name}'],
    ['تأكيد فاتورة|Invoice confirmation', 'invoice', 'مرحبًا {customer_name}، فاتورتك رقم {invoice_number} بمبلغ {amount} {currency} بتاريخ {date}. المتبقي: {remaining_balance} {currency}.', 'Hello {customer_name}, invoice {invoice_number} for {amount} {currency} dated {date}. Remaining: {remaining_balance} {currency}.'],
    ['إرسال كشف حساب|Account statement', 'statement', 'مرحبًا {customer_name}، نرسل لك كشف حسابك لدى {business_name}. الرصيد الحالي: {remaining_balance} {currency}.', 'Hello {customer_name}, here is your statement from {business_name}. Balance: {remaining_balance} {currency}.'],
    ['تذكير بدين|Debt reminder', 'debt', 'مرحبًا {customer_name}، نذكّرك بأن المتبقي عليك {remaining_balance} {currency}. نرجو السداد في أقرب وقت. {business_name}', 'Hello {customer_name}, a reminder that the outstanding balance is {remaining_balance} {currency}. {business_name}'],
    ['تذكير بموعد السداد|Due date reminder', 'debt', 'مرحبًا {customer_name}، موعد سداد {amount} {currency} هو {due_date}. شكرًا لتعاونك.', 'Hello {customer_name}, {amount} {currency} is due on {due_date}. Thank you.'],
    ['استلام دفعة|Payment received', 'payment', 'استلمنا دفعتك {amount} {currency} يا {customer_name}. المتبقي: {remaining_balance} {currency}. شكرًا لك.', 'We received your payment of {amount} {currency}, {customer_name}. Remaining: {remaining_balance} {currency}.'],
    ['توفر منتج جديد|New product', 'marketing', 'جديدنا في {business_name}: {product_name} بسعر {product_price} {currency}. تواصل معنا للطلب.', 'New at {business_name}: {product_name} for {product_price} {currency}. Contact us to order.'],
    ['إعلان تخفيض|Sale announcement', 'marketing', 'تخفيضات خاصة في {business_name} على {product_name}! السعر الآن {product_price} {currency}.', 'Special sale at {business_name} on {product_name}! Now {product_price} {currency}.'],
    ['عرض خاص|Special offer', 'marketing', 'عرض خاص لك يا {customer_name}: {product_name} بسعر {product_price} {currency} لفترة محدودة.', 'Special offer for you {customer_name}: {product_name} at {product_price} {currency}, limited time.'],
    ['اعتذار|Apology', 'general', 'نعتذر لك يا {customer_name} عن أي إزعاج، ونعمل على حل الأمر فورًا. {business_name}', 'We apologize for any inconvenience, {customer_name}. {business_name}'],
    ['متابعة العميل|Follow-up', 'general', 'مرحبًا {customer_name}، نود الاطمئنان على طلبك ومعرفة إن احتجت أي مساعدة. {business_name}', 'Hello {customer_name}, just checking if you need any help with your order. {business_name}'],
    ['تأكيد استلام الطلب|Order received', 'order', 'استلمنا طلبك يا {customer_name} وبدأنا تجهيزه. {business_name}', 'We received your order, {customer_name}, and started preparing it. {business_name}'],
    ['تغيير سعر|Price change', 'marketing', 'إشعار: تغيّر سعر {product_name} ليصبح {product_price} {currency}. {business_name}', 'Notice: the price of {product_name} is now {product_price} {currency}. {business_name}'],
    ['متابعة الشحن|Delivery follow-up', 'order', 'مرحبًا {customer_name}، طلبك في الطريق إليك. سنبلغك عند الوصول. {business_name}', 'Hello {customer_name}, your order is on its way. {business_name}'],
  ];

  static Future<void> seedIfEmpty() async {
    final n = nz((await DB.db.rawQuery('SELECT COUNT(*) n FROM wa_templates')).first['n']);
    if (n > 0) return;
    for (final s in seeds) {
      await DB.db.insert('wa_templates', {'name': t(s[0]), 'category': s[1], 'lang': lang, 'body': lang == 'ar' ? s[2] : s[3], 'builtin': 1});
    }
  }
}

// ───────────────────────── مساعد واتساب المحلي (قواعد) ─────────────────────────
class WaAi {
  static String _n(String s) => AiEngine.norm(s);

  static String intent(String text) {
    final q = _n(text);
    bool h(List<String> k) => k.any((e) => q.contains(_n(e)));
    if (h(['شكوى', 'مشكله', 'سيء', 'تاخر', 'مو راضي', 'complaint', 'problem'])) return 'complaint';
    if (h(['دفعت', 'حواله', 'سداد', 'تحويل', 'paid', 'payment', 'transfer'])) return 'payment';
    if (h(['اريد', 'ابغى', 'ابي', 'اطلب', 'طلب', 'order', 'buy', 'i want'])) return 'purchase';
    if (h(['سعر', 'بكم', 'كم سعر', 'price', 'how much'])) return 'price';
    if (h(['متوفر', 'موجود', 'available', 'in stock'])) return 'availability';
    if (h(['مرحبا', 'السلام', 'اهلا', 'hello', 'hi'])) return 'greeting';
    return 'other';
  }

  static String intentLabel(String i) => const {
        'complaint': 'شكوى|Complaint', 'payment': 'دفع/سداد|Payment', 'purchase': 'طلب شراء محتمل|Possible purchase', 'price': 'استفسار سعر|Price inquiry',
        'availability': 'استفسار توفر|Availability inquiry', 'greeting': 'تحية|Greeting', 'other': 'عام|General',
      }[i] ?? i;

  /// منتجات مذكورة في النص بالاسم الكامل أو بكل كلماته الطويلة، مع كمية مقترحة
  static Future<List<Map<String, Object?>>> products(String text) async {
    final q = _n(text);
    final out = <Map<String, Object?>>[];
    for (final p in await DB.db.query('products', where: 'deleted=0')) {
      final name = _n('${p['name']}');
      if (name.length < 2) continue;
      final words = name.split(RegExp(r'\s+')).where((w) => w.length >= 3).toList();
      final hit = q.contains(name) || (words.isNotEmpty && words.every((w) => q.contains(w)));
      if (!hit) continue;
      final i = q.indexOf(words.isNotEmpty ? words.first : name);
      final seg = q.substring(i < 0 ? 0 : (i - 12 < 0 ? 0 : i - 12), q.length < (i < 0 ? 0 : i) + 24 ? q.length : (i < 0 ? 0 : i) + 24);
      final m = RegExp(r'([0-9٠-٩]+)').firstMatch(seg);
      final qty = m == null ? 1.0 : (dn(m.group(1)!) <= 0 ? 1.0 : dn(m.group(1)!));
      final stock = nz((await DB.db.rawQuery('SELECT IFNULL(SUM(qty),0) q FROM moves WHERE product_id=?', [p['id']])).first['q']);
      out.add({'id': p['id'], 'name': p['name'], 'price': nz(p['price']), 'qty': qty, 'stock': stock, 'service': p['kind'] == 'service'});
    }
    return out;
  }

  static Future<String> localReply(String name, String lastIn) async {
    final i = intent(lastIn);
    final ps = await products(lastIn);
    final hi = name.isEmpty ? '' : '$name، ';
    switch (i) {
      case 'price':
      case 'availability':
        if (ps.isNotEmpty) {
          final p = ps.first;
          final av = p['service'] == true ? '' : (nz(p['stock']) > 0 ? ' ${t('متوفر حاليًا (الكمية ${fmt(nz(p['stock']))})|In stock (${fmt(nz(p['stock']))})')}.' : ' ${t('غير متوفر حاليًا.|Currently out of stock.')}');
          return '$hi${t('سعر|Price of')} ${p['name']}: ${fmt(nz(p['price']))} ${Cur.base}.$av';
        }
        return '$hi${t('أخبرنا باسم المنتج وسنوافيك بسعره وتوفره.|Tell us the product name and we will send its price and availability.')}';
      case 'purchase':
        return ps.isEmpty ? '$hi${t('يسعدنا خدمتك! ما المنتج والكمية المطلوبة؟|Happy to help! Which product and quantity?')}' : '$hi${t('تمام، سنجهّز لك:|Sure, we will prepare:')} ${ps.map((p) => '${p['name']} × ${fmt(nz(p['qty']))}').join('، ')}. ${t('هل تؤكد الطلب؟|Do you confirm?')}';
      case 'payment':
        return '$hi${t('شكرًا لك، سنتحقق من الدفعة ونؤكد لك فور استلامها.|Thank you, we will verify the payment and confirm.')}';
      case 'complaint':
        return '$hi${t('نعتذر عن ذلك، أخبرنا بالتفاصيل لنحل الأمر فورًا.|We apologize; please share details so we can fix it right away.')}';
      case 'greeting':
        return '$hi${t('أهلًا وسهلًا! كيف نخدمك؟|Welcome! How can we help?')}';
    }
    return '$hi${t('شكرًا لتواصلك، كيف نستطيع مساعدتك؟|Thanks for contacting us, how can we help?')}';
  }

  static Future<String> summary(List<Rw> msgs) async {
    if (msgs.isEmpty) return t('لا رسائل.|No messages.');
    final inn = msgs.where((m) => m['direction'] == 'in').toList();
    final out = msgs.length - inn.length;
    final last = inn.isEmpty ? '' : '${inn.last['body'] ?? ''}';
    final intents = <String, int>{};
    for (final m in inn) {
      final i = intent('${m['body'] ?? ''}');
      if (i != 'other') intents[i] = (intents[i] ?? 0) + 1;
    }
    final ps = <String>{};
    for (final m in inn) {
      for (final p in await products('${m['body'] ?? ''}')) {
        ps.add('${p['name']}');
      }
    }
    return '${t('عدد الرسائل|Messages')}: ${msgs.length} (${t('واردة|in')} ${inn.length}، ${t('صادرة|out')} $out)\n'
        '${t('آخر رسالة من العميل|Last customer message')}: ${last.isEmpty ? '-' : last}\n'
        '${t('الاهتمامات المكتشفة|Detected topics')}: ${intents.isEmpty ? '-' : intents.keys.map((k) => t(intentLabel(k))).join('، ')}\n'
        '${t('منتجات مذكورة|Products mentioned')}: ${ps.isEmpty ? '-' : ps.join('، ')}';
  }
}
