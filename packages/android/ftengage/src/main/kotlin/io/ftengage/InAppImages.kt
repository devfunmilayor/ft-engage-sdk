package io.ftengage

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import java.io.File
import java.net.URL
import java.security.MessageDigest

/**
 * Pictures for in-app messages: a memory cache for this run and a small disk cache so a message looks the same
 * offline. A picture that cannot be loaded is simply skipped; the message still shows.
 */
internal object InAppImages {
    private const val MAX_DISK = 20L * 1024 * 1024
    private const val MAX_PIXELS = 1600
    private val memory = object : LruCache<String, Bitmap>((Runtime.getRuntime().maxMemory() / 8 / 1024).toInt().coerceAtLeast(2048)) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount / 1024
    }

    private fun key(url: String) = MessageDigest.getInstance("SHA-1").digest(url.toByteArray()).joinToString("") { "%02x".format(it) }

    private fun decode(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        while (bounds.outWidth / sample > MAX_PIXELS || bounds.outHeight / sample > MAX_PIXELS) sample *= 2
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
    }

    private fun trim(dir: File) {
        val files = dir.listFiles()?.sortedBy { it.lastModified() } ?: return
        var total = files.sumOf { it.length() }
        for (f in files) {
            if (total <= MAX_DISK) break
            total -= f.length()
            f.delete()
        }
    }

    /** The picture, from memory, disk or the network. Blocks; call off the main thread. Null when it cannot be had. */
    fun load(context: Context, url: String): Bitmap? {
        val k = key(url)
        memory.get(k)?.let { return it }
        val dir = File(context.cacheDir, "ftengage_inapp").apply { mkdirs() }
        val file = File(dir, k)
        val bytes = runCatching { if (file.exists()) file.readBytes() else null }.getOrNull()
            ?: runCatching {
                val conn = URL(url).openConnection().apply { connectTimeout = 8000; readTimeout = 8000 }
                conn.getInputStream().use { it.readBytes() }.also { if (it.size <= 8 * 1024 * 1024) { file.writeBytes(it); trim(dir) } }
            }.getOrNull()
            ?: return null
        val bitmap = runCatching { decode(bytes) }.getOrNull()
        if (bitmap == null) file.delete() else memory.put(k, bitmap)
        return bitmap
    }

    internal fun clearMemory() = memory.evictAll()

    /** Puts a picture in the memory cache, so tests (and previews) need no network. */
    internal fun seed(url: String, bitmap: Bitmap) { memory.put(key(url), bitmap) }
}
