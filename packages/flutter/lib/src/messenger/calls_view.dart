import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'blocks.dart';
import 'skeleton_rows.dart';
import 'call_row.dart';
import 'common.dart';
import 'host.dart';

class CallsView extends StatelessWidget {
  const CallsView({super.key, required this.host, this.selectedId});

  final MessengerHost host;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final s = host.snapshot;
    final calls = s.calls;
    return Column(
      children: [
        PageHeader(
          colors: c,
          title: 'Calls',
          actions: [
            if (!host.wide)
              IconButton(
                tooltip: 'Close support',
                onPressed: host.close,
                icon: Icon(Icons.close_rounded, color: c.ink),
              ),
          ],
        ),
        if (host.canCall)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: c.accent,
                  foregroundColor: c.onAccent,
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => host.callTeam(),
                icon: const Icon(Icons.call_outlined, size: 18),
                label: const Text('Call us'),
              ),
            ),
          ),
        Chips<CallFilter>(
          colors: c,
          values: [
            for (final f in CallFilter.values)
              if (f != CallFilter.dialled || s.features.customerCalls) f,
          ],
          selected: s.filter,
          label: (f) => switch (f) {
            CallFilter.all => 'All',
            CallFilter.missed => 'Missed',
            CallFilter.received => 'Received',
            CallFilter.dialled => 'Dialled',
          },
          onSelected: (f) => unawaited(host.data.loadCalls(filter: f)),
        ),
        Expanded(
          child: calls == null
              ? Skeleton(colors: c)
              : calls.isEmpty
              ? Blank(
                  colors: c,
                  title: 'No calls yet',
                  text: 'Calls you make or receive show up here.',
                )
              : NotificationListener<ScrollEndNotification>(
                  onNotification: (n) {
                    if (n.metrics.extentAfter < 200 && s.callsCursor != null) {
                      unawaited(host.data.loadCalls(more: true));
                    }
                    return false;
                  },
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: calls.length,
                    itemBuilder: (_, i) => CallRowTile(
                      key: ValueKey(calls[i].id),
                      host: host,
                      call: calls[i],
                      selected: calls[i].id == selectedId,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
