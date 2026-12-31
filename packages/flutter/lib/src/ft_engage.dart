import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'hive_storage.dart';
import 'install_source.dart';
import 'insights/engage_navigator_observer.dart';
import 'insights/replay_recorder.dart';
import 'integrity_checks.dart';
import 'network.dart';
import 'push_source.dart';

class FtEngage with WidgetsBindingObserver {
  bool _pushButtons = false;
  KeyValueStore? _store;

  FtEngage._(
    this.client,
    this._pushSource,
    this._platform,
    this._appVersion,
    this.insights,
    this.replay, {
    String? timezone,
    this.sessions,
    this.inApp,
  }) : _timezone = timezone;

  final EngageClient client;
  final InsightsRecorder? insights;
  final ReplayRecorder? replay;
  int navigationEpoch = 0;
  late final NavigatorObserver navigatorObserver = EngageNavigatorObserver(
    this,
  );
  final PushSource? _pushSource;
  final String? _platform;
  final String? _appVersion;
  String? _deviceModel;
  InstallDates? _installDates;
  String? _appId;
  final String? _timezone;
  final SessionTracker? sessions;

  /// Decides when to show in-app messages. Pair it with [EngageInApp] to
  /// draw them. `null` when `inAppMessages` is off.
  final InAppEngine? inApp;
  PushState? _lastPush;
  StreamSubscription<void>? _pushChanges;
  final List<StreamSubscription<Map<String, Object?>>> _pushReceipts = [];
  bool _observing = false;

  static Future<FtEngage> init({
    required String publicKey,
    required Uri endpoint,
    Uri? liveEndpoint,
    bool requireConsent = false,
    String? appVersion,
    String? appId,
    String? timezone,
    Duration? sessionTimeout = const Duration(minutes: 30),
    bool inAppMessages = true,
    PushSource? pushSource,
    Transport? transport,
    EngageStorage? storage,
    Duration? flushInterval = const Duration(seconds: 30),
    bool observeLifecycle = true,
    String? platformOverride,
    InsightsConfig? insights,
    ReplayConfig? replay,
    bool ai = false,
    bool integrity = false,
    IntegrityTokenProvider? integrityToken,
    bool pushButtons = false,
    bool installSource = true,
    bool probableMatching = true,
    bool encrypt = true,
    bool shareDesign = true,
    bool requireSealed = false,
    List<String> pinnedServerKeys = const [],
  }) async {
    WidgetsFlutterBinding.ensureInitialized();
    final store = storage ?? await HiveStorage.open();
    final client = await EngageClient.create(
      config: EngageConfig(
        publicKey: publicKey,
        endpoint: endpoint,
        liveEndpoint: liveEndpoint,
        requireConsent: requireConsent,
        flushInterval: flushInterval,
        appVersion: appVersion,
        appId: appId,
        probableMatching: probableMatching,
        renderer: inAppMessages ? 4 : null,
        shareDesign: shareDesign,
        seal: SealPolicy(
          requireSealed: requireSealed,
          pinnedServerKeys: pinnedServerKeys,
        ),
      ),
      transport:
          transport ??
          (encrypt
              ? SealedTransport(HttpTransport(), endpoint: endpoint)
              : HttpTransport()),
      storage: store,
    );
    final platform = platformOverride ?? _detectPlatform();
    final sessions = sessionTimeout == null
        ? null
        : SessionTracker(
            store: store,
            clock: const SystemClock(),
            timeout: sessionTimeout,
            track: client.track,
          );
    final recorder = replay == null
        ? null
        : ReplayRecorder(
            buffer: ReplayBuffer(
              config: replay,
              send: client.postReplay,
              installId: () => client.installId,
              platform: platform,
            ),
            frames: replay.frames == null
                ? null
                : FrameUploader(
                    store: store,
                    clock: const SystemClock(),
                    post: client.postFrame,
                    unmetered: onUnmeteredNetwork,
                    config: replay.frames!,
                  ),
          );
    final insightsConfig =
        insights ?? (replay == null && !ai ? null : const InsightsConfig());
    final instance = FtEngage._(
      client,
      pushSource,
      platform,
      appVersion,
      insightsConfig == null
          ? null
          : InsightsRecorder(
              config: insightsConfig,
              track: client.track,
              storage: store,
              listener: recorder,
            ),
      recorder,
      timezone: timezone,
      inApp: inAppMessages
          ? InAppEngine(
              store: store,
              clock: const SystemClock(),
              track: client.track,
              fetch: client.fetchInApp,
              session: sessions?.number,
              consented: () =>
                  client.canCollect && client.consent != ConsentState.denied,
            )
          : null,
      sessions: sessions,
    );
    instance.insights?.rules = client.screenRules;
    if (instance.insights != null) unawaited(client.refreshScreenRules());
    instance._pushButtons = pushButtons;
    instance._store = store;
    await instance.insights?.recover();
    if (observeLifecycle) instance._startObserving();
    if (pushSource is PushChanges) {
      instance._pushChanges = (pushSource as PushChanges).changes.listen(
        (_) => unawaited(instance._syncRegistration()),
        onError: (Object _) {},
      );
    }
    if (pushSource is PushReceipts) {
      final receipts = pushSource as PushReceipts;
      instance._pushReceipts
        ..add(
          receipts.received.listen(
            (data) => unawaited(client.pushReceived(data)),
            onError: (Object _) {},
          ),
        )
        ..add(
          receipts.opened.listen(
            (data) => unawaited(client.pushOpened(data)),
            onError: (Object _) {},
          ),
        );
    }
    await instance._syncRegistration();
    final inApp = instance.inApp;
    if (inApp != null) {
      await inApp.load();
      client.onTracked = inApp.onEvent;
      unawaited(inApp.refresh());
    }
    final recorderForAi = instance.insights;
    if (ai && recorderForAi != null) {
      recorderForAi.onHelp = instance.inApp?.offerHelp;
      unawaited(
        loadModels(
              FunctionModelSource(
                fetch: client.fetchModels,
                read: store.read,
                write: store.write,
                delete: store.delete,
              ),
            )
            .then((models) => recorderForAi.ai = models)
            .catchError((Object _) => null),
      );
    }
    await client.track('app.opened');
    await instance.sessions?.foreground();
    instance._integrityToken = integrityToken;
    if (integrity) {
      unawaited(instance.checkIntegrity().catchError((Object _) => null));
    }
    if (installSource && (platform == 'android' || platform == 'ios')) {
      unawaited(
        reportInstallSource(
          client,
          store,
          probable: probableMatching && platform == 'ios',
        ).catchError((Object _) {}),
      );
    }
    unawaited(client.retryLinks().catchError((Object _) {}));
    return instance;
  }

