package io.ftengage.chat.messenger.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.ftengage.chat.ChatSnapshot
import io.ftengage.chat.messenger.ChatTopicChoice
import io.ftengage.chat.messenger.HistoryItem
import io.ftengage.chat.messenger.MessengerSnapshot
import io.ftengage.chat.ui.ChatWords

@Composable
internal fun Header(c: MessengerColors, title: String, onClose: (() -> Unit)?, actions: @Composable () -> Unit = {}) {
    Row(Modifier.fillMaxWidth().statusBarsPadding().padding(start = 16.dp, end = 6.dp, top = 8.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, color = c.ink, fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        actions()
        if (onClose != null) IconButton(onClick = onClose) { Icon(Icons.Rounded.Close, "Close support", tint = c.ink) }
    }
}

@Composable
internal fun SearchField(c: MessengerColors, value: String, hint: String, modifier: Modifier = Modifier, onChange: (String) -> Unit, onSearch: (String) -> Unit) {
    Row(
        modifier.padding(horizontal = 16.dp, vertical = 4.dp).fillMaxWidth().heightIn(min = 44.dp).background(c.alt, RoundedCornerShape(10.dp)).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Rounded.Search, null, tint = c.muted, modifier = Modifier.size(20.dp))
        Box(Modifier.weight(1f).padding(start = 10.dp)) {
            if (value.isEmpty()) Text(hint, color = c.muted, fontSize = 15.sp)
            BasicTextField(
                value, onChange, singleLine = true, textStyle = TextStyle(fontSize = 15.sp, color = c.ink), cursorBrush = SolidColor(c.accent),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { onSearch(value.trim()) }),
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = hint },
            )
        }
    }
}

private val FILTERS = listOf("All", "Unread", "Open", "Resolved")

