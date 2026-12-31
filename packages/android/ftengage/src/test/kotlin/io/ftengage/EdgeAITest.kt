package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executor

private val dir = File("../../contracts/fixtures/edge_ai")
private fun read(name: String) = File(dir, name).readText()
private fun json(name: String) = JSONObject(read(name))
private fun hex(s: String) = MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }

class ServingModels(breakNames: Boolean = false) : FakeTransport() {
    val files = HashMap<String, String>()
    var manifestStatus = 200
    var downloads = 0
    private val manifest: String

    init {
        val models = JSONArray()
        for (name in listOf("error-meaning", "screen-kind", "person-name", "struggle")) {
            files[name] = read("$name.json")
            models.put(JSONObject().put("name", name).put("version", 1).put("sha256", if (breakNames && name == "person-name") "0".repeat(64) else hex(files[name]!!)))
        }
        manifest = JSONObject().put("models", models).put("help", JSONObject().put("network", JSONObject().put("title", "Offline?").put("body", "Try again on Wi-Fi."))).toString()
    }

    override fun get(url: String, headers: Map<String, String>): Pair<Int, String> {
        val path = url.substringAfter("example.com")
        if (path == "/v1/models") {
            if (manifestStatus == -1) throw java.io.IOException("offline")
            return manifestStatus to if (manifestStatus == 200) manifest else ""
        }
        downloads += 1
        return 200 to (files[path.split("/")[3]] ?: "")
    }
}

class EdgeAITest {
    private var clock = 1_796_000_000_000L
    private val direct = Executor { it.run() }

    @Test fun featuresMatchTheSharedVectors() {
        val fixture = json("features.json")
        val size = fixture.getInt("buckets")
        val vectors = fixture.getJSONArray("vectors")
        for (i in 0 until vectors.length()) {
            val v = vectors.getJSONObject(i)
            val t = v.getString("text")
            assertEquals(t, v.getString("normalised"), EdgeText.normalise(t))
            val f = v.getJSONArray("features")
            assertEquals(t, List(f.length()) { f.getString(it) }, EdgeText.features(t))
            val b = v.getJSONArray("buckets")
            assertEquals(t, List(b.length()) { b.getInt(it) }, EdgeText.buckets(t, size))
        }
    }

    @Test fun modelsGiveTheSharedLabels() {
        for (name in listOf("error-meaning", "screen-kind", "person-name")) {
            val model = TextModel(json("$name.json"))
            val cases = json("$name.cases.json").getJSONArray("cases")
            for (i in 0 until cases.length()) {
                val c = cases.getJSONObject(i)
                val p = model.predict(c.getString("text"))
                assertEquals(c.getString("text"), c.getString("label"), p.label)
                assertEquals(c.getString("text"), c.getDouble("confidence"), p.confidence, 1e-4)
            }
        }
        val struggle = StruggleModel(json("struggle.json"))
        val cases = json("struggle.cases.json").getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val f = c.getJSONObject("features")
            assertEquals(c.getDouble("score"), struggle.score(f.keys().asSequence().associateWith { f.getDouble(it) }), 1e-4)
        }
    }

    @Test fun namesAreMaskedInRunsOrAfterAGreeting() {
        val names = TextModel(json("person-name.json"))
        assertEquals("Hi ••••••••, welcome back", maskNames(names, "Hi Chiamaka, welcome back"))
        assertEquals("Paid to ••••••• ••••••• today", maskNames(names, "Paid to Adeyemi Okonkwo today"))
        assertEquals("Transfer Balance Settings", maskNames(names, "Transfer Balance Settings"))
    }

    @Test fun modelsAreCheckedKeptOfflineAndRemovedWhenTurnedOff() {
        val t = ServingModels(breakNames = true)
        val storage = MemoryStorage()
        val engage = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), storage, t, { clock }, direct)
        val first = engage.loadAi()
        assertNotNull(first?.errors)
        assertNull("a file failing its check is never used", first?.names)
        assertEquals("Offline?", first?.help?.get("network")?.title)
        val before = t.downloads
        t.manifestStatus = -1
        assertEquals("network", engage.loadAi()?.errors?.predict("No internet connection")?.label)
        assertEquals(before + 1, t.downloads)
        t.manifestStatus = 403
        assertNull(engage.loadAi())
        assertNull(storage.get("ai.manifest"))
        assertNull(storage.get("ai.error-meaning"))
    }

    @Test fun labelsNamesAndHelpOnTheDevice() {
        val t = ServingModels()
        val engage = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), MemoryStorage().also { it.set("screen.strict", "off") }, t, { clock }, direct)
        engage.loadAi()
        val shown = mutableListOf<String>()
        engage.inApp?.subscribe { shown += it.title }
        engage.screen("LoginPage")
        engage.content(ScreenContent(title = "Welcome back Chiamaka Okonkwo", buttons = listOf("Sign in", "Forgot password?"), fields = listOf(ScreenField("Email address", true), ScreenField("Password", true))))
        for ((wait, where, message) in listOf(Triple(20_000L, "banner", "Incorrect email or password"), Triple(60_000L, "field", "Your password no correct"), Triple(90_000L, "dialog", "Incorrect email or password"))) {
            clock += wait
            engage.content(ScreenContent(title = "Welcome back Chiamaka Okonkwo", buttons = listOf("Sign in"), errors = listOf(ScreenError(where, message))))
        }
        engage.flush(force = true)
        assertEquals("sign_in", t.named("screen.changed").first().getJSONObject("props").getString("ai_kind"))
        assertFalse(t.events().toString().contains("Chiamaka"))
        assertEquals(listOf("wrong_credentials", "wrong_credentials", "wrong_credentials"), t.named("ui.error_shown").map { it.getJSONObject("props").getString("ai_code") })
        val struggle = t.named("ui.struggle")
        assertEquals(1, struggle.size)
        assertTrue(struggle[0].getJSONObject("props").getDouble("score") >= 0.7)
        assertEquals(listOf("Trouble signing in?"), shown)
    }
}

