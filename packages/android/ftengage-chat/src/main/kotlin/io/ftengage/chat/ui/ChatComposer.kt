package io.ftengage.chat.ui

import android.Manifest
import android.content.Context
import android.widget.Toast
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.rounded.AddPhotoAlternate
import androidx.compose.material.icons.rounded.AttachFile
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.FiberManualRecord
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import io.ftengage.chat.ChatAttachment
import io.ftengage.chat.ChatMessage
import io.ftengage.chat.FtEngageChat
import io.ftengage.chat.messenger.ui.LocalChatExtras
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File

/** Shrinks a photo to 1600px, re-encodes it (which drops location and other EXIF) and makes a 24px preview. */
internal fun preparePhoto(context: Context, uri: Uri): Pair<ByteArray, ChatAttachment>? = runCatching {
    val source: Bitmap = if (Build.VERSION.SDK_INT >= 28) {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { d, info, _ ->
            val s = minOf(1f, 1600f / maxOf(info.size.width, info.size.height))
            d.setTargetSize((info.size.width * s).toInt(), (info.size.height * s).toInt())
            d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
    } else {
        context.contentResolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it) }.let { b ->
            val s = minOf(1f, 1600f / maxOf(b.width, b.height))
            Bitmap.createScaledBitmap(b, (b.width * s).toInt(), (b.height * s).toInt(), true)
        }
    }
    val out = ByteArrayOutputStream().also { source.compress(Bitmap.CompressFormat.JPEG, 78, it) }.toByteArray()
    val tiny = Bitmap.createScaledBitmap(source, 24, maxOf(1, 24 * source.height / source.width), true)
    val thumb = Base64.encodeToString(ByteArrayOutputStream().also { tiny.compress(Bitmap.CompressFormat.JPEG, 50, it) }.toByteArray(), Base64.NO_WRAP)
    out to ChatAttachment(mime = "image/jpeg", w = source.width, h = source.height, thumb = thumb.takeIf { it.length < 2200 })
}.getOrNull()

private class Recorder(private val context: Context) {
    var recorder: MediaRecorder? = null
    var file: File? = null
    val samples = mutableListOf<Float>()

    fun start(): Boolean = runCatching {
        val f = File(context.cacheDir, "ft_chat_${System.currentTimeMillis()}.m4a")
        val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(context) else @Suppress("DEPRECATION") MediaRecorder()
        r.setAudioSource(MediaRecorder.AudioSource.MIC)
        r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
        r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
        r.setAudioChannels(1)
        r.setAudioSamplingRate(22050)
        r.setAudioEncodingBitRate(24000)
        r.setOutputFile(f.absolutePath)
        r.prepare()
        r.start()
        recorder = r
        file = f
        samples.clear()
        true
    }.getOrDefault(false)

    fun level(): Float = (recorder?.maxAmplitude ?: 0).let { (it / 20000f).coerceIn(0f, 1f) }.also { samples += it }

    fun stop(keep: Boolean, ms: Long): Triple<ByteArray, Int, List<Int>>? {
        val r = recorder ?: return null
        recorder = null
        runCatching { r.stop() }
        r.release()
        val f = file ?: return null
        try {
            if (!keep || ms < 700) return null
            val bytes = f.readBytes()
            val wave = List(48) { i -> if (samples.isEmpty()) 4 else (samples[(i * samples.size / 48).coerceAtMost(samples.size - 1)] * 100).toInt().coerceIn(4, 100) }
            return Triple(bytes, ms.toInt(), wave)
        } finally {
            f.delete()
        }
    }
}

