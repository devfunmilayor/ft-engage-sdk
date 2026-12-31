import 'package:flutter/material.dart';

import 'colors.dart';
import 'draft_files.dart';
import 'format.dart';

class ReplyPreview extends StatelessWidget {
  const ReplyPreview({
    super.key,
    required this.colors,
    required this.name,
    required this.line,
    required this.onClose,
  });

  final MessengerColors colors;
  final String name;
  final String line;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Container(
          margin: const EdgeInsets.fromLTRB(6, 6, 0, 0),
          padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
          decoration: BoxDecoration(
            color: colors.alt,
            border: Border(left: BorderSide(color: colors.accent, width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Replying to $name',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.accentText,
                ),
              ),
              Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: colors.muted),
              ),
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: 'Cancel reply',
        onPressed: onClose,
        icon: Icon(Icons.close_rounded, color: colors.muted),
      ),
    ],
  );
}

class FileTray extends StatelessWidget {
  const FileTray({
    super.key,
    required this.colors,
    required this.files,
    required this.onRemove,
  });

  final MessengerColors colors;
  final List<DraftFile> files;
  final ValueChanged<DraftFile> onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 62,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(top: 6),
      children: [
        for (final f in files)
          Container(
            width: 200,
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.only(left: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              children: [
                if (f.kind == 'image')
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.memory(
                      f.bytes,
                      width: 40,
                      height: 40,
                      cacheWidth: 120,
                      fit: BoxFit.cover,
                    ),
                  )
                else
                  Icon(Icons.description_rounded, color: colors.red, size: 36),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                      Text(
                        fileSize(f.bytes.length),
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove ${f.name}',
                  onPressed: () => onRemove(f),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: colors.muted,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