class NamesWithoutEdgeAiTest {
    private var clock = 1_796_000_000_000L

    @Test fun namesAreMaskedWithEdgeAiOff() {
        val t = ServingModels()
        val engage = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), MemoryStorage().also { it.set("screen.strict", "off") }, t, { clock }, Executor { it.run() })
        engage.screen("Transfer")
        val change = engage.content(
            ScreenContent(
                title = "Welcome back Chiamaka Okonkwo",
                texts = listOf("Paid to Adeyemi Balogun"),
                buttons = listOf("Send to Chiamaka Okonkwo", "Send Money"),
                fields = listOf(ScreenField("Note for Adeyemi Balogun", false)),
                errors = listOf(ScreenError("field", "Chiamaka Okonkwo cannot receive this", "Adeyemi Balogun")),
                dialog = "Pay Adeyemi Okonkwo",
            ),
        )
        engage.tap(0.5, 0.5, "Chiamaka Okonkwo")
        engage.flush(force = true)
        val all = t.events().toString() + engage.trail.describe()
        for (name in listOf("Chiamaka", "Okonkwo", "Adeyemi", "Balogun")) assertFalse(all, all.contains(name))
        assertFalse((change as ContentChange.Error).message.contains("Okonkwo"))
        assertEquals("Send to •••••••• ••••••• | Send Money", t.named("screen.changed").first().getJSONObject("props").getString("buttons"))
    }

    @Test fun theLibraryCarriesTheSharedNameModel() {
        val names = TextModel(json("person-name.json"))
        for (text in listOf("Chiamaka", "Okonkwo", "Balance", "Nwankwo")) assertEquals(names.predict(text), bundledNames.predict(text))
    }
}

class HelpAgentTest {
    @Test fun sharedPromptAndAnswerRules() {
        val fixture = json("help_agent.json")
        assertEquals(fixture.getString("instructions"), HELP_INSTRUCTIONS)
        val words = fixture.getJSONObject("codeWords")
        assertEquals(words.keys().asSequence().associateWith { words.getString(it) }, CODE_WORDS)
        val prompts = fixture.getJSONArray("prompts")
        for (i in 0 until prompts.length()) {
            val c = prompts.getJSONObject(i)
            val h = c.getJSONObject("help")
            assertEquals(c.getString("prompt"), helpPrompt(c.getString("message"), c.getString("code"), HelpText(h.getString("title"), h.getString("body"))))
        }
        val answers = fixture.getJSONArray("answers")
        for (i in 0 until answers.length()) {
            val c = answers.getJSONObject(i)
            assertEquals(c.getString("text"), if (c.isNull("clean")) null else c.getString("clean"), cleanAnswer(c.getString("text")))
        }
    }

    @Test fun asksWithMaskedTextAndFallsBack() {
        val models = EdgeModels(
            errors = TextModel(json("error-meaning.json")),
            names = TextModel(json("person-name.json")),
            help = DEFAULT_HELP + ("wrong_credentials" to HelpText("Forgot your PIN?", "Tap Forgot PIN to reset it.")),
        )
        val asked = mutableListOf<String>()
        val written = explainError("Hi Chiamaka, your PIN no correct", models, OnDeviceModel { i, p -> asked += i; asked += p; " Your PIN was not accepted.  Tap Forgot PIN. " })
        assertEquals(Explanation("wrong_credentials", "Forgot your PIN?", "Your PIN was not accepted. Tap Forgot PIN.", "device_model"), written)
        assertFalse(asked[1].contains("Chiamaka"))
        assertEquals("prepared", explainError("Your PIN no correct", models, OnDeviceModel { _, _ -> "Your PIN 1234 is wrong" }).source)
        val slow = explainError("Your PIN no correct", models, OnDeviceModel { _, _ -> Thread.sleep(2_000); "late" }, timeoutMs = 50)
        assertEquals("Tap Forgot PIN to reset it.", slow.answer)
        assertEquals(listOf("unknown", "prepared"), explainError("Something went wrong", null, null).let { listOf(it.code, it.source) })
        assertNull("no ML Kit library in tests, so no device model", GeminiNano.available())
    }
}

class CrashNamesTest {
    @Test fun namesInAnErrorMessageDoNotLeaveWithTheCrashReport() {
        val props = errorProps(IllegalStateException("No wallet for Chiamaka Okonkwo"), fatal = false, trail = null, source = "app")
        assertFalse(props.getValue("message").toString().contains("Okonkwo"))
    }
}
