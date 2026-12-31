import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'colors.dart';
import 'host.dart';
import 'share_sheet.dart';
import 'sheet.dart';

Widget _tile(
  MessengerColors c,
  IconData icon,
  String label,
  VoidCallback onTap,
) => Expanded(
  child: InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: c.soft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: c.accentText),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: c.ink),
          ),
        ],
      ),
    ),
  ),
);

Future<void> showAttach(
  BuildContext context,
  MessengerHost host, {
  required Future<void> Function(ImageSource) onPhoto,
  required Future<void> Function() onDocument,
}) {
  final c = host.colors;
  final conv = host.chatSnapshot.conversation;
  return messengerSheet<void>(
    context,
    c,
    title: 'Add to your message',
    children: (sheet) {
      void pick(Future<void> Function() then) {
        Navigator.pop(sheet);
        unawaited(then());
      }

      return [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _tile(
              c,
              Icons.photo_camera_outlined,
              'Camera',
              () => pick(() => onPhoto(ImageSource.camera)),
            ),
            _tile(
              c,
              Icons.image_outlined,
              'Photo',
              () => pick(() => onPhoto(ImageSource.gallery)),
            ),
            _tile(
              c,
              Icons.description_outlined,
              'Document',
              () => pick(onDocument),
            ),
            if (host.snapshot.features.screenShare &&
                !kIsWeb &&
                conv != null &&
                !conv.ended)
              _tile(
                c,
                Icons.screen_share_outlined,
                'Share screen',
                () => pick(() => offerShare(context, host)),
              ),
          ],
        ),
      ];
    },
  );
}
