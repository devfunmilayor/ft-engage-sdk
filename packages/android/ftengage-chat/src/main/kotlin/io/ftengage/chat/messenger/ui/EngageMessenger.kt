package io.ftengage.chat.messenger.ui

import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.Toast
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.HelpOutline
import androidx.compose.material.icons.rounded.Call
import androidx.compose.material.icons.rounded.ChatBubbleOutline
import androidx.compose.material.icons.rounded.NotificationsNone
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import io.ftengage.chat.FtEngageChat
import io.ftengage.engageConversation
import io.ftengage.chat.messenger.ChatTopicChoice
import io.ftengage.chat.messenger.CallFilter
import io.ftengage.chat.messenger.MessengerData
import io.ftengage.chat.messenger.MessengerTab
import io.ftengage.chat.messenger.visibleTabs
import io.ftengage.chat.ui.EngageChatScreen
import io.ftengage.chat.ui.EngageScreenShare
import kotlinx.coroutines.launch

/** The messenger: chats, calls, updates and help in one place. `EngageChatScreen` still works on its own. */
object EngageMessenger {
    internal var opened: Pair<MessengerData, EngageMessengerOptions>? = null

    fun open(context: Context, chat: FtEngageChat, options: EngageMessengerOptions = EngageMessengerOptions()) {
        val data = opened?.first?.takeIf { it.chat === chat } ?: MessengerData(chat)
        opened = data to options
        (context.applicationContext as? Application)?.let { EngageScreenShare.attach(it, chat) }
        context.startActivity(Intent(context, EngageMessengerActivity::class.java).apply { if (context !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) })
    }
}

class EngageMessengerActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val (data, options) = EngageMessenger.opened ?: return finish()
        enableEdgeToEdge()
        window.decorView.engageConversation = true
        setContent { EngageMessengerScreen(data.chat, options, data = data, onClose = ::finish) }
    }
}

