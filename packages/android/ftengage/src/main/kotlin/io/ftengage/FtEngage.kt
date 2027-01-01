package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import kotlin.math.hypot
import kotlin.math.min

const val SDK_VERSION = "0.45.0"
private val APP_ID = Regex("^[A-Za-z0-9._-]{1,150}$")

interface EngageTransport {
    fun post(url: String, headers: Map<String, String>, body: String): Int

    /** Reads a resource, for the in-app feed. Returns the status and body. */
    fun get(url: String, headers: Map<String, String>): Pair<Int, String> = 0 to ""

    /** Posts and reads the reply. Falls back to `post` with an empty reply for transports that cannot read. */
    fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> = post(url, headers, body) to ""
}

class HttpTransport : EngageTransport {
    override fun post(url: String, headers: Map<String, String>, body: String): Int {
        val c = URL(url).openConnection() as HttpURLConnection
        return try {
            c.requestMethod = "POST"
            c.connectTimeout = 15_000
            c.readTimeout = 20_000
            c.doOutput = true
            headers.forEach { (k, v) -> c.setRequestProperty(k, v) }
            c.outputStream.use { it.write(body.toByteArray()) }
            c.responseCode
        } finally {
            c.disconnect()
        }
    }

    override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
        val c = URL(url).openConnection() as HttpURLConnection
        return try {
            c.requestMethod = "POST"
            c.connectTimeout = 15_000
            c.readTimeout = 20_000
            c.doOutput = true
            headers.forEach { (k, v) -> c.setRequestProperty(k, v) }
            c.outputStream.use { it.write(body.toByteArray()) }
            val code = c.responseCode
            val reply = when (code) {
                200 -> c.inputStream
                401, 404 -> c.errorStream
                else -> null
            }
            code to (reply?.bufferedReader()?.use { it.readText() } ?: "")
        } finally {
            c.disconnect()
        }
    }

    override fun get(url: String, headers: Map<String, String>): Pair<Int, String> {
        val c = URL(url).openConnection() as HttpURLConnection
        return try {
            c.connectTimeout = 15_000
            c.readTimeout = 20_000
            headers.forEach { (k, v) -> c.setRequestProperty(k, v) }
            val code = c.responseCode
            val reply = when (code) {
                200 -> c.inputStream
                401 -> c.errorStream
                else -> null
            }
            code to (reply?.bufferedReader()?.use { it.readText() } ?: "")
        } finally {
            c.disconnect()
        }
    }
}

interface EngageStorage {
    fun get(key: String): String?
    fun set(key: String, value: String?)
}

class MemoryStorage : EngageStorage {
    private val values = HashMap<String, String>()
    @Synchronized override fun get(key: String) = values[key]
    @Synchronized override fun set(key: String, value: String?) {
        if (value == null) values.remove(key) else values[key] = value
    }
}

data class EngageConfig(
    val publicKey: String,
    val endpoint: String,
    val appVersion: String? = null,
    val appId: String? = null,
    val batchSize: Int = 20,
    val maxQueue: Int = 1000,
    val sessionTimeoutMs: Long = 30 * 60_000,
    val appPackage: String? = null,
    /** When true, nothing is collected, queued or sent until `setConsent(true)`. */
    val requireConsent: Boolean = false,
    /** Seals every call to the API. On by default; falls back to plain calls only when the server has no key. */
    val encrypt: Boolean = true,
    /** In-app messages built in the console. Draw them with `FtEngageInApp.attach` or your own UI. */
    val inAppMessages: Boolean = true,
    /** Real-screen frames and replay, masked on the device. Off until set. */
    val frames: FrameConfig? = null,
    /**
     * Engage Edge AI: models on the device that read what a screen is for, what an error means and when the person is
     * struggling, and mask names. Only labels and scores are sent, never text. Off until set.
     */
    val ai: Boolean = false,
    /** App integrity: checks the device and the app once a day and reports a risk score. Off until set. */
    val integrity: Boolean = false,
    /** SHA-256 of your release signing certificate, to detect a repackaged app. */
    val signatureSha256: String? = null,
    /** Your Google Cloud project number, for Play Integrity when your app adds `com.google.android.play:integrity`. */
    val playCloudProjectNumber: Long? = null,
    /** Your `onMessageReceived` calls `FtEngagePush.show`, so pushes with buttons may come as data for it to draw. */
    val pushButtons: Boolean = false,
    /** The live socket (`wss://.../v1/graphql/ws`) for support chat replies the moment they are sent; needs OkHttp. */
    val liveEndpoint: String? = null,
    /** Send each flush as one GraphQL Sync request (default). False keeps the older one-request-per-kind REST calls. */
    val sync: Boolean = true,
    /** Never send plain: a server without a key fails the call. Off by default. Seals even if `encrypt` is false. */
    val requireSealed: Boolean = false,
    /** Server public keys (base64) the app accepts; setting any also requires sealing. See docs/PROTOCOL.md. */
    val pinnedServerKeys: List<String> = emptyList(),
    /**
     * Send the app's brand colours, font names and shapes so the console can preview messages in them. On by default;
     * false stops the upload, messages still match your app.
     */
    val shareDesign: Boolean = true,
) {
    val seal: SealPolicy get() = SealPolicy(requireSealed, pinnedServerKeys)
}

private val HASH = Regex("^[a-f0-9]{64}$")
private val NAME = Regex("^[a-z][a-z0-9_.]{0,63}$")
private val KEY = Regex("^[a-z][a-z0-9_]{0,39}$")
private val MONEY_KEY = Regex("(^|_)(amount|amounts|fee|fees|rate|rates|price|prices|balance|balances|revenue|volume|usd|total|cost|salary)($|_)")

fun cleanProps(props: Map<String, Any?>): Map<String, Any?> {
    val out = LinkedHashMap<String, Any?>()
    for ((k, v) in props) {
        if (out.size >= 40 || !KEY.matches(k) || MONEY_KEY.containsMatchIn(k)) continue
        when (v) {
            is String -> out[k] = v.take(256)
            is Number, is Boolean, null -> out[k] = v
        }
    }
    return out
}

internal fun isoNow(date: Date): String = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.format(date)

