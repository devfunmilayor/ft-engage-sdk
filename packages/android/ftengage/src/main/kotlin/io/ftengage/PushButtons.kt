package io.ftengage

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.os.Build
import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL

/** A button on an FT.Engage notification: its id, the label shown, and where it opens, if anywhere. */
data class PushButton(val id: String, val label: String, val link: String?)

private val BUTTON_ID = Regex("^[a-z0-9_-]{1,16}$")
private val BUTTON_LINK = Regex("^\\S{1,500}$")

/** The extra that carries the id of the tapped button on the intent that opens the app. */
const val BUTTON_EXTRA = "ft_button"

/** The buttons a notification of ours carries, up to 3. Entries that are not valid are left out. */
fun pushButtons(data: Map<String, String?>): List<PushButton> {
    val raw = data["buttons"] ?: return emptyList()
    if (pushSend(data) == null) return emptyList()
    val list = runCatching { JSONArray(raw) }.getOrNull() ?: return emptyList()
    val out = ArrayList<PushButton>()
    for (i in 0 until list.length()) {
        if (out.size == 3) break
        val entry = list.optJSONObject(i) ?: continue
        val id = entry.opt("id") as? String ?: continue
        val label = entry.opt("label") as? String ?: continue
        if (!BUTTON_ID.matches(id) || label.isBlank() || label.length > 40) continue
        val link = (entry.opt("link") as? String)?.takeIf { BUTTON_LINK.matches(it) }
        out.add(PushButton(id, label, link))
    }
    return out
}

/** Where a tap opens: the tapped button's own link, or the notification's deep link. Null when the push is not ours. */
fun pushTarget(data: Map<String, String?>, button: String? = null): String? {
    if (pushSend(data) == null) return null
    return pushButtons(data).firstOrNull { it.id == button }?.link ?: pushLink(data)
}

internal object PushDrawing {
    fun show(context: Context, data: Map<String, String?>, smallIcon: Int, channelId: String, channelName: String): Boolean {
        val send = pushSend(data) ?: return false
        val title = data["title"]?.takeIf { it.isNotBlank() } ?: return false
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            if (manager.getNotificationChannel(channelId) == null) {
                manager.createNotificationChannel(NotificationChannel(channelId, channelName, NotificationManager.IMPORTANCE_HIGH))
            }
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
        }
        val body = data["body"].orEmpty()
        builder.setSmallIcon(smallIcon).setContentTitle(title).setContentText(body).setAutoCancel(true)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(open(context, data, null, send.hashCode()))
        data["image"]?.let { image(it) }?.let { builder.setLargeIcon(it).setStyle(Notification.BigPictureStyle().bigPicture(it)) }
        pushButtons(data).forEachIndexed { i, b ->
            val icon = Icon.createWithResource(context, smallIcon)
            builder.addAction(Notification.Action.Builder(icon, b.label, open(context, data, b.id, send.hashCode() + i + 1)).build())
        }
        manager.notify(send.hashCode(), builder.build())
        return true
    }

    private fun open(context: Context, data: Map<String, String?>, button: String?, code: Int): PendingIntent? {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        for ((k, v) in data) if (v != null && k != "buttons") launch.putExtra(k, v)
        if (button != null) launch.putExtra(BUTTON_EXTRA, button)
        return PendingIntent.getActivity(context, code, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun image(address: String): Bitmap? {
        if (!address.startsWith("https://")) return null
        return runCatching {
            val connection = URL(address).openConnection() as HttpURLConnection
            connection.connectTimeout = 5_000
            connection.readTimeout = 5_000
            connection.inputStream.use { BitmapFactory.decodeStream(it) }
        }.getOrNull()
    }
}