/** The messenger as a composable, for apps that place it themselves. */
@Composable
fun EngageMessengerScreen(
    chat: FtEngageChat,
    options: EngageMessengerOptions = EngageMessengerOptions(),
    onClose: (() -> Unit)? = null,
    dark: Boolean = isSystemInDarkTheme(),
    data: MessengerData = remember(chat) { MessengerData(chat) },
) {
    val context = LocalContext.current
    val host = LocalView.current
    DisposableEffect(host) {
        host.engageConversation = true
        onDispose { host.engageConversation = false }
    }
    val scope = rememberCoroutineScope()
    val s by data.snapshot.collectAsState()
    val chatSnap by chat.snapshot.collectAsState()
    val theme = s.theme?.takeIf { it.accent != null } ?: chatSnap.theme
    val c = remember(theme, dark) { MessengerColors(theme, dark) }
    var chosen by rememberSaveable { mutableStateOf(options.tab) }
    var detail by remember { mutableStateOf<Detail?>(null) }
    var touring by remember { mutableStateOf<List<TourStep>?>(null) }
    var offered by remember { mutableStateOf(false) }
    val anchors = remember { Anchors() }
    val help = options.help ?: if (s.features.help) data.servedHelp else null
    val tabs = visibleTabs(s.features, help != null)
    val current = (chosen ?: s.features.first)?.takeIf { it in tabs } ?: tabs.first()
    val canCall = options.calls != null && data.link != null && s.features.calls && s.features.customerCalls && s.status == "ready"
    val calls = rememberCalls(data, options.calls, context)

    fun load(tab: MessengerTab) {
        val f = data.snapshot.value.features
        scope.launch {
            when (tab) {
                MessengerTab.CHATS -> if (f.history) data.loadHistory()
                MessengerTab.CALLS -> if (f.calls && f.history) {
                    data.loadCalls()
                    data.seeCalls()
                }
                MessengerTab.UPDATES -> if (f.inbox) data.loadInbox()
                MessengerTab.HELP -> Unit
            }
        }
    }
    fun show(next: Detail?) {
        detail = next
        if (next !is Detail.Thread) {
            chat.leaveView()
            chat.hide()
        }
    }
    fun showTab(tab: MessengerTab) {
        chosen = tab
        show(null)
        load(tab)
    }
    fun showTickets() {
        show(Detail.Tickets)
        scope.launch { data.loadTickets() }
    }
    fun openChat(id: String) {
        chosen = MessengerTab.CHATS
        detail = Detail.Thread
        scope.launch { chat.view(id) }
    }
    fun newChat(topic: String? = null) {
        val unfinished = data.snapshot.value.history?.firstOrNull { !it.ended && it.thisDevice }
        if (unfinished != null) openChat(unfinished.id) else {
            val conv = chat.snapshot.value.conversation
            if (conv == null || conv.ended) chat.openNewConversation()
            chosen = MessengerTab.CHATS
            detail = Detail.Thread
        }
        if (topic != null) chat.send(topic)
    }
    /** The project's own topics, which place the chat they open in the right queue. */
    fun newServedChat(topic: ChatTopicChoice) {
        newChat()
        chat.send(topic.title, topicId = topic.id)
    }
    val callTeam: (String?) -> Unit = { id -> calls.place(id) { openChat(it) ; detail = Detail.Thread } }
    fun replay() {
        show(null)
        touring = tourSteps(data.snapshot.value, help != null, canCall, options.topics.isNotEmpty() || data.snapshot.value.features.topics.isNotEmpty())
    }

    LaunchedEffect(data) { data.start() }
    LaunchedEffect(s.status != "loading") {
        if (s.status == "loading") return@LaunchedEffect
        load(current)
        if (!offered && s.status == "ready" && data.tourDue()) replay()
        offered = true
    }
    LaunchedEffect(s.call) { calls.follow(s.call, s.theme?.teamName) }

    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner, data) {
        val watch = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME && data.snapshot.value.status != "loading") data.overview(listOf("chats", "calls", "inbox", "tickets", "settings", "presence"))
            if (event == Lifecycle.Event.ON_STOP) chat.hide()
        }
        owner.lifecycle.addObserver(watch)
        onDispose {
            owner.lifecycle.removeObserver(watch)
            chat.leaveView()
            chat.hide()
        }
    }
    BackHandler(detail != null || touring != null) {
        if (touring != null) touring = null else if (detail is Detail.Ticket) showTickets() else show(null)
    }

    val list: @Composable () -> Unit = {
            val stopped = s.status == "paused" || s.status == "signin"
            val team = theme.teamName ?: "Support"
            if ((current == MessengerTab.CHATS && !s.features.chats) || (stopped && (current == MessengerTab.CHATS || current == MessengerTab.CALLS))) {
                Column {
                    Header(c, current.label, onClose)
                    if (s.status == "signin") Blank(c, "Chats could not be opened", "We could not confirm your account with $team. Your history is safe.", "Try again") { scope.launch { data.reload() } }
                    else Blank(c, if (stopped) "$team chat is paused" else "Chat is not available", "Your history is safe. Help articles and updates still work.")
                }
            } else when (current) {
                MessengerTab.CHATS -> ChatsTab(
                    c, s, chatSnap, options, anchors, onClose, onOpen = ::openChat, onNew = ::newChat, onReplay = ::replay, onServed = ::newServedChat,
                    onSearch = { q -> scope.launch { data.loadHistory(q) } }, onMore = { scope.launch { data.loadHistory(more = true) } },
                    onNotifications = { chat.setNotifications(!chatSnap.notify) },
                    onTickets = if (s.features.tickets) ({ showTickets() }) else null,
                    onRetry = { scope.launch { data.reload() } },
                )
                MessengerTab.CALLS -> CallsTab(
                    c, s, onClose, onFilter = { f: CallFilter -> scope.launch { data.loadCalls(f) } }, onMore = { scope.launch { data.loadCalls(more = true) } },
                    onCall = if (canCall) ({ callTeam(it) }) else null, onOpen = { detail = Detail.Call(it) },
                )
                MessengerTab.UPDATES -> UpdatesTab(c, s, onClose, onReadAll = { ids -> scope.launch { data.readInbox(ids) } }) { m ->
                    if (!m.read) scope.launch { data.readInbox(listOf(m.id)) }
                    detail = Detail.Update(m.id)
                }
                MessengerTab.HELP -> HelpTab(c, help, onClose, onArticle = { detail = Detail.Article(it) }, onChat = if (s.features.chats) ({ newChat() }) else null)
            }
    }
    val page: @Composable (Detail) -> Unit = { d ->
            when (d) {
            Detail.Thread -> CompositionLocalProvider(
                LocalChatExtras provides ChatExtras(canCall, { callTeam(chat.snapshot.value.conversation?.id) }, s.features.attachments, s.features.voiceNotes, anchors,
                    pinned = chatSnap.conversation?.id in s.pins, onPin = { chatSnap.conversation?.let { data.togglePin(it.id) } }, reactions = s.features.reactions,
                    muted = chatSnap.conversation?.id?.takeIf { s.features.mute }?.let { it in s.features.mutedChats },
                    onMute = { chatSnap.conversation?.id?.let { id -> scope.launch { data.setChatMuted(id, id !in s.features.mutedChats) } } },
                    onEmail = chatSnap.conversation?.id?.takeIf { s.features.emailCopy }?.let { id ->
                        { scope.launch { Toast.makeText(context, data.emailChat(id), Toast.LENGTH_LONG).show() } }
                    }),
            ) { EngageChatScreen(chat, onBack = { showTab(MessengerTab.CHATS) }, dark = dark) }
            Detail.Tickets -> TicketsScreen(c, s, onBack = { show(null) }, onOpen = { show(Detail.Ticket(it)) }, onRetry = { scope.launch { data.loadTickets() } }, onMore = { scope.launch { data.loadTickets(more = true) } })
            is Detail.Ticket -> TicketScreen(c, data, d.id, s.ticketsChanged, onBack = { showTickets() }, onOpenChat = { openChat(it) })
            is Detail.Update -> UpdateDetail(c, s.inbox?.firstOrNull { it.id == d.id }, onBack = { show(null) }) { message, link ->
                val custom = options.onOpenUpdate
                if (custom != null) custom(message, link)
                else if (link != null && link.startsWith("https://")) runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            }
            is Detail.Article -> ArticleView(c, d.article, onBack = { show(null) }, help = help, onChat = if (s.features.chats) ({ newChat() }) else null)
            is Detail.Call -> CallDetail(c, d.call, onBack = { show(null) }, onCall = if (canCall) ({ callTeam(d.call.conversationId) }) else null, onOpenChat = { openChat(d.call.conversationId) })
            }
    }

    MaterialTheme(if (dark) darkColorScheme(primary = c.accent, surface = c.bg, background = c.bg) else lightColorScheme(primary = c.accent, surface = c.bg, background = c.bg)) {
        Box(Modifier.fillMaxSize().background(c.bg)) {
            Column(Modifier.fillMaxSize()) {
                calls.Ribbon(c)
                if (s.status == "offline") Text(
                    "No network. Showing what is saved on this device.",
                    Modifier.fillMaxWidth().background(c.alt).statusBarsPadding().padding(8.dp), color = c.ink, fontSize = 12.5.sp, textAlign = TextAlign.Center,
                )
                BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                    // A tablet, or a phone on its side with room for the list and the open chat together.
                    if (maxWidth >= 720.dp) Row {
                        Column(Modifier.width(340.dp).fillMaxHeight()) {
                            Box(Modifier.weight(1f).fillMaxWidth()) { list() }
                            if (tabs.size > 1) TabBar(c, tabs, current, anchors, listOf(s.badges.chats, s.badges.missedCalls, s.badges.inbox), ::showTab)
                        }
                        Box(Modifier.width(1.dp).fillMaxHeight().background(c.line))
                        Box(Modifier.weight(1f).fillMaxHeight()) {
                            detail?.let { page(it) } ?: Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Blank(c, "Nothing selected", "Pick something from the list.") }
                        }
                    } else Column {
                        Box(Modifier.weight(1f).fillMaxWidth()) { detail?.let { page(it) } ?: list() }
                        if (detail == null && tabs.size > 1) TabBar(c, tabs, current, anchors, listOf(s.badges.chats, s.badges.missedCalls, s.badges.inbox), ::showTab)
                    }
                }
            }
            calls.Screen(c)
            touring?.let { steps ->
                TourOverlay(
                    c, steps, anchors,
                    onStep = { step ->
                        step.tab?.let { chosen = it }
                        detail = if (step.inChat) Detail.Thread else null
                    },
                    onDone = { status, index ->
                        touring = null
                        show(null)
                        scope.launch { data.saveTour(status, index) }
                    },
                )
            }
        }
    }
}

