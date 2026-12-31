import 'package:flutter/material.dart';

import 'chat_rows.dart';
import 'colors.dart';
import 'common.dart';
import 'format.dart';

class ChatRow extends StatelessWidget {
  const ChatRow({
    super.key,
    required this.colors,
    required this.row,
    required this.onTap,
    this.query = '',
    this.selected = false,
  });

  final MessengerColors colors;
  final ChatRowData row;
  final VoidCallback onTap;
  final String query;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final unread = row.unread > 0;
    final (text, from, to) = snippet(row.line, query);
    final line = TextStyle(
      fontSize: 13.5,
      color: unread ? c.ink : c.muted,
      fontWeight: unread ? FontWeight.w500 : FontWeight.w400,
    );
    return Material(
      color: selected ? c.soft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              Avatar(
                colors: c,
                name: row.agentName,
                url: row.avatarUrl,
                online: row.online,
                assistant: row.assistant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            row.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              color: c.ink,
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (row.at != null)
                          Text(
                            listTime(context, row.at!),
                            style: TextStyle(
                              fontSize: 12,
                              color: unread ? c.accentText : c.muted,
                              fontWeight: unread
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: text.substring(0, from)),
                                TextSpan(
                                  text: text.substring(from, to),
                                  style: TextStyle(
                                    backgroundColor: c.accent.withValues(
                                      alpha: 0.28,
                                    ),
                                  ),
                                ),
                                TextSpan(text: text.substring(to)),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: line,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (unread)
                          CountBadge(
                            count: row.unread,
                            color: c.accent,
                            on: c.onAccent,
                          )
                        else if (row.ended)
                          Tag(label: 'Ended', color: c.muted, fill: c.alt),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
