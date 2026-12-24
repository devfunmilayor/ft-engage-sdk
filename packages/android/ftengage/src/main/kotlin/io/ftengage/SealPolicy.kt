package io.ftengage

/** How strict sealed calls are. Both settings are off by default. */
data class SealPolicy(
    /** Never send plain: a server without a key fails the call. */
    val requireSealed: Boolean = false,
    /** The server public keys (base64, as `GET /v1/envelope/key` gives them) the app accepts. Setting any also requires sealing. */
    val pinnedServerKeys: List<String> = emptyList(),
) {
    val required: Boolean get() = requireSealed || pinnedServerKeys.isNotEmpty()

    internal fun checkKey(publicKey: ByteArray) {
        if (pinnedServerKeys.isEmpty()) return
        if (pinnedServerKeys.none { fromBase64(it).contentEquals(publicKey) }) throw java.io.IOException("envelope_key_not_pinned")
    }
}
