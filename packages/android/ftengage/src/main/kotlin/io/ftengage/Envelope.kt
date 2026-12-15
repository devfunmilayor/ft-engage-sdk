package io.ftengage

import org.json.JSONObject
import java.math.BigInteger
import java.security.AlgorithmParameters
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.SecureRandom
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECParameterSpec
import java.security.spec.ECPoint
import java.security.spec.ECPrivateKeySpec
import java.security.spec.ECPublicKeySpec
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

internal class EnvelopeKey(val kid: String, val publicKey: ByteArray)

internal class SealedCall(val envelope: String, val open: (iv: String, ct: String) -> JSONObject)

private const val LABEL = "ft-engage-envelope-v1"
private const val ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

internal fun toBase64(bytes: ByteArray): String {
    val out = StringBuilder()
    var i = 0
    while (i < bytes.size) {
        val n = ((bytes[i].toInt() and 255) shl 16) or ((if (i + 1 < bytes.size) bytes[i + 1].toInt() and 255 else 0) shl 8) or (if (i + 2 < bytes.size) bytes[i + 2].toInt() and 255 else 0)
        out.append(ALPHABET[(n shr 18) and 63]).append(ALPHABET[(n shr 12) and 63])
        out.append(if (i + 1 < bytes.size) ALPHABET[(n shr 6) and 63] else '=')
        out.append(if (i + 2 < bytes.size) ALPHABET[n and 63] else '=')
        i += 3
    }
    return out.toString()
}

internal fun fromBase64(value: String): ByteArray {
    val clean = value.trimEnd('=')
    val out = ByteArray(clean.length * 3 / 4)
    var bits = 0
    var acc = 0
    var at = 0
    for (ch in clean) {
        acc = (acc shl 6) or ALPHABET.indexOf(ch)
        bits += 6
        if (bits >= 8) {
            bits -= 8
            out[at++] = ((acc shr bits) and 255).toByte()
        }
    }
    return out
}

internal fun envelopeBucket(length: Int): Int {
    var size = 256
    while (size < length) size *= 2
    return size
}

private fun pad(data: ByteArray): ByteArray {
    val out = ByteArray(envelopeBucket(data.size + 4))
    out[0] = (data.size ushr 24).toByte()
    out[1] = (data.size ushr 16).toByte()
    out[2] = (data.size ushr 8).toByte()
    out[3] = data.size.toByte()
    data.copyInto(out, 4)
    return out
}

private fun unpad(data: ByteArray): ByteArray {
    val n = ((data[0].toInt() and 255) shl 24) or ((data[1].toInt() and 255) shl 16) or ((data[2].toInt() and 255) shl 8) or (data[3].toInt() and 255)
    return data.copyOfRange(4, 4 + n)
}

internal val curve: ECParameterSpec by lazy {
    AlgorithmParameters.getInstance("EC").apply { init(ECGenParameterSpec("secp256r1")) }.getParameterSpec(ECParameterSpec::class.java)
}

internal fun fixed32(v: BigInteger): ByteArray {
    val raw = v.toByteArray()
    val out = ByteArray(32)
    val take = minOf(raw.size, 32)
    raw.copyInto(out, 32 - take, raw.size - take, raw.size)
    return out
}

private fun hmac(key: ByteArray, data: ByteArray): ByteArray = Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(key, "HmacSHA256")) }.doFinal(data)

internal fun hkdf(secret: ByteArray, kid: String, direction: String): ByteArray {
    val prk = hmac(LABEL.toByteArray(), secret)
    return hmac(prk, "$kid|$direction".toByteArray() + byteArrayOf(1))
}

internal fun gcm(encrypt: Boolean, key: ByteArray, iv: ByteArray, aad: String, input: ByteArray): ByteArray =
    Cipher.getInstance("AES/GCM/NoPadding").apply {
        init(if (encrypt) Cipher.ENCRYPT_MODE else Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, iv))
        updateAAD(aad.toByteArray())
    }.doFinal(input)

internal fun jsonText(value: String): String {
    val out = StringBuilder("\"")
    for (c in value) {
        when {
            c == '"' -> out.append("\\\"")
            c == '\\' -> out.append("\\\\")
            c == '\n' -> out.append("\\n")
            c == '\r' -> out.append("\\r")
            c == '\t' -> out.append("\\t")
            c == '\b' -> out.append("\\b")
            c == '\u000C' -> out.append("\\f")
            c < ' ' -> out.append("\\u%04x".format(c.code))
            else -> out.append(c)
        }
    }
    return out.append('"').toString()
}

