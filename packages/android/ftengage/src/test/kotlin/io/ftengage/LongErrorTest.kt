package io.ftengage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LongErrorTest {
    @Test fun aLongMessageTravelsInParts() {
        val props = errorProps(IllegalStateException("The key was used twice in the tree. ".repeat(20)), fatal = false, trail = null, source = "app")
        val parts = listOf("message", "message_2", "message_3").mapNotNull { props[it] as String? }
        assertEquals(3, parts.size)
        assertTrue(parts.all { it.length <= 256 })
    }
}
