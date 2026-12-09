import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';

import 'chat_bits.dart';
import 'chat_text.dart';

class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.chat,
    required this.colors,
    required this.replyTo,
    required this.onReplyDone,
  });

  final FtEngageChat chat;
  final ChatColors colors;
  final ChatMessage? replyTo;
  final VoidCallback onReplyDone;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final _text = TextEditingController();
  AudioRecorder? _rec;
  StreamSubscription<Amplitude>? _amp;
  final _levels = <double>[];
  final _samples = <double>[];
  DateTime? _started;
  Timer? _tick;

  bool get _recording => _started != null;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _amp?.cancel();
    _tick?.cancel();
    _rec?.dispose();
    super.dispose();
  }

  void _send() {
    if (_text.text.trim().isEmpty) return;
    HapticFeedback.lightImpact();
    widget.chat.send(_text.text, replyTo: widget.replyTo?.id);
    _text.clear();
    widget.onReplyDone();
  }

  Future<void> _photo(ImageSource source) async {
    final f = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 78,
    );
    if (f == null) return;
    final bytes = await f.readAsBytes();
    final full = await (await ui.instantiateImageCodec(bytes)).getNextFrame();
    final tiny = await (await ui.instantiateImageCodec(
      bytes,
      targetWidth: 24,
    )).getNextFrame();
    final png = await tiny.image.toByteData(format: ui.ImageByteFormat.png);
    final thumb = png == null ? null : base64Encode(png.buffer.asUint8List());
    final type = (f.mimeType ?? '').contains('png')
        ? 'image/png'
        : 'image/jpeg';
    widget.chat.sendMedia(
      'image',
      bytes,
      type,
      extra: ChatAttachment(
        key: '',
        mime: type,
        w: full.image.width,
        h: full.image.height,
        thumb: thumb != null && thumb.length < 2200 ? thumb : null,
      ),
      caption: _text.text,
      replyTo: widget.replyTo?.id,
    );
    _text.clear();
    widget.onReplyDone();
  }

  Future<void> _startRecording() async {
    if (kIsWeb) return;
    final rec = _rec ??= AudioRecorder();
    if (!await rec.hasPermission()) return;
    HapticFeedback.mediumImpact();
    final path =
        '${Directory.systemTemp.path}/ft_chat_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await rec.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 24000,
        sampleRate: 22050,
        numChannels: 1,
      ),
      path: path,
    );
    _levels.clear();
    _samples.clear();
    setState(() => _started = DateTime.now());
    _amp = rec.onAmplitudeChanged(const Duration(milliseconds: 80)).listen((a) {
      final v = ((a.current + 50) / 50).clamp(0.0, 1.0);
      _samples.add(v);
      setState(() {
        _levels.add(v);
        if (_levels.length > 36) _levels.removeAt(0);
      });
    });
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      setState(() {});
      if (DateTime.now().difference(_started!).inMinutes >= 5) {
        _stopRecording(true);
      }
    });
  }

  Future<void> _stopRecording(bool keep) async {
    _amp?.cancel();
    _tick?.cancel();
    final started = _started;
    setState(() => _started = null);
    final path = await _rec?.stop();
    if (!keep || path == null || started == null) return;
    final ms = DateTime.now().difference(started).inMilliseconds;
    if (ms < 700) return;
    final bytes = await File(path).readAsBytes();
    final count = 48;
    final step = _samples.isEmpty ? 1.0 : _samples.length / count;
    final wave = [
      for (var i = 0; i < count; i++)
        _samples.isEmpty
            ? 4
            : (_samples[(i * step).floor().clamp(0, _samples.length - 1)] * 100)
                  .round()
                  .clamp(4, 100),
    ];
    widget.chat.sendMedia(
      'voice',
      bytes,
      'audio/mp4',
      extra: ChatAttachment(
        key: '',
        mime: 'audio/mp4',
        durationMs: ms,
        waveform: wave,
      ),
      replyTo: widget.replyTo?.id,
    );
    widget.onReplyDone();
    unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final reply = widget.replyTo;
    final hasText = _text.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: reply == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: QuoteBox(
                        message: reply,
                        colors: c,
                        onClose: widget.onReplyDone,
                      ),
                    ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (_recording)
                  IconButton(
                    tooltip: 'Cancel',
                    onPressed: () => _stopRecording(false),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFE5484D),
                    ),
                  )
                else
                  PopupMenuButton<ImageSource>(
                    tooltip: 'Send a photo',
                    icon: Icon(
                      Icons.add_circle_outline_rounded,
                      color: c.muted,
                    ),
                    onSelected: _photo,
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: ImageSource.camera,
                        child: ListTile(
                          leading: Icon(Icons.photo_camera_outlined),
                          title: Text('Camera'),
                        ),
                      ),
                      PopupMenuItem(
                        value: ImageSource.gallery,
                        child: ListTile(
                          leading: Icon(Icons.photo_outlined),
                          title: Text('Photos'),
                        ),
                      ),
                    ],
                  ),
                Expanded(
                  child: _recording
                      ? Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: c.card,
                            borderRadius: BorderRadius.circular(23),
                            border: Border.all(color: c.line),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.fiber_manual_record_rounded,
                                color: Color(0xFFE5484D),
                                size: 14,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                durationOf(
                                  DateTime.now()
                                      .difference(_started!)
                                      .inMilliseconds,
                                ),
                                style: TextStyle(
                                  color: c.ink,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    for (final v in _levels)
                                      Container(
                                        width: 3,
                                        height: 4 + 22 * v,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c.accent,
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      : TextField(
                          controller: _text,
                          minLines: 1,
                          maxLines: 6,
                          maxLength: 4000,
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (_) => widget.chat.typing(),
                          style: TextStyle(fontSize: 15.5, color: c.ink),
                          decoration: InputDecoration(
                            hintText: 'Message',
                            counterText: '',
                            filled: true,
                            fillColor: c.card,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(23),
                              borderSide: BorderSide(color: c.line),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(23),
                              borderSide: BorderSide(color: c.line),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(23),
                              borderSide: BorderSide(
                                color: c.accent,
                                width: 1.4,
                              ),
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 6),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (child, a) => ScaleTransition(
                    scale: CurvedAnimation(
                      parent: a,
                      curve: Curves.easeOutBack,
                    ),
                    child: RotationTransition(
                      turns: Tween(begin: -0.12, end: 0.0).animate(a),
                      child: child,
                    ),
                  ),
                  child: IconButton.filled(
                    key: ValueKey(hasText || _recording),
                    style: IconButton.styleFrom(
                      backgroundColor: c.accent,
                      fixedSize: const Size(46, 46),
                    ),
                    tooltip: hasText || _recording
                        ? 'Send'
                        : 'Record a voice note',
                    onPressed: _recording
                        ? () => _stopRecording(true)
                        : hasText
                        ? _send
                        : (kIsWeb ? null : _startRecording),
                    icon: Icon(
                      hasText || _recording
                          ? Icons.send_rounded
                          : Icons.mic_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
