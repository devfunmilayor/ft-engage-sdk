package io.ftengage

import org.json.JSONObject
import java.security.MessageDigest
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min

/**
 * Engage Edge AI: small models that run on the device and send only labels and scores, never text. The recipe is in
 * packages/contracts/EDGE_AI.md and every SDK reproduces it exactly.
 */
object EdgeText {
    private val fold: Map<Int, Char> = buildMap {
        mapOf(
            'a' to "àáâãäåāăąǎ", 'e' to "èéêëēĕėęěẹẽ", 'i' to "ìíîïĩīĭįịǐ", 'o' to "òóôõöōŏőọǒ", 'u' to "ùúûüũūŭůűųụǔ",
            'n' to "ñńņňǹṅ", 's' to "śŝşšṣ", 'c' to "çćĉċč", 'y' to "ýÿŷƴ", 'b' to "ɓ", 'd' to "ɗđ", 'k' to "ƙ", 'g' to "ĝğġģ", 'z' to "źżž",
        ).forEach { (base, letters) ->
            var i = 0
            while (i < letters.length) {
                val cp = letters.codePointAt(i)
                put(cp, base)
                i += Character.charCount(cp)
            }
        }
    }

    /** Lowercases, drops accents, turns digits into 0 and everything else that is not a to z into single spaces. */
    fun normalise(text: String): String {
        val lower = text.lowercase()
        val out = StringBuilder()
        var i = 0
        while (i < lower.length) {
            val cp = lower.codePointAt(i)
            i += Character.charCount(cp)
            if (cp in 0x300..0x36F) continue
            val base = fold[cp]
            when {
                base != null -> out.append(base)
                cp in 0x30..0x39 || cp == 0x2022 -> out.append('0')
                cp in 0x61..0x7A -> out.append(cp.toChar())
                else -> out.append(' ')
            }
        }
        return out.split(' ').filter { it.isNotEmpty() }.joinToString(" ")
    }

    fun features(text: String): List<String> {
        val n = normalise(text)
        val words = if (n.isEmpty()) emptyList() else n.split(' ')
        val out = ArrayList<String>()
        words.forEach { out += "w:$it" }
        for (i in 0 until words.size - 1) out += "b:${words[i]} ${words[i + 1]}"
        for (w in words) {
            val s = "<$w>"
            for (size in intArrayOf(3, 4)) for (i in 0..s.length - size) out += "c:" + s.substring(i, i + size)
        }
        return out
    }

    fun fnv1a(text: String): Long {
        var h = 0x811C9DC5.toInt()
        for (b in text.toByteArray(Charsets.UTF_8)) {
            h = h xor (b.toInt() and 0xFF)
            h *= 0x01000193
        }
        return h.toLong() and 0xFFFFFFFFL
    }

    fun buckets(text: String, size: Int): List<Int> = features(text).map { (fnv1a(it) % size).toInt() }
}

data class Prediction(val label: String, val confidence: Double)

private val FALLBACK = mapOf("error-meaning" to "unknown", "screen-kind" to "other", "person-name" to "other")

internal fun decodeBase64(text: String): ByteArray =
    try {
        java.util.Base64.getDecoder().decode(text)
    } catch (e: NoClassDefFoundError) {
        android.util.Base64.decode(text, android.util.Base64.NO_WRAP)
    }

/** A hashed n-gram linear classifier, weights stored as int8. */
class TextModel(json: JSONObject) {
    val name: String = json.getString("name")
    val version: Int = json.getInt("version")
    val labels: List<String> = json.getJSONArray("labels").let { a -> List(a.length()) { a.getString(it) } }
    private val size = json.getInt("buckets")
    private val scale = json.getDouble("scale")
    private val bias = json.getJSONArray("bias").let { a -> DoubleArray(a.length()) { a.getDouble(it) } }
    private val minConfidence = json.optDouble("minConfidence", 0.0)
    private val weights: ByteArray = decodeBase64(json.getString("weights"))

    init {
        require(json.getString("kind") == "ngram-linear") { "not an n-gram model" }
        require(weights.size == size * labels.size) { "model weights do not match its size" }
    }

    val tag: String get() = "$name@$version"

