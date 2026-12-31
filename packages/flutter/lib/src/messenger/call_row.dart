import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'call_words.dart';
import 'common.dart';
import 'format.dart';
import 'host.dart';

class CallRowTile extends StatelessWidget {
  const CallRowTile({
    super.key,
    required this.host,
    required this.call,
    this.selected = false,
  });

  final MessengerHost host;
  final CallItem call;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final missed = callMissed(call);
    final tint = missed ? c.red : c.muted;
    return Material(
      color: selected ? c.soft : Colors.transparent,
      child: InkWell(
        onTap: () => host.select(CallDetailPage(call)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 10, host.canCall ? 6 : 14, 10),
          child: Row(
            children: [
              Avatar(colors: c, name: call.agentName, url: call.agentAvatarUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      callName(call),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: missed ? c.red : c.ink,
                      ),
                    ),
                    Row(
                      children: [
                        Icon(callArrow(call.direction), size: 16, color: tint),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            callLine(call),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, color: tint),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Text(
                listTime(context, call.startedAt),
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
              if (host.canCall)
                IconButton(
                  tooltip: 'Call back',
                  onPressed: () => host.callTeam(call.conversationId),
                  icon: Icon(Icons.call_outlined, color: c.accentText),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
