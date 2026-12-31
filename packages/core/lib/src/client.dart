import 'sync_answer.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'app_look.dart';
import 'attribution.dart';
import 'deep_link.dart';
import 'clock.dart';
import 'config.dart';
import 'consent.dart';
import 'device_secret.dart';
import 'revenue.dart';
import 'engage_action.dart';
import 'identity.dart';
import 'identity_payload.dart';
import 'in_app.dart';
import 'inbox.dart';
import 'support_chat.dart';
import 'integrity.dart';
import 'issue_report.dart';
import 'property_guard.dart';
import 'queue.dart';
import 'replay.dart';
import 'screen_rules.dart';
import 'session.dart';
import 'storage.dart';
import 'transport.dart';
import 'sealed_transport.dart';
import 'exceptions.dart';

class RegisterInfo {
  const RegisterInfo({
    required this.platform,
    this.appVersion,
    this.appId,
    this.timezone,
    this.locale,
    this.deviceModel,
    this.pushStatus = 'unknown',
    this.pushToken,
    this.pushButtons = false,
    this.installedAt,
    this.appUpdatedAt,
  });

  final String platform;
  final String? appVersion;
  final String? appId;
  final String? timezone;
  final String? locale;
  final String? deviceModel;
  final String pushStatus;
  final String? pushToken;

  /// The app draws notifications itself and shows their buttons, so Android
  /// pushes with buttons may arrive as data for it to draw.
  final bool pushButtons;

  /// When the phone says the app was first installed and last updated. The
  /// platform uses them to tell a new install from an updated one.
  final DateTime? installedAt;
  final DateTime? appUpdatedAt;
}

class FlushResult {
  const FlushResult({
    this.sent = 0,
    this.dropped = 0,
    this.pending = 0,
    this.retryAt,
    this.lastStatus,
  });

  final int sent;
  final int dropped;
  final int pending;
  final DateTime? retryAt;
  final int? lastStatus;
}

class EngageClient {
  EngageClient._(
    this.config,
    this._store,
    this._transport,
    this._clock,
    this._ids,
    this._queue,
    this._installId,
    this._userId,
    this._consent,
    this._pendingRegister,
    this._pendingIdentify,
    this._pendingLogout,
    this._pendingIssues,
  );

  static const _installKey = 'ft_engage.install_id';
  static const _userKey = 'ft_engage.user_id';
  static const _consentKey = 'ft_engage.consent';
  static const _integrityAtKey = 'ft_engage.integrity.at';
  static const _consentsKey = 'ft_engage.consents';
  static const _integrityBandKey = 'ft_engage.integrity.band';
  static const _registerKey = 'ft_engage.register';
  static const _identifyKey = 'ft_engage.identify';
  static const _logoutKey = 'ft_engage.logout';
  static const _attributionKey = 'ft_engage.attribution';
  static const _linkQueueKey = 'ft_engage.links.queue';
  static const _linkMaxAge = Duration(hours: 24);
  static const _issuesKey = 'ft_engage.issues';
  static const _maxPendingIssues = 20;
  static const _baseBackoff = Duration(seconds: 5);
  static const _maxBackoff = Duration(minutes: 5);

  final EngageConfig config;
  final EngageStorage _store;
  final Transport _transport;
  final Clock _clock;
  final IdGenerator _ids;
  final EventQueue _queue;
  String _installId;
  String _deviceSecret = '';
  String? _userId;
  ConsentState _consent;
  Map<String, Object?>? _pendingRegister;
  Map<String, Object?>? _pendingIdentify;
  bool _pendingLogout;
  final List<Map<String, Object?>> _pendingIssues;
  int _failures = 0;
  DateTime? _retryAt;
  Future<FlushResult>? _flushing;
  bool _flushingFullOnly = false;
  Timer? _timer;
  final _pushReports = <String>{};

  /// Links the person opened or arrived through, delivered once to the app.
  late final DeepLinkHub links = DeepLinkHub(_store, _clock);

  /// An app that requires sealing gets it whatever transport it passed in.
  static Transport _sealedWhenRequired(EngageConfig config, Transport given) {
    if (!config.seal.required) return given;
    final inner = given is SealedTransport ? given.inner : given;
    if (inner is! ReadTransport) {
      throw const EngageConfigException(
        'Requiring sealed calls needs a transport that can also read (ReadTransport).',
      );
    }
    return SealedTransport(
      inner,
      endpoint: config.endpoint,
      policy: config.seal,
    );
  }

  static Future<EngageClient> create({
    required EngageConfig config,
    required Transport transport,
    EngageStorage? storage,
    Clock clock = const SystemClock(),
    IdGenerator? ids,
  }) async {
    final kv = storage ?? MemoryStore();
    final generator = ids ?? RandomIdGenerator();
    var installId = await kv.read(_installKey);
    if (installId == null) {
      installId = generator.install();
      await kv.write(_installKey, installId);
    }
    final queue = EventQueue(kv, config.maxQueueSize);
    await queue.load();
    final consentName = await kv.read(_consentKey);
    final consent = ConsentState.values.firstWhere(
      (state) => state.name == consentName,
      orElse: () => ConsentState.unknown,
    );
    final rawRegister = await kv.read(_registerKey);
    final rawIdentify = await kv.read(_identifyKey);
    final rawIssues = await kv.read(_issuesKey);
    final client =
        EngageClient._(
            config,
            kv,
            _sealedWhenRequired(config, transport),
            clock,
            generator,
            queue,
            installId,
            await kv.read(_userKey),
            consent,
            rawRegister == null
                ? null
                : Map<String, Object?>.from(jsonDecode(rawRegister) as Map),
            rawIdentify == null
                ? null
                : Map<String, Object?>.from(jsonDecode(rawIdentify) as Map),
            await kv.read(_logoutKey) != null,
            _readIssues(rawIssues),
          )
          .._deviceSecret = await keptDeviceSecret(kv)
          .._showAmounts = await kv.read(_amountsKey) == 'show';
    await client.screenRules.load(kv);
    final interval = config.flushInterval;
    if (interval != null) {
      client._timer = Timer.periodic(
        interval,
        (_) => unawaited(client.flush()),
      );
    }
    await client.links.load();
    return client;
  }

  final screenRules = ScreenRules();

  bool _screenRulesWanted = false;

  Future<void> refreshScreenRules() async {
    _screenRulesWanted = true;
    final transport = _transport;
    if (!canCollect || transport is! ReadTransport) return;
    await screenRules.refresh(
      _clock.now(),
      _store,
      () => (transport as ReadTransport).get(_url(ScreenRules.path), _headers),
    );
  }

  String get installId => _installId;