    fun predict(text: String): Prediction {
        val n = labels.size
        val fallback = FALLBACK[name] ?: labels.last()
        val hits = EdgeText.buckets(text, size)
        if (hits.isEmpty()) return Prediction(fallback, 0.0)
        val sums = LongArray(n)
        for (k in hits) for (j in 0 until n) sums[j] += weights[k * n + j].toLong()
        val z = DoubleArray(n) { sums[it] * scale + bias[it] }
        val top = z.max()
        val e = DoubleArray(n) { exp(z[it] - top) }
        val total = e.sum()
        var best = 0
        for (j in 1 until n) if (e[j] > e[best]) best = j
        val confidence = e[best] / total
        return if (confidence < minConfidence) Prediction(fallback, confidence) else Prediction(labels[best], confidence)
    }
}

/** Logistic regression over what happened on one screen visit. */
class StruggleModel(json: JSONObject) {
    val version: Int = json.getInt("version")
    private val weights = json.getJSONArray("weights").let { a -> DoubleArray(a.length()) { a.getDouble(it) } }
    private val bias = json.getDouble("bias")

    init {
        require(json.getString("kind") == "logistic") { "not a logistic model" }
    }

    val tag: String get() = "struggle@$version"

    fun score(f: Map<String, Double>): Double {
        fun l(v: Double) = ln(1 + max(0.0, v))
        val x = doubleArrayOf(
            l(f["errors"] ?: 0.0), l(f["repeats"] ?: 0.0), l(f["backtracks"] ?: 0.0), l(f["edits"] ?: 0.0) / 3,
            l(min(f["seconds"] ?: 0.0, 600.0)) / 6, l(min(f["idle"] ?: 0.0, 300.0)) / 6,
            if ((f["same_error"] ?: 0.0) != 0.0) 1.0 else 0.0, if ((f["flow"] ?: 0.0) != 0.0) 1.0 else 0.0,
        )
        var z = bias
        for (i in 0 until min(x.size, weights.size)) z += weights[i] * x[i]
        return 1 / (1 + exp(-z))
    }
}

val FLOW_KINDS = setOf("sign_in", "sign_up", "kyc", "otp", "payment", "transfer")

private val WORD = Regex("[\\p{L}'’-]+")
private val UPPER = Regex("^\\p{Lu}")
private val GREETING = Regex(
    "^(hi|hello|hey|dear|welcome|good morning|good afternoon|good evening|ẹ káàárọ̀|ina kwana|nnọọ)(?=[\\s,!.]|$)",
    RegexOption.IGNORE_CASE,
)

/** Masks words a person-name model reads as names: two or more in a row, or one right after a greeting. */
fun maskNames(model: TextModel, text: String): String {
    val words = WORD.findAll(text).toList()
    val named = words.map { it.value.length >= 3 && UPPER.containsMatchIn(it.value) && model.predict(it.value).label == "name" }
    fun joined(a: Int, b: Int) = text.substring(words[a].range.last + 1, words[b].range.first).isBlank()
    val out = StringBuilder()
    var at = 0
    for (i in words.indices) {
        if (!named[i]) continue
        val run = (i > 0 && named[i - 1] && joined(i - 1, i)) || (i + 1 < words.size && named[i + 1] && joined(i, i + 1))
        val before = text.substring(0, words[i].range.first).trim()
        val greeted = before.isNotEmpty() && i <= 3 && GREETING.containsMatchIn(before)
        if (!run && !greeted) continue
        out.append(text, at, words[i].range.first)
        out.append("•".repeat(words[i].value.codePointCount(0, words[i].value.length)))
        at = words[i].range.last + 1
    }
    return out.append(text.substring(at)).toString()
}

/** What happened on the current screen visit, kept to score struggle. */
class StruggleTracker {
    private var visits = ArrayList<Pair<String, Long>>()
    private val seenErrors = HashSet<String>()
    private var errors = 0
    private var edits = 0
    private var sameError = false
    private var startedAt = 0L
    private var changedAt = 0L
    private var reported = false
    var kind: String? = null