  static String? _detectPlatform() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => null,
    };
  }

  void _startObserving() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// Records an event. Pass [revenue] when the event earned money, for
  /// example `Revenue(250000, 'NGN')` for ₦2,500: the amount is in the
  /// smallest unit. It is kept apart from [props] so FT.Engage can total it.
  Future<void> track(
    String name, {
    Map<String, Object?> props = const {},
    String? screen,
    Revenue? revenue,
  }) => client.track(name, props: props, screen: screen, revenue: revenue);

  /// Says where a task of yours begins and ends, such as
  /// `taskStarted('renew_licence')`, so that FT.Engage can show where people
  /// stop in it. Name the task, never the person or what they typed.
  Future<void> taskStarted(String task) => client.taskStarted(task);

  Future<void> taskFinished(String task) => client.taskFinished(task);

  Future<void> taskFailed(String task) => client.taskFailed(task);

  void screen(String name) {
    insights?.screenViewed(name);
    inApp?.screenChanged(insights?.screen ?? name);
  }

  /// `ios`, `android` or `web`; null elsewhere.
  String? get platform => _platform;

  /// Sends the app's brand colours, type and shape for console previews.
  /// [EngageInApp] does this itself; `shareDesign: false` turns it off.
  Future<bool> reportAppLook(EngageAppLook look) => client.reportAppLook(look);

  /// Tells FT.Engage which screens your app can open, so the console offers
  /// them as destinations for in-app buttons, push messages and links:
  ///
  /// ```dart
  /// await engage.registerScreens(const [
  ///   EngageScreen(route: '/cards', name: 'Cards'),
  ///   EngageScreen(route: '/transfer/:id', name: 'Transfer'),
  /// ]);
  /// ```
  ///
  /// Safe to call on every start: an unchanged list is not sent again for a
  /// week, and offline it is kept and sent when the app is next opened.
  /// Returns true when the server has the list.
  Future<bool> registerScreens(List<EngageScreen> screens) =>
      client.registerScreens(screens);

  IntegrityTokenProvider? _integrityToken;

  /// Records the choices a person made about how their data is used, such
  /// as `{'analytics': true, 'marketing_email': false}`, as consent receipts.
  /// Returns each receipt with a link the person can open, or null when
  /// offline; the choices are then kept and sent with the next flush.
  /// The App Inbox for this person, or `null` when it cannot be read.
  Future<Inbox?> inbox() => client.inbox();

  /// Marks inbox messages read; the campaign counts them as read.
  Future<bool> markInboxRead(List<String> ids) => client.markInboxRead(ids);

  /// Removes inbox messages for this person, on every device.
  Future<bool> removeFromInbox(List<String> ids) => client.removeFromInbox(ids);

  Future<List<Map<String, Object?>>?> recordConsent(
    Map<String, bool> purposes, {
    String? language,
  }) => client.recordConsent(purposes, language: language);

  /// Checks the device and the app and reports a risk score to FT.Engage,
  /// with the attestation `integrityToken` gives. At most once a day unless
  /// [force]. Tracks `app.integrity` when the risk band changes.
  Future<IntegrityResult?> checkIntegrity({bool force = false}) {
    final platform = _platform;
    if (platform == null) return Future.value();
    return client.checkIntegrity(
      platform: platform,
      checks: deviceIntegrityChecks,
      token: _integrityToken,
      force: force,
    );
  }

  /// Explains an error the person sees, in plain words. Pass [model] to use
  /// a language model on the device (for example one your app already
  /// runs); otherwise the project's prepared help is used. Nothing leaves the
  /// device.
  Future<Explanation> explain(String message, {OnDeviceModel? model}) =>
      explainError(
        redactText(message, max: 200) ?? message,
        insights?.ai,
        model,
      );

  Future<void> identify(
    String userId, {
    String? userHash,
    DateTime? userHashExpiresAt,
    String? email,
    String? phone,
    Map<String, Object?> traits = const {},
    Map<MarketingChannel, bool> marketingConsent = const {},
  }) => client.identify(
    userId,
    userHash: userHash,
    userHashExpiresAt: userHashExpiresAt,
    email: email,
    phone: phone,
    traits: traits,
    marketingConsent: marketingConsent,
  );

  Future<void> logout() => client.logout();

  /// Reports a problem the person just hit, such as a failed sign in, and
  /// fetches any reply at once so it can be shown in the app. See
  /// [EngageClient.reportIssue].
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
    final delivered = await client.reportIssue(
      kind,
      code: code,
      message: message,
      screen: screen,
      httpStatus: httpStatus,
      requestId: requestId,
      attemptedEmail: attemptedEmail,
      attemptedPhone: attemptedPhone,
      props: props,
    );
    if (delivered) await inApp?.refresh(force: true);
    if (kind == IssueKind.paymentFailed) await inApp?.paymentFailed();
    return delivered;
  }

  Future<AttributionResult?> reportAttribution({
    String? referrer,
    String? appleToken,
  }) => client.reportAttribution(referrer: referrer, appleToken: appleToken);

  /// Called when the server refused the identity proof, with the reason. The
  /// app goes on sending anonymously; call [identify] again with a fresh
  /// `userHash`.
  set onIdentityRefused(void Function(String reason)? handler) =>
      client.onIdentityRefused = handler;

  Future<void> trackLinkOpened(Uri link) => client.trackLinkOpened(link);

  /// Tell FT.Engage the app was opened from [link] (a universal link or app
  /// link on your link domain) and find out where it leads. The answer also
  /// arrives through [onDeepLink]. Only `https` links count; offline, the link
  /// is kept and tried again on the next start.
  Future<EngageDeepLink?> handleLink(Uri link) => client.handleLink(link);

  /// Where links lead: the ones passed to [handleLink], and, once, the link
  /// that led to the install (`deferred` is true). A link that arrives before
  /// anything listens waits until something does.
  Stream<EngageDeepLink> get deepLinks => client.links.stream;

  /// Listens to [deepLinks]:
  ///
  /// ```dart
  /// engage.onDeepLink((l) => router.go(l.route ?? '/', extra: l.params));
  /// ```
  StreamSubscription<EngageDeepLink> onDeepLink(
    void Function(EngageDeepLink link) listener,
  ) => deepLinks.listen(listener);

  Future<void> setConsent(ConsentState state) async {
    await client.setConsent(state);
    if (state == ConsentState.denied) replay?.buffer.clear();
    inApp?.changed();
    if (state == ConsentState.granted) {
      await _syncRegistration(force: true);
      unawaited(inApp?.refresh(force: true) ?? Future<void>.value());
    }
  }

  Future<PushState> requestPushPermission() async {
    final Object? source = _pushSource;
    if (source is! PushPermission) return _lastPush ?? PushState.unknown;
    final state = await source.request();
    await _syncRegistration(force: true);
    return state;
  }

  Future<FlushResult> flush() => client.flush(force: true);

  Future<void> forget() async {
    _lastPush = null;
    replay?.buffer.clear();
    await client.forget();
    await inApp?.forget();
    final store = _store;
    if (store != null) await forgetInstallSource(store);
  }

  /// Chat with the app's team (chat v2), with its own key from the console. It shares this device and storage, works
  /// offline, and sends photos and voice notes. Show it with [EngageChatScreen.open].
  Future<FtEngageChat> chat(
    String chatKey, {
    String? userId,
    String? userHash,
    int? userHashExpiresAt,
    String? name,
    String? email,
  }) => FtEngageChat.start(
    chatKey: chatKey,
    endpoint: client.config.endpoint.toString(),
    liveEndpoint: client.config.liveEndpoint,
    store: _store,
    installId: client.installId,
    deviceSecret: client.deviceSecret,
    userId: userId,
    userHash: userHash,
    userHashExpiresAt: userHashExpiresAt,
    name: name,
    email: email,
    seal: client.config.seal,
  );

  void dispose() {
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    _observing = false;
    unawaited(_pushChanges?.cancel());
    _pushChanges = null;
    for (final subscription in _pushReceipts) {
      unawaited(subscription.cancel());
    }
    _pushReceipts.clear();
    insights?.dropZone();
    replay?.dispose();
    unawaited(inApp?.dispose() ?? Future<void>.value());
    client.close();
  }

  Future<String?> _deviceTimezone() async {
    final now = DateTime.now();
    return resolveTimezone(
      configured: _timezone,
      deviceName: _timezone == null
          ? await readDeviceTimezone() ?? now.timeZoneName
          : now.timeZoneName,
      offset: now.timeZoneOffset,
    );
  }

  Future<void> _syncRegistration({bool force = false}) async {
    final platform = _platform;
    if (platform == null) return;
    final push = await _pushSource?.read() ?? PushState.unknown;
    if (!force && push == _lastPush) return;
    _lastPush = push;
    final dates = _installDates ??= await readInstallDates();
    await client.register(
      RegisterInfo(
        platform: platform,
        appVersion: _appVersion,
        appId: _appId ??= await readAppId(),
        timezone: await _deviceTimezone(),
        locale: PlatformDispatcher.instance.locale.toLanguageTag(),
        deviceModel: _deviceModel ??= await readDeviceModel(),
        pushStatus: push.status,
        pushToken: push.token,
        pushButtons: _pushButtons,
        installedAt: dates.installed,
        appUpdatedAt: dates.updated,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        replay?.mark('fg');
        client.track('app.foregrounded');
        unawaited(sessions?.foreground() ?? Future<void>.value());
        unawaited(inApp?.refresh() ?? Future<void>.value());
        unawaited(client.retryScreens());
        _syncRegistration();
      case AppLifecycleState.paused:
        insights?.leaveScreen();
        unawaited(sessions?.background() ?? Future<void>.value());
        replay?.mark('bg');
        unawaited(replay?.buffer.flush() ?? Future<void>.value());
        client.track('app.backgrounded').then((_) => client.flush(force: true));
      default:
        break;
    }
  }
}