  String get deviceSecret => _deviceSecret;
  String? get userId => _userId;
  ConsentState get consent => _consent;
  int get pendingCount => _queue.length;
  bool get canCollect =>
      !config.requireConsent || _consent == ConsentState.granted;

  Future<void> setConsent(ConsentState state) async {
    _consent = state;
    await _store.write(_consentKey, state.name);
    if (_screenRulesWanted) unawaited(refreshScreenRules());
    if (state == ConsentState.denied) {
      await _queue.clear();
      _pendingRegister = null;
      _pendingIdentify = null;
      _pendingLogout = false;
      await _store.delete(_registerKey);
      await _store.delete(_identifyKey);
      await _store.delete(_logoutKey);
      await _store.delete(_appLookKey);
      await _forgetSlots();
      _pendingIssues.clear();
      await _store.delete(_issuesKey);
    }
  }

  static List<Map<String, Object?>> _readIssues(String? raw) {
    if (raw == null) return [];
    try {
      return [
        for (final item in jsonDecode(raw) as List<dynamic>)
          Map<String, Object?>.from(item as Map),
      ];
    } on Object {
      return [];
    }
  }

  /// Reports a problem the person just ran into, such as a sign in that
  /// failed. FT.Engage records it with this device, and when the person is
  /// known in your project it reaches them within a minute by push, in-app
  /// message or email. Pass what the person typed as [attemptedEmail] or
  /// [attemptedPhone], never a password. [requestId] lets your server report
  /// the real reason for the same request. Returns true once it is delivered;
  /// otherwise it is kept and sent with the next flush.
  Future<bool> reportIssue(
    IssueKind kind, {
    String? code,
    String? message,
    String? screen,
    int? httpStatus,
    String? requestId,
    String? attemptedEmail,
    String? attemptedPhone,
    Map<String, Object?> props = const {},
  }) async {
    if (!canCollect) return false;
    final issue = buildIssue(
      issueId: _ids.event().replaceFirst('evt_', 'iss_'),
      installId: _installId,
      kind: kind,
      at: _clock.now(),
      code: code,
      message: message,
      screen: screen,
      httpStatus: httpStatus,
      requestId: requestId,
      attemptedEmail: attemptedEmail,
      attemptedPhone: attemptedPhone,
      props: props,
    );
    _pendingIssues.add(issue);
    while (_pendingIssues.length > _maxPendingIssues) {
      _pendingIssues.removeAt(0);
    }
    await _store.write(_issuesKey, jsonEncode(_pendingIssues));
    await flush(force: true);
    return !_pendingIssues.contains(issue);
  }

  Future<void> identify(
    String userId, {
    String? userHash,
    DateTime? userHashExpiresAt,
    String? email,
    String? phone,
    Map<String, Object?> traits = const {},
    Map<MarketingChannel, bool> marketingConsent = const {},
  }) async {
    validateIdentity(
      userId: userId,
      userHash: userHash,
      userHashExpiresAt: userHashExpiresAt,
      email: email,
      phone: phone,
      traits: traits,
    );
    _userId = userId;
    await _store.write(_userKey, userId);
    if (!canCollect) return;
    _pendingIdentify = buildIdentify(
      installId: _installId,
      userId: userId,
      userHash: userHash,
      userHashExpiresAt: userHashExpiresAt,
      email: email,
      phone: phone,
      traits: traits,
      marketingConsent: marketingConsent,
      pending: _pendingIdentify,
    );
    await _store.write(_identifyKey, jsonEncode(_pendingIdentify));
    await flush(force: true);
  }

  /// Called when the server refused the identity proof, with the reason
  /// (`identity_unverified`, `identity_expired` and the like). The app goes on
  /// sending anonymously; call [identify] again with a fresh `userHash`.
  void Function(String reason)? onIdentityRefused;

  /// Drops a refused identify so it cannot hold back everything queued after it.
  Future<void> _refuseIdentity(
    Map<String, Object?> refused,
    String reason,
  ) async {
    if (!identical(_pendingIdentify, refused)) return;
    _pendingIdentify = null;
    _userId = null;
    await _store.delete(_identifyKey);
    await _store.delete(_userKey);
    onIdentityRefused?.call(reason);
  }

