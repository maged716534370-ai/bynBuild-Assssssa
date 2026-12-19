// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'db.dart';
import 'crypto_box.dart';
import 'google_sync.dart';

class DriveFile {
  final String id, name, created, md5;
  final int size;
  DriveFile(this.id, this.name, this.size, this.created, [this.md5 = '']);
  factory DriveFile.fromJson(Map<String, dynamic> f) => DriveFile('${f['id']}', '${f['name']}', int.tryParse('${f['size']}') ?? 0, '${f['createdTime'] ?? ''}', '${f['md5Checksum'] ?? ''}');
}

class OfflineException implements Exception {
  @override
  String toString() => t('لا يوجد اتصال بالإنترنت.|No internet connection.');
}

class DriveError implements Exception {
  final int status;
  final String body;
  DriveError(this.status, this.body);
  bool get authExpired => status == 401;
  @override
  String toString() {
    if (status == 401) return t('انتهت جلسة Google — سجّل الدخول مجددًا.|Google session expired — sign in again.');
    if (status == 403 && body.contains('accessNotConfigured')) return t('Google Drive API غير مفعّل في مشروع Google Cloud.|Google Drive API is not enabled in your Google Cloud project.');
    if (status == 403 && body.contains('storageQuotaExceeded')) return t('مساحة Google Drive ممتلئة.|Google Drive storage is full.');
    if (status == 403) return t('رُفض الوصول إلى Drive (الصلاحية أو إعداد OAuth).|Drive access denied (permission or OAuth setup).');
    if (status == 404) return t('الملف غير موجود على Drive.|File not found on Drive.');
    if (status == 429) return t('Google يحدّ الطلبات حاليًا؛ أعد المحاولة بعد قليل.|Google is rate-limiting; retry shortly.');
    return 'Drive $status';
  }
}

/// قفل عام: عملية نسخ/مزامنة واحدة في كل مرة (يمنع النسخ المتزامن والرفع الجزئي المتداخل)
class Gate {
  static String? current;
  static Future<T> run<T>(String what, Future<T> Function() f) async {
    if (current != null) throw Exception(t('عملية أخرى قيد التنفيذ ($current). انتظر انتهاءها.|Another operation is running ($current). Wait for it to finish.'));
    current = what;
    try {
      return await f();
    } finally {
      current = null;
    }
  }
}

class _Resp {
  final int status;
  final List<int> body;
  final HttpHeaders headers;
  _Resp(this.status, this.body, this.headers);
}

class DriveApi {
  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _up = 'https://www.googleapis.com/upload/drive/v3/files';
  static const _fields = 'id,name,size,createdTime,md5Checksum';