@Composable
internal fun ChatComposer(chat: FtEngageChat, p: ChatPalette, replyTo: ChatMessage?, onReplyDone: () -> Unit) {
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    var text by remember { mutableStateOf("") }
    val rec = remember { Recorder(context) }
    var started by remember { mutableLongStateOf(0L) }
    var now by remember { mutableLongStateOf(0L) }
    val levels = remember { mutableStateListOf<Float>() }
    val recording = started > 0
    val extras = LocalChatExtras.current
    val hasText = text.isNotBlank()
    DisposableEffect(Unit) { onDispose { rec.stop(false, 0) } }

    fun startRecording() {
        if (!rec.start()) return
        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        levels.clear()
        started = System.currentTimeMillis()
    }
    fun stopRecording(keep: Boolean) {
        val ms = System.currentTimeMillis() - started
        started = 0
        val note = rec.stop(keep, ms) ?: return
        chat.sendMedia("voice", note.first, "audio/mp4", ChatAttachment(mime = "audio/mp4", durationMs = note.second, waveform = note.third), replyTo = replyTo?.id)
        onReplyDone()
    }
    LaunchedEffect(recording) {
        while (started > 0) {
            levels += rec.level()
            if (levels.size > 36) levels.removeAt(0)
            now = System.currentTimeMillis()
            if (now - started >= 300_000) stopRecording(true)
            delay(80)
        }
    }
    val askMic = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { if (it) startRecording() }
    val pickPhoto = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val (bytes, extra) = withContext(Dispatchers.Default) { preparePhoto(context, uri) } ?: return@launch
            chat.sendMedia("image", bytes, "image/jpeg", extra, caption = text, replyTo = replyTo?.id)
            text = ""
            onReplyDone()
        }
    }

    val pickDocument = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val picked = withContext(Dispatchers.Default) { prepareDocument(context, uri) }
            if (picked == null) {
                Toast.makeText(context, "That file cannot be sent. Use PDF, Word, Excel, PowerPoint, CSV or text up to 10 MB.", Toast.LENGTH_LONG).show()
                return@launch
            }
            chat.sendMedia("file", picked.first, picked.second.mime, picked.second, replyTo = replyTo?.id)
            onReplyDone()
        }
    }

    Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(start = 8.dp, end = 8.dp, top = 6.dp, bottom = 8.dp)) {
        AnimatedVisibility(replyTo != null, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
            replyTo?.let { Box(Modifier.padding(bottom = 6.dp)) { QuoteBox(it, p, onClose = onReplyDone) } }
        }
        val attachButtons: @Composable () -> Unit = {
            if (recording) {
                IconButton(onClick = { stopRecording(false) }, modifier = Modifier.size(46.dp)) { Icon(Icons.Rounded.DeleteOutline, "Cancel recording", tint = Color(0xFFE5484D)) }
            } else if (extras?.attachments != false) {
                IconButton(onClick = { pickPhoto.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, modifier = Modifier.size(46.dp)) {
                    Icon(Icons.Rounded.AddPhotoAlternate, "Send a photo", tint = p.muted)
                }
                IconButton(onClick = { pickDocument.launch(DOCUMENT_TYPES) }, modifier = Modifier.size(46.dp)) {
                    Icon(Icons.Rounded.AttachFile, "Send a document", tint = p.muted)
                }
            }
        }
        val inputField: @Composable (Modifier, Boolean) -> Unit = { modifier, boxed ->
            Box(
                modifier.heightIn(min = 46.dp).then(if (boxed) Modifier.background(p.card, RoundedCornerShape(23.dp)).border(1.dp, p.line, RoundedCornerShape(23.dp)) else Modifier)
                    .padding(horizontal = if (boxed) 16.dp else 8.dp, vertical = 12.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (recording) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.FiberManualRecord, null, tint = Color(0xFFE5484D), modifier = Modifier.size(12.dp))
                        Text(ChatWords.duration((now - started).coerceAtLeast(0).toInt()), color = p.ink, modifier = Modifier.padding(start = 6.dp))
                        Spacer(Modifier.weight(1f))
                        levels.forEach { v -> Box(Modifier.padding(horizontal = 1.dp).width(3.dp).height((4 + 18 * v).dp).background(p.accent, CircleShape)) }
                    }
                } else {
                    if (text.isEmpty()) Text("Message", color = p.faint, fontSize = 16.sp)
                    BasicTextField(
                        value = text,
                        onValueChange = { text = it.take(4000); chat.typing() },
                        textStyle = TextStyle(fontSize = 16.sp, color = p.ink),
                        cursorBrush = SolidColor(p.accent),
                        maxLines = 6,
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
        val sendButton: @Composable () -> Unit = {
            val send = hasText || recording
            val voice = extras?.voiceNotes != false
            FilledIconButton(
                onClick = {
                    when {
                        recording -> stopRecording(true)
                        hasText -> {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            chat.send(text, replyTo?.id)
                            text = ""
                            onReplyDone()
                        }
                        !voice -> Unit
                        ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED -> startRecording()
                        else -> askMic.launch(Manifest.permission.RECORD_AUDIO)
                    }
                },
                colors = IconButtonDefaults.filledIconButtonColors(containerColor = p.accent),
                modifier = Modifier.size(46.dp),
            ) {
                AnimatedContent(send, transitionSpec = { scaleIn(spring(dampingRatio = Spring.DampingRatioMediumBouncy)) + fadeIn() togetherWith scaleOut() + fadeOut() }, label = "send") { s ->
                    Icon(if (s || !voice) Icons.AutoMirrored.Rounded.Send else Icons.Rounded.Mic, if (s || !voice) "Send" else "Record a voice note", tint = p.onAccent)
                }
            }
        }
        if (extras == null) {
            Row(verticalAlignment = Alignment.Bottom) {
                attachButtons()
                inputField(Modifier.weight(1f), true)
                Spacer(Modifier.width(6.dp))
                sendButton()
            }
        } else {
            // The messenger's composer: one rounded field, text on top and actions below.
            Column(extras.anchors.mark("composer").fillMaxWidth().background(p.card, RoundedCornerShape(22.dp)).border(1.dp, p.line, RoundedCornerShape(22.dp)).padding(6.dp)) {
                inputField(Modifier.fillMaxWidth(), false)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    attachButtons()
                    Spacer(Modifier.weight(1f))
                    sendButton()
                }
            }
        }
    }
}
