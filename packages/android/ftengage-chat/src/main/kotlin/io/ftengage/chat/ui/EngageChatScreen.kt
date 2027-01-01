package io.ftengage.chat.ui

import android.graphics.Bitmap
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material3.Switch
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.SupportAgent
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import android.view.View
import android.view.ViewTreeObserver
import androidx.compose.ui.platform.LocalView
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import io.ftengage.chat.FtEngageChat
import io.ftengage.chat.searchMessages
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material.icons.rounded.Close
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.text.TextStyle
import io.ftengage.chat.messenger.ui.ChatExtras
import io.ftengage.chat.messenger.ui.LocalChatExtras
import io.ftengage.chat.messenger.ui.Words
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.rounded.Call
import androidx.compose.material.icons.rounded.CallMissed
import androidx.compose.material3.TextButton
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Calendar

/**
 * The ready-made chat screen: replies, photos, voice notes, read ticks, typing, offline sending, locked endings and an
 * animated rating. `emojiBase`: where the animated rating emoji come from (your own copy of Noto Animated Emoji, say).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EngageChatScreen(
    chat: FtEngageChat,
    onBack: (() -> Unit)? = null,
    dark: Boolean = isSystemInDarkTheme(),
    emojiBase: String = "https://fonts.gstatic.com/s/e/notoemoji/latest",
) {
    val snap by chat.snapshot.collectAsState()
    val p = remember(snap.theme, dark) { ChatPalette(snap.theme, dark) }
    val scope = rememberCoroutineScope()
    var replyTo by remember { mutableStateOf<io.ftengage.chat.ChatMessage?>(null) }
    var flash by remember { mutableStateOf<String?>(null) }
    var zoomed by remember { mutableStateOf<Bitmap?>(null) }
    var rating by remember { mutableStateOf(false) }
    val asked = remember { mutableSetOf<String>() }
    var wasOffline by remember { mutableStateOf(false) }
    var backOnline by remember { mutableStateOf(false) }
    val list = rememberLazyListState()

    val view = LocalView.current
    DisposableEffect(chat, view) {
        chat.show()
        // Off screen, the chat must stop looking open, or replies would not be pushed.
        val seen = ViewTreeObserver.OnWindowVisibilityChangeListener { if (it == View.VISIBLE) chat.show() else chat.hide() }
        view.viewTreeObserver.addOnWindowVisibilityChangeListener(seen)
        onDispose {
            view.viewTreeObserver.removeOnWindowVisibilityChangeListener(seen)
            chat.hide()
        }
    }
    WatchCaptures(snap.blockScreenshots) { event -> scope.launch { chat.captured(event) } }
    LaunchedEffect(snap.status) {
        if (wasOffline && snap.status == "ready") {
            backOnline = true
            delay(2000)
            backOnline = false
        }
        wasOffline = snap.status == "offline"
    }
    LaunchedEffect(snap.conversation?.ended) {
        val c = snap.conversation ?: return@LaunchedEffect
        if (c.ended && c.rating == null && asked.add(c.id)) rating = true
    }
    LaunchedEffect(snap.messages.lastOrNull()?.id) {
        if (list.firstVisibleItemIndex <= 1) list.animateScrollToItem(0)
        if (list.firstVisibleItemIndex == 0) chat.seen()
    }
    val extras = LocalChatExtras.current
    var search by remember(snap.conversation?.id) { mutableStateOf<String?>(null) }
    val searching = !search.isNullOrBlank()
    val found = remember(snap.messages, search) { searchMessages(snap.messages, search.orEmpty()) }
    LaunchedEffect(list.canScrollForward, snap.hasOlder, searching) { if (!searching && !list.canScrollForward && snap.hasOlder) chat.loadOlder() }

    val status = snap.agentTyping?.let { "$it is typing…" } ?: when (snap.conversation?.state) {
        "agent" -> "Online"
        "queued" -> "Connecting you to a person"
        "ended" -> "Chat ended"
        "bot" -> "AI assistant"
        else -> "We usually reply in a few minutes"
    }
    val rows = remember(found, snap.agentTyping, searching) { buildRows(if (searching) snap.copy(messages = found, agentTyping = null) else snap) }

    Column(Modifier.fillMaxSize().background(p.bg).imePadding()) {
        // In the messenger the thread has a plain header; on its own it keeps the company colour.
        val head = if (extras == null) p.header else p.card
        val onHead = if (extras == null) p.onHeader else p.ink
        Row(Modifier.fillMaxWidth().background(head).statusBarsPadding().padding(horizontal = 6.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            if (onBack != null) IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back", tint = onHead) }
            val c = snap.conversation
            val team = snap.theme.teamName ?: "Support"
            val withRep = c?.state == "agent"
            val name = if (withRep) c?.agentName ?: team else team
            val photo = if (withRep) c?.agentAvatarUrl ?: snap.theme.avatarUrl else snap.theme.avatarUrl
            Box(Modifier.padding(start = 6.dp)) {
                Photo(photo, 36.dp, p, initial = name.take(1).uppercase(), modifier = Modifier.semantics { contentDescription = name })
                if (withRep) Box(Modifier.align(Alignment.BottomEnd).size(11.dp).background(head, CircleShape).padding(2.dp).background(Color(0xFF22C55E), CircleShape))
            }
            Column(Modifier.weight(1f).padding(start = 10.dp)) {
                Text(name, color = onHead, fontSize = 16.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                AnimatedContent(status, transitionSpec = { fadeIn() togetherWith fadeOut() }, label = "status") {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (c?.state == "bot" && snap.agentTyping == null) Icon(Icons.Rounded.AutoAwesome, null, tint = onHead.copy(alpha = 0.85f), modifier = Modifier.padding(end = 4.dp).size(13.dp))
                        Text(it, color = onHead.copy(alpha = 0.8f), fontSize = 12.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
            if (c != null && !c.ended && c.state != "agent") IconButton(onClick = { scope.launch { chat.talkToPerson() } }) { Icon(Icons.Rounded.SupportAgent, "Talk to a person", tint = onHead) }
            if (extras?.canCall == true) IconButton(onClick = extras.onCall, modifier = extras.anchors.mark("callButton")) { Icon(Icons.Rounded.Call, "Call", tint = onHead) }
            var menu by remember { mutableStateOf(false) }
            Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreVert, "More", tint = onHead) }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem(
                        text = { Text("Chat notifications") },
                        trailingIcon = { Switch(checked = snap.notify, onCheckedChange = null) },
                        onClick = { menu = false; chat.setNotifications(!snap.notify) },
                    )
                    if (extras != null) DropdownMenuItem(text = { Text("Search in this chat") }, onClick = { menu = false; search = "" })
                    if (extras != null && c != null) DropdownMenuItem(text = { Text(if (extras.pinned) "Unpin chat" else "Pin chat") }, onClick = { menu = false; extras.onPin() })
                    if (c != null && extras?.muted != null) DropdownMenuItem(text = { Text(if (extras.muted) "Unmute this chat" else "Mute this chat") }, onClick = { menu = false; extras.onMute() })
                    val email = extras?.onEmail
                    if (c != null && email != null) DropdownMenuItem(text = { Text("Email me a copy") }, onClick = { menu = false; email() })
                    if (c != null && !c.ended) DropdownMenuItem(text = { Text("End chat") }, onClick = { menu = false; scope.launch { chat.end() } })
                }
            }
        }
        search?.let { q ->
            Row(Modifier.fillMaxWidth().background(p.card).padding(start = 14.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f).heightIn(min = 44.dp), contentAlignment = Alignment.CenterStart) {
                    if (q.isEmpty()) Text("Search in this chat", color = p.muted, fontSize = 15.sp)
                    BasicTextField(
                        q, { search = it }, singleLine = true, textStyle = TextStyle(fontSize = 15.sp, color = p.ink), cursorBrush = SolidColor(p.accent),
                        modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Search in this chat" },
                    )
                }
                if (searching) Text(if (found.size == 1) "1 match" else "${found.size} matches", color = p.muted, fontSize = 12.5.sp, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                IconButton(onClick = { search = null }) { Icon(Icons.Rounded.Close, "Close search", tint = p.ink) }
            }
        }
        if (searching && snap.hasOlder) TextButton(onClick = { scope.launch { chat.loadOlder() } }, modifier = Modifier.fillMaxWidth()) { Text("Search earlier messages", color = p.accent) }
        AnimatedVisibility(snap.status == "offline" || backOnline, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
            Text(
                if (backOnline) "Back online" else "You're offline. Messages will send when you're back.",
                fontSize = 12.5.sp, textAlign = TextAlign.Center,
                color = if (backOnline) Color(0xFF0D5B35) else Color(0xFF6B4E00),
                modifier = Modifier.fillMaxWidth().background(if (backOnline) Color(0xFFDFF6E9) else Color(0xFFFFF4D6)).padding(8.dp),
            )
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (rows.isEmpty()) {
                Text(if (searching) "No message has that word." else snap.theme.greeting, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = p.ink, textAlign = TextAlign.Center, modifier = Modifier.align(Alignment.Center).padding(28.dp))
            } else {
                LazyColumn(state = list, reverseLayout = true, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp), modifier = Modifier.fillMaxSize()) {
                    items(rows.asReversed(), key = { it.key }) { r ->
                        Box(Modifier.animateItem(fadeInSpec = spring(stiffness = Spring.StiffnessMediumLow), placementSpec = spring(stiffness = Spring.StiffnessMediumLow))) {
                            when (r) {
                                is Row_.Day -> ChatChip(r.text, p)
                                is Row_.System -> if (r.m.meta?.event == "call" && extras != null) CallCard(r.m, p, snap, extras) else ChatChip(ChatWords.system(r.m), p, warn = r.m.meta?.event == "screenshot" || r.m.meta?.event == "recording_started", photo = r.m.meta?.avatarUrl?.takeIf { r.m.meta.event == "joined" })
                                is Row_.Typing -> Box(Modifier.padding(top = 8.dp).background(p.card, RoundedCornerShape(18.dp)).border(1.dp, p.line, RoundedCornerShape(18.dp)).padding(horizontal = 14.dp, vertical = 13.dp)) { TypingDots(p.faint) }
                                is Row_.Message -> ChatBubble(r.m, r.first, snap, chat, p, flash == r.m.id, onReply = { replyTo = it }, onJump = { id ->
                                    scope.launch {
                                        val i = rows.asReversed().indexOfFirst { it is Row_.Message && it.m.id == id }
                                        if (i >= 0) list.animateScrollToItem(i)
                                        flash = id
                                        delay(1300)
                                        flash = null
                                    }
                                }, onOpenImage = { zoomed = it }, query = search.orEmpty(), reactions = extras?.reactions == true)
                            }
                        }
                    }
                }
            }
        }
        AnimatedVisibility(snap.conduct != null, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
            snap.conduct?.let { ConductNotice(it) { chat.dismissConduct() } }
        }
        val c = snap.conversation
        when {
            snap.status == "paused" || snap.status == "off" ->
                Text("Chat is unavailable right now. Please try again later.", color = p.muted, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().navigationBarsPadding().padding(18.dp))
            c != null && c.ended -> Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(14.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.Lock, null, tint = p.muted, modifier = Modifier.size(16.dp))
                    Text("This chat has ended.", color = p.muted, modifier = Modifier.padding(start = 6.dp))
                }
                Button(onClick = { chat.startNewChat() }, colors = ButtonDefaults.buttonColors(containerColor = p.ink, contentColor = p.bg)) { Text("Start a new chat", fontWeight = FontWeight.SemiBold) }
            }
            else -> AnimatedVisibility(true, enter = slideInVertically { it } + fadeIn()) { ChatComposer(chat, p, replyTo) { replyTo = null } }
        }
    }

    if (rating) {
        val sheet = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(onDismissRequest = { rating = false }, sheetState = sheet, containerColor = p.bg) {
            ChatRatingSheet(p, emojiBase, onRate = { r, comment -> scope.launch { chat.rate(r, comment) } }, onDone = { scope.launch { sheet.hide(); rating = false } })
        }
    }
    zoomed?.let { b ->
        Dialog(onDismissRequest = { zoomed = null }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
            Box(Modifier.fillMaxSize().background(Color.Black).clickable { zoomed = null }, contentAlignment = Alignment.Center) {
                Image(b.asImageBitmap(), "Photo", Modifier.fillMaxWidth())
            }
        }
    }
}

/** A finished or missed call in the thread, with call back. */
@Composable
private fun CallCard(m: io.ftengage.chat.ChatMessage, p: ChatPalette, snap: io.ftengage.chat.ChatSnapshot, extras: ChatExtras) {
    val missed = m.meta?.callStatus == "missed"
    val alert = m.meta?.callAlert == true
    val seconds = m.meta?.seconds
    val tint = if (alert) Color(0xFFC8322B) else p.accent
    Row(
        Modifier.padding(top = 8.dp).widthIn(max = 320.dp).background(p.card, RoundedCornerShape(14.dp)).border(1.dp, p.line, RoundedCornerShape(14.dp)).padding(start = 12.dp, top = 10.dp, bottom = 10.dp, end = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(40.dp).background(tint.copy(alpha = 0.12f), RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
            Icon(if (missed) Icons.Rounded.CallMissed else Icons.Rounded.Call, null, tint = tint, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.padding(start = 12.dp).weight(1f, fill = false)) {
            Text(m.meta?.callTitle ?: "Voice call", color = p.ink, fontWeight = FontWeight.SemiBold)
            Text(if (missed || seconds == null) Words.clock(m.time) else "${Words.spoken(seconds)}, recorded", color = p.muted, fontSize = 12.5.sp)
        }
        if (extras.canCall) TextButton(onClick = extras.onCall) { Text(if (snap.conversation?.ended == true) "Request a call back" else "Call back", color = p.accent) }
    }
}

private sealed interface Row_ {
    val key: String

    data class Day(val text: String, override val key: String) : Row_
    data class System(val m: io.ftengage.chat.ChatMessage) : Row_ { override val key get() = m.clientId?.takeIf { m.pending } ?: m.id }
    data class Message(val m: io.ftengage.chat.ChatMessage, val first: Boolean) : Row_ { override val key get() = if (m.pending) "c:${m.clientId}" else m.id }
    data object Typing : Row_ { override val key = "typing" }
}

private fun buildRows(snap: io.ftengage.chat.ChatSnapshot): List<Row_> {
    val out = mutableListOf<Row_>()
    val cal = Calendar.getInstance()
    var lastDay = -1
    snap.messages.forEachIndexed { i, m ->
        val prev = snap.messages.getOrNull(i - 1)
        cal.time = m.time
        val day = cal.get(Calendar.YEAR) * 1000 + cal.get(Calendar.DAY_OF_YEAR)
        if (day != lastDay) {
            out += Row_.Day(ChatWords.day(m.time), "day:$day")
            lastDay = day
        }
        if (m.isSystem) {
            out += Row_.System(m)
        } else {
            val first = prev == null || prev.author != m.author || prev.isSystem || m.time.time - prev.time.time > 180_000
            out += Row_.Message(m, first)
        }
    }
    if (snap.agentTyping != null) out += Row_.Typing
    return out
}