    fun enter(screen: String, at: Long) {
        visits = ArrayList(visits.filter { at - it.second <= 300_000 } + (screen to at))
        errors = 0
        edits = 0
        startedAt = at
        changedAt = at
        reported = false
        kind = null
    }

    fun changed(at: Long) {
        edits += 1
        changedAt = at
    }

    fun error(message: String, at: Long) {
        errors += 1
        changedAt = at
        if (!seenErrors.add(message)) sameError = true
    }

    fun input(at: Long): Map<String, Double> {
        val names = visits.map { it.first }
        val screen = names.lastOrNull()
        var backtracks = 0
        for (i in 2 until names.size) if (names[i] == names[i - 2] && names[i] != names[i - 1]) backtracks += 1
        return mapOf(
            "errors" to errors.toDouble(),
            "repeats" to max(0, names.count { it == screen } - 1).toDouble(),
            "backtracks" to backtracks.toDouble(),
            "edits" to edits.toDouble(),
            "seconds" to max(0.0, (at - startedAt) / 1000.0),
            "idle" to max(0.0, (at - changedAt) / 1000.0),
            "same_error" to if (sameError) 1.0 else 0.0,
            "flow" to if (kind in FLOW_KINDS) 1.0 else 0.0,
        )
    }

    /** True the first time on a visit that the score crosses the line. */
    fun crossed(score: Double): Boolean {
        if (reported || score < 0.7) return false
        reported = true
        return true
    }

    fun forget() {
        visits = ArrayList()
        seenErrors.clear()
        sameError = false
    }
}

data class HelpText(val title: String, val body: String)

val DEFAULT_HELP: Map<String, HelpText> = mapOf(
    "wrong_credentials" to HelpText("Trouble signing in?", "Check the details you typed, or reset your password or PIN."),
    "network" to HelpText("You seem to be offline", "Check your data or Wi-Fi, then try again. Nothing was lost."),
    "timeout" to HelpText("This is taking a while", "Your network may be slow. Wait a moment, then try again."),
    "server" to HelpText("It is not you, it is us", "Something failed on our side. Please try again in a few minutes."),
    "insufficient_funds" to HelpText("Not enough money for this", "Add money to your account or try a smaller amount."),
    "validation" to HelpText("Something needs fixing", "Check the field marked in red, then try again."),
    "blocked" to HelpText("This is on hold", "For your safety this was stopped. Contact support to sort it out."),
    "expired" to HelpText("That has expired", "Ask for a new code or sign in again to carry on."),
    "unknown" to HelpText("Need a hand?", "It looks like this is not going smoothly. Our support team can help."),
)

data class EdgeModels(
    val errors: TextModel? = null,
    val screens: TextModel? = null,
    val names: TextModel? = null,
    val struggle: StruggleModel? = null,
    val help: Map<String, HelpText> = DEFAULT_HELP,
)

private val MODEL_NAMES = listOf("error-meaning", "screen-kind", "person-name", "struggle")

private fun sha256Hex(text: String): String =
    MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }

/**
 * Fetches the manifest, downloads any model that changed, checks each file's SHA-256 against the manifest and keeps it
 * on the device. Works offline from what was kept. A 403 means the project turned Edge AI off, so everything kept is
 * removed. Call off the main thread.
 */
fun loadModels(manifest: () -> Pair<Int, String>, model: (String, Int) -> String?, storage: EngageStorage): EdgeModels? {
    var raw: String? = null
    val fetched = runCatching { manifest() }.getOrNull()
    if (fetched != null) {
        if (fetched.first == 403) {
            (MODEL_NAMES + "manifest").forEach { storage.set("ai.$it", null) }
            return null
        }
        if (fetched.first == 200 && fetched.second.isNotEmpty()) {
            raw = fetched.second
            storage.set("ai.manifest", raw)
        }
    }
    val doc = runCatching { JSONObject(raw ?: storage.get("ai.manifest") ?: return null) }.getOrNull() ?: return null
    var models = EdgeModels()
    val list = doc.optJSONArray("models")
    for (i in 0 until (list?.length() ?: 0)) {
        val entry = list!!.optJSONObject(i) ?: continue
        val name = entry.optString("name")
        val want = entry.optString("sha256")
        var file = storage.get("ai.$name")
        if (file == null || sha256Hex(file) != want) {
            file = runCatching { model(name, entry.optInt("version")) }.getOrNull()
            if (file == null || sha256Hex(file) != want) continue
            storage.set("ai.$name", file)
        }
        val json = runCatching { JSONObject(file) }.getOrNull() ?: continue
        models = runCatching {
            when (name) {
                "error-meaning" -> models.copy(errors = TextModel(json))
                "screen-kind" -> models.copy(screens = TextModel(json))
                "person-name" -> models.copy(names = TextModel(json))
                "struggle" -> models.copy(struggle = StruggleModel(json))
                else -> models
            }
        }.getOrDefault(models)
    }
    val help = HashMap(DEFAULT_HELP)
    doc.optJSONObject("help")?.let { h ->
        for (code in h.keys()) {
            val v = h.optJSONObject(code) ?: continue
            if (v.has("title") && v.has("body")) help[code] = HelpText(v.getString("title"), v.getString("body"))
        }
    }
    return models.copy(help = help)
}

