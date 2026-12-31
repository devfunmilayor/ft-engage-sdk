package io.ftengage

import org.json.JSONObject

private const val KEY = "screen.strict"
private const val RETRY_AFTER_MS = 30_000L
private const val REFRESH_AFTER_MS = 3_600_000L

internal fun readScreenSettings(body: String): Boolean? = runCatching { JSONObject(body).opt("strictMasking") as? Boolean }.getOrNull()

internal class ScreenRules(private val storage: EngageStorage, private val now: () -> Long) {
    @Volatile private var value: Boolean? = storage.get(KEY)?.let { it != "off" }
    private var asked: Long? = null
    private var missing = false
    @Volatile var wanted = false

    val known: Boolean get() = value != null
    val strict: Boolean get() = value ?: true

    @Synchronized fun claim(): Boolean {
        val last = asked
        if (missing || (last != null && now() - last < if (known) REFRESH_AFTER_MS else RETRY_AFTER_MS)) return false
        asked = now()
        return true
    }

    @Synchronized fun answer(status: Int, body: String) {
        missing = status == 404
        val told = (if (status == 200) readScreenSettings(body) else null) ?: return
        value = told
        storage.set(KEY, if (told) "on" else "off")
    }
}
