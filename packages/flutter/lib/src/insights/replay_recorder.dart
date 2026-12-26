import 'dart:async';

import 'package:ft_engage_core/ft_engage_core.dart';

import 'layout_snapshot.dart';

typedef LayoutCapture = LayoutSnapshot? Function(int maxNodes);

typedef FrameTaker = Future<CapturedFrame?> Function();

class ReplayRecorder extends InsightsListener {
  ReplayRecorder({
    required this.buffer,
    LayoutCapture? capture,
    this.settle = const Duration(milliseconds: 350),
    this.afterTap = const Duration(milliseconds: 600),
    this.frames,
  }) : _capture =
           capture ??
           ((maxNodes) => captureLayout(
             maxNodes: maxNodes,
             captureText: buffer.config.captureFieldText,
             screenText: buffer.config.captureScreenText,
           ));

  final ReplayBuffer buffer;

  /// Sends masked real-screen frames, or null for wireframes only.
  final FrameUploader? frames;

  /// Takes a masked frame of the app. Set by `EngageInsights`.
  FrameTaker? takeFrame;

  bool _entering = false;
  final LayoutCapture _capture;
  int _framesThisVisit = 0;
  DateTime? _lastFrameAt;
  String? _lastHash;
  Map<String, Object?>? _lastClean;
  bool _framing = false;
  Timer? _frameTimer;
  final Duration settle;
  final Duration afterTap;
  Timer? _timer;
  double _offset = 0;
  double _content = 0;
  double _sentOffset = -1000;
  DateTime? _lastScroll;

  @override
  void sessionStarted(String sid) => buffer.session(sid);

  @override
  void screenChanged(String name) {
    _offset = 0;
    _content = 0;
    _frameTimer?.cancel();
    _frameTimer = null;
    _sentOffset = -1000;
    buffer.screen(name);
    schedule(settle);
    _framesThisVisit = 0;
    _lastHash = null;
    _lastClean = null;
    _scheduleFrame(FrameReason.screen);
  }

  @override
  void contentChanged() => _scheduleFrame(FrameReason.change);

  @override
  void errorShown(String message) {
    _frameTimer?.cancel();
    final before = _lastClean;
    if (before != null) unawaited(frames?.sendNow(before));
    unawaited(frame(FrameReason.error, error: message));
  }

  void _scheduleFrame(FrameReason why, [Duration? after]) {
    if (frames == null || (_frameTimer?.isActive ?? false)) return;
    _frameTimer = Timer(after ?? settle, () => unawaited(frame(why)));
  }

  @override
  void zoneStarted(SecureZone zone) {
    _entering = true;
    _frameTimer?.cancel();
    _frameTimer = null;
    _timer?.cancel();
    _zone(zone);
  }

  @override
  void zoneEnded(SecureZone zone) {
    _entering = false;
    _zone(zone);
    _scheduleFrame(FrameReason.change);
  }

  void _zone(SecureZone zone) {
    if (!buffer.config.recordTouches) return;
    buffer.zoneTap(zone.x, zone.y, zone.width, zone.height);
  }

  /// A drag that ended, shown in replay as the finger moving.
  void swiped(double x, double y, double toX, double toY, Duration took) {
    _scheduleFrame(FrameReason.change);
    if (!buffer.config.recordTouches) return;
    buffer.swipe(
      x.round(),
      y.round(),
      toX.round(),
      toY.round(),
      millis: took.inMilliseconds,
    );
  }

  /// Takes, masks and queues one frame. Error frames are sent at once.
  Future<void> frame(FrameReason why, {String? error}) async {
    final uploader = frames;
    final take = takeFrame;
    final config = buffer.config.frames;
    final sid = buffer.sid;
    if (uploader == null || take == null || config == null || sid == null) {
      return;
    }
    if (!buffer.recording || _entering) return;
    if (_framing) return _scheduleFrame(why);
    final urgent = why == FrameReason.error;
    final now = DateTime.now();
    final last = _lastFrameAt;
    if (!urgent) {
      if (_framesThisVisit >= config.maxPerVisit) return;
      final since = last == null ? null : now.difference(last);
      if (since != null && since < config.minGap) {
        return _scheduleFrame(why, config.minGap - since);
      }
    }
    _framing = true;
    try {
      final shot = await take();
      if (shot == null) return;
      final previous = _lastHash;
      if (!urgent &&
          previous != null &&
          hashDistance(previous, shot.hash) <= 2) {
        return;
      }
      final id = newFrameId();
      final placed = buffer.frame(
        id: id,
        width: shot.width,
        height: shot.height,
        why: _framesThisVisit == 0 && !urgent ? FrameReason.screen : why,
        level: config.level,
        hash: shot.hash,
        masks: shot.masks,
        error: urgent ? error : null,
      );
      if (!placed) return;
      _framesThisVisit += 1;
      _lastFrameAt = now;
      _lastHash = shot.hash;
      final payload = framePayload(
        installId: buffer.installId,
        sid: sid,
        id: id,
        frame: shot,
      );
      if (!urgent) _lastClean = payload;
      await uploader.add(payload, urgent: urgent);
    } finally {
      _framing = false;
    }
  }

  @override
  void tapped(TapRecord tap) {
    if (buffer.config.recordTouches) {
      buffer.tap(tap.x.round(), tap.y.round(), dead: tap.dead, rage: tap.rage);
    }
    schedule(afterTap);
    _scheduleFrame(FrameReason.change);
  }

  @override
  void scrolled(double offset, double contentHeight) {
    _offset = offset;
    _content = contentHeight;
    final now = DateTime.now();
    final last = _lastScroll;
    if ((last == null ||
            now.difference(last) >= buffer.config.scrollInterval) &&
        (offset - _sentOffset).abs() >= 20) {
      _lastScroll = now;
      _sentOffset = offset;
      buffer.scroll(offset.round(), contentHeight: contentHeight.round());
    }
    schedule(settle);
    _scheduleFrame(FrameReason.change);
  }

  void mark(String kind) => buffer.mark(kind);

  void schedule(Duration delay) {
    if (!buffer.recording) return;
    _timer?.cancel();
    _timer = Timer(delay, _take);
  }

  void _take() {
    if (_entering) return;
    if ((_offset - _sentOffset).abs() >= 1 && _content > 0) {
      _sentOffset = _offset;
      buffer.scroll(_offset.round(), contentHeight: _content.round());
    }
    if (!buffer.wantSnapshot()) return;
    final snapshot = _capture(buffer.config.maxNodes);
    if (snapshot == null) return;
    buffer.snapshot(
      width: snapshot.width,
      height: snapshot.height,
      scrollOffset: _offset.round(),
      nodes: snapshot.nodes,
    );
  }

  void dispose() {
    _timer?.cancel();
    _frameTimer?.cancel();
    buffer.dispose();
  }
}
