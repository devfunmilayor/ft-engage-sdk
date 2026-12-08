package io.ftengage.flutter;

import android.app.Activity;
import android.os.Build;
import android.view.WindowManager;

import androidx.annotation.NonNull;

import java.util.function.Consumer;

import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Tells the chat about screenshots (Android 14+) and screen recordings (Android 15+) of the app while the chat is open,
 * and can keep the chat out of captures with FLAG_SECURE. Older Android gives no signal, so nothing is claimed there.
 */
final class ChatCapture implements MethodChannel.MethodCallHandler {
    private final MethodChannel channel;
    private Activity activity;
    private Object screenshot;
    private Consumer<Integer> recording;
    private boolean recordingOn;
    private boolean blocking;

    ChatCapture(MethodChannel channel) {
        this.channel = channel;
    }

    void attach(Activity a) {
        activity = a;
    }

    void detach() {
        stop();
        activity = null;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if ("start".equals(call.method)) {
            Boolean block = call.argument("block");
            start(block != null && block);
            result.success(null);
        } else if ("stop".equals(call.method)) {
            stop();
            result.success(null);
        } else {
            result.notImplemented();
        }
    }

    private void send(String event) {
        if (activity != null) activity.runOnUiThread(() -> channel.invokeMethod("captured", event));
    }

    private void start(boolean block) {
        final Activity a = activity;
        if (a == null) return;
        stop();
        if (block) {
            a.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
            blocking = true;
        }
        if (Build.VERSION.SDK_INT >= 34) {
            Activity.ScreenCaptureCallback cb = () -> send("screenshot");
            a.registerScreenCaptureCallback(a.getMainExecutor(), cb);
            screenshot = cb;
        }
        if (Build.VERSION.SDK_INT >= 35) {
            Consumer<Integer> cb = state -> {
                boolean on = state == WindowManager.SCREEN_RECORDING_STATE_VISIBLE;
                if (on != recordingOn) {
                    recordingOn = on;
                    send(on ? "recording_started" : "recording_stopped");
                }
            };
            int now = a.getWindowManager().addScreenRecordingCallback(a.getMainExecutor(), cb);
            recording = cb;
            if (now == WindowManager.SCREEN_RECORDING_STATE_VISIBLE) cb.accept(now);
        }
    }

    private void stop() {
        final Activity a = activity;
        if (a == null) return;
        if (Build.VERSION.SDK_INT >= 34 && screenshot != null) a.unregisterScreenCaptureCallback((Activity.ScreenCaptureCallback) screenshot);
        if (Build.VERSION.SDK_INT >= 35 && recording != null) a.getWindowManager().removeScreenRecordingCallback(recording);
        screenshot = null;
        recording = null;
        recordingOn = false;
        if (blocking) a.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
        blocking = false;
    }
}
