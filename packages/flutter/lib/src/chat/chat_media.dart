import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:just_audio/just_audio.dart';

import 'chat_bits.dart';
import 'chat_text.dart';

class ChatPicture extends StatefulWidget {
  const ChatPicture({
    super.key,
    required this.attachment,
    required this.chat,
    required this.dataSaver,
  });

  final ChatAttachment attachment;
  final FtEngageChat chat;
  final bool dataSaver;

  @override
  State<ChatPicture> createState() => _ChatPictureState();
}

class _ChatPictureState extends State<ChatPicture> {
  String? _url;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    if (!widget.dataSaver) _load();
  }

  Future<void> _load() async {
    _asked = true;
    final url = await widget.chat.mediaUrl(widget.attachment.key);
    if (mounted) setState(() => _url = url);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    final ratio = (a.w ?? 4) / (a.h ?? 3);
    final thumb = a.thumb;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260, maxHeight: 320),
        child: AspectRatio(
          aspectRatio: ratio.clamp(0.5, 2.2),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (thumb != null)
                Image.memory(
                  base64Decode(thumb),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                )
              else
                const ColoredBox(color: Color(0x14000000)),
              if (_url != null)
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    PageRouteBuilder<void>(
                      opaque: false,
                      barrierColor: Colors.black87,
                      pageBuilder: (_, _, _) => GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: InteractiveViewer(
                          maxScale: 5,
                          child: Center(
                            child: Hero(
                              tag: a.key,
                              child: Image.network(_url!),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: Hero(
                    tag: a.key,
                    child: Image.network(
                      _url!,
                      fit: BoxFit.cover,
                      frameBuilder: (_, child, frame, sync) => AnimatedOpacity(
                        opacity: frame == null && !sync ? 0 : 1,
                        duration: const Duration(milliseconds: 220),
                        child: child,
                      ),
                    ),
                  ),
                ),
              if (a.key.isEmpty)
                const Center(
                  child: SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                ),
              if (a.key.isNotEmpty && _url == null && !_asked)
                Center(
                  child: IconButton.filledTonal(
                    tooltip: 'Download photo',
                    onPressed: _load,
                    icon: const Icon(Icons.download_rounded),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class VoicePlayer extends StatefulWidget {
  const VoicePlayer({
    super.key,
    required this.message,
    required this.chat,
    required this.colors,
  });

  final ChatMessage message;
  final FtEngageChat chat;
  final ChatColors colors;

  @override
  State<VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<VoicePlayer> {
  final _player = AudioPlayer();
  final _subs = <StreamSubscription<Object?>>[];
  double _at = 0;
  bool _playing = false;
  double _speed = 1;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _subs
      ..add(
        _player.playerStateStream.listen((s) {
          if (s.processingState == ProcessingState.completed) {
            _player.pause();
            _player.seek(Duration.zero);
          }
          setState(
            () => _playing =
                s.playing && s.processingState != ProcessingState.completed,
          );
        }),
      )
      ..add(
        _player.positionStream.listen((p) {
          final d = _player.duration?.inMilliseconds ?? 0;
          if (d > 0) setState(() => _at = p.inMilliseconds / d);
        }),
      );
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) return _player.pause();
    if (!_loaded) {
      final url = await widget.chat.mediaUrl(
        widget.message.attachment?.key ?? '',
      );
      if (url == null) return;
      await _player.setUrl(url);
      _loaded = true;
    }
    await _player.setSpeed(_speed);
    await _player.play();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final a = widget.message.attachment!;
    final bars = a.waveform.isNotEmpty ? a.waveform : List.filled(32, 20);
    return SizedBox(
      width: 240,
      child: Row(
        children: [
          IconButton.filled(
            tooltip: _playing ? 'Pause' : 'Play voice note',
            style: IconButton.styleFrom(backgroundColor: c.accent),
            onPressed: a.key.isEmpty ? null : _toggle,
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: Icon(
                _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: ValueKey(_playing),
                color: Colors.white,
              ),
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 30,
              child: Row(
                children: [
                  for (var i = 0; i < bars.length; i++)
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 0.8),
                        height: 4 + 24 * bars[i] / 100,
                        decoration: BoxDecoration(
                          color: i / bars.length <= _at ? c.accent : c.faint,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              setState(
                () => _speed = _speed == 1
                    ? 1.5
                    : _speed == 1.5
                    ? 2
                    : 1,
              );
              _player.setSpeed(_speed);
            },
            child: Text(
              _speed == 1.5 ? '1.5×' : '${_speed.toInt()}×',
              style: TextStyle(fontWeight: FontWeight.w700, color: c.muted),
            ),
          ),
          Text(
            durationOf(a.durationMs ?? 0),
            style: TextStyle(fontSize: 11.5, color: c.muted),
          ),
        ],
      ),
    );
  }
}