private fun highlighted(text: String, query: String, c: MessengerColors) = buildAnnotatedString {
    val at = if (query.isEmpty()) -1 else text.indexOf(query, ignoreCase = true)
    if (at < 0) append(text) else {
        append(text.substring(0, at))
        withStyle(SpanStyle(background = c.soft, fontWeight = FontWeight.Bold, color = c.accentText)) { append(text.substring(at, at + query.length)) }
        append(text.substring(at + query.length))
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ChatsTab(
    c: MessengerColors,
    s: MessengerSnapshot,
    chat: ChatSnapshot,
    options: EngageMessengerOptions,
    anchors: Anchors,
    onClose: (() -> Unit)?,
    onOpen: (String) -> Unit,
    onNew: (String?) -> Unit,
    onReplay: () -> Unit,
    onServed: (ChatTopicChoice) -> Unit,
    onSearch: (String) -> Unit,
    onMore: () -> Unit,
    onNotifications: () -> Unit,
    onTickets: (() -> Unit)? = null,
    onRetry: () -> Unit = {},
) {
    var filter by rememberSaveable { mutableStateOf(0) }
    var query by rememberSaveable { mutableStateOf(s.query) }
    var menu by remember { mutableStateOf(false) }
    var topics by remember { mutableStateOf(false) }
    val new = { if (options.topics.isEmpty() && s.features.topics.isEmpty()) onNew(null) else topics = true }
    // Without history the company keeps only the open chat and the ones this device already holds.
    val rows = if (s.features.history) s.history else (listOfNotNull(chat.conversation) + chat.earlier).map {
        HistoryItem(it.id, null, it.state, it.agentName, it.agentAvatarUrl, null, chat.messages.lastOrNull { m -> it.id == chat.conversation?.id }?.let(ChatWords::preview), 0, "")
    }
    val shown = rows.orEmpty().filter {
        when (filter) {
            1 -> it.unread > 0
            2 -> !it.ended
            3 -> it.ended
            else -> true
        }
    }
    Column(Modifier.fillMaxSize()) {
        Header(c, "Chats", onClose) {
            Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreHoriz, "More", tint = c.ink) }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem(text = { Text("Replay the tour") }, onClick = { menu = false; onReplay() })
                    DropdownMenuItem(text = { Text("Chat notifications") }, trailingIcon = { Switch(chat.notify, null) }, onClick = { menu = false; onNotifications() })
                    s.features.replyTime?.let { DropdownMenuItem(text = { Text(it, color = c.muted) }, enabled = false, onClick = {}) }
                }
            }
            Box(
                anchors.mark("newChat").size(44.dp).clip(RoundedCornerShape(10.dp)).background(c.accent).clickable(onClick = new),
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Rounded.Edit, "New chat", tint = c.onAccent) }
        }
        if (s.features.history) SearchField(c, query, "Search messages and people", anchors.mark("history"), { query = it; if (it.isEmpty()) onSearch("") }, onSearch)
        if (onTickets != null) TicketsEntry(c, onTickets)
        Chips(c, FILTERS, filter) { filter = it }
        when {
            rows == null && (s.status == "loading" || s.status == "ready") -> SkeletonRows(c)
            rows == null && s.status == "offline" -> Blank(c, "Chats could not be loaded", "Check your connection and try again.", "Try again", onRetry)
            shown.isEmpty() && (rows.orEmpty().isNotEmpty() || s.query.isNotEmpty()) -> Blank(c, "Nothing found", "Try another word or filter.")
            shown.isEmpty() -> Blank(c, "No chats yet", "Ask us anything. Your messages stay here.", "Start a chat", new)
            else -> LazyColumn(Modifier.fillMaxSize()) {
                val (pinned, rest) = shown.partition { it.id in s.pins }
                if (pinned.isNotEmpty()) item(key = "pinned") { GroupLabel(c, "Pinned") }
                items(pinned, key = { it.id }) { ChatRow(c, it, s.query, s.theme?.teamName, onOpen) }
                if (pinned.isNotEmpty() && rest.isNotEmpty()) item(key = "recent") { GroupLabel(c, "Recent") }
                items(rest, key = { it.id }) { ChatRow(c, it, s.query, s.theme?.teamName, onOpen) }
                if (s.features.history && s.historyCursor != null) item {
                    GhostButton(c, "Show older chats", Modifier.padding(16.dp).fillMaxWidth(), onMore)
                }
            }
        }
    }
    if (topics) ModalBottomSheet(onDismissRequest = { topics = false }, containerColor = c.bg) {
        Column(Modifier.padding(bottom = 24.dp)) {
            Text("What is it about?", color = c.ink, fontSize = 18.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(16.dp))
            s.features.replyTime?.let { Text(it, color = c.muted, modifier = Modifier.padding(horizontal = 16.dp)) }
            options.topics.forEach { topic ->
                Column(Modifier.fillMaxWidth().clickable { topics = false; onNew(topic.title) }.padding(16.dp, 12.dp)) {
                    Text(topic.title, color = c.ink, fontWeight = FontWeight.SemiBold)
                    topic.subtitle?.let { Text(it, color = c.muted, fontSize = 13.sp) }
                }
            }
            if (options.topics.isEmpty()) {
                s.features.topics.forEach { topic ->
                    Column(Modifier.fillMaxWidth().clickable { topics = false; onServed(topic) }.padding(16.dp, 12.dp)) {
                        Text(topic.title, color = c.ink, fontWeight = FontWeight.SemiBold)
                        if (topic.hint.isNotEmpty()) Text(topic.hint, color = c.muted, fontSize = 13.sp)
                    }
                }
                Text("Something else", Modifier.fillMaxWidth().clickable { topics = false; onNew(null) }.padding(16.dp, 12.dp), color = c.ink, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun GroupLabel(c: MessengerColors, text: String) {
    Text(text, color = c.muted, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(16.dp, 10.dp, 16.dp, 4.dp).semantics { heading() })
}

@Composable
private fun ChatRow(c: MessengerColors, h: HistoryItem, query: String, team: String?, onOpen: (String) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable { onOpen(h.id) }.padding(16.dp, 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Avatar(c, h.agentName ?: team, h.agentAvatarUrl, 48.dp, h.agentOnline, assistant = h.agentName == null)
        Column(Modifier.weight(1f)) {
            Text(highlighted(h.title ?: h.agentName ?: "Ask anything", query, c), color = c.ink, fontSize = 16.sp, fontWeight = if (h.unread > 0) FontWeight.Bold else FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            h.preview?.let { Text(highlighted(it, query, c), color = if (h.unread > 0) c.ink else c.muted, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        }
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(Words.listTime(h.lastMessageAt), color = if (h.unread > 0) c.accentText else c.muted, fontSize = 12.5.sp)
            if (h.unread > 0) CountBadge(h.unread, c.accent, c.onAccent, Modifier.semantics { contentDescription = "${h.unread} unread" })
            else if (h.ended) Text("Ended", color = c.muted, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.background(c.alt, RoundedCornerShape(6.dp)).padding(horizontal = 8.dp, vertical = 2.dp))
        }
    }
}
