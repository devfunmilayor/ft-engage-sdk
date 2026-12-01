package io.ftengage

/**
 * Gemini Nano through ML Kit's Prompt API, on Android devices that have it. Add
 * `com.google.mlkit:genai-prompt` to your app to use it; without that library, or on a device without the model,
 * `available()` returns null and `explain` uses the prepared help.
 */
object GeminiNano {
    fun available(): OnDeviceModel? {
        val present = runCatching { Class.forName("com.google.mlkit.genai.prompt.Generation") }.isSuccess
        return if (present) runCatching { GeminiNanoModel.ifReady() }.getOrNull() else null
    }
}

internal object GeminiNanoModel {
    fun ifReady(): OnDeviceModel? {
        val client = com.google.mlkit.genai.prompt.Generation.getClient()
        val status = kotlinx.coroutines.runBlocking { client.checkStatus() }
        if (status != com.google.mlkit.genai.common.FeatureStatus.AVAILABLE) return null
        return OnDeviceModel { instructions, prompt ->
            kotlinx.coroutines.runBlocking {
                client.generateContent("$instructions\n\n$prompt").candidates.firstOrNull()?.text
            }
        }
    }
}
