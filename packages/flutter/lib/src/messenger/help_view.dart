import 'dart:async';

import 'package:flutter/material.dart';

import 'blocks.dart';
import 'skeleton_rows.dart';
import 'chat_search.dart';
import 'help_source.dart';
import 'host.dart';

class HelpView extends StatefulWidget {
  const HelpView({super.key, required this.host});

  final MessengerHost host;

  @override
  State<HelpView> createState() => _HelpViewState();
}

class _HelpViewState extends State<HelpView> {
  List<EngageHelpTopic> _topics = const [];
  List<EngageHelpArticle>? _list;
  String _query = '';
  String? _topic;
  var _failed = false;

  EngageHelpSource get source => widget.host.options.help!;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final query = _query;
    final topic = _topic;
    try {
      final topics = await source.topics();
      final list = query.isEmpty && topic == null
          ? await source.mostRead()
          : await source.search(query, topicId: topic);
      if (!mounted || query != _query || topic != _topic) return;
      setState(() {
        _topics = topics;
        _list = list;
        _failed = false;
      });
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Widget _card(EngageHelpTopic t) {
    final c = widget.host.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        _topic = _topic == t.id ? null : t.id;
        unawaited(_load());
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _topic == t.id ? c.soft : null,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.folder_open_rounded, color: c.accentText),
            const Spacer(),
            Text(
              t.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
            ),
            if (t.count != null)
              Text(
                '${t.count} answers',
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    final c = host.colors;
    final list = _list;
    return Column(
      children: [
        PageHeader(
          colors: c,
          title: 'How can we help?',
          actions: [
            if (!host.wide)
              IconButton(
                tooltip: 'Close support',
                onPressed: host.close,
                icon: Icon(Icons.close_rounded, color: c.ink),
              ),
          ],
        ),
        SearchBox(
          host: host,
          hint: 'Search help articles',
          onChanged: (v) {
            _query = v.trim();
            unawaited(_load());
          },
        ),
        Expanded(
          child: _failed
              ? Blank(
                  colors: c,
                  title: 'Help could not load',
                  text: 'Check your network and try again.',
                  action: 'Try again',
                  onAction: () => unawaited(_load()),
                )
              : list == null
              ? Skeleton(colors: c)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  children: [
                    if (_query.isEmpty && _topics.isNotEmpty)
                      GridView.extent(
                        maxCrossAxisExtent: 220,
                        childAspectRatio: 1.6,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        children: _topics.map(_card).toList(),
                      ),
                    const SizedBox(height: 8),
                    if (list.isEmpty)
                      Text('No articles yet', style: TextStyle(color: c.muted)),
                    for (final a in list)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.description_outlined,
                          color: c.accentText,
                        ),
                        title: Text(a.title, style: TextStyle(color: c.ink)),
                        subtitle: Text(
                          a.topic,
                          style: TextStyle(color: c.muted),
                        ),
                        onTap: () => host.select(ArticleDetail(a)),
                      ),
                    if (host.snapshot.features.chats)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.ink,
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: host.newChat,
                        icon: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('Chat with us'),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
