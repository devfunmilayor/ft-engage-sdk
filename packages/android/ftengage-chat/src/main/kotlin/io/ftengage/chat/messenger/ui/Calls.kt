package io.ftengage.chat.messenger.ui

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.util.Base64
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Call
import androidx.compose.material.icons.rounded.CallEnd
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.MicOff
import androidx.compose.material.icons.rounded.ScreenShare
import androidx.compose.material.icons.rounded.StopScreenShare
import androidx.compose.material.icons.rounded.VolumeUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import io.ftengage.chat.messenger.ActiveCall
import io.ftengage.chat.messenger.CallAudioFactory
import io.ftengage.chat.messenger.CallPhase
import io.ftengage.chat.messenger.MessengerCall
import io.ftengage.chat.messenger.MessengerData
import io.ftengage.chat.messenger.refusalText
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** The one call in this process. It outlives the messenger screen, so leaving and coming back finds it again. */
private object Live {
    var call by mutableStateOf<MessengerCall?>(null)
    var minimised by mutableStateOf(false)
}

/** Consent, permission, ringing and the call screen. */
@Stable
internal class Calls(private val data: MessengerData, private val factory: CallAudioFactory?, private val context: Context) {
    var askMic: ((() -> Unit) -> Unit)? = null
    private var consent by mutableStateOf<(() -> Unit)?>(null)
    private val scope get() = data.chat.scope

    fun place(conversationId: String?, openChat: (String) -> Unit) {
        if (factory == null || Live.call != null) return
        consent = {
            askMic?.invoke {
                scope.launch {
                    val chat = data.chat
                    if (conversationId != null && chat.snapshot.value.conversation?.id != conversationId) chat.view(conversationId)
                    val conv = chat.snapshot.value.conversation
                    if (conv == null || conv.ended || conv.state != "agent") {
                        if (conv != null && !conv.ended) openChat(conv.id) else chat.openNewConversation()
                        if (chat.snapshot.value.conversation == null) {
                            chat.send("Please call me.")
                            val made = withTimeoutOrNull(20_000) { chat.snapshot.first { it.conversation != null } }
                            made?.conversation?.let { openChat(it.id) }
                        }
                        chat.talkToPerson()
                        Toast.makeText(
                            context,
                            if (data.snapshot.value.teamOnline == false) "Nobody is online. Leave a message and we will reply." else "We are finding a person. Call once they join.",
                            Toast.LENGTH_LONG,
                        ).show()
                        return@launch
                    }
                    val call = MessengerCall(data, conv.agentName ?: data.snapshot.value.theme?.teamName ?: "Support", null, context.applicationContext, factory)
                    Live.minimised = false
                    Live.call = call
                    call.start(conv.id)
                }
            }
        }
    }

    fun follow(incoming: ActiveCall?, team: String?) {
        val live = Live.call
        if (incoming != null && incoming.ringingUs) {
            if (live == null && factory != null) {
                Live.minimised = false
                Live.call = MessengerCall(data, incoming.agentName ?: team ?: "Support", incoming.id, context.applicationContext, factory)
            }
        } else if (live != null && live.snapshot.value.phase == CallPhase.RINGING) {
            scope.launch {
                live.end(remote = true)
                Live.call = null
            }
        }
    }

    @Composable
    fun Ribbon(c: MessengerColors) {
        val call = Live.call ?: return
        if (!Live.minimised) return
        val s by call.snapshot.collectAsState()
        Text(
            "On a call with ${s.name}, tap to return",
            Modifier.fillMaxWidth().background(Color(0xFF13803F)).clickable(role = Role.Button) { Live.minimised = false }.statusBarsPadding().padding(10.dp),
            color = Color.White, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center,
        )
    }

