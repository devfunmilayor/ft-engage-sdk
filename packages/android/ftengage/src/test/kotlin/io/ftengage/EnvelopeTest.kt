package io.ftengage

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.math.BigInteger
import java.security.KeyFactory
import java.security.interfaces.ECPublicKey
import java.security.spec.ECPoint
import java.security.spec.ECPrivateKeySpec
import java.security.spec.ECPublicKeySpec

private class FakeServer(var keyStatus: Int = 200, var staleOnce: Boolean = false) : EngageTransport {
    val log = mutableListOf<String>()
    val inner = mutableListOf<JSONObject>()
    private val d = BigInteger(1, ByteArray(32) { 7 })
    private val kid = "testkey000000001"
    private val priv = KeyFactory.getInstance("EC").generatePrivate(ECPrivateKeySpec(d, curve))

    private fun publicBytes(): ByteArray = fromBase64(JSONObject(envelopeVectorJson).getString("serverPublicKey"))

    override fun post(url: String, headers: Map<String, String>, body: String): Int = exchange(url, headers, body).first

    override fun get(url: String, headers: Map<String, String>): Pair<Int, String> {
        log += "GET ${java.net.URL(url).path}"
        if (java.net.URL(url).path == "/v1/envelope/key") {
            if (keyStatus != 200) return keyStatus to "{}"
            return 200 to JSONObject().put("kid", kid).put("publicKey", toBase64(publicBytes())).put("now", System.currentTimeMillis() + 5000).toString()
        }
        inner += JSONObject().put("plain", true).put("path", java.net.URL(url).path)
        return 202 to "{\"ok\":true}"
    }

    override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> {
        val path = java.net.URL(url).path
        log += "POST $path"
        if (path != "/v1/x") {
            inner += JSONObject().put("plain", true).put("path", path)
            return 202 to "{\"ok\":true}"
        }
        if (staleOnce) {
            staleOnce = false
            return 400 to ""
        }
        val sealed = JSONObject(body)
        val epk = sealed.getString("epk")
        val e = fromBase64(epk)
        val peer = KeyFactory.getInstance("EC").generatePublic(ECPublicKeySpec(ECPoint(BigInteger(1, e.copyOfRange(1, 33)), BigInteger(1, e.copyOfRange(33, 65))), curve))
        val secret = javax.crypto.KeyAgreement.getInstance("ECDH").apply { init(priv); doPhase(peer, true) }.generateSecret()
        val clear = gcm(false, hkdf(secret, kid, "req"), fromBase64(sealed.getString("iv")), "ft-engage-envelope-v1|req|$kid|$epk", fromBase64(sealed.getString("ct")))
        val n = ((clear[0].toInt() and 255) shl 24) or ((clear[1].toInt() and 255) shl 16) or ((clear[2].toInt() and 255) shl 8) or (clear[3].toInt() and 255)
        val call = JSONObject(String(clear.copyOfRange(4, 4 + n)))
        inner += call
        val answer = "{\"s\":202,\"b\":{\"accepted\":1}}".toByteArray()
        val padded = ByteArray(256).also { it[3] = answer.size.toByte(); answer.copyInto(it, 4) }
        val iv = ByteArray(12) { 1 }
        val out = gcm(true, hkdf(secret, kid, "res"), iv, "ft-engage-envelope-v1|res|$kid|$epk|${call.getString("n")}", padded)
        return 200 to JSONObject().put("v", 1).put("iv", toBase64(iv)).put("ct", toBase64(out)).toString()
    }
}

class EnvelopeTest {
    private val v = JSONObject(envelopeVectorJson)
    private val key = EnvelopeKey(v.getString("kid"), fromBase64(v.getString("serverPublicKey")))

    @Test fun sealsExactlyTheBytesTheServerCodeMakesAndOpensItsReply() {
        val call = v.getJSONObject("call")
        val h = call.getJSONObject("h")
        val sealed = sealEnvelope(key, call.getString("m"), call.getString("p"), h.keys().asSequence().associateWith { h.getString(it) }, null, call.getLong("t"),
            ephemeral = fromBase64(v.getString("ephemeralPrivate")) to fromBase64(v.getString("ephemeralPublic")), iv = fromBase64(v.getString("iv")), nonce = v.getString("nonce"))
        assertEquals(v.getJSONObject("request").getString("ct"), JSONObject(sealed.envelope).getString("ct"))
        val reply = v.getJSONObject("reply")
        val answer = sealed.open(reply.getString("iv"), reply.getString("ct"))
        assertEquals(200, answer.getInt("s"))
        assertEquals("Ada", answer.getJSONObject("b").getString("name"))
    }

