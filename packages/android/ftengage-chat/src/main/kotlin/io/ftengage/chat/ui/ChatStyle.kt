package io.ftengage.chat.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DoneAll
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.ftengage.chat.ChatConversation
import io.ftengage.chat.ChatMessage
import java.text.DateFormat
import java.util.Date

internal val ratingFaces = listOf("😠", "😕", "😐", "🙂", "😍")
internal val ratingWords = listOf("Very bad", "Bad", "Okay", "Good", "Loved it")
internal val notoCodes = listOf("1f620", "1f615", "1f610", "1f642", "1f60d")

internal class ChatPalette(hex: String?, val dark: Boolean) {
    val accent: Color = hex?.takeIf { Regex("^#[0-9a-fA-F]{6}$").matches(it) }?.let { Color(0xFF000000 or it.substring(1).toLong(16)) } ?: Color(0xFF0E7C66)
    val bg = if (dark) Color(0xFF0E1014) else Color(0xFFF5F6F8)
    val card = if (dark) Color(0xFF16181D) else Color.White
    val ink = if (dark) Color(0xFFF2F3F5) else Color(0xFF0A0B0E)
    val muted = if (dark) Color(0xFFA7ADB8) else Color(0xFF5A606B)
    val faint = if (dark) Color(0xFF6B717C) else Color(0xFF9AA0AA)
    val line = if (dark) Color(0xFF23262D) else Color(0xFFE6E8EC)
    val mine = accent.copy(alpha = if (dark) 0.28f else 0.14f)
}

internal object ChatWords {
    /** System lines worded for the customer: "You ended the chat", "Ada joined the chat". */
    fun system(m: ChatMessage): String {
        val meta = m.meta
        val who = if (meta?.by == "customer") "You" else meta?.name ?: "The team"
        val r = ((meta?.rating ?: 3) - 1).coerceIn(0, 4)
        return when (meta?.event) {
            "joined" -> "${meta.name ?: "Someone from the team"} joined the chat"
            "ended" -> if (meta.by == "auto") "This chat closed after 24 hours without messages" else "$who ended the chat"
            "screenshot" -> "$who took a screenshot"
            "recording_started" -> "$who started recording the screen"
            "recording_stopped" -> "$who stopped recording the screen"
            "rated" -> "You rated this chat ${ratingFaces[r]} ${ratingWords[r]}"
            else -> m.body
        }
    }

    fun author(m: ChatMessage) = when (m.author) {
        "customer" -> "You"
        "bot" -> "Assistant"
        "agent" -> m.authorName ?: "Team"
        else -> ""
    }

    fun preview(m: ChatMessage) = if (m.deleted) "Deleted message" else when (m.kind) {
        "image" -> if (m.body.isEmpty()) "📷 Photo" else "📷 ${m.body}"
        "voice" -> "🎤 Voice note"
        "file" -> "📄 ${m.attachment?.name ?: "Document"}"
        else -> m.body
    }

    fun clock(d: Date): String = DateFormat.getTimeInstance(DateFormat.SHORT).format(d)
    fun day(d: Date): String = DateFormat.getDateInstance(DateFormat.MEDIUM).format(d)
    fun duration(ms: Int): String {
        val s = Math.round(ms / 1000.0).toInt()
        return "%d:%02d".format(s / 60, s % 60)
    }
}

@Composable
internal fun Ticks(m: ChatMessage, c: ChatConversation?, p: ChatPalette) {
    val read = c != null && m.seq <= c.agentReadSeq
    val label = if (m.pending) (if (m.failed) "Waiting for the network" else "Sending") else if (read) "Read" else "Delivered"
    AnimatedContent(targetState = m.pending to read, transitionSpec = { fadeIn(tween(220)) togetherWith fadeOut(tween(220)) }, label = "ticks") { (pending, isRead) ->
        Icon(
            if (pending) Icons.Rounded.Schedule else Icons.Rounded.DoneAll,
            contentDescription = label,
            tint = if (isRead) p.accent else p.faint,
            modifier = Modifier.size(15.dp),
        )
    }
}

@Composable
internal fun TypingDots(color: Color) {
    val t = rememberInfiniteTransition(label = "typing")
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.semantics { contentDescription = "Typing" }) {
        repeat(3) { i ->
            val y by t.animateFloat(2f, -3f, infiniteRepeatable(tween(450, delayMillis = i * 150), RepeatMode.Reverse), label = "dot$i")
            Box(Modifier.offset(y = y.dp).size(7.dp).background(color, CircleShape))
        }
    }
}

@Composable
internal fun ChatChip(text: String, p: ChatPalette, warn: Boolean = false) {
    Box(Modifier.fillMaxWidth().padding(vertical = 6.dp), contentAlignment = Alignment.Center) {
        Text(
            text,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            color = if (warn) Color(0xFF6B4E00) else p.muted,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .background(if (warn) Color(0xFFFFF4D6) else p.card, CircleShape)
                .border(1.dp, p.line, CircleShape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
        )
    }
}

@Composable
internal fun QuoteBox(m: ChatMessage, p: ChatPalette, onTap: (() -> Unit)? = null, onClose: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth()
            .background(p.accent.copy(alpha = 0.08f), RoundedCornerShape(10.dp))
            .then(if (onTap != null) Modifier.clickable(onClick = onTap) else Modifier)
            .padding(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(3.dp).height(36.dp).background(p.accent, RoundedCornerShape(2.dp)))
        Column(Modifier.weight(1f).padding(start = 8.dp)) {
            Text(ChatWords.author(m), fontSize = 12.5.sp, fontWeight = FontWeight.Bold, color = p.accent)
            Text(ChatWords.preview(m), fontSize = 13.sp, color = p.muted, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        if (onClose != null) IconButton(onClick = onClose, modifier = Modifier.size(32.dp)) { Icon(Icons.Rounded.Close, "Cancel reply", tint = p.muted) }
    }
}
