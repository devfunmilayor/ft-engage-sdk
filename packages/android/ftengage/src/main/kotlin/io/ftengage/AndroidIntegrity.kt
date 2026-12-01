package io.ftengage

import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Debug
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket
import java.security.MessageDigest

/** Checks of this device and this app. Call off the main thread. */
object AndroidIntegrity {
    private val SU_PATHS = listOf(
        "/system/bin/su", "/system/xbin/su", "/sbin/su", "/system/su", "/su/bin/su", "/data/local/su", "/data/local/bin/su",
        "/data/local/xbin/su", "/system/app/Superuser.apk", "/data/adb/magisk", "/sbin/.magisk", "/system/bin/.ext/.su",
    )
    private val ROOT_APPS = listOf("com.topjohnwu.magisk", "eu.chainfire.supersu", "com.koushikdutta.superuser", "com.noshufou.android.su", "me.weishu.kernelsu")
    private val HOOK_LIBS = Regex("frida|gum-js-loop|gadget|xposed|lsposed|edxposed|substrate|libriru", RegexOption.IGNORE_CASE)
    private val TRUSTED_INSTALLERS = setOf(
        "com.android.vending", "com.google.android.feedback", "com.amazon.venezia", "com.huawei.appmarket",
        "com.sec.android.app.samsungapps", "com.xiaomi.market", "com.oppo.market", "com.heytap.market", "com.vivo.appstore", "com.transsion.phoenix",
    )

    /**
     * Everything this device and app show. Pass the SHA-256 of your release signing certificate (hex, from
     * `keytool -list -v` or Play Console) as [signatureSha256] to detect a repackaged app.
     */
    fun checks(context: Context, signatureSha256: String? = null): List<String> = buildList {
        if (rooted(context)) add("root")
        if (emulator()) add("emulator")
        if (Debug.isDebuggerConnected() || Debug.waitingForDebugger()) add("debugger")
        if (hooked()) add("hooked")
        if (signatureSha256 != null && !signedBy(context, signatureSha256)) add("tampered")
        if (!trustedInstaller(context)) add("untrusted_installer")
        if ((context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) add("dev_build")
    }

    fun rooted(context: Context): Boolean {
        if (Build.TAGS?.contains("test-keys") == true) return true
        if (SU_PATHS.any { runCatching { File(it).exists() }.getOrDefault(false) }) return true
        val pm = context.packageManager
        return ROOT_APPS.any { runCatching { pm.getPackageInfo(it, 0); true }.getOrDefault(false) }
    }

    fun emulator(): Boolean {
        val f = Build.FINGERPRINT.orEmpty()
        val model = Build.MODEL.orEmpty()
        val hardware = Build.HARDWARE.orEmpty()
        val product = Build.PRODUCT.orEmpty()
        return f.startsWith("generic") || f.startsWith("unknown") || f.contains("emulator") ||
            model.contains("google_sdk") || model.contains("Emulator") || model.contains("Android SDK built for") ||
            hardware == "goldfish" || hardware == "ranchu" || hardware.contains("vbox") ||
            product.startsWith("sdk") || product.contains("emulator") || product.contains("simulator") ||
            Build.MANUFACTURER.orEmpty().contains("Genymotion") || (Build.BRAND.orEmpty().startsWith("generic") && Build.DEVICE.orEmpty().startsWith("generic"))
    }

    fun hooked(): Boolean {
        val maps = runCatching { File("/proc/self/maps").readText() }.getOrDefault("")
        if (HOOK_LIBS.containsMatchIn(maps)) return true
        if (runCatching { Class.forName("de.robv.android.xposed.XposedBridge"); true }.getOrDefault(false)) return true
        return runCatching { Socket().use { it.connect(InetSocketAddress("127.0.0.1", 27042), 150); true } }.getOrDefault(false)
    }

    @Suppress("DEPRECATION")
    fun signedBy(context: Context, sha256: String): Boolean = runCatching {
        val pm = context.packageManager
        val signatures = if (Build.VERSION.SDK_INT >= 28) {
            pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo?.apkContentsSigners
        } else {
            pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNATURES).signatures
        }
        val want = sha256.replace(":", "").lowercase()
        signatures.orEmpty().any { s -> MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) } == want }
    }.getOrDefault(false)

    @Suppress("DEPRECATION")
    fun trustedInstaller(context: Context): Boolean = runCatching {
        val pm = context.packageManager
        val installer = if (Build.VERSION.SDK_INT >= 30) pm.getInstallSourceInfo(context.packageName).installingPackageName else pm.getInstallerPackageName(context.packageName)
        installer != null && installer in TRUSTED_INSTALLERS
    }.getOrDefault(false)
}

/**
 * Play Integrity, for apps that add `com.google.android.play:integrity` and link a Google Cloud project in Play
 * Console. Returns null without that library, so integrity reports carry only the device checks.
 */
object PlayIntegrity {
    fun provider(context: Context, cloudProjectNumber: Long): TokenProvider? {
        val present = runCatching { Class.forName("com.google.android.play.core.integrity.IntegrityManagerFactory") }.isSuccess
        return if (present) PlayIntegrityTokens(context.applicationContext, cloudProjectNumber) else null
    }
}

internal class PlayIntegrityTokens(private val context: Context, private val cloudProjectNumber: Long) : TokenProvider {
    override fun token(nonce: String): org.json.JSONObject? {
        val manager = com.google.android.play.core.integrity.IntegrityManagerFactory.create(context)
        val request = com.google.android.play.core.integrity.IntegrityTokenRequest.builder().setNonce(nonce).setCloudProjectNumber(cloudProjectNumber).build()
        val response = com.google.android.gms.tasks.Tasks.await(manager.requestIntegrityToken(request), 20, java.util.concurrent.TimeUnit.SECONDS)
        return org.json.JSONObject().put("kind", "play_integrity").put("value", response.token())
    }
}
