import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'clock.dart';
import 'replay.dart';
import 'skeleton.dart';
import 'storage.dart';

/// What is painted over in a real-screen frame, before it leaves the device.
enum PrivacyLevel {
  /// Only what is sensitive: passwords, PINs, codes, card, account and
  /// identity numbers, email, phone and anything marked sensitive. The screen
  /// is otherwise shown as it was. The default.
  sensitive('sensitive'),

  /// Every text input, secure fields, anything marked sensitive, platform
  /// views and any visible text that holds personal data.
  inputs('inputs'),

  /// Everything above and all text.
  text('text'),

  /// Everything above and all images: only the structure of the screen.
  structure('structure');

  const PrivacyLevel(this.wire);

  final String wire;
}

/// Why a frame was taken.
enum FrameReason {
  screen('screen'),
  error('error'),
  beforeError('before_error'),
  change('change');

  const FrameReason(this.wire);

  final String wire;
}

/// The version of the masking rules. Sent with every frame for audit.
const maskingVersion = 3;

/// How real-screen frames are taken and sent.
class FrameConfig {
  const FrameConfig({
    this.level = PrivacyLevel.sensitive,
    this.width = 480,
    this.maxPerVisit = 120,
    this.minGap = const Duration(milliseconds: 500),
    this.dailyBytes = 30 * 1024 * 1024,
    this.everythingOnMobileData = true,
    this.maskBudget = const Duration(milliseconds: 150),
    this.retryEvery = const Duration(seconds: 30),
  });

  final PrivacyLevel level;

  /// Frames are scaled to this width before they are encoded.
  final int width;
  final int maxPerVisit;
  final Duration minGap;

  /// The most frame bytes one device sends in a day.
  final int dailyBytes;

  /// Error frames always go at once. Others wait for Wi-Fi unless this is on.
  final bool everythingOnMobileData;

  /// Masking that takes longer than this drops the frame.
  final Duration maskBudget;

  /// How often frames that could not be sent are tried again.
  final Duration retryEvery;
}

/// A 64-bit average hash of an 8x8 grey picture, as 16 hex characters.
String averageHash(List<int> grey) {
  if (grey.length != 64) throw ArgumentError('needs 64 grey values');
  final mean = grey.reduce((a, b) => a + b) / 64;
  var out = BigInt.zero;
  for (final v in grey) {
    out = (out << 1) | (v >= mean ? BigInt.one : BigInt.zero);
  }
  return out.toRadixString(16).padLeft(16, '0');
}

/// How many bits differ between two hashes.
int hashDistance(String a, String b) {
  var x = BigInt.parse(a, radix: 16) ^ BigInt.parse(b, radix: 16);
  var n = 0;
  while (x > BigInt.zero) {
    n += (x & BigInt.one).toInt();
    x >>= 1;
  }
  return n;
}

String newFrameId([Random? random]) {
  final r = random ?? Random.secure();
  return 'f${List.generate(8, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
}

/// A masked frame ready to send.
class CapturedFrame {
  const CapturedFrame({
    required this.bytes,
    required this.mime,
    required this.width,
    required this.height,
    required this.hash,
    this.masks = const [],
  });

  /// Where placeholders were drawn, for replay to animate over them.
  final List<MaskShape> masks;

  final List<int> bytes;
  final String mime;
  final int width;
  final int height;
  final String hash;
}

typedef FramePost = Future<int?> Function(Map<String, Object?> frame);

/// Sends frames within the data rules: error frames at once, the rest only
/// on Wi-Fi (unless the project allows mobile data), never more than the
/// daily budget, and nothing at all while replay is off.
class FrameUploader {
  FrameUploader({
    required KeyValueStore store,
    required Clock clock,
    required FramePost post,
    required Future<bool> Function() unmetered,
    this.config = const FrameConfig(),
    this.maxWaiting = 60,
  }) : _store = store,
       _clock = clock,
       _post = post,
       _unmetered = unmetered;

  static const budgetKey = 'ft_engage.frames.budget';

