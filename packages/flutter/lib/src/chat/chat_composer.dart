import 'package:file_picker/file_picker.dart';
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
  final _focus = FocusNode();
  AudioRecorder? _rec;
  StreamSubscription<Amplitude>? _amp;
  final _levels = <double>[];
  final _samples = <double>[];
  DateTime? _started;
  Timer? _tick;
  var _starting = false;

  bool get _recording => _started != null;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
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

  Future<void> _document() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: chatDocumentExtensions,
    );
    final f = picked.firstOrNull;
    if (f == null) return;
    final known = await f.length();
    final bytes = known != null && known > chatDocumentMaxBytes
        ? null
        : await f.readAsBytes();
    final mime = chatDocumentMime(f.name);
    if (mime == null || bytes == null || bytes.length > chatDocumentMaxBytes) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            mime == null
                ? 'That file type cannot be sent.'
                : 'That file is over 10 MB.',
          ),
        ),
      );
      return;
    }
    widget.chat.sendMedia(
      'file',
      bytes,
      mime,
      extra: ChatAttachment(
        key: '',
        mime: mime,
        size: bytes.length,
        name: f.name,
      ),
      replyTo: widget.replyTo?.id,
    );
    widget.onReplyDone();
  }

  Future<void> _startRecording() async {
    if (kIsWeb || _recording || _starting) return;
    _starting = true;
    try {
      final rec = _rec ??= AudioRecorder();
      if (!await rec.hasPermission() || !mounted) return;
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
      if (!mounted) {
        await rec.stop();
        return;
      }
      _amp?.cancel();
      _tick?.cancel();
      _levels.clear();
      _samples.clear();
      setState(() => _started = DateTime.now());
      _amp = rec.onAmplitudeChanged(const Duration(milliseconds: 80)).listen((
        a,
      ) {
        if (!mounted) return;
        final v = ((a.current + 50) / 50).clamp(0.0, 1.0);
        _samples.add(v);
        setState(() {
          _levels.add(v);
          if (_levels.length > 36) _levels.removeAt(0);
        });
      });
      _tick = Timer.periodic(const Duration(milliseconds: 250), (t) {
        final started = _started;
        if (!mounted || started == null) {
          t.cancel();
          return;
        }
        setState(() {});
        if (DateTime.now().difference(started).inMinutes >= 5) {
          _stopRecording(true);
        }
      });
    } on Object {
      _started = null;
    } finally {
      _starting = false;
    }
  }

  Future<void> _stopRecording(bool keep) async {
    _amp?.cancel();
    _tick?.cancel();
    final started = _started;
    if (mounted) {
      setState(() => _started = null);
    } else {
      _started = null;
    }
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
            AnimatedContainer(
              key: const Key('chat-composer'),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: _focus.hasFocus
                      ? c.accent.withValues(alpha: 0.75)
                      : c.line,
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _focus.hasFocus
                        ? c.accent.withValues(alpha: 0.16)
                        : const Color(0x0A000000),
                    blurRadius: _focus.hasFocus ? 16 : 6,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (_recording)
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 46,
                        height: 46,
                      ),
                      tooltip: 'Cancel',
                      onPressed: () => _stopRecording(false),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Color(0xFFE5484D),
                      ),
                    )
                  else
                    SizedBox(
                      width: 46,
                      height: 46,
                      child: PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        tooltip: 'Send a photo or document',
                        icon: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: c.accent.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.add_rounded,
                            size: 20,
                            color: c.accent,
                          ),
                        ),
                        onSelected: (v) => v == 'document'
                            ? _document()
                            : _photo(
                                v == 'camera'
                                    ? ImageSource.camera
                                    : ImageSource.gallery,
                              ),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'camera',
                            child: ListTile(
                              leading: Icon(Icons.photo_camera_outlined),
                              title: Text('Camera'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'gallery',
                            child: ListTile(
                              leading: Icon(Icons.photo_outlined),
                              title: Text('Photos'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'document',
                            child: ListTile(
                              leading: Icon(Icons.description_outlined),
                              title: Text('Document'),
                              subtitle: Text('PDF, Word, Excel, PowerPoint'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: _recording
                        ? Container(
                            height: 46,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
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
                            focusNode: _focus,
                            minLines: 1,
                            maxLines: 6,
                            maxLength: 4000,
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: (_) => widget.chat.typing(),
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.35,
                              color: c.ink,
                            ),
                            cursorColor: c.accent,
                            decoration: InputDecoration(
                              hintText: 'Write a message',
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: c.faint,
                              ),
                              counterText: '',
                              isDense: true,
                              constraints: const BoxConstraints(minHeight: 46),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 11,
                              ),
                            ),
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: AnimatedSwitcher(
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
                          fixedSize: const Size(36, 36),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                          color: c.onAccent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
