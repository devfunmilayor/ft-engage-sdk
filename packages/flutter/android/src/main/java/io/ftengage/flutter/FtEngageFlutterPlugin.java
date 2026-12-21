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
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Reads where the app was installed from: the Google Play install referrer, once, with no permission needed. */
public class FtEngageFlutterPlugin implements FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private MethodChannel channel;
    private MethodChannel captureChannel;
    private ChatCapture capture;
    private Context context;
    private final Handler main = new Handler(Looper.getMainLooper());

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "ft_engage/install_source");
        channel.setMethodCallHandler(this);
        captureChannel = new MethodChannel(binding.getBinaryMessenger(), "ft_engage/chat_capture");
        capture = new ChatCapture(captureChannel);
        captureChannel.setMethodCallHandler(capture);
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        if (capture != null) capture.attach(binding.getActivity());
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        if (capture != null) capture.detach();
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        onAttachedToActivity(binding);
    }

    @Override
    public void onDetachedFromActivity() {
        if (capture != null) capture.detach();
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        channel = null;
        if (captureChannel != null) captureChannel.setMethodCallHandler(null);
        captureChannel = null;
        capture = null;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if ("appId".equals(call.method)) {
            result.success(context.getPackageName());
            return;
        }
        if ("installDates".equals(call.method)) {
            try {
                final android.content.pm.PackageInfo info = context.getPackageManager().getPackageInfo(context.getPackageName(), 0);
                final java.util.Map<String, Long> dates = new java.util.HashMap<>();
                dates.put("installed", info.firstInstallTime);
                dates.put("updated", info.lastUpdateTime);
                result.success(dates);
            } catch (android.content.pm.PackageManager.NameNotFoundException e) {
                result.success(null);
            }
            return;
        }
        if ("timezone".equals(call.method)) {
            result.success(java.util.TimeZone.getDefault().getID());
            return;
        }
        if ("deviceModel".equals(call.method)) {
            final String maker = android.os.Build.MANUFACTURER == null ? "" : android.os.Build.MANUFACTURER;
            final String model = android.os.Build.MODEL == null ? "" : android.os.Build.MODEL;
            final String name = model.toLowerCase(java.util.Locale.ROOT).startsWith(maker.toLowerCase(java.util.Locale.ROOT))
                ? model
                : (maker.isEmpty() ? model : (Character.toUpperCase(maker.charAt(0)) + maker.substring(1) + " " + model));
            result.success(name.trim());
            return;
        }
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
