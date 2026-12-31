import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:image_picker/image_picker.dart';

class DraftFile {
  DraftFile({
    required this.kind,
    required this.name,
    required this.mime,
    required this.bytes,
    this.w,
    this.h,
    this.thumb,
  });

  final String kind;
  final String name;
  final String mime;
  final Uint8List bytes;
  final int? w;
  final int? h;
  final String? thumb;

  ChatAttachment get extra => ChatAttachment(
    key: '',
    mime: mime,
    size: bytes.length,
    w: w,
    h: h,
    thumb: thumb,
    name: kind == 'file' ? name : null,
  );
}

Future<DraftFile?> pickPhoto(ImageSource source) async {
  final f = await ImagePicker().pickImage(
    source: source,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 78,
  );
  if (f == null) return null;
  final bytes = await f.readAsBytes();
  final full = await (await ui.instantiateImageCodec(bytes)).getNextFrame();
  final tiny = await (await ui.instantiateImageCodec(
    bytes,
    targetWidth: 24,
  )).getNextFrame();
  final png = await tiny.image.toByteData(format: ui.ImageByteFormat.png);
  final thumb = png == null ? null : base64Encode(png.buffer.asUint8List());
  return DraftFile(
    kind: 'image',
    name: f.name,
    mime: (f.mimeType ?? '').contains('png') ? 'image/png' : 'image/jpeg',
    bytes: bytes,
    w: full.image.width,
    h: full.image.height,
    thumb: thumb != null && thumb.length < 2200 ? thumb : null,
  );
}

Future<(DraftFile?, String?)> pickDocument() async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: chatDocumentExtensions,
  );
  final f = picked.firstOrNull;
  if (f == null) return (null, null);
  final mime = chatDocumentMime(f.name);
  if (mime == null) return (null, 'That file type cannot be sent.');
  final known = await f.length();
  if (known != null && known > chatDocumentMaxBytes) {
    return (null, 'That file is over 10 MB.');
  }
  final bytes = await f.readAsBytes();
  if (bytes.length > chatDocumentMaxBytes) {
    return (null, 'That file is over 10 MB.');
  }
  return (
    DraftFile(kind: 'file', name: f.name, mime: mime, bytes: bytes),
    null,
  );
}
