package io.ftengage

import org.robolectric.RuntimeEnvironment
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class AndroidIntegrityTest {
    @Test fun aCleanTestDeviceShowsOnlyWhatItIs() {
        val app = RuntimeEnvironment.getApplication()
        val checks = AndroidIntegrity.checks(app)
        assertFalse("no hooking libraries in a test run", "hooked" in checks)
        assertTrue("sideloaded test builds have no store installer", "untrusted_installer" in checks)
        assertTrue("a wrong certificate means the app was repackaged", "tampered" in AndroidIntegrity.checks(app, "00".repeat(32)))
    }
}