@Composable
private fun TabBar(c: MessengerColors, tabs: List<MessengerTab>, current: MessengerTab, anchors: Anchors, counts: List<Int?>, onPick: (MessengerTab) -> Unit) {
    Column(Modifier.background(c.bg)) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
        Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(vertical = 6.dp), horizontalArrangement = Arrangement.SpaceAround) {
            tabs.forEach { t ->
                val on = t == current
                Column(
                    anchors.mark("tab-${t.key}").weight(1f).heightIn(min = 52.dp).clickable(role = Role.Tab) { onPick(t) }.semantics { selected = on },
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Box {
                        Box(Modifier.background(if (on) c.soft else c.bg, CircleShape).padding(horizontal = 14.dp, vertical = 4.dp)) {
                            val icon = when (t) {
                                MessengerTab.CHATS -> Icons.Rounded.ChatBubbleOutline
                                MessengerTab.CALLS -> Icons.Rounded.Call
                                MessengerTab.UPDATES -> Icons.Rounded.NotificationsNone
                                MessengerTab.HELP -> Icons.AutoMirrored.Rounded.HelpOutline
                            }
                            Icon(icon, null, tint = if (on) c.accentText else c.muted, modifier = Modifier.size(22.dp))
                        }
                        val count = counts.getOrNull(t.ordinal) ?: 0
                        if (count > 0) CountBadge(count, c.red, modifier = Modifier.align(Alignment.TopEnd))
                    }
                    Text(t.label, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = if (on) c.accentText else c.muted)
                }
            }
        }
    }
}