/** What the on-device help agent is told. The same words on every platform. */
const val HELP_INSTRUCTIONS = "You help people using a mobile or web app. A screen just showed them an error. In at most two short sentences, in the same language as the error, say what it most likely means and what to do next. Use only the guidance given. Never ask for, repeat or mention passwords, PINs, one-time codes, card numbers or account numbers. If you are unsure, suggest contacting support."

val CODE_WORDS: Map<String, String> = mapOf(
    "wrong_credentials" to "the details typed were not accepted",
    "network" to "the device is offline or the network is weak",
    "timeout" to "the request took too long",
    "server" to "the app had a problem on its side",
    "insufficient_funds" to "there is not enough money for this",
    "validation" to "a field needs fixing",
    "blocked" to "it was blocked, declined or locked",
    "expired" to "a code, link or session expired",
    "unknown" to "not clear",
)

fun helpPrompt(message: String, code: String, help: HelpText): String =
    "Error: $message\nMeaning: ${CODE_WORDS[code] ?: CODE_WORDS.getValue("unknown")}\nGuidance: ${help.title}. ${help.body}"

private val SPACES = Regex("\\s+")
private val NUMBERS = Regex("\\d[\\d\\s-]{3,}\\d|\\d{4,}")
private val TAIL_WORD = Regex("\\s+\\S*$")

/** Keeps a model's answer short and plain, or null when it cannot be shown. */
fun cleanAnswer(text: String?): String? {
    val t = (text ?: "").replace(SPACES, " ").trim()
    if (t.isEmpty() || NUMBERS.containsMatchIn(t)) return null
    return if (t.length <= 320) t else t.substring(0, 317).replace(TAIL_WORD, "") + "..."
}

/** A language model that runs on the device. Called off the main thread. */
fun interface OnDeviceModel {
    fun answer(instructions: String, prompt: String): String?
}

/** `source` is `device_model` when the device's own language model wrote the answer, `prepared` for the project's help text. */
data class Explanation(val code: String, val title: String, val answer: String, val source: String)

private val helpThreads = java.util.concurrent.Executors.newCachedThreadPool { r -> Thread(r, "ft-engage-help").apply { isDaemon = true } }

/** Explains an error in plain words: the device's language model when it has one, the prepared help otherwise. Blocks. */
fun explainError(message: String, models: EdgeModels?, model: OnDeviceModel?, timeoutMs: Long = 8_000): Explanation {
    val hidden = hideNames(message)
    val masked = models?.names?.let { maskNames(it, hidden) } ?: hidden
    val code = models?.errors?.predict(message)?.label ?: "unknown"
    val help = models?.help?.get(code) ?: DEFAULT_HELP[code] ?: DEFAULT_HELP.getValue("unknown")
    val prepared = Explanation(code, help.title, help.body, "prepared")
    if (model == null) return prepared
    val pending = helpThreads.submit<String?> { model.answer(HELP_INSTRUCTIONS, helpPrompt(masked, code, help)) }
    val written = runCatching { pending.get(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS) }.getOrElse { pending.cancel(true); null }
    return cleanAnswer(written)?.let { Explanation(code, help.title, it, "device_model") } ?: prepared
}
