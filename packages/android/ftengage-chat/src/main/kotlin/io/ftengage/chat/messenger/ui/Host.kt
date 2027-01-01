package io.ftengage.chat.messenger.ui

import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import io.ftengage.InboxMessage
import io.ftengage.chat.messenger.CallAudioFactory
import io.ftengage.chat.messenger.CallItem
import io.ftengage.chat.messenger.EngageHelpSource
import io.ftengage.chat.messenger.EngageTopic
import io.ftengage.chat.messenger.HelpArticle
import io.ftengage.chat.messenger.MessengerTab

/** What the messenger can be given by the app. All optional. */
data class EngageMessengerOptions(
    /** Voice calls: pass `EngageCallAudio` from `ftengage-calls`. Without it there are no call buttons. */
    val calls: CallAudioFactory? = null,
    val help: EngageHelpSource? = null,
    val topics: List<EngageTopic> = emptyList(),
    /** Opens the action of an update; without it `https` links open in the browser. */
    val onOpenUpdate: ((InboxMessage, String?) -> Unit)? = null,
    val tab: MessengerTab? = null,
)

internal sealed interface Detail {
    data object Thread : Detail
    data object Tickets : Detail
    data class Ticket(val id: String) : Detail
    data class Update(val id: String) : Detail
    data class Article(val article: HelpArticle) : Detail
    data class Call(val call: CallItem) : Detail
}

/** Where the walkthrough's spotlight goes: each real control reports its own place. */
@Stable
internal class Anchors {
    val places = mutableStateMapOf<String, Rect>()
    fun mark(name: String): Modifier = Modifier.onGloballyPositioned { places[name] = it.boundsInRoot() }
}

/** What the messenger adds to the chat screen it shows. Null when the chat screen is used on its own. */
internal class ChatExtras(
    val canCall: Boolean,
    val onCall: () -> Unit,
    val attachments: Boolean,
    val voiceNotes: Boolean,
    val anchors: Anchors,
    val pinned: Boolean = false,
    val onPin: () -> Unit = {},
    val reactions: Boolean = false,
    /** Null when one chat cannot be muted on its own. */
    val muted: Boolean? = null,
    val onMute: () -> Unit = {},
    /** Present when the signed in person can have this chat emailed to them. */
    val onEmail: (() -> Unit)? = null,
)

internal val LocalChatExtras = compositionLocalOf<ChatExtras?> { null }
