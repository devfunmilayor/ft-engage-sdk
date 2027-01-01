package io.ftengage.chat.ui

import android.graphics.Bitmap
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Reply
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.PictureAsPdf
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.ftengage.chat.ChatMessage
import io.ftengage.chat.ChatSnapshot
import io.ftengage.chat.FtEngageChat
import io.ftengage.chat.matchRanges
import io.ftengage.chat.chatReactions
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun ChatBubble(
    m: ChatMessage,
    first: Boolean,
    snap: ChatSnapshot,
    chat: FtEngageChat,
    p: ChatPalette,
    highlight: Boolean,
    onReply: (ChatMessage) -> Unit,
    onJump: (String) -> Unit,
    onOpenImage: (Bitmap) -> Unit,
    query: String = "",
    reactions: Boolean = false,
) {
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val clipboard = LocalClipboardManager.current
    val drag = remember { Animatable(0f) }
    var armed by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val ended = snap.conversation?.ended == true
    val canReply = !ended && !m.deleted
    val canReact = reactions && !ended && !m.deleted && !m.pending && !m.failed
    val react: (String?) -> Unit = { emoji -> scope.launch { chat.react(m.id, emoji) } }
    val canDelete = m.mine && !m.pending && !m.deleted && !ended && System.currentTimeMillis() - m.time.time < 3_600_000
    val shape = RoundedCornerShape(topStart = if (!m.mine && first) 4.dp else 18.dp, topEnd = if (m.mine && first) 4.dp else 18.dp, bottomStart = 18.dp, bottomEnd = 18.dp)
    val bg by animateColorAsState(if (highlight) Color(0x66FDE68A) else if (m.mine) p.mine else p.card, label = "bubble")
    val maxWidth = (LocalConfiguration.current.screenWidthDp * 0.78f).dp

    Box(Modifier.fillMaxWidth().padding(top = if (first) 8.dp else 2.dp)) {
        Icon(
            Icons.AutoMirrored.Rounded.Reply, null, tint = p.muted,
            modifier = Modifier.align(Alignment.CenterStart).padding(start = 6.dp).alpha((drag.value / 72f).coerceIn(0f, 1f)).scale(if (armed) 1.15f else 0.85f),
        )
        Row(
            Modifier.fillMaxWidth().offset { IntOffset(drag.value.roundToInt(), 0) }
                .pointerInput(canReply) {
                    if (!canReply) return@pointerInput
                    detectHorizontalDragGestures(
                        onDragEnd = {
                            if (armed) onReply(m)
                            armed = false
                            scope.launch { drag.animateTo(0f, spring(dampingRatio = 0.7f, stiffness = Spring.StiffnessMediumLow)) }
                        },
                        onDragCancel = { armed = false; scope.launch { drag.animateTo(0f, spring()) } },
                    ) { change, dx ->
                        change.consume()
                        scope.launch { drag.snapTo((drag.value + dx * 0.6f).coerceIn(0f, 72f)) }
                        val now = drag.value > 54f
                        if (now && !armed) haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        armed = now
                    }
                }
                .semantics { if (canReply) customActions = listOf(CustomAccessibilityAction("Reply") { onReply(m); true }) },
            horizontalArrangement = if (m.mine) Arrangement.End else Arrangement.Start,
        ) {
            if (!m.mine && (m.author == "agent" || m.author == "bot")) {
                if (first) Photo(m.authorAvatarUrl, 24.dp, p, initial = (m.authorName ?: "T").take(1).uppercase(), ai = m.author == "bot", modifier = Modifier.padding(end = 6.dp))
                else Spacer(Modifier.width(30.dp))
            }
            Column(horizontalAlignment = if (m.mine) Alignment.End else Alignment.Start) {
            Box {
                Column(
                    Modifier.widthIn(max = maxWidth)
                        .shadow(1.dp, shape, clip = false, ambientColor = Color(0x0A000000), spotColor = Color(0x0A000000))
                        .background(bg, shape)
                        .then(if (m.mine) Modifier else Modifier.border(1.dp, p.line, shape))
                        .combinedClickable(onClick = {}, onLongClick = { haptic.performHapticFeedback(HapticFeedbackType.LongPress); menu = true })
                        .padding(start = 12.dp, end = 10.dp, top = 8.dp, bottom = 6.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    if (first && !m.mine) Text(ChatWords.author(m), fontSize = 12.5.sp, fontWeight = FontWeight.Bold, color = p.link)
                    snap.message(m.replyTo)?.let { q -> QuoteBox(q, p, onTap = { onJump(q.id) }) }
                    if (m.deleted) {
                        Text("This message was deleted", fontStyle = FontStyle.Italic, color = p.faint)
                    } else {
                        if (m.kind == "image" && m.attachment != null) ChatPicture(m.attachment, chat, snap.dataSaver, onOpenImage)
                        if (m.kind == "voice" && m.attachment != null) VoiceNote(m, chat, p)
                        if (m.kind == "file" && m.attachment != null) Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(if (m.attachment.name?.lowercase()?.endsWith(".pdf") == false) Icons.Rounded.Description else Icons.Rounded.PictureAsPdf, null, tint = Color(0xFFE5484D))
                            Text(m.attachment.name ?: "Document", color = p.ink, modifier = Modifier.padding(start = 6.dp))
                        }
                        if (m.body.isNotEmpty()) Text(marked(m.body, query, p.accent.copy(alpha = 0.3f)), fontSize = 15.5.sp, lineHeight = 21.sp, color = if (m.mine) p.onMine else p.ink)
                    }
                    Row(Modifier.align(Alignment.End), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                        if (m.masked) Icon(Icons.Rounded.Shield, "Sensitive details hidden", tint = p.faint, modifier = Modifier.size(12.dp))
                        Text(ChatWords.clock(m.time), fontSize = 11.sp, color = p.faint)
                        snap.upload?.takeIf { m.pending && it.clientId == m.clientId }?.let { Text("Uploading ${it.percent}%", fontSize = 11.sp, color = p.faint) }
                        if (m.mine) Ticks(m, snap.conversation, p)
                    }
                }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    if (canReact) Row(Modifier.padding(horizontal = 6.dp)) {
                        chatReactions.forEach { emoji ->
                            val on = m.myReaction == emoji
                            Box(
                                Modifier.size(44.dp).background(if (on) p.line else Color.Transparent, CircleShape)
                                    .clickable(role = Role.Button) { menu = false; react(if (on) null else emoji) }
                                    .semantics { contentDescription = if (on) "Remove your reaction" else "React $emoji" },
                                contentAlignment = Alignment.Center,
                            ) { Text(emoji, fontSize = 22.sp) }
                        }
                    }
                    if (canReply) DropdownMenuItem(text = { Text("Reply") }, leadingIcon = { Icon(Icons.AutoMirrored.Rounded.Reply, null) }, onClick = { menu = false; onReply(m) })
                    if (m.body.isNotEmpty()) DropdownMenuItem(text = { Text("Copy") }, leadingIcon = { Icon(Icons.Rounded.ContentCopy, null) }, onClick = { menu = false; clipboard.setText(AnnotatedString(m.body)) })
                    if (canDelete) DropdownMenuItem(text = { Text("Delete for everyone") }, leadingIcon = { Icon(Icons.Rounded.DeleteOutline, null) }, onClick = { menu = false; scope.launch { chat.remove(m.id) } })
                }
            }
            if (!m.deleted && !m.reactions.isNullOrEmpty()) Row(Modifier.padding(top = 3.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                m.reactions.forEach { r ->
                    val own = r.by == "customer"
                    val label = if (!own) "Reaction from the team ${r.emoji}" else if (canReact) "Your reaction ${r.emoji}, remove" else "Your reaction ${r.emoji}"
                    Box(
                        Modifier.heightIn(min = 28.dp).widthIn(min = 34.dp).background(p.card, CircleShape).border(1.dp, if (own) p.accent else p.line, CircleShape)
                            .then(if (own && canReact) Modifier.clickable(role = Role.Button) { react(null) } else Modifier)
                            .semantics(mergeDescendants = true) { contentDescription = label }
                            .padding(horizontal = 6.dp),
                        contentAlignment = Alignment.Center,
                    ) { Text(r.emoji, fontSize = 14.sp) }
                }
            }
            }
            if (!m.mine) Spacer(Modifier.size(1.dp))
        }
    }
}

private fun marked(text: String, query: String, fill: Color) = buildAnnotatedString {
    append(text)
    matchRanges(text, query).forEach { addStyle(SpanStyle(background = fill, fontWeight = FontWeight.Bold), it.first, it.last + 1) }
}
