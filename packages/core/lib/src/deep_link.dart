import 'dart:async';
import 'dart:convert';

import 'clock.dart';
import 'storage.dart';

/// Where a link sent the person: a screen of your app with its parameters, or
/// an address. Delivered by `onDeepLink` both for links opened while the app
/// is installed and, once, for the link that led to the install.
class EngageDeepLink {
  const EngageDeepLink({
    this.route,
    this.params = const {},
    this.url,
    this.source,
    this.campaign,
    this.link,
    this.deferred = false,
    this.method,
    this.confidence,
  });

  /// Reads the server's `deepLinkValue`.
  factory EngageDeepLink.fromJson(
    Map<String, dynamic> json, {
    bool? deferred,
    String? confidence,
  }) {
    final raw = json['params'];
    return EngageDeepLink(
      route: json['route'] as String?,
      params: raw is Map
          ? {for (final e in raw.entries) '${e.key}': '${e.value}'}
          : const {},
      url: json['url'] as String?,
      source: json['source'] as String?,
      campaign: json['campaign'] as String?,
      link: json['link'] as String?,
      deferred: deferred ?? json['deferred'] == true,
      method: json['method'] as String?,
      confidence: confidence ?? json['confidence'] as String?,
    );
  }

  /// The screen to open, such as `/transfer/:id` already filled in or the
  /// route you registered, with [params] for anything left over.
  final String? route;
  final Map<String, String> params;

  /// Set when the link leads to an address rather than a screen.
  final String? url;
  final String? source;
  final String? campaign;

  /// The FT.Engage link this came from.
  final String? link;

  /// True for the link that led to the install, delivered after the first open.
  final bool deferred;

  /// How the install was matched: `referrer`, `click_id`, `probable` and so on.
  final String? method;

  /// `exact`, or `probable` for a match by network and OS version (iPhone).
  final String? confidence;

  bool get isEmpty => route == null && url == null;

  EngageDeepLink asDeferred() => EngageDeepLink(
    route: route,
    params: params,
    url: url,
    source: source,
    campaign: campaign,
    link: link,
    deferred: true,
    method: method,
    confidence: confidence,
  );

  Map<String, Object?> toJson() => {
    'route': route,
    'params': params,
    'url': url,
    'source': source,
    'campaign': campaign,
    'link': link,
    'deferred': deferred,
    'method': method,
    'confidence': confidence,
  };

  @override
  String toString() => 'EngageDeepLink(${route ?? url}, deferred: $deferred)';
}

/// Reads a link out of an `attribution/install` or `attribution/open` answer.
EngageDeepLink? deepLinkFromBody(
  Map<String, dynamic> body, {
  bool deferred = false,
}) {
  final confidence = body['confidence'] as String?;
  final value = body['deepLinkValue'];
  if (value is Map<String, dynamic>) {
    final link = EngageDeepLink.fromJson(
      value,
      deferred: deferred,
      confidence: confidence,
    );
    if (!link.isEmpty) return link;
  }
  final plain = body['deepLink'];
  if (plain is String && plain.isNotEmpty) {
    return EngageDeepLink(
      route: plain.startsWith('/') ? plain : null,
      url: plain.startsWith('/') ? null : plain,
      source: body['source'] as String?,
      campaign: body['campaign'] as String?,
      deferred: deferred,
      method: body['method'] as String?,
      confidence: confidence,
    );
  }
  return null;
}

/// Hands links to the app once. A link that arrives before the app has
/// listened waits (one, the newest, kept across restarts for a day), and a
/// link already delivered in the last few minutes is not delivered again, so
/// a launch link replayed by the system does not navigate twice.
class DeepLinkHub {
  DeepLinkHub(this._store, this._clock) {
    _controller = StreamController<EngageDeepLink>.broadcast(
      onListen: () => scheduleMicrotask(_flush),
    );
  }

  static const waitingKey = 'ft_engage.links.waiting';
  static const seenKey = 'ft_engage.links.seen';
  static const deferredKey = 'ft_engage.links.deferred';
  static const _waitFor = Duration(hours: 24);
  static const _seenFor = Duration(minutes: 5);
  static const _maxSeen = 20;

  final KeyValueStore _store;
  final Clock _clock;
  late final StreamController<EngageDeepLink> _controller;
  EngageDeepLink? _waiting;

  Stream<EngageDeepLink> get stream => _controller.stream;

  Future<void> load() async {
    try {
      final saved = await _store.read(waitingKey);
      if (saved == null) return;
      final json = jsonDecode(saved) as Map<String, dynamic>;
      final at = DateTime.tryParse(json['at'] as String? ?? '');
      if (at == null || _clock.now().difference(at) > _waitFor) {
        await _store.delete(waitingKey);
        return;
      }
      _waiting = EngageDeepLink.fromJson(json['link'] as Map<String, dynamic>);
      if (_controller.hasListener) scheduleMicrotask(_flush);
    } on Object {
      await _store.delete(waitingKey);
    }
  }

  /// Gives [link] to the listener, or keeps it until there is one. [key] says
  /// which link this is for the replay check. Returns false for a replay.
  Future<bool> deliver(EngageDeepLink link, {required String key}) async {
    final now = _clock.now();
    final seen = await _readSeen();
    seen.removeWhere((k, at) => now.difference(at) > _seenFor);
    if (seen.containsKey(key)) return false;
    seen[key] = now;
    while (seen.length > _maxSeen) {
      seen.remove(seen.keys.first);
    }
    await _store.write(
      seenKey,
      jsonEncode({
        for (final e in seen.entries) e.key: e.value.toIso8601String(),
      }),
    );
    if (_controller.hasListener) {
      _controller.add(link);
    } else {
      _waiting = link;
      await _store.write(
        waitingKey,
        jsonEncode({'link': link.toJson(), 'at': now.toIso8601String()}),
      );
    }
    return true;
  }

  Future<bool> deferredDone() async => await _store.read(deferredKey) != null;

  Future<void> markDeferred() => _store.write(deferredKey, '1');

  Future<Map<String, DateTime>> _readSeen() async {
    try {
      final saved = await _store.read(seenKey);
      if (saved == null) return {};
      final out = <String, DateTime>{};
      for (final e in (jsonDecode(saved) as Map<String, dynamic>).entries) {
        final at = DateTime.tryParse('${e.value}');
        if (at != null) out[e.key] = at;
      }
      return out;
    } on Object {
      return {};
    }
  }

  Future<void> _flush() async {
    final link = _waiting;
    if (link == null || !_controller.hasListener) return;
    _waiting = null;
    await _store.delete(waitingKey);
    _controller.add(link);
  }

  Future<void> forget() async {
    _waiting = null;
    await _store.delete(waitingKey);
    await _store.delete(seenKey);
    await _store.delete(deferredKey);
  }
}
