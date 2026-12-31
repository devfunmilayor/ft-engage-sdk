import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'blocks.dart';
import 'call_screen.dart';
import 'host.dart';
import 'live_call.dart';
import 'panes.dart';
import 'ribbon.dart';
import 'tab_bar.dart';
import 'views.dart';

class MessengerLayout extends StatelessWidget {
  const MessengerLayout({
    super.key,
    required this.host,
    required this.tab,
    required this.detail,
  });

  final MessengerHost host;
  final MessengerTab tab;
  final MessengerDetail? detail;

  Widget _list(BuildContext context) => listPane(host, tab, detail);

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final s = host.snapshot;
    final tabs = visibleTabs(s.features, help: host.options.help != null);
    final open = detail == null ? null : detailPane(host, detail!);
    final Widget body;
    if (host.wide) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tabs.length > 1)
            TabStrip(host: host, tabs: tabs, selected: tab, rail: true),
          Container(
            width: 304,
            decoration: BoxDecoration(
              border: Border(right: BorderSide(color: c.line)),
            ),
            child: _list(context),
          ),
          Expanded(
            child: ColoredBox(
              color: c.thread,
              child:
                  open ??
                  Stack(
                    children: [
                      Blank(
                        colors: c,
                        title: 'Nothing selected',
                        text: 'Pick something from the list.',
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: IconButton(
                          tooltip: 'Close support',
                          onPressed: host.close,
                          icon: Icon(Icons.close_rounded, color: c.ink),
                        ),
                      ),
                    ],
                  ),
            ),
          ),
        ],
      );
    } else {
      body =
          open ??
          Column(
            children: [
              Expanded(child: _list(context)),
              if (tabs.length > 1)
                TabStrip(host: host, tabs: tabs, selected: tab),
            ],
          );
    }
    final live = LiveCall.current.value;
    return ListenableBuilder(
      listenable: Listenable.merge([live?.minimized, live]),
      builder: (context, _) => Stack(
        children: [
          Positioned.fill(
            child: SafeArea(
              child: Column(
                children: [
                  if (live != null && live.minimized.value)
                    CallRibbon(live: live),
                  if (s.status == 'offline' &&
                      (host.wide || detail is! ChatDetail))
                    const OfflineBanner(),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
          if (live != null && !live.minimized.value)
            Positioned.fill(
              child: CallScreen(host: host, live: live),
            ),
        ],
      ),
    );
  }
}
