package io.ftengage.chat.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import android.graphics.BitmapFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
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
import io.ftengage.chat.ChatColors
import io.ftengage.chat.ChatConversation
import io.ftengage.chat.ChatTheme
import io.ftengage.chat.ChatMessage
import java.text.DateFormat
import java.util.Date

internal val ratingFaces = listOf("😠", "😕", "😐", "🙂", "😍")
internal val ratingWords = listOf("Very bad", "Bad", "Okay", "Good", "Loved it")
internal val notoCodes = listOf("1f620", "1f615", "1f610", "1f642", "1f60d")

internal class ChatPalette(theme: ChatTheme, val dark: Boolean) {
    constructor(hex: String?, dark: Boolean) : this(ChatTheme(accent = hex), dark)

    /** The server's colours for this mode when it sends them; otherwise made from the accent. */
    private val server: ChatColors? = if (dark) theme.dark else theme.light
    val accent: Color = color(server?.accent ?: theme.accent) ?: Color(0xFF0E7C66)
    val bg = color(server?.background) ?: if (dark) Color(0xFF0E1014) else Color(0xFFF5F6F8)
    val card = color(server?.theirs) ?: if (dark) Color(0xFF16181D) else Color.White
    val ink = color(server?.onTheirs) ?: if (dark) Color(0xFFF2F3F5) else Color(0xFF0A0B0E)
    val muted = color(server?.muted) ?: if (dark) Color(0xFFA7ADB8) else Color(0xFF5A606B)
    val faint = if (dark) Color(0xFF6B717C) else Color(0xFF9AA0AA)
    val line = if (dark) Color(0xFF23262D) else Color(0xFFE6E8EC)
    val mine = color(server?.mine) ?: accent.copy(alpha = if (dark) 0.28f else 0.14f)
    val onMine = color(server?.onMine) ?: ink
    val header = color(server?.header) ?: accent
    val onHeader = color(server?.onHeader) ?: Color.White
    val onAccent = color(server?.onAccent) ?: Color.White
    val tick = color(server?.tick) ?: accent
    val link = color(server?.link) ?: accent

    private companion object {
        val HEX = Regex("^#[0-9a-fA-F]{6}$")
        fun color(hex: String?): Color? = hex?.takeIf { HEX.matches(it) }?.let { Color(0xFF000000 or it.substring(1).toLong(16)) }
    }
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
        "bot" -> "AI assistant"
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
            tint = if (isRead) p.tick else p.faint,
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
internal fun ChatChip(text: String, p: ChatPalette, warn: Boolean = false, photo: String? = null) {
    Box(Modifier.fillMaxWidth().padding(vertical = 6.dp), contentAlignment = Alignment.Center) {
        Row(
            Modifier
                .background(if (warn) Color(0xFFFFF4D6) else p.card, CircleShape)
                .border(1.dp, p.line, CircleShape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (photo != null) Photo(photo, 18.dp, p, initial = "", modifier = Modifier.padding(end = 6.dp))
            Text(
                text,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = if (warn) Color(0xFF6B4E00) else p.muted,
                textAlign = TextAlign.Center,
            )
        }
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

/** A round photo loaded once per address and kept for the session, with the initial while it loads. */
@Composable
internal fun Photo(url: String?, size: androidx.compose.ui.unit.Dp, p: ChatPalette, initial: String, modifier: Modifier = Modifier, ai: Boolean = false) {
    var image by remember(url) { mutableStateOf(url?.let { photos[it] }) }
    LaunchedEffect(url) {
        if (url == null || image != null || !url.startsWith("https://")) return@LaunchedEffect
        val bytes = download(url) ?: return@LaunchedEffect
        val decoded = withContext(Dispatchers.Default) { BitmapFactory.decodeByteArray(bytes, 0, bytes.size) } ?: return@LaunchedEffect
        photos[url] = decoded
        image = decoded
    }
    Box(modifier.size(size).clip(CircleShape).background(p.accent), contentAlignment = Alignment.Center) {
        val img = image
        when {
            img != null -> Image(img.asImageBitmap(), null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            ai -> Icon(Icons.Rounded.AutoAwesome, null, tint = p.onAccent, modifier = Modifier.size(size * 0.55f))
            initial.isNotEmpty() -> Text(initial, color = p.onAccent, fontSize = (size.value * 0.45f).sp, fontWeight = FontWeight.Bold)
        }
    }
}

private val photos = java.util.concurrent.ConcurrentHashMap<String, android.graphics.Bitmap>()
