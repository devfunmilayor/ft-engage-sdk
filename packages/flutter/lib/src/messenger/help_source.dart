class EngageHelpTopic {
  const EngageHelpTopic({
    required this.id,
    required this.title,
    required this.count,
  });

  final String id;
  final String title;
  final int? count;
}

class EngageHelpArticle {
  const EngageHelpArticle({
    required this.id,
    required this.title,
    this.topic = '',
    this.summary = '',
    this.steps = const [],
  });

  final String id;
  final String title;
  final String topic;
  final String summary;
  final List<String> steps;
}

abstract interface class EngageHelpSource {
  Future<List<EngageHelpTopic>> topics();
  Future<List<EngageHelpArticle>> mostRead();
  Future<List<EngageHelpArticle>> search(String query, {String? topicId});
  Future<void> helpful(String articleId, bool yes);
}
