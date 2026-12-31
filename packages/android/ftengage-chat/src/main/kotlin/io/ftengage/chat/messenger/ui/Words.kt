package io.ftengage.chat.messenger.ui

import io.ftengage.chat.messenger.CallItem
import io.ftengage.chat.parseTime
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

internal object Words {
    fun clock(d: Date): String = SimpleDateFormat("HH:mm", Locale.getDefault()).format(d)

    fun listTime(at: String, now: Date = Date()): String {
        if (at.isEmpty()) return ""
        val then = parseTime(at)
        fun day(d: Date) = Calendar.getInstance().apply {
            time = d
            set(Calendar.HOUR_OF_DAY, 12); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val ago = Math.round((day(now) - day(then)) / 86_400_000.0)
        return when {
            ago <= 0 -> clock(then)
            ago == 1L -> "Yesterday"
            ago < 7 -> SimpleDateFormat("EEE", Locale.getDefault()).format(then)
            else -> SimpleDateFormat("d MMM", Locale.getDefault()).format(then)
        }
    }

    fun spoken(seconds: Int) = if (seconds < 60) "$seconds s" else "${seconds / 60} min ${"%02d".format(seconds % 60)} s"

    fun timer(seconds: Long) = "${seconds / 60}:${"%02d".format(seconds % 60)}"

    fun callName(c: CallItem) = c.agentName ?: "Support line"

    fun callLine(c: CallItem): String {
        val word = when (c.direction) {
            "missed" -> "Missed"
            "dialled" -> "Dialled"
            else -> "Received"
        }
        c.seconds?.let { return "$word, ${spoken(it)}" }
        return when {
            c.reason == "no_answer" && c.direction == "dialled" -> "$word, no answer"
            c.reason == "declined" -> "$word, declined"
            c.reason == "cancelled" && c.direction == "dialled" -> "$word, cancelled"
            else -> word
        }
    }
}
