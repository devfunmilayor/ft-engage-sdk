package io.ftengage.flutter;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;

import androidx.annotation.NonNull;

import com.android.installreferrer.api.InstallReferrerClient;
import com.android.installreferrer.api.InstallReferrerStateListener;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Reads where the app was installed from: the Google Play install referrer, once, with no permission needed. */
public class FtEngageFlutterPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private MethodChannel channel;
    private Context context;
    private final Handler main = new Handler(Looper.getMainLooper());

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "ft_engage/install_source");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        channel = null;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if (!"read".equals(call.method)) {
            result.notImplemented();
            return;
        }
        final AtomicBoolean answered = new AtomicBoolean(false);
        final Runnable empty = () -> answer(result, answered, null);
        main.postDelayed(empty, 10_000);
        try {
            final InstallReferrerClient client = InstallReferrerClient.newBuilder(context).build();
            client.startConnection(new InstallReferrerStateListener() {
                @Override
                public void onInstallReferrerSetupFinished(int code) {
                    String referrer = null;
                    if (code == InstallReferrerClient.InstallReferrerResponse.OK) {
                        try {
                            referrer = client.getInstallReferrer().getInstallReferrer();
                        } catch (Exception ignored) {
                        }
                    }
                    try {
                        client.endConnection();
                    } catch (Exception ignored) {
                    }
                    main.removeCallbacks(empty);
                    answer(result, answered, referrer);
                }

                @Override
                public void onInstallReferrerServiceDisconnected() {
                }
            });
        } catch (Exception e) {
            main.removeCallbacks(empty);
            answer(result, answered, null);
        }
    }

    private void answer(MethodChannel.Result result, AtomicBoolean answered, String referrer) {
        if (!answered.compareAndSet(false, true)) return;
        final Map<String, String> found = new HashMap<>();
        if (referrer != null && !referrer.trim().isEmpty()) found.put("referrer", referrer);
        main.post(() -> result.success(found));
    }
}
