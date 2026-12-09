package io.ftengage.chat.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.os.Build
import android.view.WindowManager
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.platform.LocalContext
import java.util.function.Consumer

private tailrec fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}

/**
 * Tells the chat about screenshots (Android 14+) and screen recordings (Android 15+) while it is open, and keeps it out
 * of both with FLAG_SECURE when the company turned on "Block screenshots in chat". Older Android gives no signal.
 */
@Composable
internal fun WatchCaptures(block: Boolean, onCapture: (String) -> Unit) {
    val activity = LocalContext.current.activity() ?: return
    DisposableEffect(activity, block) {
        if (block) activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        var shot: Any? = null
        var recording: Consumer<Int>? = null
        if (Build.VERSION.SDK_INT >= 34) {
            val cb = Activity.ScreenCaptureCallback { onCapture("screenshot") }
            runCatching { activity.registerScreenCaptureCallback(activity.mainExecutor, cb); shot = cb }
        }
        if (Build.VERSION.SDK_INT >= 35) {
            var on = false
            val cb = Consumer<Int> { state ->
                val now = state == WindowManager.SCREEN_RECORDING_STATE_VISIBLE
                if (now != on) {
                    on = now
                    onCapture(if (now) "recording_started" else "recording_stopped")
                }
            }
            runCatching {
                val first = activity.windowManager.addScreenRecordingCallback(activity.mainExecutor, cb)
                recording = cb
                if (first == WindowManager.SCREEN_RECORDING_STATE_VISIBLE) cb.accept(first)
            }
        }
        onDispose {
            if (block) activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            if (Build.VERSION.SDK_INT >= 34) (shot as? Activity.ScreenCaptureCallback)?.let { runCatching { activity.unregisterScreenCaptureCallback(it) } }
            if (Build.VERSION.SDK_INT >= 35) recording?.let { runCatching { activity.windowManager.removeScreenRecordingCallback(it) } }
        }
    }
}
