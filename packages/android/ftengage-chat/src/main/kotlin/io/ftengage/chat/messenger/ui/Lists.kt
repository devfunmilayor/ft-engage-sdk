package io.ftengage.chat.messenger.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Call
import androidx.compose.material.icons.rounded.CallMissed
import androidx.compose.material.icons.rounded.NorthEast
import androidx.compose.material.icons.rounded.SouthWest
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.ftengage.InboxMessage
import io.ftengage.chat.messenger.CallFilter
import io.ftengage.chat.messenger.CallItem
import io.ftengage.chat.messenger.EngageHelpSource
import io.ftengage.chat.messenger.HelpArticle
import io.ftengage.chat.messenger.MessengerSnapshot
import io.ftengage.chat.ui.download
import kotlinx.coroutines.launch

@Composable
internal fun BackHeader(c: MessengerColors, title: String, onBack: () -> Unit) {
    Row(Modifier.fillMaxWidth().statusBarsPadding().padding(4.dp, 6.dp), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back", tint = c.ink) }
        Text(title, color = c.ink, fontSize = 17.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun Arrow(c: MessengerColors, call: CallItem) {
    val icon = when (call.direction) {
        "missed" -> Icons.Rounded.CallMissed
        "dialled" -> Icons.Rounded.NorthEast
        else -> Icons.Rounded.SouthWest
    }
    Icon(icon, null, tint = if (call.direction == "missed") c.red else c.muted, modifier = Modifier.size(15.dp))
}

@Composable
internal fun CallsTab(
    c: MessengerColors,
    s: MessengerSnapshot,
    onClose: (() -> Unit)?,
    onFilter: (CallFilter) -> Unit,
    onMore: () -> Unit,
    onCall: ((String) -> Unit)?,
    onOpen: (CallItem) -> Unit,
) {
    val filters = CallFilter.entries.filter { it != CallFilter.DIALLED || s.features.customerCalls }
    Column(Modifier.fillMaxSize()) {
        Header(c, "Calls", onClose)
        Chips(c, filters.map { it.label }, filters.indexOf(s.filter)) { onFilter(filters[it]) }
        val calls = s.calls
        when {
            calls == null -> SkeletonRows(c)
            calls.isEmpty() -> Blank(c, "No calls yet", "Calls with the team show here.")
            else -> LazyColumn(Modifier.fillMaxSize()) {
                items(calls, key = { it.id }) { call ->
                    Row(Modifier.fillMaxWidth().clickable { onOpen(call) }.padding(16.dp, 10.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Avatar(c, Words.callName(call), null)
                        Column(Modifier.weight(1f)) {
                            Text(Words.callName(call), color = if (call.direction == "missed") c.red else c.ink, fontWeight = FontWeight.SemiBold, fontSize = 16.sp, maxLines = 1)
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Arrow(c, call)
                                Text(Words.callLine(call), color = c.muted, fontSize = 13.5.sp, maxLines = 1)
                            }
                        }
                        Text(Words.listTime(call.startedAt), color = c.muted, fontSize = 12.5.sp)
                        if (onCall != null) IconButton(onClick = { onCall(call.conversationId) }) { Icon(Icons.Rounded.Call, "Call back", tint = c.accentText) }
                    }
                }
                if (s.callsCursor != null) item { GhostButton(c, "Show older calls", Modifier.padding(16.dp).fillMaxWidth(), onMore) }
            }
        }
    }
}

@Composable
internal fun CallDetail(c: MessengerColors, call: CallItem, onBack: () -> Unit, onCall: (() -> Unit)?, onOpenChat: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        BackHeader(c, "Call details", onBack)
        Column(Modifier.fillMaxWidth().padding(24.dp).navigationBarsPadding(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Avatar(c, Words.callName(call), null, 80.dp)
            Text(Words.callName(call), color = c.ink, fontSize = 20.sp, fontWeight = FontWeight.Bold)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Arrow(c, call)
                Text(Words.callLine(call), color = c.muted)
            }
            Text(listOfNotNull(Words.listTime(call.startedAt), call.chatTitle).joinToString(" · "), color = c.muted, fontSize = 13.sp)
            if (onCall != null) PrimaryButton(c, "Call back", Modifier.fillMaxWidth(), onCall)
            GhostButton(c, "Open the chat", Modifier.fillMaxWidth(), onOpenChat)
        }
    }
}

@Composable
private fun Picture(url: String, modifier: Modifier) {
    var image by remember(url) { mutableStateOf<android.graphics.Bitmap?>(null) }
    LaunchedEffect(url) {
        if (url.startsWith("https://")) download(url)?.let { image = android.graphics.BitmapFactory.decodeByteArray(it, 0, it.size) }
    }
    image?.let { Image(it.asImageBitmap(), null, modifier, contentScale = ContentScale.Crop) }
}

@Composable
internal fun UpdatesTab(c: MessengerColors, s: MessengerSnapshot, onClose: (() -> Unit)?, onReadAll: (List<String>) -> Unit, onOpen: (InboxMessage) -> Unit) {
    val items = s.inbox
    val unread = items.orEmpty().filterNot { it.read }.map { it.id }
    Column(Modifier.fillMaxSize()) {
        Header(c, "Updates", onClose) {
            if (unread.isNotEmpty()) TextButton(onClick = { onReadAll(unread) }) { Text("Mark all read", color = c.accentText) }
        }
        when {
            s.inboxSignIn -> Blank(c, "Sign in to see updates", "Updates are kept for signed in customers.")
            items == null -> SkeletonRows(c, 4)
            items.isEmpty() -> Blank(c, "Nothing new", "News from us lands here.")
            else -> LazyColumn(Modifier.fillMaxSize()) {
                items(items, key = { it.id }) { m ->
                    Column(
                        Modifier.fillMaxWidth().padding(16.dp, 6.dp).clip(RoundedCornerShape(14.dp)).border(1.dp, c.line, RoundedCornerShape(14.dp)).clickable { onOpen(m) },
                    ) {
                        m.imageUrl?.let { Picture(it, Modifier.fillMaxWidth().size(140.dp)) }
                        Column(Modifier.padding(14.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                if (!m.read) Box(Modifier.size(9.dp).background(c.accent, CircleShape).semantics { contentDescription = "Unread" })
                                Text(m.title, color = c.ink, fontWeight = if (m.read) FontWeight.SemiBold else FontWeight.Bold, fontSize = 15.5.sp, modifier = Modifier.weight(1f))
                                Text(Words.listTime(m.createdAt.orEmpty()), color = c.muted, fontSize = 12.sp)
                            }
                            if (m.body.isNotEmpty()) Text(m.body, color = c.muted, fontSize = 14.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun UpdateDetail(c: MessengerColors, m: InboxMessage?, onBack: () -> Unit, onOpen: (InboxMessage, String?) -> Unit) {
    Column(Modifier.fillMaxSize()) {
        BackHeader(c, "Updates", onBack)
        if (m == null) return Blank(c, "This update has gone", "It may have expired.")
        Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            m.imageUrl?.let { Picture(it, Modifier.fillMaxWidth().size(200.dp).clip(RoundedCornerShape(14.dp))) }
            Text(m.title, color = c.ink, fontSize = 22.sp, fontWeight = FontWeight.Bold)
            Text(m.body, color = c.ink, fontSize = 16.sp)
            m.buttons.forEachIndexed { i, b ->
                if (i == 0) PrimaryButton(c, b.label, Modifier.fillMaxWidth()) { onOpen(m, b.link) }
                else GhostButton(c, b.label, Modifier.fillMaxWidth()) { onOpen(m, b.link) }
            }
            if (m.buttons.isEmpty() && m.deepLink != null) PrimaryButton(c, "Open", Modifier.fillMaxWidth()) { onOpen(m, m.deepLink) }
        }
    }
}

@Composable
internal fun HelpTab(c: MessengerColors, help: EngageHelpSource?, onClose: (() -> Unit)?, onArticle: (HelpArticle) -> Unit, onChat: (() -> Unit)?) {
    var query by rememberSaveable { mutableStateOf("") }
    var articles by remember { mutableStateOf<List<HelpArticle>?>(null) }
    val scope = rememberCoroutineScope()
    suspend fun find(q: String) {
        articles = runCatching { help?.search(q) }.getOrNull().orEmpty()
    }
    LaunchedEffect(help) { find(query) }
    Column(Modifier.fillMaxSize()) {
        Header(c, "How can we help?", onClose)
        SearchField(c, query, "Search help articles", onChange = { query = it }, onSearch = { scope.launch { find(it) } })
        val found = articles
        if (found == null) SkeletonRows(c, 4) else LazyColumn(Modifier.weight(1f)) {
            if (found.isEmpty()) item { Blank(c, "No articles found", "Try other words, or ask us.") }
            items(found, key = { it.id }) { a ->
                Column(Modifier.fillMaxWidth().clickable { onArticle(a) }.padding(16.dp, 12.dp)) {
                    Text(a.title, color = c.ink, fontWeight = FontWeight.SemiBold)
                    if (a.topic.isNotEmpty()) Text(a.topic, color = c.muted, fontSize = 13.sp)
                }
            }
        }
        if (onChat != null) GhostButton(c, "Chat with us", Modifier.padding(16.dp).fillMaxWidth(), onChat)
    }
}

@Composable
internal fun ArticleView(c: MessengerColors, entry: HelpArticle, onBack: () -> Unit, help: EngageHelpSource?, onChat: (() -> Unit)?) {
    var a by remember(entry.id) { mutableStateOf(entry) }
    LaunchedEffect(entry.id) { runCatching { help?.article(entry.id) }.getOrNull()?.let { a = it } }
    val scope = rememberCoroutineScope()
    var answered by remember(a.id) { mutableStateOf<Boolean?>(null) }
    fun answer(yes: Boolean) {
        answered = yes
        scope.launch { runCatching { help?.helpful(a.id, yes) } }
    }
    Column(Modifier.fillMaxSize()) {
        BackHeader(c, a.topic.ifEmpty { "Help" }, onBack)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(a.title, color = c.ink, fontSize = 22.sp, fontWeight = FontWeight.Bold)
            if (a.summary.isNotEmpty()) Text(a.summary, color = c.ink, fontSize = 16.sp)
            a.body.forEach { line -> Text(line, color = c.ink, fontSize = 16.sp) }
            a.steps.forEachIndexed { i, step -> Text("${i + 1}. $step", color = c.ink, fontSize = 16.sp) }
            Text(if (answered == true) "Thank you." else "Did this answer it?", color = c.muted)
            if (answered == null) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                PrimaryButton(c, "Yes", Modifier.weight(1f)) { answer(true) }
                GhostButton(c, "No", Modifier.weight(1f)) { answer(false) }
            }
            if (answered == false && onChat != null) PrimaryButton(c, "Chat with us", Modifier.fillMaxWidth(), onChat)
        }
    }
}
