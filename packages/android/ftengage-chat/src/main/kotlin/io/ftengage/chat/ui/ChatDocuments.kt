package io.ftengage.chat.ui

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import io.ftengage.chat.ChatAttachment

internal const val DOCUMENT_MAX_BYTES = 10 * 1024 * 1024

private val BY_EXTENSION = mapOf(
    "pdf" to "application/pdf",
    "txt" to "text/plain",
    "csv" to "text/csv",
    "docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "pptx" to "application/vnd.openxmlformats-officedocument.presentationml.presentation",
)

/** What the document picker offers. */
internal val DOCUMENT_TYPES: Array<String> = BY_EXTENSION.values.toTypedArray()

/** The document type for a file the chat accepts, from its own type or its name, or null when it is not one. */
internal fun chatDocumentMime(name: String, type: String? = null): String? {
    if (type != null && BY_EXTENSION.containsValue(type)) return type
    val dot = name.lastIndexOf('.')
    return if (dot < 0) null else BY_EXTENSION[name.substring(dot + 1).lowercase()]
}

/** Reads a picked document, or null when it is not an accepted type, is too large or cannot be read. */
internal fun prepareDocument(context: Context, uri: Uri): Pair<ByteArray, ChatAttachment>? = runCatching {
    val name = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0) else null
    } ?: uri.lastPathSegment.orEmpty()
    val mime = chatDocumentMime(name, context.contentResolver.getType(uri)) ?: return null
    val bytes = context.contentResolver.openInputStream(uri)!!.use { it.readBytes() }
    if (bytes.size > DOCUMENT_MAX_BYTES) return null
    bytes to ChatAttachment(mime = mime, size = bytes.size, name = name)
}.getOrNull()
