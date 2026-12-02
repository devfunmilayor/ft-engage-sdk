package io.ftengage

import android.app.NotificationManager
import android.content.Context
import android.content.Intent

/** Whether this device allows notifications. */
enum class PushStatus(val wire: String) { GRANTED("granted"), DENIED("denied"), UNKNOWN("unknown") }

/** The FT.Engage send a notification belongs to, or null when it is not one of ours or is a silent uninstall check. */
fun pushSend(data: Map<String, String?>): String? {
    if (data.containsKey("probe")) return null
    return data["stepId"]?.takeIf { it.isNotEmpty() && it.length <= 64 }
}

object FtEngagePush {
    /** Reads whether the app may show notifications. */
    fun status(context: Context): PushStatus {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return PushStatus.UNKNOWN
        return if (manager.areNotificationsEnabled()) PushStatus.GRANTED else PushStatus.DENIED
    }

    /** Reports the current permission with the token, for example from `FirebaseMessagingService.onNewToken`. */
    fun sync(engage: FtEngage, context: Context, token: String?) = engage.setPush(status(context), token)

    /**
     * Reports a tap on one of our notifications from the intent that opened the app, including the button tapped,
     * and returns where to go: the button's link or the campaign's deep link, if any.
     */
    fun openedFrom(engage: FtEngage, intent: Intent?): String? {
        val extras = intent?.extras ?: return null
        val data = extras.keySet().filter { it != BUTTON_EXTRA }.associateWith { extras.getString(it) }
        return engage.pushOpened(data, extras.getString(BUTTON_EXTRA))
    }

    /**
     * Draws a push of ours that came as data, with its image and buttons, from `onMessageReceived`. Pushes with
     * buttons come as data when `EngageConfig(pushButtons = true)`. Returns false when the message is not ours.
     */
    fun show(context: Context, data: Map<String, String?>, smallIcon: Int, channelId: String = "ftengage", channelName: String = "Notifications"): Boolean =
        PushDrawing.show(context, data, smallIcon, channelId, channelName)
}
