package io.ftengage.chat

/**
 * The messages of an open chat that hold [query], in their words or a file's name. Deleted messages and system lines
 * are never matched.
 */
fun searchMessages(messages: List<ChatMessage>, query: String): List<ChatMessage> {
    val q = query.trim()
    if (q.isEmpty()) return messages
    return messages.filter { !it.deleted && !it.isSystem && (it.body.contains(q, ignoreCase = true) || it.attachment?.name.orEmpty().contains(q, ignoreCase = true)) }
}

/** Where [query] appears in [text]. */
fun matchRanges(text: String, query: String): List<IntRange> {
    val q = query.trim()
    if (q.isEmpty()) return emptyList()
    return generateSequence(text.indexOf(q, ignoreCase = true).takeIf { it >= 0 }) { at -> text.indexOf(q, at + q.length, ignoreCase = true).takeIf { it >= 0 } }
        .map { it until it + q.length }.toList()
}
