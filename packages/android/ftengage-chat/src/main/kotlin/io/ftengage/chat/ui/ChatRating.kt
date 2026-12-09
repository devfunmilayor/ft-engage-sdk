package io.ftengage.chat.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

/** Five animated emoji from "Very bad" to "Loved it", an optional comment and a short thank-you. */
@Composable
internal fun ChatRatingSheet(p: ChatPalette, emojiBase: String, onRate: (Int, String) -> Unit, onDone: () -> Unit) {
    val haptic = LocalHapticFeedback.current
    var chosen by remember { mutableIntStateOf(0) }
    var comment by remember { mutableStateOf("") }
    var sent by remember { mutableStateOf(false) }
    LaunchedEffect(sent) { if (sent) { delay(1300); onDone() } }
    Column(Modifier.fillMaxWidth().imePadding().padding(start = 20.dp, end = 20.dp, bottom = 24.dp)) {
        if (sent) {
            Text("${ratingFaces[chosen - 1]}  Thank you!", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = p.ink, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(vertical = 28.dp))
            return@Column
        }
        Text("How was this chat?", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = p.ink)
        Text("Your rating helps the team.", color = p.muted, modifier = Modifier.padding(top = 4.dp, bottom = 18.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            repeat(5) { i ->
                val on = chosen == i + 1
                val scale by animateFloatAsState(if (on) 1.3f else 1f, spring(dampingRatio = Spring.DampingRatioHighBouncy, stiffness = Spring.StiffnessMedium), label = "pick$i")
                Box(
                    Modifier.scale(scale).alpha(if (chosen == 0 || on) 1f else 0.35f)
                        .semantics { contentDescription = ratingWords[i]; selected = on }
                        .clickable(remember { MutableInteractionSource() }, null, role = Role.Button) {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            chosen = i + 1
                        },
                ) { AnimatedEmoji(i, emojiBase) }
            }
        }
        AnimatedContent(chosen, transitionSpec = { fadeIn() togetherWith fadeOut() }, label = "word") { c ->
            Text(if (c == 0) " " else ratingWords[c - 1], fontWeight = FontWeight.SemiBold, color = p.ink, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(vertical = 10.dp))
        }
        AnimatedVisibility(chosen > 0, enter = expandVertically() + fadeIn()) {
            Column {
                OutlinedTextField(comment, { comment = it.take(1000) }, placeholder = { Text("Anything to add? (optional)") }, minLines = 2, maxLines = 4, modifier = Modifier.fillMaxWidth())
                Button(
                    onClick = { onRate(chosen, comment.trim()); sent = true },
                    colors = ButtonDefaults.buttonColors(containerColor = p.accent),
                    modifier = Modifier.fillMaxWidth().padding(top = 10.dp).height(48.dp),
                ) { Text("Send", fontSize = 16.sp, fontWeight = FontWeight.SemiBold) }
            }
        }
    }
}
