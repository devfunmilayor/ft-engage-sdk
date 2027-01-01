package io.ftengage.chat.messenger.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.ftengage.chat.messenger.MessengerData
import io.ftengage.chat.messenger.MessengerSnapshot
import io.ftengage.chat.messenger.TicketItem
import io.ftengage.chat.parseTime
import java.text.SimpleDateFormat
import java.util.Locale

private fun word(status: String) = status.replaceFirstChar { it.uppercase() }

private fun time(at: String) = SimpleDateFormat("d MMM, HH:mm", Locale.getDefault()).format(parseTime(at))

@Composable
private fun TicketBadge(c: MessengerColors, t: TicketItem) {
    Text(
        word(t.status), color = if (t.done) c.muted else c.accentText, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold,
        modifier = Modifier.background(if (t.done) c.alt else c.soft, RoundedCornerShape(10.dp)).padding(horizontal = 9.dp, vertical = 2.dp),
    )
}

/** The row in the chat list that opens the person's tickets. */
@Composable
internal fun TicketsEntry(c: MessengerColors, onOpen: () -> Unit) {
    Row(
        Modifier.padding(horizontal = 16.dp, vertical = 4.dp).fillMaxWidth().heightIn(min = 44.dp).border(1.dp, c.line, RoundedCornerShape(10.dp)).clickable(onClick = onOpen).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("Your tickets", color = c.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
        Text("›", color = c.muted, fontSize = 20.sp)
    }
}

@Composable
internal fun TicketsScreen(c: MessengerColors, s: MessengerSnapshot, onBack: () -> Unit, onOpen: (String) -> Unit, onRetry: () -> Unit, onMore: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        BackHeader(c, "Your tickets", onBack)
        val tickets = s.tickets
        when {
            tickets == null && s.ticketsFailed -> Blank(c, "Could not load your tickets", "Check your connection and try again.", "Try again", onRetry)
            tickets == null -> SkeletonRows(c, 4)
            tickets.isEmpty() -> Blank(c, "No tickets yet", "When the team needs to follow something up, it shows here.")
            else -> LazyColumn(Modifier.fillMaxSize()) {
                items(tickets, key = { it.id }) { t ->
                    Row(
                        Modifier.fillMaxWidth().clickable { onOpen(t.id) }.padding(16.dp, 12.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(t.subject, color = c.ink, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text("#${t.number} · Updated ${Words.listTime(t.updatedAt)}", color = c.muted, fontSize = 13.sp)
                        }
                        TicketBadge(c, t)
                    }
                }
                if (s.ticketsCursor != null) item { GhostButton(c, "Show more", Modifier.padding(16.dp).fillMaxWidth(), onMore) }
            }
        }
    }
}

@Composable
internal fun TicketScreen(c: MessengerColors, data: MessengerData, id: String, changed: Int, onBack: () -> Unit, onOpenChat: (String) -> Unit) {
    var ticket by remember(id) { mutableStateOf<TicketItem?>(null) }
    var failed by remember(id) { mutableStateOf(false) }
    var tries by remember(id) { mutableStateOf(0) }
    LaunchedEffect(id, changed, tries) {
        data.ticket(id)?.let { ticket = it }
        failed = ticket == null
    }
    Column(Modifier.fillMaxSize()) {
        BackHeader(c, ticket?.let { "Ticket #${it.number}" } ?: "Ticket", onBack)
        val t = ticket
        when {
            t != null -> Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(t.subject, color = c.ink, fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
                Box { TicketBadge(c, t) }
                t.dueAt?.let { Text("Expected by ${time(it)}", color = c.muted, fontSize = 14.sp) }
                t.timeline.forEach { step ->
                    Column(Modifier.semantics(mergeDescendants = true) {}) {
                        Text(step.note ?: word(step.status), color = c.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                        Text(time(step.at), color = c.muted, fontSize = 12.5.sp)
                    }
                }
                t.conversationId?.let { chat -> PrimaryButton(c, "Open the chat", Modifier.fillMaxWidth()) { onOpenChat(chat) } }
            }
            failed -> Blank(c, "Could not load this ticket", "Check your connection and try again.", "Try again") {
                failed = false
                tries++
            }
            else -> SkeletonRows(c, 3)
        }
    }
}
