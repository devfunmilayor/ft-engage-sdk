import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';

class VoiceDraft extends ChangeNotifier {
  AudioRecorder? _rec;
  AudioPlayer? _player;
  StreamSubscription<Amplitude>? _amp;
  Timer? _tick;
  DateTime? _started;
  String? _path;
  final levels = <double>[];
  final _samples = <double>[];
  int durationMs = 0;
  bool _starting = false;
  bool _gone = false;

  bool get recording => _started != null;
  bool get recorded => _started == null && _path != null;
  bool get active => recording || recorded;

  int get elapsedMs => recording
      ? DateTime.now().difference(_started!).inMilliseconds
      : durationMs;

  void _changed() {
    if (!_gone) notifyListeners();
  }

  Future<void> start() async {
    if (kIsWeb || active || _starting) return;
    _starting = true;
    try {
      final rec = _rec ??= AudioRecorder();
      if (!await rec.hasPermission() || _gone) return;
      final path =
          '${Directory.systemTemp.path}/ft_chat_'
          '${DateTime.now().millisecondsSinceEpoch}.m4a';
      await rec.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 24000,
          sampleRate: 22050,
          numChannels: 1,
        ),
        path: path,
      );
      levels.clear();
      _samples.clear();
      _started = DateTime.now();
      _amp = rec.onAmplitudeChanged(const Duration(milliseconds: 80)).listen((
        a,
      ) {
        final v = ((a.current + 50) / 50).clamp(0.0, 1.0);
        _samples.add(v);
        levels.add(v);
        if (levels.length > 36) levels.removeAt(0);
        _changed();
      });
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (elapsedMs >= 5 * 60 * 1000) unawaited(stop());
        _changed();
      });
      _changed();
    } on Object {
      _started = null;
    } finally {
      _starting = false;
    }
  }

  Future<void> stop() async {
    if (!recording) return;
    durationMs = elapsedMs;
    _started = null;
    await _amp?.cancel();
    _tick?.cancel();
    _path = await _rec?.stop();
    _changed();
  }

  Future<void> play() async {
    final path = _path;
    if (path == null) return;
    final player = _player ??= AudioPlayer();
    await player.setFilePath(path);
    await player.play();
  }

  Future<void> discard() async {
    if (recording) await stop();
    await _player?.stop();
    final path = _path;
    _path = null;
    durationMs = 0;
    _changed();
    if (path != null) {
      await File(path).delete().then((_) {}, onError: (Object _) {});
    }
  }

  Future<void> send(FtEngageChat chat, {String? replyTo}) async {
    await stop();
    final path = _path;
    if (path == null || durationMs < 700) return discard();
    final bytes = await File(path).readAsBytes();
    final step = _samples.isEmpty ? 1.0 : _samples.length / 48;
    chat.sendMedia(
      'voice',
      bytes,
      'audio/mp4',
      replyTo: replyTo,
      extra: ChatAttachment(
        key: '',
        mime: 'audio/mp4',
        durationMs: durationMs,
        waveform: [
          for (var i = 0; i < 48; i++)
            _samples.isEmpty
                ? 4
                : (_samples[(i * step).floor().clamp(0, _samples.length - 1)] *
                          100)
                      .round()
                      .clamp(4, 100),
        ],
      ),
    );
    await discard();
  }

  @override
  void dispose() {
    _gone = true;
    unawaited(discard());
    _amp?.cancel();
    _tick?.cancel();
    _rec?.dispose();
    _player?.dispose();
    super.dispose();
  }
}
