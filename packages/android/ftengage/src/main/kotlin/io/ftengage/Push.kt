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

/** The support chat a notification is about (a reply while the chat screen was closed), or null. */
fun chatPushConversation(data: Map<String, String?>): String? =
    data["conversationId"]?.takeIf { data["ftengage_type"] == "chat" && Regex("^[0-9a-fA-F-]{36}$").matches(it) }

object FtEngagePush {
    /**
     * Called with the chat's id when the person taps a support chat reply, so the app can show its chat screen, for
     * example `EngageChatScreen(chat)` from the ft-engage-android-chat module. Set it once, in `Application.onCreate`.
     */
    @Volatile
    @JvmStatic
    var onChatOpened: ((String) -> Unit)? = null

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
        val link = engage.pushOpened(data, extras.getString(BUTTON_EXTRA))
        chatPushConversation(data)?.let { chat ->
            onChatOpened?.invoke(chat)
            return null
        }
        return link
    }

    /**
     * Draws a push of ours that came as data, with its image and buttons, from `onMessageReceived`. Pushes with
     * buttons come as data when `EngageConfig(pushButtons = true)`. Returns false when the message is not ours.
     */
    fun show(context: Context, data: Map<String, String?>, smallIcon: Int, channelId: String = "ftengage", channelName: String = "Notifications"): Boolean =
        PushDrawing.show(context, data, smallIcon, channelId, channelName)
}
