package io.ftengage

data class ScreenField(val label: String, val filled: Boolean, val error: String? = null)

data class ScreenError(val where: String, val message: String, val field: String? = null)

/** What is on a screen, in words. Built by the Android reader or by the app, masked before it is sent. */
data class ScreenContent(
    val title: String? = null,
    val texts: List<String> = emptyList(),
    val buttons: List<String> = emptyList(),
    val fields: List<ScreenField> = emptyList(),
    val errors: List<ScreenError> = emptyList(),
    val images: Int = 0,
    val listItems: Int = 0,
    val dialog: String? = null,
) {
    internal class Normalised(val props: Map<String, Any>, val errors: List<ScreenError>, val fingerprint: String, val empty: Boolean)

    private fun clean(items: List<String>, cap: Int, hidden: (String, Int) -> String?): List<String> {
        val out = mutableListOf<String>()
        for (raw in items) {
            val t = hidden(raw, 60) ?: continue
            if (t !in out) out += t
            if (out.size >= cap) break
        }
        return out
    }

    private fun join(parts: List<String>): String? {
        var out = ""
        for (p in parts) {
            val next = if (out.isEmpty()) p else "$out | $p"
            if (next.length > 256) break
            out = next
        }
        return out.ifEmpty { null }?.let(::hideNames)
    }

    internal fun normalised(strict: Boolean = false): Normalised {
        fun hidden(value: String, max: Int = 120) = shownText(value, strict, max)
        val t = clean(texts, 24, ::hidden)
        val b = clean(buttons, 16, ::hidden)
        val f = fields.take(16).map { ScreenField(hidden(it.label, 60) ?: "Field", it.filled, it.error?.let { e -> hidden(e) }) }
        val e = errors.take(8).mapNotNull { x -> hidden(x.message)?.let { ScreenError(x.where, it, x.field?.let { fl -> hidden(fl, 60) }) } }
        val cleanTitle = title?.let { hidden(it) }
        val cleanDialog = dialog?.let { hidden(it) }
        val fieldText = f.map { "${it.label} (${if (it.filled) "filled" else "empty"}${if (it.error != null) ", error" else ""})" }
        val props = linkedMapOf<String, Any>("text_count" to t.size, "button_count" to b.size, "field_count" to f.size, "error_count" to e.size, "image_count" to images, "list_items" to listItems)
        cleanTitle?.let { props["title"] = it }
        join(t)?.let { props["texts"] = it }
        join(b)?.let { props["buttons"] = it }
        join(fieldText)?.let { props["fields"] = it }
        join(e.map { it.message })?.let { props["errors"] = it }
        cleanDialog?.let { props["dialog"] = it }
        val print = listOf(cleanTitle ?: "", b.joinToString(","), fieldText.joinToString(","), e.joinToString(",") { "${it.where}|${it.field ?: ""}|${it.message}" }, cleanDialog ?: "", t.take(4).joinToString(",")).joinToString("#")
        return Normalised(props, e, print, cleanTitle == null && cleanDialog == null && e.isEmpty() && t.isEmpty() && b.isEmpty() && f.isEmpty())
    }
}