  static String? _identityError(TransportResponse response) {
    if (response.status != 401) return null;
    try {
      final body = jsonDecode(response.body);
      final error = body is Map ? body['error'] : null;
      return error is String && error.startsWith('identity_') ? error : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> logout() async {
    final hadUser = _userId != null || _pendingIdentify != null;
    _userId = null;
    _pendingIdentify = null;
    await _store.delete(_userKey);
    await _store.delete(_identifyKey);
    if (!hadUser || !canCollect) return;
    _pendingLogout = true;
    await _store.write(_logoutKey, '1');
    await flush(force: true);
  }

  /// Tells FT.Engage where the install came from. On an iPhone first open
  /// with nothing else to go on, [probable] asks for a match by network and
  /// OS version ([osVersion], such as `17.2`); that match is labelled
  /// `probable`. A link that led to the install is delivered once to
  /// `links` with `deferred: true`.
  Future<AttributionResult?> reportAttribution({
    String? referrer,
    String? appleToken,
    bool probable = false,
    String? osVersion,
  }) async {
    final hasReferrer = (referrer ?? '').isNotEmpty;
    final hasToken = (appleToken ?? '').isNotEmpty;
    final askProbable = probable && !hasReferrer && !hasToken;
    if (!canCollect || (!hasReferrer && !hasToken && !askProbable)) {
      return null;
    }
    final cached = await _store.read(_attributionKey);
    if (cached != null) {
      return AttributionResult.fromJson(
        jsonDecode(cached) as Map<String, dynamic>,
      );
    }
    await flush(force: true);
    try {
      final response = await _transport.post(
        _url('/v1/attribution/install'),
        _headers,
        jsonEncode({
          'installId': _installId,
          if (hasReferrer) 'referrer': referrer,
          if (hasToken) 'appleToken': appleToken,
          if (askProbable) 'probable': true,
          if (askProbable && (osVersion ?? '').isNotEmpty)
            'osVersion': osVersion,
        }),
      );
      if (response.status == 404) {
        return const AttributionResult(attributed: false, retry: true);
      }
      if (response.status != 200) {
        return null;
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final result = AttributionResult.fromJson(body);
      if (result.attributed) {
        await _store.write(_attributionKey, jsonEncode(result.toJson()));
      }
      final link = deepLinkFromBody(body, deferred: true);
      if (result.attributed && link != null && !await links.deferredDone()) {
        await links.markDeferred();
        await links.deliver(link, key: 'deferred');
      }
      return result;
    } on TransportException {
      return null;
    }
  }

  /// Reports that the app was opened from [url] (a universal link or app link
  /// on your link domain) and delivers where it leads to `links`. Only
  /// `https` addresses count. Offline, the link is kept and tried again by
  /// [retryLinks] for up to a day. Returns the link, or null when there is
  /// none, nothing to collect, or it will be retried.
  Future<EngageDeepLink?> handleLink(Uri url) async {
    final text = url.toString();
    if (url.scheme != 'https' || text.length > 1000 || !canCollect) return null;
    await flush(force: true);
    return (await _openLink(text, queue: true)).$1;
  }

  /// Sends the links that could not be reported earlier.
  Future<void> retryLinks() async {
    if (!canCollect) return;
    final queued = await _readLinkQueue();
    if (queued.isEmpty) return;
    await flush(force: true);
    final keep = <Map<String, String>>[];
    for (final item in queued) {
      final (_, retry) = await _openLink(item['url']!, queue: false);
      if (retry) keep.add(item);
    }
    await _writeLinkQueue(keep);
  }

  Future<(EngageDeepLink?, bool)> _openLink(
    String url, {
    required bool queue,
  }) async {
    try {
      final response = await _transport.post(
        _url('/v1/attribution/open'),
        _headers,
        jsonEncode({'installId': _installId, 'url': url}),
      );
      if (response.status == 200) {
        final link = deepLinkFromBody(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
        if (link != null) await links.deliver(link, key: url);
        return (link, false);
      }
      if (response.status == 429 || response.status >= 500) {
        if (queue) await _queueLink(url);
        return (null, true);
      }
      return (null, false);
    } on TransportException {
      if (queue) await _queueLink(url);
      return (null, true);
    }
  }

  Future<List<Map<String, String>>> _readLinkQueue() async {
    try {
      final saved = await _store.read(_linkQueueKey);
      if (saved == null) return [];
      final now = _clock.now();
      final items = <Map<String, String>>[];
      for (final item in jsonDecode(saved) as List<dynamic>) {
        if (item is! Map || item['url'] is! String) continue;
        final at = DateTime.tryParse('${item['at']}');
        if (at == null || now.difference(at) > _linkMaxAge) continue;
        items.add({'url': item['url'] as String, 'at': '${item['at']}'});
      }
      return items;
    } on Object {
      return [];
    }
  }

  Future<void> _writeLinkQueue(List<Map<String, String>> items) async {
    if (items.isEmpty) {
      await _store.delete(_linkQueueKey);
    } else {
      await _store.write(_linkQueueKey, jsonEncode(items));
    }
  }

  Future<void> _queueLink(String url) async {
    final items = await _readLinkQueue();
    if (items.any((i) => i['url'] == url)) return;
    items.add({'url': url, 'at': _clock.now().toIso8601String()});
    await _writeLinkQueue(
      items.length > 5 ? items.sublist(items.length - 5) : items,
    );
  }

  Future<void> trackLinkOpened(Uri link) {
    final query = link.queryParameters;
    return track(
      'link.opened',
      props: {
        'host': link.host,
        'utm_source': ?query['utm_source'],
        'utm_medium': ?query['utm_medium'],
        'utm_campaign': ?query['utm_campaign'],
      },
    );
  }

  Future<void> register(RegisterInfo info) async {
    if (!canCollect) return;
    final granted = info.pushStatus == 'granted';
    _pendingRegister = {
      'installId': _installId,
      'platform': info.platform,
      'sdkVersion': sdkVersion,
      'appVersion': ?(info.appVersion ?? config.appVersion),
      'appId': ?(config.appId ?? info.appId),
      'timezone': ?info.timezone,
      'locale': ?info.locale,
      'deviceModel': ?info.deviceModel,
      'pushStatus': info.pushStatus,
      'pushToken': ?(granted ? info.pushToken : null),
      'pushButtons': ?(info.pushButtons ? true : null),
      'installedAt': ?info.installedAt?.toUtc().toIso8601String(),
      'appUpdatedAt': ?info.appUpdatedAt?.toUtc().toIso8601String(),
    };
    await _store.write(_registerKey, jsonEncode(_pendingRegister));
    await flush(force: true);
  }

  Future<void> track(
    String name, {
    Map<String, Object?> props = const {},
    String? screen,
    DateTime? at,
    Revenue? revenue,
  }) async {
    validateEventName(name);
    validateProps(props);
    revenue?.validate();
    if (!canCollect || _reportedBefore(name, props)) return;
    await _queue.add({
      'eventId': _ids.event(),
      'name': name,
      'installId': _installId,
      'userId': ?_userId,
      'screen': ?screen,
      'at': (at ?? _clock.now()).toUtc().toIso8601String(),
      if (revenue != null) 'revenue': revenue.toJson(),
      if (props.isNotEmpty) 'props': Map<String, Object?>.from(props),
    });
    if (name.startsWith('inapp.') && config.flushInterval != null) {
      unawaited(flush());
    } else if (_queue.length >= config.batchSize) {
      unawaited(flush(fullBatchesOnly: true));
    }
    final listener = onTracked;
    if (listener != null) listener(name, screen);
  }

  /// Says where a task of yours begins and ends, such as
  /// `taskStarted('renew_licence')`, so that FT.Engage can show where people
  /// stop in it. Name the task, never the person or what they typed.
  Future<void> taskStarted(String task) => _task(task, 'started');

  Future<void> taskFinished(String task) => _task(task, 'finished');

  Future<void> taskFailed(String task) => _task(task, 'failed');

  Future<void> _task(String task, String state) async {
    var name = task.trim();
    if (name.length > 48) name = name.substring(0, 48);
    if (name.isEmpty) return;
    await track('ft.task', props: {'task': name, 'state': state});
  }

  /// Reports one of our notifications that arrived while the app was open, from
  /// its payload data. Other senders' notifications and the silent uninstall
  /// checks are ignored. The console counts it as delivered.
  Future<void> pushReceived(Map<String, Object?> data) =>
      _reportPush('push.received', data);

  /// Reports a tap on one of our notifications, from its payload data. The
  /// console counts it as delivered and opened.
  Future<void> pushOpened(Map<String, Object?> data) =>
      _reportPush('push.opened', data);

  Future<void> _reportPush(String name, Map<String, Object?> data) async {
    if (data.containsKey('probe') || data['ftengage_type'] == 'chat') return;
    final send = data['stepId'];
    if (send is! String || send.isEmpty || send.length > 64) return;
    await track(name, props: {'send': send});
  }

  /// A notification can be reported both by the push source and by an app's own
  /// tracker, so each arrival, open and button tap is queued once.
  bool _reportedBefore(String name, Map<String, Object?> props) {
    if (name != 'push.received' && name != 'push.opened') return false;
    final send = props['send'];
    if (send is! String) return false;
    return !_pushReports.add('$name $send ${props['button'] ?? ''}');
  }

  /// Called after each event is queued, with its name and screen. In-app
  /// messages use it to react to what the person does.
  void Function(String name, String? screen)? onTracked;

  /// The in-app messages the server has for this install, as JSON, or
  /// `null` when it cannot say (offline, not registered yet, or a transport
  /// that cannot read).
  Future<String?> fetchInApp() async {
    final transport = _transport;
    if (transport is! ReadTransport || !canCollect) return null;
    try {
      final url = _url('/v1/in-app').replace(
        queryParameters: {
          'installId': _installId,
          'renderer': ?config.renderer?.toString(),
          // This version shows an "App opened" message on the launch itself,
          // so the server need not move it to the next screen.
          'opens': '1',
        },
      );
      final response = await (transport as ReadTransport).get(url, _headers);
      return response.status == 200 ? response.body : null;
    } on TransportException {
      return null;
    }
  }

  static const _appLookKey = 'ft_engage.app_look';
  Future<bool>? _reportingLook;

  /// Tells FT.Engage the app's brand colours, type and shape, so the console
  /// can preview messages in them. Sent only when it changed, at most once a
  /// day, and never without consent or with `shareDesign: false`. The last
  /// light and dark colours seen are kept and sent together. Returns true when
  /// the server took this report.
  Future<bool> reportAppLook(EngageAppLook look) {
    if (!config.shareDesign || !canCollect) return Future.value(false);
    final before = _reportingLook ?? Future.value(false);
    return _reportingLook = before.then(
      (_) => _sendLook(look).catchError((Object _) => false),
    );
  }

  Future<bool> _sendLook(EngageAppLook look) async {
    Map<String, dynamic> kept = {};
    try {
      final raw = await _store.read(_appLookKey);
      if (raw != null) kept = jsonDecode(raw) as Map<String, dynamic>;
    } on Object {
      kept = {};
    }
    Map<String, int>? scheme(String mode, Map<String, int>? seen) {
      final saved = seen ?? (kept[mode] as Map?)?.cast<String, int>();
      if (saved != null) kept[mode] = saved;
      return saved;
    }

    final appVersion = config.appVersion;
    final body = look.toJson(
      installId: _installId,
      sdkVersion: sdkVersion,
      appVersion: appVersion,
      light: scheme('light', look.light),
      dark: scheme('dark', look.dark),
    );
    if (body == null) return false;
    Future<void> keep() => _store.write(_appLookKey, jsonEncode(kept));
    await keep();
    final version = '$appVersion|$sdkVersion';
    if (kept['stopped'] == version) return false;
    final encoded = jsonEncode(body);
    final digest = sha256.convert(utf8.encode(encoded)).toString();
    if (kept['sent'] == digest) return false;
    final now = _clock.now();
    final at = DateTime.tryParse('${kept['at']}');
    if (at != null && now.difference(at) < const Duration(days: 1)) {
      return false;
    }
    final TransportResponse response;
    try {
      response = await _transport.post(_url('/v1/app-look'), _headers, encoded);
    } on TransportException {
      return false;
    }
    final status = response.status;
    if (status == 200 || status == 400 || status == 413 || status == 422) {
      kept['sent'] = digest;
      kept['at'] = now.toIso8601String();
    } else if (status == 404 && !response.body.contains('unknown_install')) {
      kept['stopped'] = version;
    } else {
      return false;
    }
    await keep();
    return status == 200;
  }

  static const _slotsSeenKey = 'ft_engage.slots.seen';
  static const _slotsReportKey = 'ft_engage.slots.report';
  Future<Map<String, Map<String, Object?>>>? _slotsKept;
  Timer? _slotsTimer;
  Completer<bool>? _slotsWaiting;
  Future<bool>? _reportingSlots;

  /// Records a slot this app has shown and reports the list, which replaces
  /// this install's last report (`POST /v1/slots`). Sent when a slot or its
  /// screen is new, otherwise at most once a day, and never without consent.
  /// Slots shown together go in one report. Returns true when the server took
  /// it. [platform] is `ios`, `android` or `web`.
  Future<bool> slotSeen({
    required String id,
    required String platform,
    required String sdk,
    required bool release,
    String? screen,
    num? width,
    num? height,
  }) async {
    if (!canCollect || !inAppSlotId.hasMatch(id)) return false;
    final slots = await (_slotsKept ??= _keptSlots());
    int? size(num? v) =>
        v != null && v.isFinite && v >= 1 ? min(4000, v.round()) : null;
    final before = slots.remove(id);
    final on = screen == null || screen.isEmpty
        ? (before?['screen'])
        : screen.substring(0, min(100, screen.length));
    slots[id] = {
      'id': id,
      'screen': ?on,
      'width': ?(size(width) ?? before?['width']),
      'height': ?(size(height) ?? before?['height']),
    };
    while (slots.length > 20) {
      slots.remove(slots.keys.first);
    }
    final waiting = _slotsWaiting ??= Completer<bool>();
    _slotsTimer ??= Timer(const Duration(milliseconds: 500), () {
      _slotsTimer = null;
      _slotsWaiting = null;
      final before = _reportingSlots ?? Future.value(false);
      waiting.complete(
        _reportingSlots = before.then(
          (_) => _sendSlots(
            platform,
            sdk,
            release,
          ).catchError((Object _) => false),
        ),
      );
    });
    return waiting.future;
  }

  Future<Map<String, Map<String, Object?>>> _keptSlots() async {
    final out = <String, Map<String, Object?>>{};
    try {
      final raw = await _store.read(_slotsSeenKey);
      for (final s in jsonDecode(raw ?? '[]') as List) {
        final slot = (s as Map).cast<String, Object?>();
        final id = slot['id'];
        if (id is String && inAppSlotId.hasMatch(id)) out[id] = slot;
      }
    } on Object {
      return out;
    }
    return out;
  }

  Future<bool> _sendSlots(String platform, String sdk, bool release) async {
    final seen = await _slotsKept;
    if (!canCollect || seen == null || seen.isEmpty) return false;
    final slots = [for (final id in seen.keys.toList()..sort()) seen[id]!];
    await _store.write(_slotsSeenKey, jsonEncode(slots));
    Map<String, dynamic> kept = {};
    try {
      final raw = await _store.read(_slotsReportKey);
      if (raw != null) kept = jsonDecode(raw) as Map<String, dynamic>;
    } on Object {
      kept = {};
    }
    final appVersion = config.appVersion;
    final version = '$appVersion|$sdkVersion';
    // Sizes move with the window, so only a new slot or screen is worth
    // sending before the day is out.
    final sent = jsonEncode([
      for (final s in slots) [s['id'], s['screen'] ?? ''],
    ]);
    final now = _clock.now();
    final at = DateTime.tryParse('${kept['at']}');
    if (kept['stopped'] == version ||
        (kept['sent'] == sent &&
            at != null &&
            now.difference(at) < const Duration(days: 1))) {
      return false;
    }
    final body = jsonEncode({
      'v': 1,
      'installId': _installId,
      'platform': platform,
      'sdk': sdk,
      'sdkVersion': sdkVersion,
      if (appVersion != null && appVersion.isNotEmpty)
        'appVersion': appVersion.substring(0, min(32, appVersion.length)),
      'build': release ? 'release' : 'debug',
      'slots': slots,
    });
    // The server refuses a report from an install it does not know yet.
    if (_pendingRegister != null) await flush(force: true);
    final TransportResponse response;
    try {
      response = await _transport.post(_url('/v1/slots'), _headers, body);
    } on TransportException {
      return false;
    }
    final status = response.status;
    final Map<String, Object?> next;
    if (status == 200 || status == 400 || status == 413 || status == 422) {
      next = {'sent': sent, 'at': now.toIso8601String()};
    } else if (status == 404 && !response.body.contains('unknown_install')) {
      next = {'stopped': version};
    } else {
      return false;
    }
    await _store.write(_slotsReportKey, jsonEncode(next));
    return status == 200;
  }

  Future<void> _forgetSlots() async {
    _slotsKept = null;
    await _store.delete(_slotsSeenKey);
    await _store.delete(_slotsReportKey);
  }

  static const _screensKey = 'ft_engage.screens.sent';
  List<EngageScreen>? _pendingScreens;

  /// Tells FT.Engage which screens your app can open, so the console offers
  /// them as destinations for buttons, push messages and links. Safe to call
  /// on every start: the same list is not sent again for a week. Offline, it
  /// is kept and sent the next time [retryScreens] runs. Returns true when
  /// the server has the list.
  Future<bool> registerScreens(List<EngageScreen> screens) async {
    final valid = <String, EngageScreen>{
      for (final s in screens)
        if (s.valid) s.route: s,
    }.values.take(300).toList();
    if (valid.isEmpty) return false;
    _pendingScreens = valid;
    return retryScreens();
  }

  /// Sends the screens still waiting to be registered.
  Future<bool> retryScreens() async {
    final screens = _pendingScreens;
    if (screens == null) return true;
    final body = jsonEncode({
      'routes': [for (final s in screens) s.toJson()],
    });
    final digest = sha256.convert(utf8.encode(body)).toString();
    final now = _clock.now();
    try {
      final saved = await _store.read(_screensKey);
      final parts = saved?.split(' ');
      final at = parts != null && parts.length == 2
          ? DateTime.tryParse(parts[1])
          : null;
      if (parts != null &&
          parts[0] == digest &&
          at != null &&
          now.difference(at) < const Duration(days: 7)) {
        _pendingScreens = null;
        return true;
      }
      final response = await _transport.post(
        _url('/v1/app/routes'),
        _headers,
        body,
      );
      if (response.status == 200) {
        await _store.write(_screensKey, '$digest ${now.toIso8601String()}');
        _pendingScreens = null;
        return true;
      }
      if (response.status == 400 || response.status == 404) {
        _pendingScreens = null;
      }
    } on TransportException {
      return false;
    }
    return false;
  }

  /// The App Inbox for this person, or `null` when it cannot be read.
  Future<Inbox?> inbox() async {
    final transport = _transport;
    if (transport is! ReadTransport || !canCollect) return null;
    await flush(force: true);
    try {
      final url = _url(
        '/v1/inbox',
      ).replace(queryParameters: {'installId': _installId});
      final response = await (transport as ReadTransport).get(url, _headers);
      return response.status == 200
          ? Inbox.fromJson(jsonDecode(response.body))
          : null;
    } on TransportException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// The customer's support chat so far, or `null` when it cannot be read.
  Future<SupportChat?> supportChat() async {
    final transport = _transport;
    if (transport is! ReadTransport) return null;
    try {
      final url = _url(
        '/v1/support/chat',
      ).replace(queryParameters: {'installId': _installId});
      final response = await (transport as ReadTransport).get(url, _headers);
      return response.status == 200
          ? SupportChat.fromJson(jsonDecode(response.body))
          : null;
    } on TransportException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// Sends a message to the app's team. The AI agent may answer at once; its reply is in the result.
  Future<SupportChat?> sendSupportMessage(
    String body, {
    String? name,
    String? email,
    SupportChat? current,
  }) async {
    final text = body.trim();
    if (text.isEmpty || text.length > 4000) return null;
    try {
      final response = await _transport.post(
        _url('/v1/support/chat'),
        _headers,
        jsonEncode({
          'installId': _installId,
          'body': text,
          'name': ?name,
          'email': ?email,
        }),
      );
      return response.status == 200
          ? SupportChat.fromJson(
              jsonDecode(response.body),
              before: current?.messages ?? const [],
            )
          : null;
    } on TransportException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// "Talk to a person": hands the chat from the AI agent to the team.
  Future<Handoff> talkToPerson() async {
    try {
      final response = await _transport.post(
        _url('/v1/support/chat/handoff'),
        _headers,
        jsonEncode({'installId': _installId}),
      );
      if (response.status == 200) return Handoff.connecting;
      return response.status == 402 ? Handoff.teamUnavailable : Handoff.failed;
    } on TransportException {
      return Handoff.failed;
    }
  }

  /// Starts a voice call with the team on the customer's chat, or says why it could not. Every call is recorded.
  /// Audio needs the ft_engage_calls package.
  Future<SupportCallAttempt> placeSupportCall() async {
    try {
      final r = await _transport.post(
        _url('/v1/support/chat/call'),
        _headers,
        jsonEncode({'installId': _installId}),
      );
      if (r.status != 201 && r.status != 200) {
        return SupportCallAttempt.refused(_refusalOf(r));
      }
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      return SupportCallAttempt.started(
        (j['call'] as Map<String, dynamic>)['id'] as String,
        (j['iceServers'] as List<dynamic>).cast<Map<String, dynamic>>(),
        merged: j['merged'] == true,
      );
    } on TransportException {
      return const SupportCallAttempt.refused(CallRefusal.unavailable);
    } on FormatException {
      return const SupportCallAttempt.refused(CallRefusal.unavailable);
    }
  }

  CallRefusal _refusalOf(TransportResponse r) {
    try {
      return switch ((jsonDecode(r.body) as Map<String, dynamic>)['error']) {
        'needs_an_agent' => CallRefusal.needsAgent,
        'call_minutes_used_up' => CallRefusal.minutesUsedUp,
        'recording_unavailable' => CallRefusal.notRecordable,
        'no_conversation' => CallRefusal.noChat,
        'already_on_a_call' => CallRefusal.busy,
        _ => CallRefusal.unavailable,
      };
    } on Object {
      return CallRefusal.unavailable;
    }
  }

  /// Like [placeSupportCall] for callers that only need the call id and the ICE servers; null when there is no call.
  Future<(String, List<Map<String, dynamic>>)?> startSupportCall() async {
    final attempt = await placeSupportCall();
    final id = attempt.callId;
    return id == null ? null : (id, attempt.iceServers);
  }

  /// Answers the agent's ringing call; returns the ICE servers, or null. The team's side sets up the recording
  /// before a call can be answered, so a call answered in the first moments is retried briefly.
  Future<List<Map<String, dynamic>>?> answerSupportCall(
    String callId, {
    Duration retryEvery = const Duration(milliseconds: 500),
  }) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      try {
        final r = await _transport.post(
          _url('/v1/support/chat/call/${Uri.encodeComponent(callId)}/answer'),
          _headers,
          jsonEncode({'installId': _installId}),
        );
        if (r.status == 200) {
          return ((jsonDecode(r.body) as Map<String, dynamic>)['iceServers']
                  as List<dynamic>)
              .cast<Map<String, dynamic>>();
        }
        if (r.status != 409 || !r.body.contains('recording_required')) {
          return null;
        }
      } on TransportException {
        return null;
      } on FormatException {
        return null;
      }
      await Future<void>.delayed(retryEvery);
    }
    return null;
  }

  /// Ends a call, so its minutes are counted.
  Future<void> endSupportCall(String callId) async {
    try {
      await _transport.post(
        _url('/v1/support/chat/call/${Uri.encodeComponent(callId)}/end'),
        _headers,
        jsonEncode({'installId': _installId}),
      );
    } on TransportException {
      return;
    }
  }

  /// The public key and install id the live socket needs, for packages such as ft_engage_calls.
  ({String publicKey, String installId, String deviceSecret, Uri? live})
  get liveIdentity => (
    publicKey: config.publicKey,
    installId: _installId,
    deviceSecret: _deviceSecret,
    live: config.liveEndpoint,
  );

  /// The chat, pushed live while listened to. Empty when no live endpoint is configured.
  Stream<SupportChat?> watchSupportChat() {
    final live = config.liveEndpoint;
    if (live == null) return const Stream.empty();
    return liveSupportChat(
      url: live,
      seal: config.seal,
      publicKey: config.publicKey,
      installId: _installId,
      deviceSecret: _deviceSecret,
    );
  }

  /// Marks inbox messages read; the campaign counts them as read.
  Future<bool> markInboxRead(List<String> ids) =>
      _inboxAction('/v1/inbox/read', ids);

  /// Removes inbox messages for this person, on every device.
  Future<bool> removeFromInbox(List<String> ids) =>
      _inboxAction('/v1/inbox/delete', ids);

  Future<bool> _inboxAction(String path, List<String> ids) async {
    if (!canCollect || ids.isEmpty) return false;
    try {
      final response = await _transport.post(
        _url(path),
        _headers,
        jsonEncode({'installId': _installId, 'ids': ids.take(100).toList()}),
      );
      return response.status == 200;
    } on TransportException {
      return false;
    }
  }

  List<Map<String, Object?>>? _pendingConsents;

  Future<List<Map<String, Object?>>> _consents() async {
    final loaded = _pendingConsents;
    if (loaded != null) return loaded;
    final raw = await _store.read(_consentsKey);
    return _pendingConsents = raw == null
        ? []
        : [
            for (final c in jsonDecode(raw) as List)
              (c as Map).cast<String, Object?>(),
          ];
  }

  /// Records the choices a person made about how their data is used, such
  /// as `{'analytics': true, 'marketing_email': false}`, as consent receipts
  /// the Nigeria Data Protection Act asks you to keep. Returns each receipt
  /// with a link the person can open, or null when offline; the choices are
  /// then kept and sent with the next flush.
  Future<List<Map<String, Object?>>?> recordConsent(
    Map<String, bool> purposes, {
    String? language,
  }) async {
    if (!canCollect) return null;
    final body = <String, Object?>{
      'installId': _installId,
      'userId': ?_userId,
      'purposes': purposes,
      'language': ?language,
    };
    await flush(force: true);
    final response = await _transport
        .post(_url('/v1/consent'), _headers, jsonEncode(body))
        .then<TransportResponse?>((r) => r)
        .catchError((Object _) => null, test: (e) => e is TransportException);
    if (response?.status == 200) {
      final receipts = (jsonDecode(response!.body) as Map)['receipts'];
      return [
        for (final r in receipts as List? ?? const [])
          (r as Map).cast<String, Object?>(),
      ];
    }
    if (response?.status == 400) return const [];
    final pending = await _consents();
    pending.add(body);
    while (pending.length > 20) {
      pending.removeAt(0);
    }
    await _store.write(_consentsKey, jsonEncode(pending));
    return null;
  }

  /// Checks the device and the app with [checks], gets a one-time challenge
  /// from FT.Engage, adds the attestation [token] gives, and reports it. At
  /// most once a day unless [force]. Tracks `app.integrity` when the risk band
  /// changes.
  Future<IntegrityResult?> checkIntegrity({
    required String platform,
    required List<String> Function() checks,
    IntegrityTokenProvider? token,
    bool force = false,
  }) async {
    final transport = _transport;
    if (transport is! ReadTransport || !canCollect) return null;
    final now = _clock.now().millisecondsSinceEpoch;
    final last = int.tryParse(await _store.read(_integrityAtKey) ?? '') ?? 0;
    if (!force && now - last < 86400000) return null;
    await flush(force: true);
    final found = <String>{...checks()}.toList();
    var risk = riskOf(found);
    var verified = false;
    try {
      final challenge = await (transport as ReadTransport).get(
        _url(
          '/v1/integrity/challenge',
        ).replace(queryParameters: {'installId': _installId}),
        _headers,
      );
      if (challenge.status != 200) return null;
      final nonce =
          (jsonDecode(challenge.body) as Map<String, Object?>)['nonce']!
              as String;
      Map<String, Object?>? attestation;
      if (token != null) {
        try {
          attestation = await token(nonce);
        } on Object {
          attestation = null;
        }
      }
      final sent = await transport.post(
        _url('/v1/integrity'),
        _headers,
        jsonEncode({
          'installId': _installId,
          'platform': platform,
          'nonce': nonce,
          'checks': found,
          'risk': risk,
          'sdkVersion': sdkVersion,
          'token': ?attestation,
        }),
      );
      if (sent.status == 200) {
        final reply = jsonDecode(sent.body) as Map<String, Object?>;
        risk = (reply['risk'] as num?)?.toInt() ?? risk;
        verified = reply['verified'] == true;
      }
    } on Object {
      return null;
    }
    final band = bandOf(risk);
    await _store.write(_integrityAtKey, '$now');
    if (await _store.read(_integrityBandKey) != band) {
      await _store.write(_integrityBandKey, band);
      await track(
        'app.integrity',
        props: {
          'risk': risk,
          'band': band,
          'checks': found.isEmpty ? 'none' : found.join(','),
          'verified': verified,
        },
      );
    }
    return IntegrityResult(
      risk: risk,
      band: band,
      checks: found,
      verified: verified,
    );
  }

  /// Reads the Edge AI manifest (`status` 403 when the project turned Edge
  /// AI off) or one model file. Used by [loadModels].
  Future<({int status, String? body})> fetchModels([
    String? name,
    int? version,
  ]) async {
    final transport = _transport;
    if (transport is! ReadTransport) return (status: 0, body: null);
    final path = name == null ? '/v1/models' : '/v1/models/$name/$version';
    final response = await (transport as ReadTransport).get(
      _url(path),
      _headers,
    );
    return (
      status: response.status,
      body: response.status == 200 ? response.body : null,
    );
  }

  Future<FlushResult> flush({
    bool force = false,
    bool fullBatchesOnly = false,
  }) {
    if (_screenRulesWanted) unawaited(refreshScreenRules());
    final running = _flushing;
    if (running != null) {
      if (fullBatchesOnly || !_flushingFullOnly) return running;
      return running.then((_) => flush(force: force));
    }
    _flushingFullOnly = fullBatchesOnly;
    final next = _flush(
      force,
      fullBatchesOnly,
    ).whenComplete(() => _flushing = null);
    _flushing = next;
    return next;
  }

  static const _amountsKey = 'ft_engage.replay.amounts';

  /// The project's switch to show amounts in replay. Amounts are hidden until
  /// the server says otherwise.
  bool get showAmounts => _showAmounts;
  bool _showAmounts = false;

  Future<void> _keepAmounts(String reply) async {
    var show = false;
    try {
      final body = jsonDecode(reply);
      show = body is Map && body['showAmounts'] == true;
    } on FormatException {
      show = false;
    }
    if (show == _showAmounts) return;
    _showAmounts = show;
    if (show) {
      await _store.write(_amountsKey, 'show');
    } else {
      await _store.delete(_amountsKey);
    }
  }

  Future<ReplayDelivery> postReplay(Map<String, Object?> chunk) async {
    if (!canCollect) return ReplayDelivery.dropped;
    try {
      final response = await _transport.post(
        _url('/v1/replay'),
        _headers,
        jsonEncode(chunk),
      );
      final status = response.status;
      if (status == 200) await _keepAmounts(response.body);
      if (status == 200) return ReplayDelivery.sent;
      if (status == 403) return ReplayDelivery.disabled;
      if (status == 400 || status == 409 || status == 413 || status == 422) {
        return ReplayDelivery.dropped;
      }
      return ReplayDelivery.retry;
    } on TransportException {
      return ReplayDelivery.retry;
    }
  }

  /// Sends one masked replay frame. Returns the status, or null when offline.
  Future<int?> postFrame(Map<String, Object?> frame) async {
    if (!canCollect) return 403;
    try {
      final response = await _transport.post(
        _url('/v1/replay/frames'),
        _headers,
        jsonEncode(frame),
      );
      return response.status;
    } on TransportException {
      return null;
    }
  }

  Future<void> forget() async {
    _timer?.cancel();
    await _queue.clear();
    for (final key in [
      _installKey,
      _userKey,
      _consentKey,
      _registerKey,
      _identifyKey,
      _logoutKey,
      _attributionKey,
      _linkQueueKey,
      SessionTracker.storageKey,
      InAppEngine.messagesKey,
      InAppEngine.historyKey,
      InAppEngine.closedKey,
      _integrityAtKey,
      _integrityBandKey,
      _consentsKey,
      _appLookKey,
    ]) {
      await _store.delete(key);
    }
    await links.forget();
    await _forgetSlots();
    _pendingRegister = null;
    _pendingIdentify = null;
    _pendingLogout = false;
    _userId = null;
    _consent = ConsentState.unknown;
    _installId = _ids.install();
    await _store.write(_installKey, _installId);
    await _store.delete(deviceSecretKey);
    _deviceSecret = await keptDeviceSecret(_store);
  }

  void close() {
    _timer?.cancel();
    _slotsTimer?.cancel();
  }

  Map<String, String> get _headers => {
    'content-type': 'application/json',
    'authorization': 'Bearer ${config.publicKey}',
    'x-engage-app': ?config.appId,
    deviceSecretHeader: _deviceSecret,
  };

  Uri _url(String path) => config.endpoint.replace(
    path: '${config.endpoint.path.replaceAll(RegExp(r'/+$'), '')}$path',
  );

  FlushResult _result(int sent, int dropped, int? status) => FlushResult(
    sent: sent,
    dropped: dropped,
    pending: _queue.length,
    retryAt: _retryAt,
    lastStatus: status,
  );

  void _fail() {
    _failures += 1;
    final seconds = min(
      _maxBackoff.inSeconds,
      _baseBackoff.inSeconds * pow(2, _failures - 1).toInt(),
    );
    _retryAt = _clock.now().add(Duration(seconds: seconds));
  }

  bool _syncOff = false;

  /// One flush as Sync requests. Null when the server has no Sync, so the
  /// caller falls back to the REST calls.
  Future<FlushResult?> _syncFlush(bool fullBatchesOnly) async {
    var sent = 0;
    var dropped = 0;
    int? status;
    for (var round = 0; round < 20; round++) {
      final register = _pendingRegister;
      final identify = _pendingIdentify;
      final logout = _pendingLogout;
      final consents = (await _consents()).take(20).toList();
      final issues = _pendingIssues.take(10).toList();
      var taken = await _queue.head(config.batchSize);
      while (taken.rawCount > 0 && taken.events.isEmpty) {
        await _queue.removeFirst(taken.rawCount);
        taken = await _queue.head(config.batchSize);
      }
      final sendEvents =
          taken.events.isNotEmpty &&
          !(fullBatchesOnly && taken.rawCount < config.batchSize);
      if (register == null &&
          identify == null &&
          !logout &&
          consents.isEmpty &&
          issues.isEmpty &&
          !sendEvents) {
        break;
      }
      final input = <String, Object?>{
        'installId': _installId,
        'register': ?register,
        if (logout) 'logout': true,
        'identify': ?identify,
        if (consents.isNotEmpty) 'consents': consents,
        if (issues.isNotEmpty) 'issues': issues,
        if (sendEvents)
          'events': {
            'sentAt': _clock.now().toUtc().toIso8601String(),
            'events': taken.events,
          },
      };
      final TransportResponse response;
      try {
        response = await _transport.post(
          _url('/v1/graphql'),
          _headers,
          jsonEncode({
            'id': syncOperation,
            'variables': {'input': input},
          }),
        );
      } on TransportException {
        _fail();
        return _result(sent, dropped, null);
      }
      status = response.status;
      final answer = readSyncAnswer(response.status, response.body);
      if (answer == null) {
        _syncOff = true;
        return null;
      }
      if (answer.failed) {
        _fail();
        return _result(sent, dropped, status);
      }
      if (answer.register && identical(_pendingRegister, register)) {
        _pendingRegister = null;
        await _store.delete(_registerKey);
      }
      if (answer.logout && logout) {
        _pendingLogout = false;
        await _store.delete(_logoutKey);
      }
      final refused = answer.identityRefused;
      if (refused != null && identify != null) {
        await _refuseIdentity(identify, refused);
      } else if (answer.identify && identical(_pendingIdentify, identify)) {
        _pendingIdentify = null;
        await _store.delete(_identifyKey);
      }
      if (answer.consents > 0) {
        final all = await _consents();
        all.removeRange(0, min(answer.consents, all.length));
        await _store.write(_consentsKey, jsonEncode(all));
      }
      if (answer.issues > 0) {
        _pendingIssues.removeRange(
          0,
          min(answer.issues, _pendingIssues.length),
        );
        await _store.write(_issuesKey, jsonEncode(_pendingIssues));
      }
      if (answer.events) {
        if (answer.eventsStatus == 200) {
          sent += taken.events.length;
        } else {
          dropped += taken.events.length;
        }
        await _queue.removeFirst(taken.rawCount);
      }
      if (answer.stoppedStatus != null) {
        _fail();
        return _result(sent, dropped, answer.stoppedStatus);
      }
    }
    _failures = 0;
    _retryAt = null;
    return _result(sent, dropped, status);
  }

  Future<FlushResult> _flush(bool force, bool fullBatchesOnly) async {
    if (!canCollect) return _result(0, 0, null);
    final retryAt = _retryAt;
    if (!force && retryAt != null && _clock.now().isBefore(retryAt)) {
      return _result(0, 0, null);
    }
    if (config.sync && !_syncOff) {
      final synced = await _syncFlush(fullBatchesOnly);
      if (synced != null) return synced;
    }
    int? status;
    final register = _pendingRegister;
    if (register != null) {
      try {
        final response = await _transport.post(
          _url('/v1/register'),
          _headers,
          jsonEncode(register),
        );
        status = response.status;
        if (status == 200 || status == 400) {
          if (identical(_pendingRegister, register)) {
            _pendingRegister = null;
            await _store.delete(_registerKey);
          }
        } else {
          _fail();
          return _result(0, 0, status);
        }
      } on TransportException {
        _fail();
        return _result(0, 0, null);
      }
    }
    if (_pendingLogout) {
      try {
        final response = await _transport.post(
          _url('/v1/logout'),
          _headers,
          jsonEncode({'installId': _installId}),
        );
        status = response.status;
        if (status == 200 || status == 400 || status == 404) {
          _pendingLogout = false;
          await _store.delete(_logoutKey);
        } else {
          _fail();
          return _result(0, 0, status);
        }
      } on TransportException {
        _fail();
        return _result(0, 0, null);
      }
    }
    final identify = _pendingIdentify;
    if (identify != null) {
      try {
        final response = await _transport.post(
          _url('/v1/identify'),
          _headers,
          jsonEncode(identify),
        );
        status = response.status;
        final refused = _identityError(response);
        if (refused != null) {
          await _refuseIdentity(identify, refused);
        } else if (status == 200 || status == 400) {
          if (identical(_pendingIdentify, identify)) {
            _pendingIdentify = null;
            await _store.delete(_identifyKey);
          }
        } else {
          _fail();
          return _result(0, 0, status);
        }
      } on TransportException {
        _fail();
        return _result(0, 0, null);
      }
    }
    final consents = await _consents();
    while (consents.isNotEmpty) {
      try {
        final response = await _transport.post(
          _url('/v1/consent'),
          _headers,
          jsonEncode(consents.first),
        );
        status = response.status;
        if (status == 200 || status == 400 || status == 404) {
          consents.removeAt(0);
          await _store.write(_consentsKey, jsonEncode(consents));
        } else {
          _fail();
          return _result(0, 0, status);
        }
      } on TransportException {
        _fail();
        return _result(0, 0, null);
      }
    }
    while (_pendingIssues.isNotEmpty) {
      try {
        final response = await _transport.post(
          _url('/v1/issues'),
          _headers,
          jsonEncode(_pendingIssues.first),
        );
        status = response.status;
        if (status == 200 || status == 201 || status == 400 || status == 404) {
          _pendingIssues.removeAt(0);
          await _store.write(_issuesKey, jsonEncode(_pendingIssues));
        } else {
          _fail();
          return _result(0, 0, status);
        }
      } on TransportException {
        _fail();
        return _result(0, 0, null);
      }
    }
    var sent = 0;
    var dropped = 0;
    while (true) {
      final taken = await _queue.head(config.batchSize);
      if (taken.rawCount == 0 ||
          (fullBatchesOnly && taken.rawCount < config.batchSize)) {
        break;
      }
      final batch = taken.events;
      if (batch.isEmpty) {
        await _queue.removeFirst(taken.rawCount);
        continue;
      }
      try {
        final response = await _transport.post(
          _url('/v1/events'),
          _headers,
          jsonEncode({
            'sentAt': _clock.now().toUtc().toIso8601String(),
            'events': batch,
          }),
        );
        status = response.status;
        if (status == 200) {
          sent += batch.length;
        } else if (status == 400 || status == 422) {
          dropped += batch.length;
        } else {
          _fail();
          return _result(sent, dropped, status);
        }
        await _queue.removeFirst(taken.rawCount);
        _failures = 0;
        _retryAt = null;
      } on TransportException {
        _fail();
        return _result(sent, dropped, null);
      }
    }
    _failures = 0;
    _retryAt = null;
    return _result(sent, dropped, status);
  }
}
