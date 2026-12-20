// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// المحادثة الصوتية: تحويل الكلام إلى نص (speech_to_text) وقراءة الردود (flutter_tts).
// يعمل دون إنترنت فقط إذا كان على الجهاز محرك/حزمة لغة عربية محلية؛ وإلا يستخدم محرك النظام المتاح. لم يُجرَّب على جهاز.
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'db.dart';

enum VoiceState { idle, listening, thinking, speaking }

class AiVoice {
  static final SpeechToText _stt = SpeechToText();
  static final FlutterTts _tts = FlutterTts();
  static final ValueNotifier<VoiceState> state = ValueNotifier(VoiceState.idle);
  static bool _sttReady = false, _ttsReady = false;
  static String? _locale;
  static String lastError = '';

  static Future<bool> _initStt() async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(onError: (e) {
        lastError = e.errorMsg;
        if (state.value == VoiceState.listening) state.value = VoiceState.idle;
      }, onStatus: (s) {
        if ((s == 'done' || s == 'notListening') && state.value == VoiceState.listening) state.value = VoiceState.idle;
      });
      if (_sttReady) {
        final ls = await _stt.locales();
        final want = Cfg.get('voice_locale');
        _locale = ls.where((l) => l.localeId == want).map((l) => l.localeId).firstOrNull ?? ls.where((l) => l.localeId.toLowerCase().startsWith('ar')).map((l) => l.localeId).firstOrNull;
      }
    } catch (e) {
      lastError = '$e';
      _sttReady = false;
    }
    return _sttReady;
  }

  static bool get hasArabic => _locale != null;

  /// يبدأ الاستماع. onText(نص، نهائي؟). يعيد false إن لم يتوفر التعرّف على الصوت أو رُفض الإذن.
  static Future<bool> listen(void Function(String text, bool done) onText) async {
    if (!await _initStt()) return false;
    await stopSpeaking();
    state.value = VoiceState.listening;
    await _stt.listen(
      onResult: (r) {
        onText(r.recognizedWords, r.finalResult);
        if (r.finalResult && state.value == VoiceState.listening) state.value = VoiceState.thinking;
      },
      localeId: _locale,
      listenFor: const Duration(seconds: 40),
      pauseFor: const Duration(seconds: 3),
      listenOptions: SpeechListenOptions(partialResults: true, onDevice: Cfg.on('voice_ondevice', false), cancelOnError: true),
    );
    return true;
  }

  static Future<void> stopListening() async {
    try {
      await _stt.stop();
    } catch (e) {
      lastError = '$e';
    }
    if (state.value == VoiceState.listening) state.value = VoiceState.idle;
  }

  static Future<void> _initTts() async {
    if (_ttsReady) return;
    await _tts.awaitSpeakCompletion(true);
    _tts.setCompletionHandler(() => state.value = VoiceState.idle);
    _tts.setCancelHandler(() => state.value = VoiceState.idle);
    _tts.setErrorHandler((m) {
      lastError = '$m';
      state.value = VoiceState.idle;
    });
    _ttsReady = true;
  }

  /// نص صالح للنطق: بلا رموز وسطور المصدر، ومبالغ بلا فواصل آلاف حتى تُنطق كرقم واحد.
  static String speakable(String s) {
    final lines = s.split('\n').where((l) => !RegExp(r'^\s*(📎|🗓|💱|🌐)').hasMatch(l)).join('. ');
    return lines.replaceAllMapped(RegExp(r'(?<=\d),(?=\d{3})'), (_) => '').replaceAll(RegExp(r'[•📚✓→↔|*_#]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static Future<void> speak(String text) async {
    final s = speakable(text);
    if (s.isEmpty) return;
    await _initTts();
    try {
      await _tts.setLanguage(Cfg.get('tts_lang', 'ar'));
      await _tts.setSpeechRate(Cfg.num('tts_rate', 0.5).clamp(0.1, 1.0).toDouble());
      await _tts.setVolume(Cfg.num('tts_volume', 1.0).clamp(0.0, 1.0).toDouble());
      final v = Cfg.get('tts_voice');
      if (v.isNotEmpty) {
        final all = await voices();
        final m = all.where((e) => e['name'] == v).firstOrNull;
        if (m != null) await _tts.setVoice(m);
      }
      state.value = VoiceState.speaking;
      await _tts.speak(s);
    } catch (e) {
      lastError = '$e';
    }
    if (state.value == VoiceState.speaking) state.value = VoiceState.idle;
  }

  static Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (e) {
      lastError = '$e';
    }
    if (state.value == VoiceState.speaking) state.value = VoiceState.idle;
  }

  /// الأصوات العربية المتاحة على الجهاز.
  static Future<List<Map<String, String>>> voices() async {
    try {
      final raw = await _tts.getVoices as List?;
      return (raw ?? []).map((e) => (e as Map).map((k, v) => MapEntry('$k', '$v'))).where((m) => (m['locale'] ?? '').toLowerCase().startsWith('ar')).toList();
    } catch (e) {
      return [];
    }
  }
}
