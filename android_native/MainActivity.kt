package PACKAGE_PLACEHOLDER

import android.media.AudioManager
import android.media.ToneGenerator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي
class MainActivity : FlutterActivity() {
    private var tone: ToneGenerator? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "asm/sound").setMethodCallHandler { call, result ->
            try {
                if (tone == null) tone = ToneGenerator(AudioManager.STREAM_MUSIC, 80)
                when (call.method) {
                    "ok" -> tone?.startTone(ToneGenerator.TONE_PROP_ACK, 220)
                    "err" -> tone?.startTone(ToneGenerator.TONE_PROP_NACK, 380)
                    "done" -> tone?.startTone(ToneGenerator.TONE_PROP_PROMPT, 320)
                    else -> tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 50)
                }
                result.success(null)
            } catch (e: Exception) {
                result.success(null)
            }
        }
    }
}
