package io.ftengage.chat.ui

import android.app.Activity
import android.app.Application
import android.graphics.PixelFormat
import android.os.Bundle
import android.util.Base64
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.updateTransition
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ScreenShare
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import io.ftengage.FrameCapture
import io.ftengage.FrameConfig
import io.ftengage.chat.ChatSnapshot
import io.ftengage.chat.FtEngageChat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/**
 * Lets your team see this app's screen during a chat, when the customer agrees. Call `EngageScreenShare.attach(app, chat)`
 * once you have the chat. Only your app is shared, never the rest of the phone: each picture is masked exactly like
 * replay, sent only when the screen changes, and never stored. The consent card, the bar and the pointer live in their
 * own small windows, so they never appear in what the team sees.
 */
object EngageScreenShare {
    private var current: Controller? = null

    fun attach(app: Application, chat: FtEngageChat) {
        if (current?.chat === chat) return
        current?.close()
        current = Controller(app, chat)
    }

    fun detach() {
        current?.close()
        current = null
    }

    private class Controller(val app: Application, val chat: FtEngageChat) : Application.ActivityLifecycleCallbacks {
        private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        private var activity: Activity? = null
        private val views = mutableListOf<View>()
        private var loop: Job? = null
        private var lastHash = ""
        private var lastSent = 0L
        private var busy = false

        init {
            app.registerActivityLifecycleCallbacks(this)
            scope.launch { chat.snapshot.collect { follow(it) } }
        }

        private fun follow(s: ChatSnapshot) {
            if (s.screen != null && views.isEmpty()) activity?.let(::show)
            if (s.screen == "on" && loop == null) {
                lastHash = ""
                loop = scope.launch {
                    while (true) {
                        tick()
                        delay(500)
                    }
                }
            } else if (s.screen != "on") {
                loop?.cancel()
                loop = null
            }
        }

        private fun tick() {
            val a = activity ?: return
            if (busy || chat.snapshot.value.screen != "on") return
            busy = true
            FrameCapture.take(a, FrameConfig(width = 360)) { frame ->
                scope.launch {
                    try {
                        if (frame == null) return@launch
                        if (frame.hash == lastHash && System.currentTimeMillis() - lastSent < 20_000) return@launch
                        if (chat.sendScreenFrame("data:${frame.mime};base64,${Base64.encodeToString(frame.bytes, Base64.NO_WRAP)}")) {
                            lastHash = frame.hash
                            lastSent = System.currentTimeMillis()
                        }
                    } finally {
                        busy = false
                    }
                }
            }
        }

        private fun panel(a: ComponentActivity, gravity: Int, touchable: Boolean, fullScreen: Boolean, content: @Composable () -> Unit) {
            val view = ComposeView(a).apply {
                setViewTreeLifecycleOwner(a)
                setViewTreeSavedStateRegistryOwner(a)
                setContent(content)
            }
            val flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                (if (touchable) 0 else WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
            val params = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                if (fullScreen) WindowManager.LayoutParams.MATCH_PARENT else WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.TYPE_APPLICATION_PANEL,
                flags,
                PixelFormat.TRANSLUCENT,
            ).apply {
                this.gravity = gravity
                token = a.window.decorView.applicationWindowToken
            }
            runCatching { a.windowManager.addView(view, params) }.onSuccess { views += view }
        }

        private fun show(a: Activity) {
            if (a !is ComponentActivity || a.window.decorView.applicationWindowToken == null) return
            panel(a, Gravity.FILL, touchable = false, fullScreen = true) { PointLayer(chat) }
            panel(a, Gravity.TOP, touchable = true, fullScreen = false) { SharingBar(chat) }
            panel(a, Gravity.BOTTOM, touchable = true, fullScreen = false) { ConsentPanel(chat) }
        }

        private fun hide() {
            val a = activity
            views.forEach { v -> runCatching { a?.windowManager?.removeViewImmediate(v) } }
            views.clear()
        }

        override fun onActivityResumed(a: Activity) {
            activity = a
            if (chat.snapshot.value.screen != null) a.window.decorView.post { if (activity === a && views.isEmpty()) show(a) }
        }

        override fun onActivityPaused(a: Activity) {
            if (activity === a) hide()
        }

        override fun onActivityCreated(a: Activity, b: Bundle?) = Unit
        override fun onActivityStarted(a: Activity) = Unit
        override fun onActivityStopped(a: Activity) = Unit
        override fun onActivitySaveInstanceState(a: Activity, b: Bundle) = Unit
        override fun onActivityDestroyed(a: Activity) {
            if (activity === a) activity = null
        }

