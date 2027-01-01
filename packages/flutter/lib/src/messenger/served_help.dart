import 'package:ft_engage_core/ft_engage_core.dart';

import 'help_source.dart';

/// The Help tab fed by the articles the team published, when the app gives no source of its own.
class ServedHelp implements EngageHelpSource {
  ServedHelp(this._api);

  final MessengerApi _api;

  static Iterable<Map<String, dynamic>> _maps(Object? v) => (v is List ? v : [])
      .whereType<Map<dynamic, dynamic>>()
      .map((m) => m.cast<String, dynamic>());

  static List<String> _lines(Object? v) =>
      (v is List ? v : []).whereType<String>().toList();

  static EngageHelpArticle _article(Map<String, dynamic> j) =>
      EngageHelpArticle(
        id: '${j['id']}',
        title: '${j['title'] ?? ''}',
        topic: '${j['topic'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        steps: _lines(j['steps']),
        body: _lines(j['body']),
      );

  @override
  Future<List<EngageHelpTopic>> topics() async => [
    for (final t in _maps((await _api.help())['topics']))
      EngageHelpTopic(
        id: '${t['id']}',
        title: '${t['title']}',
        count: t['count'] is int ? t['count'] as int : null,
      ),
  ];

  @override
  Future<List<EngageHelpArticle>> mostRead() async => [
    ..._maps((await _api.help())['mostRead']).map(_article),
  ];

  @override
  Future<List<EngageHelpArticle>> search(
    String query, {
    String? topicId,
  }) async => [
    ..._maps(
      (await _api.help(query: query, topic: topicId))['articles'],
    ).map(_article),
  ];

  /// The whole article; lists carry only the title and summary.
  Future<EngageHelpArticle> article(String id) async =>
      _article(await _api.helpArticle(id));

  @override
  Future<void> helpful(String articleId, bool yes) async {
    try {
      await _api.helpFeedback(articleId, yes);
    } on Object {
      return;
    }
  }
}
