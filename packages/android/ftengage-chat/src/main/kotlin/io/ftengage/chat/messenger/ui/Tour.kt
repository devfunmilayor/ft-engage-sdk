package io.ftengage.chat.messenger.ui

import android.provider.Settings
import android.view.accessibility.AccessibilityManager
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.ftengage.chat.messenger.MessengerSnapshot
import io.ftengage.chat.messenger.MessengerTab
import io.ftengage.chat.messenger.visibleTabs
import kotlinx.coroutines.delay

internal data class TourStep(val name: String, val title: String, val body: String, val anchor: String? = null, val tab: MessengerTab? = null, val inChat: Boolean = false)

/** A step is dropped when its part is switched off; the company's wording replaces ours. */
internal fun tourSteps(s: MessengerSnapshot, help: Boolean, calls: Boolean, topics: Boolean = false): List<TourStep> {
    val f = s.features
    val tabs = visibleTabs(f, help)
    val chats = MessengerTab.CHATS in tabs
    return listOfNotNull(
        TourStep(
            "welcome", "Welcome to ${s.theme?.teamName ?: "our"} support",
            if (f.assistant) "Message us here. Our assistant answers first, and you can ask for a person at any time." else "A quick tour of where everything is. It takes under a minute.",
        ),
        TourStep("history", "Every chat is kept", "Scroll back through past conversations, or search for a word someone said.", "history", MessengerTab.CHATS).takeIf { chats && f.history },
        TourStep("newChat", "Start a new chat", if (topics) "Pick a topic and you reach the right team first time." else "One tap and you are talking to the team.", "newChat", MessengerTab.CHATS).takeIf { chats },
        TourStep(
            "composer", "Say it your way",
            (if (f.attachments && f.voiceNotes) "Type, send a photo or document, or record a voice note." else "Type your message and see when it is read.") + " Card numbers, PINs and codes are hidden.",
            "composer", MessengerTab.CHATS, inChat = true,
        ).takeIf { chats },
        TourStep("callButton", "Call from any chat", "The person who answers already knows what you wrote. Calls are recorded.", "callButton", MessengerTab.CHATS, inChat = true).takeIf { chats && calls },
        TourStep("share", "Show us what you see", "During a call you can share this app's screen. Private values stay hidden and you can stop at any time.").takeIf { f.screenShare && calls },
        TourStep("calls", "Your calls in one place", "Missed, received and dialled calls, each with a call back button.", "tab-calls", MessengerTab.CALLS).takeIf { MessengerTab.CALLS in tabs },
        TourStep("updates", "News from us lands here", "Offers, safety notices and account news, with a badge when unread.", "tab-updates", MessengerTab.UPDATES).takeIf { MessengerTab.UPDATES in tabs },
        TourStep("help", "Answers without waiting", "Search short articles. If one does not help, chat with us from the same page.", "tab-help", MessengerTab.HELP).takeIf { MessengerTab.HELP in tabs },
        TourStep("done", "You are set", "You can replay this tour from the More menu at any time."),
    ).map { it.copy(body = f.walkthrough.text[it.name] ?: it.body) }
}

@Composable
internal fun TourOverlay(c: MessengerColors, steps: List<TourStep>, anchors: Anchors, onStep: (TourStep) -> Unit, onDone: (status: String, step: Int) -> Unit) {
    var index by rememberSaveable { mutableStateOf(0) }
    val context = LocalContext.current
    // Someone reading with TalkBack, or with animations off, moves on their own.
    val still = remember {
        val reader = (context.getSystemService(android.content.Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager)?.isTouchExplorationEnabled == true
        reader || Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
    var paused by remember { mutableStateOf(still) }
    val at = index.coerceAtMost(steps.lastIndex)
    val step = steps[at]
    LaunchedEffect(at) { onStep(step) }
    LaunchedEffect(at, paused) {
        if (!paused && at < steps.lastIndex) {
            delay(5000)
            index = at + 1
        }
    }
    val hole = step.anchor?.let { anchors.places[it] }
    BoxWithConstraints(Modifier.fillMaxSize().pointerInput(Unit) {}) {
        Canvas(Modifier.fillMaxSize().graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)) {
            drawRect(Color.Black.copy(alpha = 0.6f))
            if (hole != null) {
                val pad = 6.dp.toPx()
                drawRoundRect(Color.Transparent, Offset(hole.left - pad, hole.top - pad), Size(hole.width + pad * 2, hole.height + pad * 2), CornerRadius(14.dp.toPx()), blendMode = BlendMode.Clear)
            }
        }
        val top = hole != null && hole.center.y > constraints.maxHeight / 2
        Column(
            Modifier.align(if (hole == null) Alignment.Center else if (top) Alignment.TopCenter else Alignment.BottomCenter)
                .statusBarsPadding().navigationBarsPadding().padding(20.dp).fillMaxWidth().background(c.bg, RoundedCornerShape(20.dp)).padding(18.dp)
                .semantics { liveRegion = LiveRegionMode.Polite },
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text("${at + 1} of ${steps.size}", color = c.muted, fontSize = 12.sp)
            Text(step.title, color = c.ink, fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Text(step.body, color = c.muted)
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = { onDone("skipped", at) }) { Text("Skip", color = c.muted) }
                if (!still) TextButton(onClick = { paused = !paused }) { Text(if (paused) "Play" else "Pause", color = c.muted) }
                Box(Modifier.weight(1f))
                if (at > 0) TextButton(onClick = { paused = true; index = at - 1 }) { Text("Back", color = c.accentText) }
                PrimaryButton(c, if (at == steps.lastIndex) "Done" else "Next") { if (at == steps.lastIndex) onDone("completed", at) else index = at + 1 }
            }
        }
    }
}