        fun close() {
            hide()
            app.unregisterActivityLifecycleCallbacks(this)
            scope.cancel()
        }
    }
}

@Composable
private fun palette(s: ChatSnapshot) = ChatPalette(s.theme, isSystemInDarkTheme())

@Composable
private fun SharingBar(chat: FtEngageChat) {
    val s by chat.snapshot.collectAsState()
    if (s.screen != "on") return
    Row(
        Modifier.statusBarsPadding().padding(horizontal = 12.dp, vertical = 6.dp).fillMaxWidth()
            .background(Color(0xFFE5484D), RoundedCornerShape(22.dp)).padding(start = 14.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = androidx.compose.ui.Alignment.CenterVertically,
    ) {
        Icon(Icons.Rounded.ScreenShare, null, tint = Color.White, modifier = Modifier.size(18.dp))
        Text("Sharing this app with ${s.theme.teamName ?: "the team"}", color = Color.White, fontWeight = FontWeight.SemiBold, maxLines = 1, modifier = Modifier.weight(1f).padding(start = 8.dp))
        val scope = androidx.compose.runtime.rememberCoroutineScope()
        TextButton(
            onClick = { scope.launch { chat.stopScreenShare() } },
            colors = ButtonDefaults.textButtonColors(containerColor = Color.White, contentColor = Color(0xFFE5484D)),
        ) { Text("Stop", fontWeight = FontWeight.Bold) }
    }
}

@Composable
private fun ConsentPanel(chat: FtEngageChat) {
    val s by chat.snapshot.collectAsState()
    if (s.screen != "asked") return
    val p = palette(s)
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = p.card,
        shadowElevation = 12.dp,
        modifier = Modifier.navigationBarsPadding().padding(12.dp).fillMaxWidth(),
    ) {
        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                Box(Modifier.size(40.dp).background(p.accent.copy(alpha = 0.12f), CircleShape), contentAlignment = androidx.compose.ui.Alignment.Center) {
                    Icon(Icons.Rounded.ScreenShare, null, tint = p.accent)
                }
                Text("${s.screenAskedBy ?: s.theme.teamName ?: "The team"} wants to see this app's screen", fontSize = 16.5.sp, fontWeight = FontWeight.Bold, color = p.ink, modifier = Modifier.padding(start = 12.dp))
            }
            Text("Only this app is shared, never the rest of your phone. Passwords, card details and anything private stay hidden. You can stop at any time.", color = p.muted)
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedButton(onClick = { scope.launch { chat.answerScreenShare(false) } }, modifier = Modifier.weight(1f)) { Text("Not now") }
                Button(onClick = { scope.launch { chat.answerScreenShare(true) } }, colors = ButtonDefaults.buttonColors(containerColor = p.accent), modifier = Modifier.weight(1f)) { Text("Share") }
            }
        }
    }
}

@Composable
private fun PointLayer(chat: FtEngageChat) {
    val s by chat.snapshot.collectAsState()
    s.highlight?.takeIf { s.screen == "on" }?.let { h ->
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val ring = palette(s).accent
            Box(
                Modifier.offset { IntOffset((constraints.maxWidth * h.x).roundToInt(), (constraints.maxHeight * h.y).roundToInt()) }
                    .size(maxWidth * h.w.toFloat(), maxHeight * h.h.toFloat()).border(3.dp, ring, RoundedCornerShape(10.dp)).background(ring.copy(alpha = 0.12f), RoundedCornerShape(10.dp)),
            )
        }
    }
    val point = s.point ?: return
    var shown by remember(point.at) { mutableStateOf(System.currentTimeMillis() - point.at < 2000) }
    LaunchedEffect(point.at) {
        delay(1800)
        shown = false
    }
    if (!shown) return
    val p = palette(s)
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val x = with(density) { (constraints.maxWidth * point.x).toFloat() - 32.dp.toPx() }
        val y = with(density) { (constraints.maxHeight * point.y).toFloat() - 32.dp.toPx() }
        var go by remember(point.at) { mutableStateOf(false) }
        LaunchedEffect(point.at) { go = true }
        val t = updateTransition(go, label = "point")
        val k by t.animateFloat({ tween(1600) }, label = "k") { if (it) 1f else 0f }
        Box(
            Modifier.offset { IntOffset(x.roundToInt(), y.roundToInt()) }.size(64.dp).scale(0.4f + k).alpha(1f - k)
                .background(p.accent.copy(alpha = 0.12f), CircleShape).border(4.dp, p.accent, CircleShape),
        )
    }
}