  static Future<_Resp> _send(String method, String url, {List<int>? body, Map<String, String>? headers}) async {
    var refreshed = false;
    for (var i = 0;; i++) {
      final cl = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final r = await cl.openUrl(method, Uri.parse(url));
        r.headers.set('Authorization', 'Bearer ${await GoogleSync.token(refresh: refreshed)}');
        headers?.forEach((k, v) => r.headers.set(k, v));
        if (body != null) {
          r.headers.contentLength = body.length;
          r.add(body);
        }
        final resp = await r.close().timeout(const Duration(seconds: 180));
        final bb = BytesBuilder(copy: false);
        await for (final ch in resp) {
          bb.add(ch);
        }
        final bytes = bb.takeBytes();
        if (resp.statusCode == 401 && !refreshed) {
          refreshed = true;
          continue;
        }
        if ((resp.statusCode == 429 || resp.statusCode >= 500) && i < 3) {
          await Future<void>.delayed(Duration(seconds: 1 << i));
          continue;
        }
        if (resp.statusCode < 200 || resp.statusCode >= 300) throw DriveError(resp.statusCode, utf8.decode(bytes, allowMalformed: true));
        return _Resp(resp.statusCode, bytes, resp.headers);
      } on SocketException {
        throw OfflineException();
      } on HandshakeException {
        throw OfflineException();
      } on TimeoutException {
        throw OfflineException();
      } finally {
        cl.close(force: true);
      }
    }
  }

  /// كل ملفات appDataFolder (مع ترقيم الصفحات) مع مرشح بادئة الاسم من جهة التطبيق
  static Future<List<DriveFile>> list({String prefix = ''}) async {
    final out = <DriveFile>[];
    String? tok;
    do {
      final url = Uri.https('www.googleapis.com', '/drive/v3/files', {
        'spaces': 'appDataFolder',
        'fields': 'nextPageToken,files($_fields)',
        'orderBy': 'createdTime desc',
        'pageSize': '1000',
        'q': 'trashed=false',
        if (tok != null) 'pageToken': tok,
      }).toString();
      final j = jsonDecode(utf8.decode((await _send('GET', url)).body)) as Map<String, dynamic>;
      for (final f in (j['files'] as List? ?? const [])) {
        final d = DriveFile.fromJson(f as Map<String, dynamic>);
        if (prefix.isEmpty || d.name.startsWith(prefix)) out.add(d);
      }
      tok = j['nextPageToken'] as String?;
    } while (tok != null);
    return out;
  }

  /// يرفع ملفًا ولا يعيد نجاحًا إلا بعد تأكيد Google للحجم وبصمة MD5 (أو يرمي استثناءً).
  static Future<DriveFile> upload(String name, List<int> bytes, {String? replaceId}) async {
    DriveFile f;
    if (bytes.length < 4 * 1024 * 1024) {
      final boundary = 'asmbnd${DateTime.now().microsecondsSinceEpoch}';
      final meta = jsonEncode({'name': name, if (replaceId == null) 'parents': ['appDataFolder']});
      final bb = BytesBuilder()
        ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n'))
        ..add(bytes)
        ..add(utf8.encode('\r\n--$boundary--'));
      final url = replaceId == null ? '$_up?uploadType=multipart&fields=$_fields' : '$_up/$replaceId?uploadType=multipart&fields=$_fields';
      final r = await _send(replaceId == null ? 'POST' : 'PATCH', url, body: bb.toBytes(), headers: {'Content-Type': 'multipart/related; boundary=$boundary'});
      f = DriveFile.fromJson(jsonDecode(utf8.decode(r.body)) as Map<String, dynamic>);
    } else {
      final meta = jsonEncode({'name': name, if (replaceId == null) 'parents': ['appDataFolder']});
      final start = await _send(replaceId == null ? 'POST' : 'PATCH', replaceId == null ? '$_up?uploadType=resumable&fields=$_fields' : '$_up/$replaceId?uploadType=resumable&fields=$_fields',
          body: utf8.encode(meta), headers: {'Content-Type': 'application/json; charset=UTF-8', 'X-Upload-Content-Type': 'application/octet-stream'});
      final loc = start.headers.value('location');
      if (loc == null) throw Exception(t('لم يعطِ Drive رابط الرفع.|Drive returned no upload URL.'));
      final r = await _send('PUT', loc, body: bytes, headers: {'Content-Type': 'application/octet-stream'});
      f = DriveFile.fromJson(jsonDecode(utf8.decode(r.body)) as Map<String, dynamic>);
    }
    if (f.size != bytes.length || (f.md5.isNotEmpty && f.md5 != CryptoBox.md5Hex(bytes))) {
      try {
        if (replaceId == null) await delete(f.id);
      } catch (_) {}
      throw Exception(t('لم يؤكد Google سلامة الملف المرفوع (الحجم/البصمة) — لم يُعتبر الرفع ناجحًا.|Google did not confirm the uploaded file integrity (size/checksum) — upload not counted as successful.'));
    }
    return f;
  }

  static Future<Uint8List> download(DriveFile f) async {
    final r = await _send('GET', '$_api/${f.id}?alt=media');
    final b = Uint8List.fromList(r.body);
    if (f.md5.isNotEmpty && CryptoBox.md5Hex(b) != f.md5) throw Exception(t('الملف المنزَّل تالف (بصمة MD5 لا تطابق).|Downloaded file is corrupt (MD5 mismatch).'));
    return b;
  }

  static Future<void> delete(String id) async {
    try {
      await _send('DELETE', '$_api/$id');
    } on DriveError catch (e) {
      if (e.status != 404) rethrow;
    }
  }
}
