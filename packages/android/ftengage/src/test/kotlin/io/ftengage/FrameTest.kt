package io.ftengage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class FrameTest {
    private val direct = Executor { it.run() }
    private var wifi = false

    private fun make(t: FakeTransport, budget: Int = 2 * 1024 * 1024) =
        FtEngage(EngageConfig("pk_test_android", "https://api.example.com", frames = FrameConfig(minGapMs = 0, dailyBytes = budget, everythingOnMobileData = false)), MemoryStorage(), t, { System.currentTimeMillis() }, direct, { wifi })

    private fun shot(hash: String, bytes: Int = 300) = CapturedFrame(ByteArray(bytes) { 7 }, "image/jpeg", 360, 780, hash)

    @Test fun hashesAndIds() {
        assertEquals("00000000ffffffff", averageHash(IntArray(64) { if (it < 32) 10 else 200 }))
        assertEquals(1, hashDistance("00000000ffffffff", "00000000fffffffe"))
        assertTrue(Regex("^f[0-9a-f]{16}$").matches(newFrameId()))
        assertTrue(Regex("^s[0-9a-f]{8}$").matches(newReplaySid()))
    }

    @Test fun errorFramesGoAtOnceWithTheCleanFrameBeforeThem() {
        val t = FakeTransport()
        val e = make(t)
        e.screen("SignInActivity")
        e.frameTaken(shot("00000000ffffffff"), FrameReason.SCREEN)
        assertTrue("waits for Wi-Fi", t.sent.none { it.first == "/v1/replay/frames" })
        e.frameTaken(shot("ffffffff00000000"), FrameReason.ERROR, "Incorrect email or password")
        assertEquals(2, t.sent.count { it.first == "/v1/replay/frames" })
        val chunk = t.sent.first { it.first == "/v1/replay" }.third
        val events = chunk.getJSONArray("events")
        assertEquals(listOf("screen", "frame", "frame"), (0 until events.length()).map { events.getJSONObject(it).getString("k") })
        assertEquals("error", events.getJSONObject(2).getString("why"))
        assertEquals("Incorrect email or password", events.getJSONObject(2).getString("err"))
        assertEquals("android", chunk.getString("platform"))
        assertTrue(Regex("^s[0-9a-f]{8}$").matches(chunk.getString("sid")))
        val frame = t.sent.first { it.first == "/v1/replay/frames" }.third
        assertEquals("image/jpeg", frame.getString("mime"))
        assertEquals(400, frame.getString("data").length)
    }

    @Test fun onWifiFramesFlowDuplicatesAreSkippedAndTheBudgetHolds() {
        wifi = true
        val t = FakeTransport()
        val e = make(t, budget = 500)
        e.screen("Home")
        e.frameTaken(shot("00000000ffffffff"), FrameReason.SCREEN)
        e.frameTaken(shot("00000000fffffffe"), FrameReason.CHANGE)
        e.frameTaken(shot("ffff0000ffff0000"), FrameReason.CHANGE)
        assertEquals(1, t.sent.count { it.first == "/v1/replay/frames" })
    }

    @Test fun replayTurnedOffStopsEverythingAndNoConfigMeansNoFrames() {
        wifi = true
        val t = object : FakeTransport() {
            override fun post(url: String, headers: Map<String, String>, body: String): Int {
                super.post(url, headers, body)
                return if (url.contains("/v1/replay")) 403 else 200
            }
        }
        val e = make(t)
        e.screen("Home")
        e.frameTaken(shot("00000000ffffffff"), FrameReason.ERROR)
        assertFalse(e.recordingFrames)
        val before = t.sent.size
        e.frameTaken(shot("ffffffff00000000"), FrameReason.ERROR)
        assertEquals(before, t.sent.size)
        val plain = FakeTransport()
        val off = FtEngage(EngageConfig("pk_test_android", "https://api.example.com"), MemoryStorage(), plain, { 0L }, direct)
        off.screen("Home")
        off.frameTaken(shot("00000000ffffffff"), FrameReason.ERROR)
        assertTrue(plain.sent.none { it.first.startsWith("/v1/replay") })
    }

    @Test fun theThirdQuickTapInOnePlaceIsMarkedAsRageInReplayOnce() {
        val t = FakeTransport()
        val e = make(t)
        e.screen("Pay")
        e.pixelDensity = 3.0
        for ((x, y) in listOf(100 to 100, 100 to 600, 100 to 1100, 600 to 1800, 700 to 1800, 600 to 1900, 600 to 1800)) {
            e.touched(x, y)
            e.tap(x / 1080.0, y / 2400.0, vw = 1080, vh = 2400)
        }
        e.flushNow()
        val events = t.sent.filter { it.first == "/v1/replay" }.flatMap { sent -> sent.third.getJSONArray("events").let { a -> (0 until a.length()).map { a.getJSONObject(it) } } }
        assertEquals(listOf(false, false, false, false, false, true, false), events.filter { it.getString("k") == "tap" }.map { it.optBoolean("rage") })
    }
}
