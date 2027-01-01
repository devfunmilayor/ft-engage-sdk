import 'dart:async';

import 'package:flutter/material.dart';

import 'article_view.dart';
import 'help_source.dart';
import 'host.dart';
import 'served_help.dart';

/// Fetches the whole article behind a list entry. If that fails the entry is shown as it is.
class FullArticle extends StatefulWidget {
  FullArticle({required this.host, required this.article})
    : super(key: ValueKey('help-${article.id}'));

  final MessengerHost host;
  final EngageHelpArticle article;

  @override
  State<FullArticle> createState() => _FullArticleState();
}

class _FullArticleState extends State<FullArticle> {
  late EngageHelpArticle _article = widget.article;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final source = widget.host.helpSource;
    if (source is! ServedHelp) return;
    try {
      final full = await source.article(widget.article.id);
      if (mounted) setState(() => _article = full);
    } on Object {
      return;
    }
  }

  @override
  Widget build(BuildContext context) =>
      ArticleView(host: widget.host, article: _article);
}
