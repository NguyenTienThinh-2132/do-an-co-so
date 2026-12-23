package vn.edu.finai.finai

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.speech.RecognizerIntent
import io.flutter.plugin.common.MethodChannel

class TV3SpeechInput(private val activity: Activity) {
    private var pending: MethodChannel.Result? = null

    fun start(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("speechBusy", null, null)
            return
        }
        pending = result
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED) {
            launch()
        } else {
            try {
                activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION)
            } catch (_: SecurityException) {
                takeResult()?.error("microphoneDenied", null, null)
            }
        }
    }

    fun permissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != PERMISSION || pending == null) return
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            launch()
        } else {
            takeResult()?.error("microphoneDenied", null, null)
        }
    }

    @Suppress("DEPRECATION")
    private fun launch() {
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        try {
            activity.startActivityForResult(intent, RECOGNITION)
        } catch (_: ActivityNotFoundException) {
            takeResult()?.error("speechUnavailable", null, null)
        } catch (_: SecurityException) {
            takeResult()?.error("microphoneDenied", null, null)
        }
    }

    fun activityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != RECOGNITION) return
        val result = takeResult() ?: return
        val text = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            ?.firstOrNull()?.trim()
        when {
            resultCode == Activity.RESULT_CANCELED -> result.success(null)
            resultCode == Activity.RESULT_OK && !text.isNullOrEmpty() -> result.success(text)
            else -> result.error("speechFailed", null, null)
        }
    }

    fun close() { takeResult()?.error("speechUnavailable", null, null) }

    private fun takeResult(): MethodChannel.Result? {
        val result = pending
        pending = null
        return result
    }

    private companion object {
        const val PERMISSION = 4302
        const val RECOGNITION = 4303
    }
}