    @Test fun freshCallsDifferAndAreBucketed() {
        val a = sealEnvelope(key, "GET", "/v1/me", emptyMap(), null, 1)
        val b = sealEnvelope(key, "GET", "/v1/me", emptyMap(), null, 1)
        assertNotEquals(JSONObject(a.envelope).getString("epk"), JSONObject(b.envelope).getString("epk"))
        assertEquals(256 + 16, fromBase64(JSONObject(a.envelope).getString("ct")).size)
        val reply = v.getJSONObject("reply")
        try {
            a.open(reply.getString("iv"), reply.getString("ct"))
            fail("a reply for another call must not open")
        } catch (_: Exception) {
        }
        assertEquals(8192, envelopeBucket(5000))
    }

    @Test fun callsGoSealedThroughOneEndpointAndTheRealAnswerComesBack() {
        val s = FakeServer()
        val t = SealedTransport(s, "https://api.example")
        val status = t.post("https://api.example/v1/events?x=1", mapOf("authorization" to "Bearer pk_test_abc", "content-type" to "application/json"), "{\"events\":[]}")
        assertEquals(202, status)
        assertEquals(listOf("GET /v1/envelope/key", "POST /v1/x"), s.log)
        val call = s.inner[0]
        assertEquals("/v1/events?x=1", call.getString("p"))
        assertEquals("Bearer pk_test_abc", call.getJSONObject("h").getString("authorization"))
        t.get("https://api.example/v1/inbox", emptyMap())
        assertEquals(1, s.log.count { it == "GET /v1/envelope/key" })
    }

    @Test fun withoutAServerKeyItCarriesOnPlainAndAKeyThatCannotBeFetchedFailsTheCall() {
        val off = FakeServer(keyStatus = 404)
        assertEquals(202, SealedTransport(off, "https://api.example").post("https://api.example/v1/events", emptyMap(), "{}"))
        assertTrue(off.inner[0].getBoolean("plain"))
        val down = FakeServer(keyStatus = 503)
        try {
            SealedTransport(down, "https://api.example").post("https://api.example/v1/events", emptyMap(), "{}")
            fail("a key that cannot be fetched must fail the call")
        } catch (_: java.io.IOException) {
        }
        assertTrue(down.inner.isEmpty())
    }

    @Test fun aRefusedEnvelopeFetchesTheKeyAgainAndOtherHostsAreUntouched() {
        val s = FakeServer(staleOnce = true)
        val t = SealedTransport(s, "https://api.example")
        assertEquals(202, t.get("https://api.example/v1/me", emptyMap()).first)
        assertEquals(listOf("GET /v1/envelope/key", "POST /v1/x", "GET /v1/envelope/key", "POST /v1/x"), s.log)
        t.post("https://elsewhere.example/thing", emptyMap(), "{}")
        assertTrue(s.inner.last().getBoolean("plain"))
    }
}

class EnvelopeStreamTest {
    private val v = JSONObject(envelopeVectorJson)

    @Test fun sealsSocketFramesToExactlyTheBytesTheServerCodeMakesAndOpensItsFrames() {
        val key = EnvelopeKey(v.getString("kid"), fromBase64(v.getString("serverPublicKey")))
        val s = EnvelopeStream(key, fromBase64(v.getString("ephemeralPrivate")) to fromBase64(v.getString("ephemeralPublic")))
        val vec = v.getJSONObject("stream")
        assertEquals(vec.getJSONObject("hello").getString("epk"), JSONObject(s.hello).getString("epk"))
        val up = vec.getJSONArray("up")
        for (i in 0 until up.length()) assertEquals(up.getJSONObject(i).getString("frame"), s.seal(up.getJSONObject(i).getString("plain")))
        val down = vec.getJSONArray("down")
        for (i in 0 until down.length()) assertEquals(down.getJSONObject(i).getString("plain"), s.open(down.getJSONObject(i).getString("frame")))
    }
}
