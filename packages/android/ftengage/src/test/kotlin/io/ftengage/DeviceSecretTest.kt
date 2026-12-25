package io.ftengage

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class DeviceSecretTest {
    @Test fun `one device keeps one secret and signs the live socket with it`() {
        val storage = MemoryStorage()
        assertEquals(null, storedDeviceSecret(storage))
        val kept = keptDeviceSecret(storage)
        assertEquals(64, kept.length)
        assertEquals(kept, keptDeviceSecret(storage))
        assertNotEquals(kept, keptDeviceSecret(MemoryStorage()))
        assertEquals(kept, JSONObject(LiveChatSocket.init("pk_x", "inst_1", kept)).getJSONObject("payload").getString("deviceSecret"))
    }
}
