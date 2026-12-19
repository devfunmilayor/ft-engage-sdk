package io.ftengage.chat.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.ftengage.chat.ChatConduct
import kotlinx.coroutines.delay

/**
 * The notice that comes up when a message used foul language. A first warning goes after a few seconds; the strict
 * warning stays until the customer closes it, because it is on their record.
 */
@Composable
internal fun ConductNotice(conduct: ChatConduct, onClose: () -> Unit) {
    LaunchedEffect(conduct) {
        if (!conduct.strict) {
            delay(9_000)
            onClose()
        }
    }
    val tone = if (conduct.strict) Color(0xFFB42318) else Color(0xFF8A5A00)
    val fill = if (conduct.strict) Color(0xFFFEECEA) else Color(0xFFFFF4D6)
    val shape = RoundedCornerShape(16.dp)
    Row(
        Modifier.fillMaxWidth().padding(start = 10.dp, end = 10.dp, bottom = 6.dp).background(fill, shape).border(1.dp, tone.copy(alpha = 0.35f), shape).padding(start = 12.dp, top = 10.dp, bottom = 10.dp, end = 2.dp),
        verticalAlignment = Alignment.Top,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Rounded.Warning, null, tint = tone, modifier = Modifier.size(20.dp))
        Column(Modifier.weight(1f)) {
            Text(if (conduct.strict) "Strict warning" else "Please keep it respectful", color = tone, fontSize = 13.sp, fontWeight = FontWeight.Bold)
            Text(conduct.text, color = tone, fontSize = 12.5.sp, lineHeight = 17.sp)
        }
        IconButton(onClick = onClose, modifier = Modifier.size(32.dp)) {
            Icon(Icons.Rounded.Close, "Close", tint = tone, modifier = Modifier.size(18.dp))
        }
    }
}
