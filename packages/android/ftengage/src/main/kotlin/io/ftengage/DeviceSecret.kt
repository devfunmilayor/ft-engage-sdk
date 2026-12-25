package io.ftengage

import java.security.SecureRandom

internal const val DEVICE_SECRET_HEADER = "x-engage-device-secret"
private const val KEY = "device_secret"

/** The secret already kept on this device, or null. */
fun storedDeviceSecret(storage: EngageStorage): String? = storage.get(KEY)

/**
 * A secret only this device holds, made on first use and kept beside the install id. The public key and the install id
 * are both readable by others, so the server asks for this before it shows the device's chat.
 */
fun keptDeviceSecret(storage: EngageStorage): String = storedDeviceSecret(storage) ?: ByteArray(32)
    .also { SecureRandom().nextBytes(it) }
    .joinToString("") { "%02x".format(it) }
    .also { storage.set(KEY, it) }

internal fun forgetDeviceSecret(storage: EngageStorage) = storage.set(KEY, null)
