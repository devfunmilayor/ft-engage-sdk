import 'dart:async';

/// What a button, image or hotspot in an in-app message can do.
enum EngageActionType {
  /// Open one of your app's screens (`route`, with `params` filled into `:name` parts).
  openScreen,

  /// Open a web address (`url`, https or your app's scheme).
  openUrl,

  /// Open a link the operating system routes, such as `myapp://topup`.
  deepLink,

  /// Close the message.
  close,

  /// Ask for push permission.
  pushPermission,

  /// Open the support chat.
  openChat,

  /// Send an analytics event (`event`).
  track,

  /// Copy `value` to the clipboard.
  copy,

  /// Go to another page of a carousel (`page`, starting at 0).
  page,
}

/// One action, as set in the console. Your app handles screens, links and the
/// chat; the SDK handles closing, paging, copying and tracking itself.
class EngageAction {
  const EngageAction({
    required this.type,
    this.route,
    this.params = const {},
    this.url,
    this.event,
    this.value,
    this.page,
  });

  final EngageActionType type;
  final String? route;
  final Map<String, String> params;
  final String? url;
  final String? event;
  final String? value;
  final int? page;

  /// The route with every `:name` replaced by its parameter, for example
  /// `/transfer/:id` with `{id: 42}` is `/transfer/42`.
  String? get resolvedRoute {
    final r = route;
    if (r == null) return null;
    return r.replaceAllMapped(
      RegExp(':([A-Za-z][A-Za-z0-9_]{0,39})'),
      (m) => Uri.encodeComponent(params[m.group(1)] ?? ''),
    );
  }

  /// [url] as a [Uri], when it has one.
  Uri? get uri => url == null ? null : Uri.tryParse(url!);

  /// True for the actions your app is asked about first.
  bool get forApp => switch (type) {
    EngageActionType.openScreen ||
    EngageActionType.openUrl ||
    EngageActionType.deepLink ||
    EngageActionType.openChat ||
    EngageActionType.pushPermission => true,
    _ => false,
  };

  /// Addresses the SDK will hand to your app: web addresses or a scheme of your own.
  /// `javascript:` and `data:` links are never passed on.
  static bool safeUrl(String? raw) {
    if (raw == null || raw.length > 1024 || raw.contains(RegExp(r'\s'))) {
      return false;
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'javascript' || scheme == 'data' || scheme == 'file') {
      return false;
    }
    return true;
  }

  static final _route = RegExp(r'^/[A-Za-z0-9/_:.-]{0,199}$');

  /// An action from the server's JSON, or `null` when it is not one this
  /// version understands or is not safe.
  static EngageAction? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final type = EngageActionType.values
        .where((t) => t.name == raw['type'])
        .firstOrNull;
    if (type == null) return null;
    final params = raw['params'];
    final parsed = EngageAction(
      type: type,
      route: raw['route'] as String?,
      params: params is Map
          ? {
              for (final e in params.entries)
                if (e.value is String) e.key as String: e.value as String,
            }
          : const {},
      url: raw['url'] as String?,
      event: raw['event'] as String?,
      value: raw['value'] as String?,
      page: raw['page'] is int ? raw['page'] as int : null,
    );
    return switch (type) {
      EngageActionType.openScreen =>
        parsed.route != null && _route.hasMatch(parsed.route!) ? parsed : null,
      EngageActionType.openUrl ||
      EngageActionType.deepLink => safeUrl(parsed.url) ? parsed : null,
      EngageActionType.track =>
        parsed.event != null &&
                RegExp(r'^[a-z][a-z0-9_.]{0,63}$').hasMatch(parsed.event!)
            ? parsed
            : null,
      EngageActionType.copy =>
        (parsed.value ?? '').isNotEmpty && parsed.value!.length <= 200
            ? parsed
            : null,
      EngageActionType.page =>
        parsed.page != null && parsed.page! >= 0 && parsed.page! <= 4
            ? parsed
            : null,
      _ => parsed,
    };
  }

  /// The action for a plain message's link: a screen for `/route`, a web
  /// address for https, a deep link for your own scheme.
  static EngageAction? fromLink(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (_route.hasMatch(raw)) {
      return EngageAction(type: EngageActionType.openScreen, route: raw);
    }
    if (!safeUrl(raw)) return null;
    final https = Uri.parse(raw).scheme.toLowerCase() == 'https';
    return EngageAction(
      type: https ? EngageActionType.openUrl : EngageActionType.deepLink,
      url: raw,
    );
  }
}

/// Your app's answer to an action. Return `true` when you handled it, `false`
/// to let the SDK do its default (which, for links and screens, is nothing).
typedef EngageActionHandler = FutureOr<bool> Function(EngageAction action);

/// A screen your app can open, registered so the console can offer it as a
/// destination. `route` may have `:name` parts for parameters.
class EngageScreen {
  const EngageScreen({required this.route, required this.name});

  final String route;
  final String name;

  bool get valid =>
      EngageAction._route.hasMatch(route) &&
      name.trim().isNotEmpty &&
      name.trim().length <= 80;

  Map<String, String> toJson() => {'route': route, 'name': name.trim()};
}
