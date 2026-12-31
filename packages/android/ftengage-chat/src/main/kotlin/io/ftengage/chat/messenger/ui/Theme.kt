package io.ftengage.chat.messenger.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.ftengage.chat.ChatTheme
import io.ftengage.chat.ui.ChatPalette
import io.ftengage.chat.ui.Photo

internal class MessengerColors(theme: ChatTheme, val dark: Boolean) {
    val palette = ChatPalette(theme, dark)
    val accent = palette.accent
    val onAccent = if (accent.luminance() > 0.4f) Color(0xFF13181B) else Color.White
    private fun pick(light: Long, night: Long) = Color(if (dark) night else light)
    val bg = pick(0xFFFFFFFF, 0xFF15181A)
    val alt = pick(0xFFF3F5F6, 0xFF1D2124)
    val line = pick(0xFFE3E7E9, 0xFF2B3034)
    val ink = pick(0xFF13181B, 0xFFEEF1F2)
    val muted = pick(0xFF596268, 0xFFA3ADB3)
    val red = pick(0xFFC8322B, 0xFFFF7A72)
    val online = Color(0xFF22A861)
    val soft = accent.copy(alpha = if (dark) 0.24f else 0.11f).compositeOver(bg)
    /** Coloured text: a light company colour is darkened until it reads. */
    val accentText = readable(accent, bg)

    private fun readable(c: Color, on: Color): Color {
        var out = c
        val toward = if (dark) Color.White else Color.Black
        var i = 0
        while (contrast(out, on) < 4.5f && i++ < 20) out = toward.copy(alpha = 0.1f).compositeOver(out)
        return out
    }

    private fun contrast(a: Color, b: Color): Float {
        val x = a.luminance() + 0.05f
        val y = b.luminance() + 0.05f
        return if (x > y) x / y else y / x
    }
}

@Composable
internal fun Avatar(c: MessengerColors, name: String?, url: String?, size: Dp = 44.dp, online: Boolean? = null, assistant: Boolean = false) {
    Box(Modifier.size(size)) {
        Photo(url, size, c.palette, initial = name?.trim()?.take(1)?.uppercase().orEmpty(), ai = assistant)
        if (online == true) Box(
            Modifier.align(Alignment.BottomEnd).size(size * 0.3f).background(c.bg, CircleShape).padding(2.dp).background(c.online, CircleShape)
                .semantics { contentDescription = "Online" },
        )
    }
}

@Composable
internal fun CountBadge(count: Int, color: Color, on: Color = Color.White, modifier: Modifier = Modifier) {
    Box(modifier.widthIn(min = 19.dp).heightIn(min = 19.dp).background(color, CircleShape).padding(horizontal = 6.dp), contentAlignment = Alignment.Center) {
        Text(if (count > 99) "99+" else "$count", color = on, fontSize = 11.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
internal fun PrimaryButton(c: MessengerColors, text: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(
        modifier.heightIn(min = 46.dp).clip(RoundedCornerShape(10.dp)).background(c.accent).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 18.dp),
        contentAlignment = Alignment.Center,
    ) { Text(text, color = c.onAccent, fontWeight = FontWeight.SemiBold) }
}

@Composable
internal fun GhostButton(c: MessengerColors, text: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(
        modifier.heightIn(min = 46.dp).clip(RoundedCornerShape(10.dp)).border(1.dp, c.line, RoundedCornerShape(10.dp)).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 18.dp),
        contentAlignment = Alignment.Center,
    ) { Text(text, color = c.ink, fontWeight = FontWeight.SemiBold) }
}

@Composable
internal fun Chips(c: MessengerColors, labels: List<String>, selected: Int, onPick: (Int) -> Unit) {
    Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        labels.forEachIndexed { i, label ->
            val on = i == selected
            Box(
                Modifier.heightIn(min = 40.dp).clip(CircleShape).background(if (on) c.ink else c.bg).border(1.dp, if (on) c.ink else c.line, CircleShape)
                    .clickable(role = Role.Tab) { onPick(i) }.semantics { this.contentDescription = if (on) "$label, selected" else label }.padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) { Text(label, color = if (on) c.bg else c.ink, fontSize = 14.sp) }
        }
    }
}

@Composable
internal fun Blank(c: MessengerColors, title: String, body: String, action: String? = null, onAction: () -> Unit = {}) {
    Column(Modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(title, color = c.ink, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
        Text(body, color = c.muted, textAlign = TextAlign.Center)
        if (action != null) PrimaryButton(c, action, onClick = onAction)
    }
}

/** Loading rows: the shape of the list with a light moving across it. */
@Composable
internal fun SkeletonRows(c: MessengerColors, rows: Int = 6) {
    val t = rememberInfiniteTransition(label = "shimmer")
    val x by t.animateFloat(-400f, 1200f, infiniteRepeatable(tween(1400, easing = LinearEasing), RepeatMode.Restart), label = "x")
    val brush = Brush.linearGradient(listOf(c.alt, c.line, c.alt), start = Offset(x, 0f), end = Offset(x + 400f, 0f))
    Column(Modifier.semantics { contentDescription = "Loading" }) {
        repeat(rows) {
            Row(Modifier.fillMaxWidth().padding(16.dp, 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(Modifier.size(44.dp).background(brush, CircleShape))
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(Modifier.size(150.dp, 14.dp).background(brush, RoundedCornerShape(6.dp)))
                    Box(Modifier.size(230.dp, 12.dp).background(brush, RoundedCornerShape(6.dp)))
                }
            }
        }
    }
}
