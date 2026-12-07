package io.ftengage.rn

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerStateListener
import java.util.concurrent.atomic.AtomicBoolean

/** Reads the Google Play install referrer, with no permission needed. Answers null after 10 seconds without Play. */
internal object PlayInstallReferrer {
    fun read(context: Context, deliver: (String?) -> Unit) {
        val answered = AtomicBoolean(false)
        val main = Handler(Looper.getMainLooper())
        val answer = { value: String? -> if (answered.compareAndSet(false, true)) deliver(value?.takeIf { it.isNotBlank() }) }
        val timeout = Runnable { answer(null) }
        main.postDelayed(timeout, 10_000)
        runCatching {
            val client = InstallReferrerClient.newBuilder(context.applicationContext).build()
            client.startConnection(object : InstallReferrerStateListener {
                override fun onInstallReferrerSetupFinished(code: Int) {
                    val referrer = if (code == InstallReferrerClient.InstallReferrerResponse.OK) {
                        runCatching { client.installReferrer.installReferrer }.getOrNull()
                    } else {
                        null
                    }
                    runCatching { client.endConnection() }
                    main.removeCallbacks(timeout)
                    answer(referrer)
                }

                override fun onInstallReferrerServiceDisconnected() {}
            })
        }.onFailure {
            main.removeCallbacks(timeout)
            answer(null)
        }
    }
}
