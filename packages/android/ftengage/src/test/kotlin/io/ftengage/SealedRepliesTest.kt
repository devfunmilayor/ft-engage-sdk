package io.ftengage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.IOException
import java.net.ServerSocket
import kotlin.concurrent.thread

private val served: String by lazy { org.json.JSONObject(envelopeVectorJson).getString("serverPublicKey") }
private val other = toBase64(ByteArray(65) { 4 })

/** Has a key (or not) and answers every other call with one unsealed reply. */
private class Unsealed(val status: Int, val body: String, val keyStatus: Int = 200) : EngageTransport {
    val log = mutableListOf<String>()

    override fun post(url: String, headers: Map<String, String>, body: String): Int = exchange(url, headers, body).first

    override fun get(url: String, headers: Map<String, String>): Pair<Int, String> {
        log += "GET ${java.net.URL(url).path}"
        return keyStatus to """{"kid":"k","publicKey":"$served"}"""
    }

    override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
        log += "POST ${java.net.URL(url).path}"
        return status to this.body
    }
}

private const val API = "https://api.example"
private const val EVENTS = "$API/v1/events"

private fun sealedTo(server: EngageTransport, policy: SealPolicy = SealPolicy()) = SealedTransport(server, API, policy = policy)

private fun refused(why: String, call: () -> Unit) {
    assertEquals(why, assertThrows(IOException::class.java) { call() }.message)
}

@RunWith(RobolectricTestRunner::class)
class SealedRepliesTest {
    @Test fun aSuccessThatIsNotSealedIsRefused() {
        for ((status, body) in listOf(200 to """{"ok":true}""", 202 to """{"accepted":1}""", 200 to "<html>sign in</html>", 200 to "")) {
            refused("unsealed_reply") { sealedTo(Unsealed(status, body)).post(EVENTS, emptyMap(), "{}") }
        }
    }

    @Test fun anUnsealedErrorStillArrivesWithItsStatus() {
        for (status in listOf(404, 429, 502)) assertEquals(status, sealedTo(Unsealed(status, "<html>no</html>")).post(EVENTS, emptyMap(), "{}"))
    }

    @Test fun whenSealingIsRequiredAMissingKeySendsNothing() {
        for (keyStatus in listOf(404, 0)) {
            val s = Unsealed(200, "{}", keyStatus)
            val t = sealedTo(s, SealPolicy(requireSealed = true))
            refused("envelope_required") { t.post(EVENTS, emptyMap(), "{}") }
            refused("envelope_required") { t.post(EVENTS, emptyMap(), "{}") }
            assertEquals(listOf("GET /v1/envelope/key", "GET /v1/envelope/key"), s.log)
        }
    }

    @Test fun onlyAPinnedKeyIsUsedAndAPinAloneForbidsPlain() {
        val s = Unsealed(500, "{}")
        refused("envelope_key_not_pinned") { sealedTo(s, SealPolicy(pinnedServerKeys = listOf(other))).post(EVENTS, emptyMap(), "{}") }
        assertEquals(listOf("GET /v1/envelope/key"), s.log)
        refused("envelope_required") { sealedTo(Unsealed(200, "{}", 404), SealPolicy(pinnedServerKeys = listOf(served))).post(EVENTS, emptyMap(), "{}") }
        assertEquals(500, sealedTo(Unsealed(500, "{}"), SealPolicy(pinnedServerKeys = listOf(other, served))).post(EVENTS, emptyMap(), "{}"))
    }

    @Test fun aSdkToldToRequireSealingWrapsTheTransportItIsGiven() {
        val s = Unsealed(200, "{}", 404)
        val engage = FtEngage(EngageConfig("pk_test_abcdefghijklmnopqrstuvwx", API, encrypt = false, requireSealed = true), transport = s, executor = { it.run() })
        engage.track("open")
        runCatching { engage.flushNow(true) }
        assertEquals(true, s.log.contains("GET /v1/envelope/key"))
        assertFalse(s.log.any { it.startsWith("POST") })
    }

    @Test fun theSocketKeyObeysThePolicyEvenWhenCached() {
        fun serve(status: Int): Pair<ServerSocket, String> {
            val server = ServerSocket(0)
            thread(isDaemon = true) {
                while (!server.isClosed) {
                    val c = runCatching { server.accept() }.getOrNull() ?: break
                    c.use {
                        val lines = it.getInputStream().bufferedReader()
                        while (!lines.readLine().isNullOrEmpty()) Unit
                        val body = """{"kid":"k","publicKey":"$served"}"""
                        it.getOutputStream().write("HTTP/1.1 $status X\r\nContent-Length: ${body.length}\r\nConnection: close\r\n\r\n$body".toByteArray())
                    }
                }
            }
            return server to "ws://127.0.0.1:${server.localPort}/v1/graphql/ws"
        }
        val (none, noKey) = serve(404)
        assertNull(liveKey(noKey))
        refused("envelope_required") { liveKey(noKey, SealPolicy(requireSealed = true)) }
        val (one, withKey) = serve(200)
        assertNotNull(liveKey(withKey))
        assertNotNull(liveKey(withKey, SealPolicy(pinnedServerKeys = listOf(served))))
        refused("envelope_key_not_pinned") { liveKey(withKey, SealPolicy(pinnedServerKeys = listOf(other))) }
        none.close()
        one.close()
    }
}