/** Seals one call for the server with a fresh key; the reply opens only with the same call's key. */
internal fun sealEnvelope(
    key: EnvelopeKey,
    method: String,
    path: String,
    headers: Map<String, String>,
    body: String?,
    nowMs: Long,
    ephemeral: Pair<ByteArray, ByteArray>? = null,
    iv: ByteArray? = null,
    nonce: String? = null,
): SealedCall {
    val random = SecureRandom()
    val generated = if (ephemeral == null) KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }.generateKeyPair() else null
    val priv = generated?.private ?: KeyFactory.getInstance("EC").generatePrivate(ECPrivateKeySpec(BigInteger(1, ephemeral!!.first), curve))
    val epkBytes = ephemeral?.second ?: generated!!.public.let { p -> (p as ECPublicKey).w.let { w -> byteArrayOf(4) + fixed32(w.affineX) + fixed32(w.affineY) } }
    val epk = toBase64(epkBytes)
    val server = KeyFactory.getInstance("EC").generatePublic(
        ECPublicKeySpec(ECPoint(BigInteger(1, key.publicKey.copyOfRange(1, 33)), BigInteger(1, key.publicKey.copyOfRange(33, 65))), curve),
    )
    val secret = KeyAgreement.getInstance("ECDH").apply { init(priv); doPhase(server, true) }.generateSecret()
    val n = nonce ?: toBase64(ByteArray(12).also { random.nextBytes(it) })
    val json = StringBuilder("{\"m\":${jsonText(method)},\"p\":${jsonText(path)}")
    if (headers.isNotEmpty()) json.append(",\"h\":{").append(headers.entries.sortedBy { it.key }.joinToString(",") { "${jsonText(it.key)}:${jsonText(it.value)}" }).append('}')
    if (!body.isNullOrEmpty()) json.append(",\"b\":").append(body)
    json.append(",\"t\":$nowMs,\"n\":${jsonText(n)}}")
    val nonceBytes = iv ?: ByteArray(12).also { random.nextBytes(it) }
    val sealed = gcm(true, hkdf(secret, key.kid, "req"), nonceBytes, "$LABEL|req|${key.kid}|$epk", pad(json.toString().toByteArray()))
    val envelope = "{\"v\":1,\"kid\":${jsonText(key.kid)},\"epk\":${jsonText(epk)},\"iv\":${jsonText(toBase64(nonceBytes))},\"ct\":${jsonText(toBase64(sealed))}}"
    return SealedCall(envelope) { replyIv, replyCt ->
        val clear = gcm(false, hkdf(secret, key.kid, "res"), fromBase64(replyIv), "$LABEL|res|${key.kid}|$epk|$n", fromBase64(replyCt))
        JSONObject(String(unpad(clear)))
    }
}

/** A sealed live socket: say hello with a fresh key, then seal each frame under a key for its direction. */
internal class EnvelopeStream(private val key: EnvelopeKey, ephemeral: Pair<ByteArray, ByteArray>? = null) {
    private val epk: String
    private val up: ByteArray
    private val down: ByteArray
    private var sent = 0L
    private var received = 0L

    init {
        val generated = if (ephemeral == null) KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }.generateKeyPair() else null
        val priv = generated?.private ?: KeyFactory.getInstance("EC").generatePrivate(ECPrivateKeySpec(BigInteger(1, ephemeral!!.first), curve))
        epk = toBase64(ephemeral?.second ?: (generated!!.public as ECPublicKey).w.let { byteArrayOf(4) + fixed32(it.affineX) + fixed32(it.affineY) })
        val server = KeyFactory.getInstance("EC").generatePublic(
            ECPublicKeySpec(ECPoint(BigInteger(1, key.publicKey.copyOfRange(1, 33)), BigInteger(1, key.publicKey.copyOfRange(33, 65))), curve),
        )
        val secret = KeyAgreement.getInstance("ECDH").apply { init(priv); doPhase(server, true) }.generateSecret()
        up = hkdf(secret, key.kid, "ws-up")
        down = hkdf(secret, key.kid, "ws-down")
    }

    val hello: String get() = "{\"t\":\"hello\",\"v\":1,\"kid\":${jsonText(key.kid)},\"epk\":${jsonText(epk)}}"

    private fun iv(n: Long) = ByteArray(12).also { for (i in 0 until 8) it[11 - i] = ((n shr (8 * i)) and 255).toByte() }

    @Synchronized fun seal(message: String): String {
        val n = sent++
        return toBase64(gcm(true, up, iv(n), "$LABEL|ws-up|${key.kid}|$epk|$n", pad(message.toByteArray())))
    }

    @Synchronized fun open(frame: String): String {
        val n = received++
        return String(unpad(gcm(false, down, iv(n), "$LABEL|ws-down|${key.kid}|$epk|$n", fromBase64(frame))))
    }
}