    @Composable
    fun Screen(c: MessengerColors) {
        consent?.let { go ->
            AlertDialog(
                onDismissRequest = { consent = null },
                title = { Text("This call is recorded") },
                text = { Text("We keep recordings to check the quality of our help. Never say your PIN or a one-time code.") },
                confirmButton = { TextButton(onClick = { consent = null; go() }) { Text("Agree and call") } },
                dismissButton = { TextButton(onClick = { consent = null }) { Text("Not now") } },
            )
        }
        val call = Live.call ?: return
        val s by call.snapshot.collectAsState()
        LaunchedEffect(s.phase) {
            if (s.phase == CallPhase.ENDED) {
                delay(900)
                if (data.chat.snapshot.value.screen != null) data.chat.stopScreenShare()
                Live.call = null
                data.overview(listOf("chats", "calls"))
            }
        }
        if (Live.minimised) return
        val chat by data.chat.snapshot.collectAsState()
        val features by data.snapshot.collectAsState()
        var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
        var offerShare by remember { mutableStateOf(false) }
        LaunchedEffect(s.phase) {
            while (s.phase == CallPhase.CONNECTED) {
                now = System.currentTimeMillis()
                delay(1000)
            }
        }
        BackHandler { if (s.phase != CallPhase.RINGING) Live.minimised = true }
        Column(
            Modifier.fillMaxSize().background(c.bg).pointerInput(Unit) {}.statusBarsPadding().navigationBarsPadding().padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Row(Modifier.fillMaxWidth()) {
                if (s.phase != CallPhase.RINGING && s.phase != CallPhase.REFUSED) IconButton(onClick = { Live.minimised = true }) { Icon(Icons.Rounded.KeyboardArrowDown, "Minimise the call", tint = c.ink) }
            }
            val frame = chat.agentFrame
            if (frame != null) {
                val image = remember(frame) {
                    runCatching { Base64.decode(frame.substringAfter(","), Base64.DEFAULT).let { BitmapFactory.decodeByteArray(it, 0, it.size) } }.getOrNull()
                }
                Text("${s.name} is showing you their screen", color = c.muted)
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) { image?.let { Image(it.asImageBitmap(), "The screen ${s.name} is showing", Modifier.fillMaxWidth()) } }
            } else {
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Avatar(c, s.name, null, 104.dp)
                    Text(s.name, color = c.ink, fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 16.dp))
                    val line = when (s.phase) {
                        CallPhase.RINGING -> "Incoming voice call"
                        CallPhase.CONNECTING -> "Connecting"
                        CallPhase.CONNECTED -> Words.timer((now - (s.connectedAt ?: now)).coerceAtLeast(0) / 1000)
                        CallPhase.ENDED -> "Call ended"
                        CallPhase.REFUSED -> refusalText(s.refusal)
                    }
                    Text(line, color = c.muted, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 6.dp))
                    if (s.phase == CallPhase.CONNECTED || s.phase == CallPhase.CONNECTING) Text("This call is recorded", color = c.muted, fontSize = 12.sp)
                    if (chat.screen == "on") Text("You are sharing this app. Private values stay hidden.", color = c.red, fontSize = 13.sp, textAlign = TextAlign.Center)
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                when (s.phase) {
                    CallPhase.RINGING -> {
                        Round(c, Icons.Rounded.CallEnd, "Decline", c.red, Color.White) {
                            scope.launch {
                                call.end(action = "decline")
                                Live.call = null
                            }
                        }
                        Round(c, Icons.Rounded.Call, "Answer", Color(0xFF13803F), Color.White) { askMic?.invoke { scope.launch { call.answer() } } }
                    }
                    CallPhase.REFUSED -> PrimaryButton(c, "Close") { Live.call = null }
                    else -> {
                        Round(c, if (s.muted) Icons.Rounded.MicOff else Icons.Rounded.Mic, if (s.muted) "Unmute" else "Mute", if (s.muted) c.ink else c.alt, if (s.muted) c.bg else c.ink) { call.mute(!s.muted) }
                        Round(c, Icons.Rounded.VolumeUp, "Speaker", if (s.speaker) c.ink else c.alt, if (s.speaker) c.bg else c.ink) { call.speaker(!s.speaker) }
                        if (features.features.screenShare) {
                            if (chat.screen == "on") Round(c, Icons.Rounded.StopScreenShare, "Stop sharing", c.red, Color.White) { scope.launch { data.chat.stopScreenShare() } }
                            else Round(c, Icons.Rounded.ScreenShare, "Share screen", c.alt, c.ink) { offerShare = true }
                        }
                        Round(c, Icons.Rounded.CallEnd, "End", c.red, Color.White) { scope.launch { call.end() } }
                    }
                }
            }
        }
        if (offerShare) AlertDialog(
            onDismissRequest = { offerShare = false },
            title = { Text("Share this app's screen?") },
            text = { Text("${s.name} will see only this app, never the rest of your phone. Passwords, card details and anything private stay hidden. You can stop at any time.") },
            confirmButton = {
                TextButton(onClick = {
                    offerShare = false
                    Live.minimised = true
                    scope.launch { data.chat.shareScreen(listOf("point", "highlight")) }
                }) { Text("Share") }
            },
            dismissButton = { TextButton(onClick = { offerShare = false }) { Text("Not now") } },
        )
    }
}

@Composable
private fun Round(c: MessengerColors, icon: ImageVector, label: String, fill: Color, tint: Color, onClick: () -> Unit) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(64.dp).background(fill, CircleShape).clickable(role = Role.Button, onClick = onClick), contentAlignment = Alignment.Center) { Icon(icon, label, tint = tint) }
        Text(label, color = c.muted, fontSize = 12.sp, modifier = Modifier.padding(top = 6.dp))
    }
}

@Composable
internal fun rememberCalls(data: MessengerData, factory: CallAudioFactory?, context: Context): Calls {
    val calls = remember(data, factory) { Calls(data, factory, context) }
    val here = LocalContext.current
    var pending by remember { mutableStateOf<(() -> Unit)?>(null) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) pending?.invoke() else Toast.makeText(here, "Allow the microphone to talk to the team.", Toast.LENGTH_LONG).show()
        pending = null
    }
    calls.askMic = { go ->
        if (ContextCompat.checkSelfPermission(here, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) go()
        else {
            pending = go
            permission.launch(Manifest.permission.RECORD_AUDIO)
        }
    }
    return calls
}