  final FrameConfig config;
  final int maxWaiting;
  final KeyValueStore _store;
  final Clock _clock;
  final FramePost _post;
  final Future<bool> Function() _unmetered;
  final List<Map<String, Object?>> _waiting = [];
  Timer? _retry;
  bool _disabled = false;

  int get waiting => _waiting.length;

  /// Queues a frame. Error frames are sent straight away.
  Future<void> add(Map<String, Object?> frame, {required bool urgent}) async {
    if (_disabled) return;
    if (urgent) {
      if (!await _send(frame)) {
        _waiting.add(frame);
        _later();
      }
      return;
    }
    _waiting.add(frame);
    while (_waiting.length > maxWaiting) {
      _waiting.removeAt(0);
    }
    await pump();
  }

  void _later() {
    if (_disabled || _waiting.isEmpty || _retry != null) return;
    _retry = Timer(config.retryEvery, () {
      _retry = null;
      pump();
    });
  }

  /// Sends what waits when the network allows it.
  Future<void> pump() async {
    if (_disabled || _waiting.isEmpty) return;
    if (!config.everythingOnMobileData && !await _unmetered()) return _later();
    while (_waiting.isNotEmpty) {
      if (!await _send(_waiting.first, keep: true)) return _later();
      _waiting.removeAt(0);
    }
  }

  /// Sends a frame that may be waiting for Wi-Fi straight away, such as the
  /// screen just before an error.
  Future<void> sendNow(Map<String, Object?> frame) async {
    if (_disabled) return;
    final waited = _waiting.remove(frame);
    if (!waited && frame['sent'] == true) return;
    await _send(frame);
  }

  void clear() {
    _retry?.cancel();
    _retry = null;
    _waiting.clear();
  }

  /// True when the frame is finished with: sent, or refused for good. False
  /// when it should wait and be tried again. A frame that is allowed to wait
  /// (`keep`) also waits when today's data budget is used up.
  Future<bool> _send(Map<String, Object?> frame, {bool keep = false}) async {
    final size = ((frame['data'] as String?)?.length ?? 0) * 3 ~/ 4;
    final day = _clock.now().toUtc().toIso8601String().substring(0, 10);
    final saved = await _store.read(budgetKey);
    var used = 0;
    if (saved != null && saved.startsWith('$day:')) {
      used = int.tryParse(saved.substring(11)) ?? 0;
    }
    if (used + size > config.dailyBytes) return !keep;
    final status = await _post({
      for (final e in frame.entries)
        if (e.key != 'sent' && e.key != 'tries') e.key: e.value,
    });
    if (status == 403) {
      _disabled = true;
      _waiting.clear();
      return false;
    }
    if (status == null || status >= 500 || status == 429) return false;
    if (status == 404 || status == 409) {
      final tries = ((frame['tries'] as int?) ?? 0) + 1;
      frame['tries'] = tries;
      return tries >= 5;
    }
    if (status >= 400) return true;
    await _store.write(budgetKey, '$day:${used + size}');
    frame['sent'] = true;
    return true;
  }
}

/// Builds the body of `POST /v1/replay/frames`.
Map<String, Object?> framePayload({
  required String installId,
  required String sid,
  required String id,
  required CapturedFrame frame,
}) => {
  'installId': installId,
  'sid': sid,
  'id': id,
  'mime': frame.mime,
  'data': base64Encode(frame.bytes),
  'w': frame.width,
  'h': frame.height,
  'mv': maskingVersion,
};

extension ReplayFrames on ReplayBuffer {
  /// Records that a frame was taken, so replay can place it in time.
  bool frame({
    required String id,
    required int width,
    required int height,
    required FrameReason why,
    required PrivacyLevel level,
    String? hash,
    String? error,
    String kind = 'image',
    List<MaskShape> masks = const [],
  }) => addEvent({
    'k': 'frame',
    'id': id,
    'w': width,
    'h': height,
    'why': why.wire,
    'mv': maskingVersion,
    'pl': level.wire,
    'ph': ?hash,
    if (error != null && error.isNotEmpty)
      'err': error.length > 120 ? error.substring(0, 120) : error,
    'kind': kind,
    if (masks.isNotEmpty)
      'masks': [for (final m in masks.take(100)) m.toJson()],
  });
}
