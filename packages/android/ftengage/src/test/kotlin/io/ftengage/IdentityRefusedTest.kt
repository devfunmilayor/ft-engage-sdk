package io.ftengage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class IdentityRefusedTest {
    private val direct = Executor { it.run() }

    @Test fun aRefusedIdentityProofDoesNotHoldBackEvents() {
        val server = object : FakeTransport() {
            override fun exchange(url: String, headers: Map<String, String>, body: String): Pair<Int, String> = when {
                url.endsWith("/v1/graphql") -> 404 to ""
                url.endsWith("/v1/identify") -> 401 to """{"error":"identity_expired"}"""
                else -> post(url, headers, body) to ""
            }
        }
        val e = FtEngage(EngageConfig("pk_test_android", "https://api.example.com/"), MemoryStorage(), server, { 1_796_000_000_000L }, direct)
        val refused = mutableListOf<String>()
        e.onIdentityRefused = { refused += it }
        e.identify("ada")
        e.track("transfer.sent")
        e.flushNow(force = true)
        assertEquals(listOf("identity_expired"), refused)
        assertTrue(server.events().isNotEmpty())
    }
}