/** FT.Engage for Android. Follows the shared SDK protocol in docs/PROTOCOL.md. */
class FtEngage(
    val config: EngageConfig,
    internal val storage: EngageStorage = MemoryStorage(),
    transport: EngageTransport = HttpTransport(),
    internal val now: () -> Long = { System.currentTimeMillis() },
    private val executor: Executor = Executors.newSingleThreadExecutor(),
    unmetered: (() -> Boolean)? = null,
) {
    internal val transport: EngageTransport = when {
        config.seal.required -> SealedTransport((transport as? SealedTransport)?.inner ?: transport, config.endpoint, policy = config.seal)
        transport is HttpTransport && config.encrypt -> SealedTransport(transport, config.endpoint)
        else -> transport
    }
    val trail = Trail()
    internal val deepLinks = DeepLinks(storage, now)

    /** Decides which in-app message to show, or null when `inAppMessages` is off. */
    val inApp: InAppEngine? = if (config.inAppMessages) InAppEngine(storage, now) else null
    var installId: String = storage.get("install") ?: Ids.install()
        private set
    /** Proves requests come from this install. Keep it out of logs and never send it anywhere but your FT.Engage endpoint. */
    var deviceSecret: String = keptDeviceSecret(storage)
        private set
    private val queue = ArrayList<JSONObject>()
    private var pendingRegister: JSONObject? = null
    private var pendingIdentify: JSONObject? = null
    private var pendingLogout = false
    private var syncOff = false
    private var pendingInstallSource: JSONObject? = storage.get("install_source")?.let { runCatching { JSONObject(it) }.getOrNull() }
    private val pendingIssues = ArrayList<JSONObject>()
    private val pendingConsents = ArrayList<JSONObject>()
    private var userId: String? = storage.get("user")
    private var consent: String? = storage.get("consent")
    private val openedSends = HashSet<String>()
    private val replay = ReplayChunks()
    private var replayOff = false
    private var framesThisVisit = 0
    private var lastFrameAt = 0L
    private var lastHash: String? = null
    private var lastClean: String? = null
    /**
     * Called when the server refused the identity proof, with the reason. The app goes on sending anonymously; call
     * [identify] again with a fresh `userHash`.
     */
    @Volatile var onIdentityRefused: ((String) -> Unit)? = null
    /** Whether the device is on Wi-Fi. Set by `FtEngageAndroid.start`; false until then. */
    @Volatile var onUnmeteredNetwork: () -> Boolean = unmetered ?: { false }
    private val uploader: FrameUploader? = config.frames?.let { frames ->
        FrameUploader(storage, now, frames, { onUnmeteredNetwork() }) { body -> runCatching { post("/v1/replay/frames", body) }.getOrNull() }
    }
    private var failures = 0
    private var retryAt = 0L
    private var sid: String? = null
    private var lastActivity = 0L
    private var screenName: String? = null
    private var fingerprint: String? = null
    private var contentOnScreen = 0
    private val shownErrors = HashSet<String>()
    private val reported = HashMap<String, Long>()
    private var reportedInSession = 0
    private val taps = ArrayList<Triple<Double, Double, Long>>()
    private var raging = false
    /** Window pixels in one density independent pixel, set by the platform layer. */
    internal var pixelDensity = 1.0

    /** The Edge AI models in use, or null until they load or when Edge AI is off. */
    @Volatile var ai: EdgeModels? = null
        private set
    private val struggle = StruggleTracker()
    private var lastCode: String? = null

    /** What this app draws, told to the server with the in-app feed. Null until something here draws in-app messages. */
    private var renderer: Int? = storage.get("inapp.renderer")?.toIntOrNull()?.takeIf { it == IN_APP_RENDERER }
    private val slots = LinkedHashMap<String, SlotSeen>().apply { SlotSeen.load(storage.get("slots.seen")).forEach { put(it.id, it) } }
    private var slotsDue = false
    private val lookLock = Any()
    /** `debug` or `release`, sent with reports so a test build's look never replaces a release one. */
    @Volatile internal var buildKind = "release"
    /** Runs work after a delay. Tests replace it. */
    internal var later: (Long, () -> Unit) -> Unit = { ms, work -> delayed.schedule(work, ms, java.util.concurrent.TimeUnit.MILLISECONDS) }

    init {
        inApp?.report = { name, props -> track(name, props) }
        inApp?.fetcher = { fetchInApp() }
        require(config.publicKey.startsWith("pk_test_") || config.publicKey.startsWith("pk_live_")) {
            "FT.Engage needs a public key (pk_test_ or pk_live_). Never put a secret key in an app."
        }
        storage.set("install", installId)
        storage.get("queue")?.let { saved -> JSONArray(saved).let { a -> for (i in 0 until a.length()) queue += a.getJSONObject(i) } }
        storage.get("issues")?.let { saved -> runCatching { JSONArray(saved).let { a -> for (i in 0 until a.length()) pendingIssues += a.getJSONObject(i) } } }
        storage.get("consents")?.let { saved -> runCatching { JSONArray(saved).let { a -> for (i in 0 until a.length()) pendingConsents += a.getJSONObject(i) } } }
        val registration = registration()
        if (storage.get("registered") != registration.toString()) pendingRegister = registration
        storage.get("crash")?.takeIf { canCollect }?.let { saved ->
            val props = JSONObject(saved)
            val at = props.remove("at") as? String ?: isoNow(Date(now()))
            queue += JSONObject().put("eventId", Ids.event()).put("name", "app.error").put("installId", installId).put("at", at).put("props", props).also { e -> userId?.let { e.put("userId", it) } }
            storage.set("crash", null)
            persist()
        }
        inApp?.consented = canCollect
        if (config.ai) executor.execute { loadAi() }
    }

    /** The device checks to report; `FtEngageAndroid.start` sets the Android ones. Empty by default. */
    @Volatile var integrityChecks: () -> List<String> = { emptyList() }

    /** A platform attestation for integrity reports, such as `PlayIntegrity.provider(...)`. None by default. */
    @Volatile var integrityToken: TokenProvider? = null

    /**
     * Checks the device and the app, gets a one-time challenge from FT.Engage, adds a platform attestation when one is
     * set up, and reports it. At most once a day unless forced. Sends `app.integrity` when the risk band changes.
     * Blocks; call off the main thread.
     */
    fun checkIntegrity(force: Boolean = false): IntegrityResult? {
        if (!canCollect) return null
        val t = now()
        val last = storage.get("integrity.at")?.toLongOrNull() ?: 0L
        if (!force && t - last < 86_400_000L) return null
        flushNow(force = true)
        val checks = runCatching { integrityChecks() }.getOrDefault(emptyList()).distinct()
        val headers = mutableMapOf("authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret, "content-type" to "application/json")
        config.appId?.let { headers["x-engage-app"] = it }
        val base = config.endpoint.trimEnd('/')
        val (status, body) = runCatching { transport.get("$base/v1/integrity/challenge?installId=$installId", headers) }.getOrNull() ?: return null
        if (status != 200) return null
        val nonce = runCatching { JSONObject(body).getString("nonce") }.getOrNull() ?: return null
        val token = runCatching { integrityToken?.token(nonce) }.getOrNull()
        val sent = runCatching { transport.exchange("$base/v1/integrity", headers, integrityBody(installId, nonce, checks, token).toString()) }.getOrNull() ?: return null
        val reply = if (sent.first == 200) runCatching { JSONObject(sent.second) }.getOrNull() else null
        val risk = reply?.optInt("risk", riskOf(checks)) ?: riskOf(checks)
        val verified = reply?.optBoolean("verified", false) ?: false
        val band = bandOf(risk)
        storage.set("integrity.at", t.toString())
        if (storage.get("integrity.band") != band) {
            storage.set("integrity.band", band)
            track("app.integrity", mapOf("risk" to risk, "band" to band, "checks" to checks.joinToString(",").ifEmpty { "none" }, "verified" to verified))
        }
        return IntegrityResult(risk, band, checks, verified)
    }

    /**
     * Records the choices a person made about how their data is used, such as `mapOf("analytics" to true,
     * "marketing_email" to false)`, as consent receipts the Nigeria Data Protection Act asks you to keep. Returns each
     * receipt with a link the person can open, or null when offline; the choices are then kept and sent with the next
     * flush. Blocks; call off the main thread.
     */
    fun recordConsent(purposes: Map<String, Boolean>, language: String? = null): List<JSONObject>? {
        if (!canCollect) return null
        val body = JSONObject().put("installId", installId).put("purposes", JSONObject(purposes))
        userId?.let { body.put("userId", it) }
        language?.let { body.put("language", it) }
        flushNow(force = true)
        val headers = mutableMapOf("authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret, "content-type" to "application/json")
        config.appId?.let { headers["x-engage-app"] = it }
        val sent = runCatching { transport.exchange(config.endpoint.trimEnd('/') + "/v1/consent", headers, body.toString()) }.getOrNull()
        if (sent?.first == 200) {
            val receipts = runCatching { JSONObject(sent.second).optJSONArray("receipts") }.getOrNull()
            return List(receipts?.length() ?: 0) { receipts!!.getJSONObject(it) }
        }
        if (sent?.first == 400) return emptyList()
        synchronized(this) {
            pendingConsents += body
            while (pendingConsents.size > 20) pendingConsents.removeAt(0)
            storage.set("consents", JSONArray(pendingConsents).toString())
        }
        return null
    }

    /** Downloads the Edge AI models the project allows, checks them and keeps them for offline use. Blocks; call off the main thread. */
    fun loadAi(): EdgeModels? {
        val headers = mutableMapOf("authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
        config.appId?.let { headers["x-engage-app"] = it }
        val base = config.endpoint.trimEnd('/')
        ai = loadModels(
            manifest = { transport.get("$base/v1/models", headers) },
            model = { name, version -> transport.get("$base/v1/models/$name/$version", headers).let { if (it.first == 200) it.second else null } },
            storage = storage,
        )
        return ai
    }

    /**
     * Explains an error the person sees, in plain words. Uses Gemini Nano where the device and your app have it, or the
     * model you pass, and the project's prepared help otherwise. Nothing leaves the device. Blocks; call off the main
     * thread.
     */
    fun explain(message: String, model: OnDeviceModel? = GeminiNano.available()): Explanation =
        explainError(redactText(message, 200) ?: message, ai, model)

    private fun checkStruggle(here: Boolean) {
        val model = ai?.struggle ?: return
        val session = sid ?: return
        if (screenName == null) return
        val score = model.score(struggle.input(now()))
        if (!struggle.crossed(score)) return
        val code = lastCode ?: "unknown"
        enqueue("ui.struggle", buildMap {
            put("sid", session); put("score", Math.round(score * 1000) / 1000.0); put("ai_v", model.tag); put("ai_code", code)
            struggle.kind?.let { put("ai_kind", it) }
        })
        val help = ai?.help?.get(code)
        if (here && help != null) inApp?.offerHelp(code, help)
    }

    val pending: Int @Synchronized get() = queue.size

    private fun persist() = storage.set("queue", JSONArray(queue).toString())

    private fun active(): String {
        val t = now()
        if (sid == null || t - lastActivity > config.sessionTimeoutMs) {
            sid?.let { enqueue("session.ended", mapOf("sid" to it), lastActivity) }
            sid = Ids.session()
            inApp?.session = sid
            appOpenedInSession = false
            reportedInSession = 0
            reported.clear()
            lastActivity = t
            enqueue("session.started", mapOf("sid" to sid))
            if (canCollect) {
                appOpenedInSession = true
                enqueue("app.opened", mapOf("sid" to sid))
            }
        }
        lastActivity = t
        return sid!!
    }

    private val screenRules = ScreenRules(storage, now)

    /** Whether the project masks names and addresses more strictly. True until the server has said. */
    val strictMasking: Boolean get() = screenRules.strict

    /** Reads the project's masking setting, and keeps reading it. Called by whatever reads words off the screen. */
    fun refreshScreenRules() {
        screenRules.wanted = true
        if (!canCollect || !screenRules.claim()) return
        executor.execute {
            val headers = mutableMapOf("authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
            config.appId?.let { headers["x-engage-app"] = it }
            val (status, body) = runCatching { transport.get(config.endpoint.trimEnd('/') + "/v1/sdk/settings", headers) }.getOrNull() ?: return@execute
            screenRules.answer(status, body)
        }
    }

    /** False while consent is required and not granted. Nothing is queued or sent then. */
    val canCollect: Boolean @Synchronized get() = !config.requireConsent || consent == "granted"

    /** Records the person's answer. Denying clears everything waiting to be sent. */
    fun setConsent(granted: Boolean) {
        synchronized(this) {
            consent = if (granted) "granted" else "denied"
            storage.set("consent", consent)
            inApp?.consented = canCollect
            if (!granted) {
                queue.clear()
                pendingIssues.clear()
                pendingIdentify = null
                pendingLogout = false
                replay.restart()
                uploader?.clear()
                for (key in listOf("queue", "issues", "crash")) storage.set(key, null)
            }
        }
        if (granted) flush(force = true)
        if (screenRules.wanted) refreshScreenRules()
    }

    /** Clears identity, queue, consent and registration, and starts again with a new install id. */
    @Synchronized fun forget() {
        inApp?.forget()
        replay.restart()
        uploader?.clear()
        for (key in listOf("queue", "issues", "user", "registered", "consent", "referrer", "crash", "integrity.at", "integrity.band", "consents", "install_source", "install_source.done")) storage.set(key, null)
        pendingInstallSource = null
        queue.clear()
        pendingIssues.clear()
        pendingIdentify = null
        pendingLogout = false
        userId = null
        consent = null
        inApp?.consented = canCollect
        slots.clear()
        for (key in listOf("app_look", "slots.seen", "slots.report")) storage.set(key, null)
        sid = null
        trail.clear()
        struggle.forget()
        installId = Ids.install()
        storage.set("install", installId)
        forgetDeviceSecret(storage)
        deviceSecret = keptDeviceSecret(storage)
        pendingRegister = registration()
    }

    private fun registration(): JSONObject {
        val body = JSONObject().put("installId", installId).put("platform", "android").put("sdkVersion", SDK_VERSION).put("timezone", TimeZone.getDefault().id)
        config.appVersion?.let { body.put("appVersion", it) }
        (config.appId ?: config.appPackage)?.takeIf { APP_ID.matches(it) }?.let { body.put("appId", it) }
        if (config.pushButtons) body.put("pushButtons", true)
        storage.get("push")?.let { saved ->
            runCatching { JSONObject(saved) }.getOrNull()?.let { push ->
                body.put("pushStatus", push.optString("status", "unknown"))
                if (push.has("token") && push.optString("status") == PushStatus.GRANTED.wire) body.put("pushToken", push.getString("token"))
            }
        }
        return body
    }

    /**
     * Reports whether this device allows notifications and its Firebase Cloud Messaging token. Kept on the
     * device and sent with every registration, so it is never lost. Call it from `onNewToken` and at start. A call
     * without a token keeps the one already stored, unless the status is denied. The token is sent only while granted.
     */
    fun setPush(status: PushStatus, token: String? = null) {
        synchronized(this) {
            val push = JSONObject().put("status", status.wire)
            if (token != null && token.length in 20..4096) {
                push.put("token", token)
            } else if (status != PushStatus.DENIED) {
                storage.get("push")?.let { runCatching { JSONObject(it).optString("token") }.getOrNull() }
                    ?.takeIf { it.isNotEmpty() }?.let { push.put("token", it) }
            }
            storage.set("push", push.toString())
            pendingRegister = registration()
        }
        flush(force = true)
    }

    /** Call with a notification's data when it arrives while the app is open. */
    fun pushReceived(data: Map<String, String?>) = reportPush("push.received", data)

    /**
     * Call with a notification's data when the person taps it, and the id of the button tapped, if any. Reported once
     * per send. Returns where to go: the button's link or the campaign's deep link, if any.
     */
    fun pushOpened(data: Map<String, String?>, button: String? = null): String? {
        reportPush("push.opened", data, button)
        return pushTarget(data, button)
    }

    @Synchronized private fun reportPush(name: String, data: Map<String, String?>, button: String? = null) {
        val send = pushSend(data) ?: return
        if (name == "push.opened" && !openedSends.add(send)) return
        val tapped = button?.takeIf { b -> pushButtons(data).any { it.id == b } }
        track(name, if (tapped != null) mapOf("send" to send, "button" to tapped) else mapOf("send" to send))
    }

    private fun enqueue(name: String, props: Map<String, Any?>, at: Long = now(), revenue: Revenue? = null) {
        if (!canCollect) return
        val event = JSONObject().put("eventId", Ids.event()).put("name", name).put("installId", installId).put("at", isoNow(Date(at))).put("props", JSONObject(props.mapValues { it.value ?: JSONObject.NULL }))
        userId?.let { event.put("userId", it) }
        screenName?.let { event.put("screen", it.take(128)) }
        revenue?.let { event.put("revenue", JSONObject().put("amount", it.amountMinor).put("currency", it.currency)) }
        queue += event
        inApp?.onEvent(name, screenName)
        while (queue.size > config.maxQueue) queue.removeAt(0)
        persist()
        if (queue.size >= config.batchSize) flush()
    }

    /**
     * Links this install to a person. When the project requires signed identity, pass the [userHash] your
     * server made (and [userHashExpiresAt] for a hash that expires). [marketingConsent] records the person's
     * choice per channel: email, whatsapp or sms.
     */
    @Synchronized fun identify(
        userId: String,
        email: String? = null,
        traits: Map<String, Any?> = emptyMap(),
        phone: String? = null,
        userHash: String? = null,
        userHashExpiresAt: Long? = null,
        marketingConsent: Map<String, Boolean> = emptyMap(),
    ) {
        this.userId = userId
        storage.set("user", userId)
        if (!canCollect) return
        pendingLogout = false
        val body = JSONObject().put("installId", installId).put("userId", userId).put("traits", JSONObject(cleanProps(traits).mapValues { it.value ?: JSONObject.NULL }))
        email?.let { body.put("email", it) }
        phone?.let { body.put("phone", it) }
        if (userHash != null && HASH.matches(userHash)) {
            body.put("userHash", userHash)
            userHashExpiresAt?.takeIf { it in 1..4_102_444_800 }?.let { body.put("userHashExpiresAt", it) }
        }
        val channels = marketingConsent.filterKeys { it in setOf("email", "whatsapp", "sms") }
        if (channels.isNotEmpty()) body.put("consent", JSONObject(channels.mapValues { if (it.value) "granted" else "denied" }))
        pendingIdentify = body
        flush()
    }

    @Synchronized fun logout() {
        userId = null
        pendingIdentify = null
        pendingLogout = true
        storage.set("user", null)
        trail.clear()
        struggle.forget()
        flush()
    }

    /**
     * Reports a problem the person just ran into, such as a failed sign in. FT.Engage records it with this
     * device and, when the person is known in your project, reaches them within a minute by push, in-app
     * message or email. Pass what the person typed as [attemptedEmail] or [attemptedPhone], never a password.
     * Sends in the background; if it cannot be sent it is kept and sent with the next flush.
     */
    @Synchronized fun reportIssue(
        kind: IssueKind,
        code: String? = null,
        message: String? = null,
        screen: String? = null,
        httpStatus: Int? = null,
        requestId: String? = null,
        attemptedEmail: String? = null,
        attemptedPhone: String? = null,
        props: Map<String, Any?> = emptyMap(),
    ) {
        if (!canCollect) return
        if (kind == IssueKind.PAYMENT_FAILED) inApp?.paymentFailed()
        pendingIssues += buildIssue(installId, kind, Date(now()), code, message, screen ?: screenName, httpStatus, requestId, attemptedEmail, attemptedPhone, props)
        while (pendingIssues.size > 20) pendingIssues.removeAt(0)
        storage.set("issues", JSONArray(pendingIssues).toString())
        executor.execute {
            flushNow(force = true)
            if (synchronized(this) { pendingIssues.isEmpty() }) inApp?.refresh(force = true)
        }
    }

    /** The live in-app messages for this install, as the server sends them, or null when they cannot be read. Blocks. */
    fun fetchInApp(): String? {
        if (!canCollect) return null
        flushNow(force = true)
        val headers = mutableMapOf("authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
        config.appId?.let { headers["x-engage-app"] = it }
        val says = synchronized(this) { renderer?.let { "&renderer=$it" } ?: "" }
        val (status, body) = runCatching { transport.get(config.endpoint.trimEnd('/') + "/v1/in-app?installId=" + installId + says, headers) }.getOrNull() ?: return null
        return if (status == 200) body else null
    }

    /**
     * Says this app draws adaptive designs and slots, so the server sends it slot messages from the next feed.
     * `FtEngageInApp.attach` and `EngageSlotView` call it; call it yourself only if you draw slots your own way. True
     * the first time.
     */
    @Synchronized fun drawsInApp(): Boolean {
        if (renderer == IN_APP_RENDERER || inApp == null) return false
        renderer = IN_APP_RENDERER
        storage.set("inapp.renderer", IN_APP_RENDERER.toString())
        return true
    }

    /**
     * Tells FT.Engage the app's brand colours, type and shape, so the console can preview messages in them. Sent only
     * when it changed, at most once a day, and never without consent or with `shareDesign` off. The last light and
     * dark colours seen are kept and sent together. True when the server took this report. Blocks; call off the main
     * thread.
     */
    fun reportAppLook(look: EngageAppLook): Boolean = synchronized(lookLock) {
        if (!config.shareDesign || !canCollect) return false
        val kept = stored("app_look")
        val light = look.light ?: kept.optJSONObject("light")?.let(::strings)
        val dark = look.dark ?: kept.optJSONObject("dark")?.let(::strings)
        val body = look.body(light, dark) ?: return false
        about().let { about -> for (key in about.keys()) body.put(key, about.get(key)) }
        light?.let { kept.put("light", JSONObject(it)) }
        dark?.let { kept.put("dark", JSONObject(it)) }
        storage.set("app_look", kept.toString())
        val version = "${config.appVersion ?: ""}|$SDK_VERSION"
        val encoded = canonical(body)
        val t = now()
        if (kept.optString("stopped") == version || kept.optString("sent") == encoded) return false
        if (kept.has("at") && t - kept.optLong("at") < 86_400_000L) return false
        val outcome = sendReport("/v1/app-look", body)
        if (outcome == Report.RETRY) return false
        if (outcome == Report.UNSUPPORTED) kept.put("stopped", version) else kept.put("sent", encoded).put("at", t)
        storage.set("app_look", kept.toString())
        return outcome == Report.SENT
    }

    /**
     * Records a slot this app has shown, with its size in dp, and reports the list, which replaces this install's last
     * report. Sent when a slot or its screen is new, otherwise at most once a day. Slots that appear together go in
     * one report.
     */
    fun slotSeen(id: String, screen: String? = null, width: Int? = null, height: Int? = null) {
        if (!canCollect || !isSlotId(id)) return
        val due = synchronized(this) {
            val before = slots.remove(id)
            fun size(v: Int?) = v?.takeIf { it >= 1 }?.coerceAtMost(4000)
            slots[id] = SlotSeen(id, (screen ?: screenName)?.take(100)?.ifEmpty { null }, size(width) ?: before?.width, size(height) ?: before?.height)
            while (slots.size > 20) slots.remove(slots.keys.first())
            !slotsDue.also { slotsDue = true }
        }
        if (due) later(500) { executor.execute { sendSlots() } }
    }

    internal fun sendSlots(): Boolean {
        val list = synchronized(this) {
            slotsDue = false
            slots.values.sortedBy { it.id }
        }
        if (!canCollect || list.isEmpty()) return false
        storage.set("slots.seen", SlotSeen.save(list))
        val kept = stored("slots.report")
        val version = "${config.appVersion ?: ""}|$SDK_VERSION"
        // Sizes move with the window, so only a new slot or screen is worth sending before the day is out.
        val sent = list.joinToString("\n") { "${it.id} ${it.screen ?: ""}" }
        val t = now()
        if (kept.optString("stopped") == version) return false
        if (kept.optString("sent") == sent && t - kept.optLong("at") < 86_400_000L) return false
        val body = about().put("v", 1).put("slots", JSONArray(list.map { it.json() }))
        // The server refuses a report from an install it does not know yet.
        if (synchronized(this) { pendingRegister } != null) flushNow(force = true)
        val outcome = sendReport("/v1/slots", body)
        if (outcome == Report.RETRY) return false
        val mark = if (outcome == Report.UNSUPPORTED) JSONObject().put("stopped", version) else JSONObject().put("sent", sent).put("at", t)
        storage.set("slots.report", mark.toString())
        return outcome == Report.SENT
    }

    private fun stored(key: String) = storage.get(key)?.let { runCatching { JSONObject(it) }.getOrNull() } ?: JSONObject()

    private fun strings(j: JSONObject): Map<String, String> = j.keys().asSequence().associateWith { j.optString(it) }

    private fun about(): JSONObject {
        val about = JSONObject().put("installId", installId).put("platform", "android").put("sdk", "android").put("sdkVersion", SDK_VERSION).put("build", buildKind)
        config.appVersion?.takeIf { Regex("^[A-Za-z0-9._+-]{1,32}$").matches(it) }?.let { about.put("appVersion", it) }
        return about
    }

    private enum class Report { SENT, UNSUPPORTED, RETRY }

    /** A report about the app, not the person: sent without flushing queued events early. */
    private fun sendReport(path: String, body: JSONObject): Report {
        val headers = mutableMapOf("content-type" to "application/json", "authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
        config.appId?.let { headers["x-engage-app"] = it }
        val (status, reply) = runCatching { transport.exchange(config.endpoint.trimEnd('/') + path, headers, body.toString()) }.getOrNull() ?: return Report.RETRY
        // A refused body stays refused, so it counts as sent.
        if (status in listOf(200, 400, 413, 422)) return Report.SENT
        if (status == 404 && "unknown_install" !in reply) return Report.UNSUPPORTED
        return Report.RETRY
    }

    /** The App Inbox for this person, or null when it cannot be read. Call it off the main thread. */
    fun inbox(): Inbox? {
        if (!canCollect) return null
        flushNow(force = true)
        val headers = mutableMapOf("authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
        config.appId?.let { headers["x-engage-app"] = it }
        val (status, body) = runCatching { transport.get(config.endpoint.trimEnd('/') + "/v1/inbox?installId=" + installId, headers) }.getOrNull() ?: return null
        return if (status == 200) Inbox.parse(body) else null
    }

    /** Marks inbox messages read; the campaign counts them as read. Call it off the main thread. */
    fun markInboxRead(ids: List<String>): Boolean = inboxAction("/v1/inbox/read", ids)

    /** Removes inbox messages for this person, on every device. Call it off the main thread. */
    fun removeFromInbox(ids: List<String>): Boolean = inboxAction("/v1/inbox/delete", ids)

    private fun inboxAction(path: String, ids: List<String>): Boolean {
        if (!canCollect || ids.isEmpty()) return false
        val body = JSONObject().put("installId", installId).put("ids", JSONArray(ids.take(100))).toString()
        return runCatching { post(path, body) }.getOrNull() == 200
    }

    val pendingIssueCount: Int @Synchronized get() = pendingIssues.size

    /** True once this session has reported `app.opened`, which every session does by itself from 0.27. */
    private var appOpenedInSession = false

    /**
     * Records an event. Pass [revenue] when the event earned money, such as `Revenue(250000, "NGN")` for ₦2,500:
     * the amount is in the smallest unit of the currency, and is kept apart from the properties. A `sku` property
     * on the same event says what was bought.
     */
    @JvmOverloads
    @Synchronized fun track(name: String, props: Map<String, Any?> = emptyMap(), revenue: Revenue? = null) {
        if (!NAME.matches(name)) return
        active()
        if (name == "app.opened" && appOpenedInSession) return
        enqueue(name, cleanProps(props), revenue = revenue)
    }

    /**
     * Says where a task of yours begins and ends, such as `taskStarted("renew_licence")`, so that FT.Engage can
     * show where people stop in it. Name the task, never the person or what they typed.
     */
    fun taskStarted(task: String) = task(task, "started")

    fun taskFinished(task: String) = task(task, "finished")

    fun taskFailed(task: String) = task(task, "failed")

    private fun task(task: String, state: String) {
        val name = task.trim().take(48)
        if (name.isNotEmpty()) track("ft.task", mapOf("task" to name, "state" to state))
    }

    private var screensSent: String? = null

    /**
     * Tells FT.Engage the screens your app can open, so the console offers them when someone picks where a button, push
     * or link should go. Give each a route (`/cards`, or `/transfer/:id` with a `:name` for each parameter) and a name
     * people will recognise. Call it once at start; it is sent once per run unless the list changes, and quietly
     * skipped when offline.
     */
    fun registerScreens(screens: List<EngageScreen>) {
        val clean = screens.filter { it.valid() }.distinctBy { it.route }.take(300)
        if (clean.isEmpty() || !canCollect) return
        val body = JSONObject().put("routes", JSONArray(clean.map { JSONObject().put("route", it.route).put("name", it.name.trim()) })).toString()
        synchronized(this) {
            if (screensSent == body) return
            screensSent = body
        }
        executor.execute {
            val sent = runCatching { post("/v1/app/routes", body) }.getOrNull()
            if (sent == null || sent !in 200..299) synchronized(this) { if (screensSent == body) screensSent = null }
        }
    }

    @Synchronized fun screen(name: String) {
        val clean = name.trim().take(128)
        if (clean.isEmpty() || clean == screenName) return
        endZone()
        val session = active()
        val from = screenName
        screenName = clean
        inApp?.screenChanged(clean)
        fingerprint = null
        contentOnScreen = 0
        shownErrors.clear()
        taps.clear()
        trail.add(clean)
        enqueue("screen.viewed", buildMap { put("sid", session); from?.let { put("from", it) } })
        checkStruggle(here = false)
        struggle.enter(clean, now())
        lastCode = null
        framesThisVisit = 0
        lastHash = null
        lastClean = null
        if (recordingFrames) replay.add(JSONObject().put("k", "screen").put("name", clean), now())
    }

    /** Whether frames are being recorded: set in the config, consent given and replay allowed by the project. */
    val recordingFrames: Boolean @Synchronized get() = config.frames != null && canCollect && !replayOff

    /** Marks the app going to the background or coming back, for replay. */
    @Synchronized fun mark(kind: String) {
        if (recordingFrames && kind in setOf("bg", "fg", "focus")) replay.add(JSONObject().put("k", kind), now())
    }

    private var zone: List<Int>? = null
    private var zoneEnd: java.util.TimerTask? = null
    private val zoneTimer by lazy { java.util.Timer("ft-engage-zone", true) }

    /** Whether a secret is being entered right now. No frame is taken meanwhile. */
    val entering: Boolean @Synchronized get() = zone != null

    /** A touch where a secret is entered. Only the area is kept, once when entry starts and once when it ends. */
    @Synchronized fun zoneTap(x: Int, y: Int, width: Int, height: Int) {
        if (screenName == null) return
        active()
        val next = listOf(x.coerceAtLeast(0), y.coerceAtLeast(0), width.coerceAtLeast(1), height.coerceAtLeast(1))
        if (zone != next) {
            endZone()
            zone = next
            taps.clear()
            trail.add("secure entry")
            addZone(next)
        }
        zoneEnd?.cancel()
        zoneEnd = object : java.util.TimerTask() {
            override fun run() = endZone()
        }.also { zoneTimer.schedule(it, 2000) }
    }

    /** Ends secret entry, after a pause or on leaving the screen. */
    @Synchronized fun endZone() {
        zoneEnd?.cancel()
        zoneEnd = null
        val ended = zone ?: return
        zone = null
        addZone(ended)
    }

    private fun addZone(zone: List<Int>) {
        if (!recordingFrames) return
        replay.add(JSONObject().put("k", "zonetap").put("zone", org.json.JSONArray(zone)), now())
    }

    /** Where a finger went, in frame pixels, so replay can show the movement. */
    @Synchronized fun touched(x: Int, y: Int, toX: Int? = null, toY: Int? = null, millis: Long = 0, dead: Boolean = false) {
        if (!recordingFrames) return
        val event = JSONObject().put("x", maxOf(0, x)).put("y", maxOf(0, y))
        if (toX == null || toY == null) event.put("k", "tap").also { if (dead) it.put("dead", true) }
        else event.put("k", "swipe").put("x2", maxOf(0, toX)).put("y2", maxOf(0, toY)).put("d", millis.coerceIn(1, 60000))
        replay.add(event, now())
    }

    /** Records a masked frame the platform layer took. Error frames, and the clean frame just before them, are sent at once. */
    fun frameTaken(shot: CapturedFrame, why: FrameReason, error: String? = null) {
        val config = config.frames ?: return
        val up = uploader ?: return
        val urgent = why == FrameReason.ERROR
        val (id, body, before) = synchronized(this) {
            if (!recordingFrames || entering) return
            val t = now()
            if (!urgent) {
                if (framesThisVisit >= config.maxPerVisit || t - lastFrameAt < config.minGapMs) return
                lastHash?.let { if (hashDistance(it, shot.hash) <= 2) return }
            }
            val id = newFrameId()
            val event = JSONObject().put("k", "frame").put("id", id).put("w", shot.width).put("h", shot.height)
                .put("why", (if (framesThisVisit == 0 && !urgent) FrameReason.SCREEN else why).wire)
                .put("mv", MASKING_VERSION).put("pl", config.level.wire).put("ph", shot.hash).put("kind", "image")
            if (shot.masks.isNotEmpty()) {
                event.put("masks", org.json.JSONArray(shot.masks.take(100).map {
                    JSONObject().put("k", it.kind.wire).put("x", it.x).put("y", it.y).put("w", it.width).put("h", it.height).put("r", it.radius)
                }))
            }
            if (urgent && !error.isNullOrEmpty()) event.put("err", error.take(120))
            if (!replay.add(event, t)) return
            framesThisVisit += 1
            lastFrameAt = t
            lastHash = shot.hash
            val body = JSONObject().put("installId", installId).put("sid", replay.sid).put("id", id).put("mime", shot.mime)
                .put("data", base64(shot.bytes)).put("w", shot.width)
                .put("h", shot.height).put("mv", MASKING_VERSION)
            val before = lastClean
            if (!urgent) lastClean = id
            Triple(id, body, before)
        }
        executor.execute {
            if (urgent && before != null) up.sendNow(before)
            up.add(id, body, urgent)
            if (urgent) flushNow(force = true)
        }
    }

    @Synchronized fun content(content: ScreenContent): ContentChange {
        if (screenName == null || entering) return ContentChange.None
        refreshScreenRules()
        if (!screenRules.known) return ContentChange.None
        val n = content.normalised(screenRules.strict)
        if (n.empty || n.fingerprint == fingerprint || contentOnScreen >= 30) return ContentChange.None
        fingerprint = n.fingerprint
        contentOnScreen += 1
        val session = active()
        val at = now()
        val models = ai
        val changed = LinkedHashMap<String, Any?>(n.props)
        models?.names?.let { names -> for (k in listOf("title", "texts", "buttons", "fields", "errors", "dialog")) (changed[k] as? String)?.let { changed[k] = maskNames(names, it) } }
        models?.screens?.let { screens ->
            val kind = screens.predict(listOf("title", "fields", "buttons", "texts", "errors").mapNotNull { changed[it] as? String }.joinToString(" | "))
            if (struggle.kind == null || kind.label != "other") struggle.kind = kind.label
            changed["ai_kind"] = kind.label
            changed["ai_v"] = screens.tag
        }
        enqueue("screen.changed", changed + ("sid" to session))
        var newError: String? = null
        for (e in n.errors) {
            if (!shownErrors.add("${e.where}|${e.field ?: ""}|${e.message}")) continue
            val message = models?.names?.let { maskNames(it, e.message) } ?: e.message
            val field = e.field?.let { fl -> models?.names?.let { maskNames(it, fl) } ?: fl }
            trail.add("saw $message")
            val errorModel = models?.errors
            val code = errorModel?.predict(e.message)?.label
            if (code != null) lastCode = code
            enqueue("ui.error_shown", buildMap {
                put("sid", session); put("where", e.where); put("message", message)
                field?.let { put("field", it) }
                if (errorModel != null && code != null) { put("ai_code", code); put("ai_v", errorModel.tag); struggle.kind?.let { put("ai_kind", it) } }
            })
            struggle.error(e.message, at)
            if (newError == null) newError = message
        }
        if (newError == null) struggle.changed(at)
        checkStruggle(here = true)
        return newError?.let { ContentChange.Error(it) } ?: ContentChange.Changed
    }

    private fun withoutNames(text: String): String {
        val hidden = hideNames(text)
        return ai?.names?.let { maskNames(it, hidden) } ?: hidden
    }

    @Synchronized fun tap(x: Double, y: Double, label: String? = null, dead: Boolean = false, vw: Int? = null, vh: Int? = null) {
        if (screenName == null) return
        val session = active()
        val cx = Math.round(x.coerceIn(0.0, 1.0) * 1000) / 1000.0
        val cy = Math.round(y.coerceIn(0.0, 1.0) * 1000) / 1000.0
        val clean = label?.takeUnless(::keyLabel)?.let { shownText(it, screenRules.strict, 32, ::withoutNames) }
        trail.add(clean?.let { "tap $it" } ?: "tap")
        val props = buildMap<String, Any?> { put("sid", session); put("x", cx); put("y", cy); if (vw != null && vh != null && vw > 0 && vh > 0) { put("vw", vw); put("vh", vh) }; clean?.let { put("label", it) }; if (dead) put("dead", true) }
        enqueue("ui.tap", props)
        val burst = rageBurst(cx, cy, now(), vw, vh) ?: return
        if (recordingFrames) replay.markRage()
        enqueue("ui.rage_tap", props + ("taps" to burst))
    }

    /** Three taps within a second and 48dp of the latest one, reported once until the taps pause. Without a size the reach is a share of the screen. */
    private fun rageBurst(x: Double, y: Double, at: Long, vw: Int?, vh: Int?): Int? {
        taps.removeAll { at - it.third > 1000 }
        if (taps.isEmpty()) raging = false
        taps += Triple(x, y, at)
        val sized = vw != null && vh != null && vw > 0 && vh > 0
        val width = if (sized) vw!! / pixelDensity else 1.0
        val height = if (sized) vh!! / pixelDensity else 1.0
        val reach = if (sized) 48.0 else 0.06
        val near = taps.count { hypot((it.first - x) * width, (it.second - y) * height) <= reach }
        if (near < 3 || raging) return null
        raging = true
        return near
    }

    @Synchronized fun error(error: Throwable, fatal: Boolean = false, source: String = "app") {
        val props = errorProps(error, fatal, trail.describe(), source, config.appPackage)
        val signature = props["signature"] as String
        val t = now()
        val last = reported[signature]
        if ((last != null && t - last < 60_000) || reportedInSession >= 25) return
        reported[signature] = t
        reportedInSession += 1
        val session = active()
        enqueue("app.error", props + ("sid" to session))
    }

    /** Saves a crash synchronously so it survives the process dying. It is sent on the next launch. */
    fun recordCrash(error: Throwable) {
        if (!canCollect) return
        val props = JSONObject(errorProps(error, true, trail.describe(), "crash", config.appPackage)).put("at", isoNow(Date(now())))
        storage.set("crash", props.toString())
    }

    @Synchronized fun openedFrom(link: String) {
        if (!canCollect) return
        val found = readLink(link) ?: return
        track("link.opened", mapOf("url_host" to found.host, "source" to found.source, "medium" to found.medium, "campaign" to found.campaign, "click_id_type" to found.clickIdType))
        val referrer = found.referrer ?: return
        if (storage.get("referrer") != null) return
        storage.set("referrer", referrer)
        val body = JSONObject().put("installId", installId).put("referrer", referrer).toString()
        executor.execute { runCatching { post("/v1/attribution/install", body) } }
    }

    /** True until this install has reported where it came from, so the app only reads the referrer once. */
    val needsInstallSource: Boolean
        @Synchronized get() = storage.get("install_source.done") == null && pendingInstallSource == null

    /**
     * Reports the Google Play install referrer, or an Apple Search Ads token, once per install. It waits for the
     * install to be registered and is kept until the server has answered, so a launch without network is not lost.
     */
    @Synchronized fun reportInstallSource(referrer: String?, appleToken: String? = null) {
        if (!canCollect || !needsInstallSource) return
        val r = referrer?.trim()?.take(1000)?.ifEmpty { null }
        val a = appleToken?.trim()?.take(4096)?.ifEmpty { null }
        if (r == null && a == null) return
        val body = JSONObject().apply { r?.let { put("referrer", it) }; a?.let { put("appleToken", it) } }
        pendingInstallSource = body
        storage.set("install_source", body.toString())
        flush()
    }

    /**
     * Apple can take a little while to know about an install, and the answer to that is in a body this transport does
     * not read, so a token is sent up to 3 times at least 30 seconds apart. The server ignores repeats once attributed.
     */
    private fun sendInstallSource() {
        val body = synchronized(this) { pendingInstallSource } ?: return
        if (synchronized(this) { storage.get("registered") } == null) return
        if (now() < (body.optLong("next", 0L))) return
        val payload = JSONObject(body.toString()).apply { remove("tries"); remove("next") }.put("installId", installId)
        val answer = runCatching { exchangeApi("/v1/attribution/install", payload.toString()) }.getOrNull()
        val status = answer?.first
        if (status != 200 && status != 400) return
        if (status == 200) deliverDeferred(answer?.second.orEmpty())
        synchronized(this) {
            val tries = body.optInt("tries", 0) + 1
            if (status == 200 && body.has("appleToken") && tries < 3) {
                val again = JSONObject(body.toString()).put("tries", tries).put("next", now() + 30_000)
                pendingInstallSource = again
                storage.set("install_source", again.toString())
            } else {
                pendingInstallSource = null
                storage.set("install_source", null)
                storage.set("install_source.done", "1")
            }
        }
    }

    internal fun exchangeApi(path: String, body: String): Pair<Int, String> {
        val headers = mutableMapOf("content-type" to "application/json", "authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
        config.appId?.let { headers["x-engage-app"] = it }
        return transport.exchange(config.endpoint.trimEnd('/') + path, headers, body)
    }

    private fun deliverDeferred(reply: String) {
        if (synchronized(this) { storage.get("deferred_link.done") } != null) return
        val json = runCatching { JSONObject(reply) }.getOrNull() ?: return
        val link = EngageDeepLink.parse(json.optJSONObject("deepLinkValue"), json.optString("confidence"), deferred = true) ?: return
        synchronized(this) { storage.set("deferred_link.done", "1") }
        deepLinks.deliver(link)
    }

    /**
     * Registers the one handler that opens the screen a link points at. A link that arrives before it is registered
     * is kept (the latest one) and delivered the moment it is. The handler runs on the main thread.
     */
    fun onDeepLink(handler: (EngageDeepLink) -> Unit) = deepLinks.register(handler)

    /**
     * Call with the address your app was opened with (a verified app link on your link domain). Addresses that are not
     * `https` are ignored. The link is reported once, so turning the screen does not repeat it, and when the network is
     * down it is kept for up to 24 hours and reported with the next flush.
     */
    fun handleLink(url: String) {
        if (!canCollect || !deepLinks.acceptable(url) || deepLinks.recentlyDelivered(url)) return
        deepLinks.setPending(DeepLinks.Pending(url, now()))
        if (synchronized(this) { storage.get("registered") } == null) flush(force = true) else executor.execute { sendPendingLink() }
    }

    /** For `onCreate` and `onNewIntent`. Returns true when the intent was a web link, which is then handled. */
    fun handleIntent(intent: android.content.Intent?): Boolean {
        val url = deepLinks.urlOf(intent) ?: return false
        handleLink(url)
        return true
    }

    internal fun sendPendingLink() {
        val pending = deepLinks.pending() ?: return
        if (!deepLinks.begin()) return
        try {
            if (now() - pending.at > 24 * 3_600_000L) {
                deepLinks.setPending(null)
                return
            }
            if (synchronized(this) { storage.get("registered") } == null) return
            val body = JSONObject().put("installId", installId).put("url", pending.url).toString()
            val (status, reply) = runCatching { exchangeApi("/v1/attribution/open", body) }.getOrNull() ?: return
            if (status == 429 || status >= 500 || status == 0) return
            deepLinks.setPending(null)
            deepLinks.remember(pending.url)
            if (status != 200) return
            val json = runCatching { JSONObject(reply) }.getOrNull() ?: return
            EngageDeepLink.parse(json.optJSONObject("deepLinkValue"), json.optString("confidence"))?.let { deepLinks.deliver(it) }
        } finally {
            deepLinks.end()
        }
    }

    /** The project's switch to show amounts in replay. Amounts are hidden until the server says otherwise. */
    @Volatile var showAmounts = false
        private set

    /** Sends a replay chunk and reads the project's replay switches from the reply. */
    private fun postReplay(body: String): Int {
        val headers = mutableMapOf("content-type" to "application/json", "authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
        config.appId?.let { headers["x-engage-app"] = it }
        val (status, reply) = transport.exchange(config.endpoint.trimEnd('/') + "/v1/replay", headers, body)
        if (status == 200) showAmounts = runCatching { JSONObject(reply).optBoolean("showAmounts") }.getOrDefault(false)
        return status
    }

    private fun post(path: String, body: String): Int {
        val headers = mutableMapOf("content-type" to "application/json", "authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
        config.appId?.let { headers["x-engage-app"] = it }
        return transport.post(config.endpoint.trimEnd('/') + path, headers, body)
    }

    /** Drops a refused identify so it cannot hold back everything queued after it. */
    private fun refuseIdentity(refused: JSONObject, reason: String) {
        synchronized(this) {
            if (pendingIdentify !== refused) return
            pendingIdentify = null
            userId = null
            storage.set("user", null)
        }
        runCatching { onIdentityRefused?.invoke(reason) }
    }

    private fun sendIdentify(identify: JSONObject): Boolean {
        val headers = mutableMapOf("content-type" to "application/json", "authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
        config.appId?.let { headers["x-engage-app"] = it }
        val (status, body) = runCatching { transport.exchange(config.endpoint.trimEnd('/') + "/v1/identify", headers, identify.toString()) }.getOrNull()
            ?: run { backOff(); return false }
        val error = if (status == 401) runCatching { JSONObject(body).optString("error") }.getOrNull() else null
        if (error != null && error.startsWith("identity_")) {
            refuseIdentity(identify, error)
            return true
        }
        if (status != 200 && status != 400) {
            backOff()
            return false
        }
        synchronized(this) { if (pendingIdentify === identify) pendingIdentify = null }
        return true
    }

    private fun step(path: String, body: String, ok: Set<Int>): Boolean {
        val status = runCatching { post(path, body) }.getOrNull()
        if (status != null && status in ok) return true
        synchronized(this) {
            failures += 1
            retryAt = now() + min(300, 1 shl min(failures, 9)) * 1000L
        }
        return false
    }

    private fun backOff() = synchronized(this) {
        failures += 1
        retryAt = now() + min(300, 1 shl min(failures, 9)) * 1000L
    }

    /**
     * One flush as persisted GraphQL Sync requests. Returns true when everything was sent, false when it stopped and
     * should wait for the retry, and null when the server has no Sync, so the REST calls run instead.
     */
    private fun syncNow(): Boolean? {
        repeat(20) {
            val register: JSONObject?
            val logout: Boolean
            val identify: JSONObject?
            val consents: List<JSONObject>
            val issues: List<JSONObject>
            val batch: List<JSONObject>
            synchronized(this) {
                register = pendingRegister
                logout = pendingLogout
                identify = pendingIdentify
                consents = pendingConsents.take(20).toList()
                issues = pendingIssues.take(10).toList()
                batch = queue.take(50).toList()
            }
            if (register == null && !logout && identify == null && consents.isEmpty() && issues.isEmpty() && batch.isEmpty()) return true
            val input = JSONObject().put("installId", installId)
            register?.let { input.put("register", it) }
            if (logout) input.put("logout", true)
            identify?.let { input.put("identify", it) }
            if (consents.isNotEmpty()) input.put("consents", JSONArray(consents))
            if (issues.isNotEmpty()) input.put("issues", JSONArray(issues))
            if (batch.isNotEmpty()) input.put("events", JSONObject().put("sentAt", isoNow(Date(now()))).put("events", JSONArray(batch)))
            val request = JSONObject().put("id", "Sync.v1").put("variables", JSONObject().put("input", input)).toString()
            val headers = mutableMapOf("content-type" to "application/json", "authorization" to "Bearer ${config.publicKey}", DEVICE_SECRET_HEADER to deviceSecret)
            config.appId?.let { headers["x-engage-app"] = it }
            val (status, body) = runCatching { transport.exchange(config.endpoint.trimEnd('/') + "/v1/graphql", headers, request) }.getOrNull()
                ?: run { backOff(); return false }
            if (status == 404) return null
            if (status >= 500 || status == 429 || status == 401 || status == 403) { backOff(); return false }
            val sync = runCatching { JSONObject(body).getJSONObject("data").getJSONObject("sync") }.getOrNull()
            val done = sync?.optJSONObject("done")
            if (status != 200 || done == null || !done.has("consents")) return if (status == 200 || status == 400) null else { backOff(); false }
            val stopped = sync.optJSONObject("stopped")
            val stoppedAtIdentify = stopped?.optString("step") == "identify" && stopped.optInt("status") == 401
            val refused = done.opt("identifyError") as? String ?: if (stoppedAtIdentify) "identity_unverified" else null
            if (refused != null && identify != null) refuseIdentity(identify, refused)
            synchronized(this) {
                if (done.optBoolean("register") && register != null) {
                    storage.set("registered", register.toString())
                    if (pendingRegister === register) pendingRegister = null
                }
                if (done.optBoolean("logout") && logout) pendingLogout = false
                if (done.optBoolean("identify") && identify != null && pendingIdentify === identify) pendingIdentify = null
                repeat(minOf(done.optInt("consents"), consents.size)) { pendingConsents.remove(consents[it]) }
                if (done.optInt("consents") > 0) storage.set("consents", JSONArray(pendingConsents).toString())
                repeat(minOf(done.optInt("issues"), issues.size)) { pendingIssues.remove(issues[it]) }
                if (done.optInt("issues") > 0) storage.set("issues", JSONArray(pendingIssues).toString())
                if (done.optBoolean("events")) {
                    repeat(batch.size) { queue.removeAt(0) }
                    persist()
                }
            }
            if (stopped != null && !stoppedAtIdentify) { backOff(); return false }
        }
        return true
    }

    fun flush(force: Boolean = false) = executor.execute { flushNow(force) }

    /** Sends everything waiting, on the calling thread. */
    fun flushNow(force: Boolean = false) {
        if (!canCollect) return
        if (screenRules.wanted) refreshScreenRules()
        if (!force && now() < synchronized(this) { retryAt }) return
        if (config.sync && !synchronized(this) { syncOff }) {
            when (syncNow()) {
                false -> return
                null -> synchronized(this) { syncOff = true }
                true -> Unit
            }
        }
        synchronized(this) { pendingRegister }?.let { r ->
            if (!step("/v1/register", r.toString(), setOf(200, 400))) return
            synchronized(this) { storage.set("registered", r.toString()); if (pendingRegister === r) pendingRegister = null }
        }
        sendInstallSource()
        sendPendingLink()
        if (synchronized(this) { pendingLogout }) {
            if (!step("/v1/logout", JSONObject().put("installId", installId).toString(), setOf(200, 400, 404))) return
            synchronized(this) { pendingLogout = false }
        }
        synchronized(this) { pendingIdentify }?.let { if (!sendIdentify(it)) return }
        while (recordingFrames) {
            val chunk = replay.take(installId, "android") ?: break
            val status = runCatching { postReplay(chunk.toString()) }.getOrNull()
            if (status == 403) {
                synchronized(this) { replayOff = true }
                uploader?.clear()
                break
            }
            if (status == null || status >= 500 || status == 429) return
        }
        uploader?.pump()
        while (true) {
            val consent = synchronized(this) { pendingConsents.firstOrNull() } ?: break
            if (!step("/v1/consent", consent.toString(), setOf(200, 400, 404))) return
            synchronized(this) {
                pendingConsents.remove(consent)
                storage.set("consents", JSONArray(pendingConsents).toString())
            }
        }
        while (true) {
            val issue = synchronized(this) { pendingIssues.firstOrNull() } ?: break
            if (!step("/v1/issues", issue.toString(), setOf(200, 201, 400, 404))) return
            synchronized(this) {
                pendingIssues.remove(issue)
                storage.set("issues", JSONArray(pendingIssues).toString())
            }
        }
        while (true) {
            val batch = synchronized(this) { queue.take(50).toList() }
            if (batch.isEmpty()) break
            val body = JSONObject().put("sentAt", isoNow(Date(now()))).put("events", JSONArray(batch)).toString()
            if (!step("/v1/events", body, setOf(200, 400, 422))) return
            synchronized(this) {
                repeat(batch.size) { queue.removeAt(0) }
                persist()
            }
        }
        synchronized(this) { failures = 0; retryAt = 0 }
    }
}
