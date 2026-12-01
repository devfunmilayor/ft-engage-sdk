package io.ftengage

import org.json.JSONArray
import org.json.JSONObject

/** App integrity: what the device and the app look like, scored the same way on every platform. */
val RISK_WEIGHTS: Map<String, Int> = mapOf(
    "hooked" to 45, "tampered" to 40, "automation" to 40, "root" to 35, "jailbreak" to 35, "headless" to 30,
    "debugger" to 25, "emulator" to 20, "simulator" to 20, "untrusted_installer" to 10, "dev_build" to 5,
)

fun riskOf(checks: Collection<String>): Int = minOf(100, checks.toSet().sumOf { RISK_WEIGHTS[it] ?: 0 })

fun bandOf(risk: Int): String = when {
    risk < 30 -> "low"
    risk < 60 -> "medium"
    else -> "high"
}

/** Gives a platform attestation (Play Integrity) bound to the server's one-time challenge, or null. Blocks. */
fun interface TokenProvider {
    fun token(nonce: String): JSONObject?
}

data class IntegrityResult(val risk: Int, val band: String, val checks: List<String>, val verified: Boolean)

internal fun integrityBody(installId: String, nonce: String, checks: List<String>, token: JSONObject?): JSONObject =
    JSONObject().put("installId", installId).put("platform", "android").put("nonce", nonce)
        .put("checks", JSONArray(checks)).put("risk", riskOf(checks)).put("sdkVersion", SDK_VERSION)
        .also { body -> token?.let { body.put("token", it) } }
