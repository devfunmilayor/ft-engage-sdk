package io.ftengage

import android.content.Context

/**
 * Reads the Google Play install referrer once, for apps that add `com.android.installreferrer:installreferrer`.
 * Without that library it does nothing, and attribution still works from links the app is opened with.
 */
internal object PlayInstallReferrer {
    val present: Boolean by lazy { runCatching { Class.forName("com.android.installreferrer.api.InstallReferrerClient") }.isSuccess }

    fun read(context: Context, deliver: (String) -> Unit) {
        if (!present) return
        runCatching {
            val client = com.android.installreferrer.api.InstallReferrerClient.newBuilder(context.applicationContext).build()
            client.startConnection(object : com.android.installreferrer.api.InstallReferrerStateListener {
                override fun onInstallReferrerSetupFinished(code: Int) {
                    if (code == com.android.installreferrer.api.InstallReferrerClient.InstallReferrerResponse.OK) {
                        runCatching { client.installReferrer.installReferrer }.getOrNull()?.takeIf { it.isNotBlank() }?.let(deliver)
                    }
                    runCatching { client.endConnection() }
                }

                override fun onInstallReferrerServiceDisconnected() {}
            })
        }
    }
}
