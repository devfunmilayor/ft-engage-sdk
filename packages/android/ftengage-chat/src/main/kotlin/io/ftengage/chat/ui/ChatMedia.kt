package io.ftengage.chat.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.drawable.AnimatedImageDrawable
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.provider.Settings
import android.util.Base64
import android.widget.ImageView
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import io.ftengage.chat.ChatAttachment
import io.ftengage.chat.ChatMessage
import io.ftengage.chat.FtEngageChat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.URL
import java.nio.ByteBuffer

internal suspend fun download(url: String): ByteArray? = withContext(Dispatchers.IO) { runCatching { URL(url).openStream().use { it.readBytes() } }.getOrNull() }

@Composable
internal fun ChatPicture(a: ChatAttachment, chat: FtEngageChat, dataSaver: Boolean, onOpen: (Bitmap) -> Unit) {
    var image by remember(a.key) { mutableStateOf<Bitmap?>(null) }
    var asked by remember(a.key) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val load: () -> Unit = {
        asked = true
        scope.launch {
            val bytes = chat.mediaUrl(a.key)?.let { download(it) } ?: return@launch
            image = withContext(Dispatchers.Default) { BitmapFactory.decodeByteArray(bytes, 0, bytes.size) }
        }
    }
    LaunchedEffect(a.key) { if (!dataSaver && a.key.isNotEmpty()) load() }
    val thumb = remember(a.thumb) { a.thumb?.let { runCatching { Base64.decode(it, Base64.DEFAULT) }.getOrNull() }?.let { BitmapFactory.decodeByteArray(it, 0, it.size) } }
    val ratio = ((a.w ?: 4).toFloat() / (a.h ?: 3)).coerceIn(0.5f, 2.2f)
    Box(
        Modifier.sizeIn(maxWidth = 260.dp, maxHeight = 320.dp).aspectRatio(ratio).clip(RoundedCornerShape(12.dp)).background(Color(0x14000000))
            .clickable(enabled = image != null) { image?.let(onOpen) },
        contentAlignment = Alignment.Center,
    ) {
        if (thumb != null) Image(thumb.asImageBitmap(), null, Modifier.fillMaxSize().blur(6.dp), contentScale = ContentScale.Crop)
        AnimatedContent(image, transitionSpec = { fadeIn(tween(220)) togetherWith fadeOut(tween(1)) }, label = "picture") { b ->
            if (b != null) Image(b.asImageBitmap(), "Photo", Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        }
        when {
            a.key.isEmpty() -> CircularProgressIndicator(Modifier.size(26.dp), color = Color.White, strokeWidth = 2.4.dp)
            image == null && !asked -> FilledTonalIconButton(onClick = load) { Icon(Icons.Rounded.Download, "Download photo") }
        }
    }
}

@Composable
internal fun VoiceNote(m: ChatMessage, chat: FtEngageChat, p: ChatPalette) {
    val a = m.attachment ?: return
    val scope = rememberCoroutineScope()
    var player by remember { mutableStateOf<MediaPlayer?>(null) }
    var playing by remember { mutableStateOf(false) }
    var at by remember { mutableFloatStateOf(0f) }
    var speed by remember { mutableFloatStateOf(1f) }
    DisposableEffect(Unit) { onDispose { player?.release() } }
    LaunchedEffect(playing) {
        while (playing) {
            player?.let { if (it.duration > 0) at = it.currentPosition.toFloat() / it.duration }
            delay(50)
        }
    }
    fun applySpeed(mp: MediaPlayer) {
        if (Build.VERSION.SDK_INT >= 23) runCatching { mp.playbackParams = mp.playbackParams.setSpeed(speed) }
    }
    val raw = a.waveform.ifEmpty { List(28) { 20 } }
    val bars = List(28) { raw[(it * raw.size / 28).coerceAtMost(raw.size - 1)] }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FilledIconButton(
            onClick = {
                val mp = player
                when {
                    playing -> { mp?.pause(); playing = false }
                    mp != null -> { mp.start(); applySpeed(mp); playing = true }
                    else -> scope.launch {
                        val url = chat.mediaUrl(a.key) ?: return@launch
                        val n = MediaPlayer()
                        n.setAudioAttributes(AudioAttributes.Builder().setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).setUsage(AudioAttributes.USAGE_MEDIA).build())
                        n.setDataSource(url)
                        n.setOnPreparedListener { it.start(); applySpeed(it); playing = true }
                        n.setOnCompletionListener { playing = false; at = 0f; it.seekTo(0) }
                        n.prepareAsync()
                        player = n
                    }
                }
            },
            enabled = a.key.isNotEmpty(),
            colors = IconButtonDefaults.filledIconButtonColors(containerColor = p.accent),
            modifier = Modifier.size(38.dp),
        ) { Icon(if (playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (playing) "Pause" else "Play voice note", tint = Color.White) }
        Row(horizontalArrangement = Arrangement.spacedBy(1.6.dp), verticalAlignment = Alignment.CenterVertically, modifier = Modifier.height(30.dp)) {
            bars.forEachIndexed { i, v ->
                Box(Modifier.width(3.dp).height((4 + 24 * v / 100f).dp).background(if (at > 0 && i / 28f <= at) p.accent else p.faint, CircleShape))
            }
        }
        TextButton(onClick = {
            speed = if (speed == 1f) 1.5f else if (speed == 1.5f) 2f else 1f
            player?.takeIf { playing }?.let { applySpeed(it) }
        }) { Text(if (speed == 1.5f) "1.5×" else "${speed.toInt()}×", fontWeight = FontWeight.Bold, color = p.muted, fontSize = 12.sp) }
        Text(ChatWords.duration(a.durationMs ?: 0), fontSize = 11.5.sp, color = p.muted, maxLines = 1)
    }
}

/** One Noto animated emoji (animated WebP, CC BY 4.0). A still emoji shows until it loads, offline, below Android 9,
 * and when the person turned animations off. */
@Composable
internal fun AnimatedEmoji(index: Int, base: String) {
    val context = LocalContext.current
    var drawable by remember { mutableStateOf<android.graphics.drawable.Drawable?>(null) }
    LaunchedEffect(index) {
        val reduced = Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
        if (Build.VERSION.SDK_INT < 28 || reduced) return@LaunchedEffect
        val bytes = download("$base/${notoCodes[index]}/512.webp") ?: return@LaunchedEffect
        drawable = withContext(Dispatchers.Default) { runCatching { ImageDecoder.decodeDrawable(ImageDecoder.createSource(ByteBuffer.wrap(bytes))) }.getOrNull() }
    }
    Box(Modifier.size(52.dp), contentAlignment = Alignment.Center) {
        val d = drawable
        if (d == null) {
            Text(ratingFaces[index], fontSize = 38.sp)
        } else {
            AndroidView(factory = { ImageView(it) }, update = { v ->
                v.setImageDrawable(d)
                if (Build.VERSION.SDK_INT >= 28) (d as? AnimatedImageDrawable)?.start()
            }, modifier = Modifier.fillMaxSize())
        }
    }
}
