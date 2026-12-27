import 'dart:async';
import 'dart:convert';

import 'clock.dart';
import 'engage_action.dart';
import 'in_app_calm.dart';
import 'in_app_design.dart';
import 'storage.dart';

enum InAppLayout { modal, banner }

/// An id a slot can have.
final inAppSlotId = RegExp(r'^[a-z][a-z0-9_]{0,39}$');

/// Where an in-app message sits on the screen.
enum InAppPosition { top, center, bottom }

/// The parts of an in-app message, drawn in the order the console set.
enum InAppPart { image, title, body, button }

/// A message to show inside the app, as the server sent it.
class InAppMessage {
  const InAppMessage({
    required this.id,
    required this.triggerEvent,
    required this.layout,
    required this.title,
    required this.body,
    this.triggerScreen,
    this.buttonLabel,
    this.actionUrl,
    this.delay = Duration.zero,
    this.maxShows = 1,
    this.minHoursBetween = 24,
    this.updatedAt,
    InAppPosition? position,
    this.imageUrl,
    List<InAppPart>? parts,
    this.direct = false,
    this.design,
    this.priority = 50,
    this.holdout = false,
    this.slot,
    this.essential = false,
  }) : _position = position,
       _parts = parts;

  final String id;
  final String triggerEvent;
  final String? triggerScreen;
  final InAppLayout layout;
  final String title;
  final String body;
  final String? buttonLabel;
  final String? actionUrl;
  final Duration delay;
  final int maxShows;
  final int minHoursBetween;
  final DateTime? updatedAt;
  final InAppPosition? _position;
  final List<InAppPart>? _parts;

  /// An https image to show, when the message has one.
  final String? imageUrl;

  /// A reply to a problem this person just reported. Shown as soon as it
  /// arrives instead of waiting for its trigger.
  final bool direct;

  /// The version 2 design, when the server sent one this version understands.
  /// Without it, draw the plain card from [title], [body], [imageUrl] and
  /// [buttonLabel].
  final InAppDesign? design;

  /// 0 to 100. Higher is offered first; equal priorities go to the most
  /// recently updated message.
  final int priority;

  /// True when this person is in the holdout: they would see the message but
  /// are held back, so its lift can be measured. Never draw it.
  final bool holdout;

  /// The place inside your screens this message fills, instead of showing
  /// over the app.
  final String? slot;

  /// Not a promotion: never held back, and not counted towards the daily
  /// pop-up limit.
  final bool essential;

  /// What tapping a plain message's button does.
  EngageAction? get plainAction => EngageAction.fromLink(actionUrl);

  /// Where the message sits: as set in the console, or the middle for a
  /// modal and the top for a banner.
  InAppPosition get position =>
      _position ??
      (layout == InAppLayout.modal ? InAppPosition.center : InAppPosition.top);

  /// The parts to draw, in order. The title and body are always there; the
  /// image and button only when the message has them.
  List<InAppPart> get parts {
    final hasImage = imageUrl != null;
    final hasButton = (buttonLabel ?? '').isNotEmpty;
    final order = _parts ?? InAppPart.values;
    final out = [
      for (final p in order)
        if ((p != InAppPart.image || hasImage) &&
            (p != InAppPart.button || hasButton))
          p,
    ];
    for (final p in const [InAppPart.title, InAppPart.body]) {
      if (!out.contains(p)) out.add(p);
    }
    return out;
  }

  static String? _image(Object? raw) {
    if (raw is! String) return null;
    final uri = Uri.tryParse(raw);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? raw
        : null;
  }

  static String? _slot(Object? raw) =>
      raw is String && inAppSlotId.hasMatch(raw) ? raw : null;

  static InAppMessage? tryParse(Object? raw) {
    try {
      final j = raw! as Map<String, dynamic>;
      final trigger = j['trigger'] as Map<String, dynamic>;
      return InAppMessage(
        id: j['id'] as String,
        triggerEvent: trigger['event'] as String,
        triggerScreen: trigger['screen'] as String?,
        layout: j['layout'] == 'banner'
            ? InAppLayout.banner
            : InAppLayout.modal,
        title: j['title'] as String,
        body: j['body'] as String,
        buttonLabel: j['buttonLabel'] as String?,
        actionUrl: j['actionUrl'] as String?,
        delay: Duration(seconds: (j['delaySeconds'] as int? ?? 0).clamp(0, 60)),
        maxShows: (j['maxShows'] as int? ?? 1).clamp(1, 20),
        minHoursBetween: (j['minHoursBetween'] as int? ?? 24).clamp(0, 720),
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
        position: InAppPosition.values
            .where((p) => p.name == j['position'])
            .firstOrNull,
        imageUrl: _image(j['imageUrl']),
        parts: j['blocks'] is List
            ? [
                for (final b in j['blocks'] as List)
                  ...InAppPart.values.where((p) => p.name == b),
              ]
            : null,
        direct: j['direct'] == true,
        design: InAppDesign.tryParse(j['design']),
        priority: (j['priority'] as int? ?? 50).clamp(0, 100),
        holdout: j['holdout'] == true,
        slot: _slot(j['slot']),
        essential: j['essential'] == true,
      );
    } on Object {
      return null;
    }
  }
}

typedef InAppTrack =
    Future<void> Function(String name, {Map<String, Object?> props});

/// Decides on the device which in-app message to show and when.
///
/// The live messages are fetched from the server and kept on the device, so
/// they still appear offline. When an event matches a message's trigger, and
/// the person has seen it fewer than `maxShows` times and not within
/// `minHoursBetween`, the message is offered on [due] after its delay. Only
/// one message is on screen at a time. What the person does is reported as
/// `inapp.shown`, `inapp.clicked` and `inapp.dismissed`.
class InAppEngine {
  InAppEngine({
    required KeyValueStore store,
    required Clock clock,
    required InAppTrack track,
    required Future<String?> Function() fetch,
    this.refreshEvery = const Duration(minutes: 5),
    Future<Object?> Function()? session,
    bool Function()? consented,
  }) : _session = session,
       _consented = consented,
       _store = store,
       _clock = clock,
       _track = track,
       _fetch = fetch,
       _calm = InAppCalm(store, clock);

  static const messagesKey = 'ft_engage.in_app.messages';
  static const historyKey = 'ft_engage.in_app.history';
  static const heldKey = 'ft_engage.in_app.held';
  static const closedKey = 'ft_engage.in_app.closed';

  final InAppCalm _calm;
  final StreamController<InAppMessage> _withdrawn = StreamController.broadcast();
  InAppMessage? _showing;

  final KeyValueStore _store;
  final Clock _clock;
  final InAppTrack _track;
  final Future<String?> Function() _fetch;
  final Duration refreshEvery;

  /// The current session, so a view of a message in a slot is reported once
  /// per session.
  final Future<Object?> Function()? _session;

  /// False when the person has not agreed or said no: a slot then draws
  /// nothing.
  final bool Function()? _consented;
  final Set<void Function()> _changes = {};
  final Map<String, Object?> _viewed = {};
  Set<String> _closed = {};
  int _turn = 0;
  late final StreamController<InAppMessage> _due = StreamController.broadcast(
    onListen: () => scheduleMicrotask(_offerParked),
  );

  List<InAppMessage> _messages = const [];
  Map<String, ({int shows, DateTime last})> _history = {};
  Set<String> _held = {};
  DateTime? _fetchedAt;
  String? _onScreen;
  bool _waiting = false;

  /// A message that came due before anything could draw it. An app starts the
  /// SDK before its first screen, so this is common at launch.
  InAppMessage? _parked;

  /// Events that matched nothing, with their screen and time, so a message
  /// that arrives moments later can still answer them.
  final Map<String, ({String? screen, DateTime at})> _unanswered = {};
  static const _answerWithin = Duration(seconds: 30);

  Stream<InAppMessage> get due => _due.stream;
  List<InAppMessage> get messages => List.unmodifiable(_messages);

  /// A message on screen that must be taken down, because the person reached
  /// a marked screen.
  Stream<InAppMessage> get withdrawn => _withdrawn.stream;

  /// Screens where nothing shows, besides those marked in the console. Use
  /// the names your app reports as screens.
  set sensitiveScreens(Set<String> screens) =>
      _quieten(() => _calm.appScreens = {...screens});

  /// The person is now on [screen].
  void screenChanged(String screen) => _quieten(() => _calm.screen = screen);

  /// A payment just failed: promotions wait if the console says so.
  Future<void> paymentFailed() async {
    await _calm.paymentFailed();
    changed();
  }

  void _quieten(void Function() change) {
    final was = _calm.sensitive;
    change();
    if (was == _calm.sensitive) return;
    final showing = _showing;
    if (_calm.sensitive && showing != null) {
      _showing = null;
      _onScreen = null;
      if (!_withdrawn.isClosed) _withdrawn.add(showing);
    }
    scheduleMicrotask(changed);
  }

  /// Reads the messages and history kept from earlier runs.
  Future<void> load() async {
    final kept = await _store.read(messagesKey);
    _messages = _parse(kept) ?? const [];
    _calm.read(kept);
    await _calm.load();
    try {
      final raw = await _store.read(historyKey);
      final Map<String, dynamic> json = raw == null
          ? const <String, dynamic>{}
          : jsonDecode(raw) as Map<String, dynamic>;
      _history = {
        for (final e in json.entries)
          e.key: (
            shows: (e.value as Map<String, dynamic>)['shows'] as int,
            last: DateTime.parse(e.value['last'] as String),
          ),
      };
    } on Object {
      _history = {};
    }
    try {
      final raw = await _store.read(heldKey);
      _held = raw == null ? {} : {...(jsonDecode(raw) as List).cast<String>()};
    } on Object {
      _held = {};
    }
    try {
      final raw = await _store.read(closedKey);
      _closed = raw == null
          ? {}
          : {...(jsonDecode(raw) as List).cast<String>()};
    } on Object {
      _closed = {};
    }
  }

  /// Fetches the live messages, at most once per [refreshEvery] unless
  /// [force]d. A failed fetch keeps the messages already known.
  Future<void> refresh({bool force = false}) async {
    final now = _clock.now();
    final last = _fetchedAt;
    if (!force && last != null && now.difference(last) < refreshEvery) return;
    _fetchedAt = now;
    final turn = ++_turn;
    final body = await _fetch();
    final parsed = _parse(body);
    // An answer that arrives after a newer request's is out of date.
    if (turn != _turn) return;
    if (parsed == null) {
      // Nothing was learned, so the next call may try again at once.
      _fetchedAt = last;
      return;
    }
    _messages = parsed;
    _calm.read(body);
    final feed = jsonDecode(body!) as Map<String, dynamic>;
    await _store.write(
      messagesKey,
      jsonEncode({'messages': feed['messages'], 'calm': ?feed['calm']}),
    );
    changed();
    _offerDirect();
    _answerRecent();
  }

  /// Called when the messages change, for what stays on screen such as a
  /// slot. Returns a function that stops it.
  void Function() onChange(void Function() listener) {
    _changes.add(listener);
    return () => _changes.remove(listener);
  }

  /// Tells slots to look again, for example after consent changed.
  void changed() {
    for (final listener in _changes.toList()) {
      listener();
    }
  }

  /// The message that fills [slot] now: the highest priority one the person
  /// has not closed, ties going to the most recently updated. It has no
  /// trigger or show limit. Held-back messages are reported once and passed
  /// over.
  InAppMessage? slotMessage(String slot) {
    if (_consented?.call() == false) return null;
    final never = DateTime.utc(0);
    final matching =
        [
          for (final m in _messages)
            if (m.slot == slot &&
                (m.design?.layout == InAppDesignLayout.banner ||
                    m.design?.layout == InAppDesignLayout.carousel) &&
                !_closed.contains(m.id) &&
                _calm.allowsSlot(essential: m.essential))
              m,
        ]..sort((a, b) {
          final byPriority = b.priority.compareTo(a.priority);
          return byPriority != 0
              ? byPriority
              : (b.updatedAt ?? never).compareTo(a.updatedAt ?? never);
        });
    for (final m in matching) {
      if (!m.holdout) return m;
      unawaited(_hold(m));
    }
    return null;
  }

  /// A slot's message came into view. Reported once per session.
  Future<void> slotShown(InAppMessage m) async {
    final session = await _session?.call();
    if (_viewed.containsKey(m.id) && _viewed[m.id] == session) return;
    _viewed[m.id] = session;
    await _report('inapp.shown', m);
  }

  /// The person tapped something in a slot's message.
  Future<void> slotTapped(InAppMessage m, {String? button}) =>
      _report('inapp.clicked', m, {'button': ?button});

  /// A slot's message was closed: it is not offered again. [tapped] when a
  /// tap was already reported.
  Future<void> slotClosed(InAppMessage m, {bool tapped = false}) async {
    if (!_closed.add(m.id)) return;
    changed();
    await _store.write(closedKey, jsonEncode(_closed.toList()));
    if (!tapped) await _report('inapp.dismissed', m);
  }

  void _offerDirect() {
    if (_onScreen != null || _waiting || _due.isClosed) return;
    final now = _clock.now();
    final pick = _messages
        .where((m) => m.direct && m.slot == null && _allowed(m, now))
        .firstOrNull;
    if (pick != null) _offer(pick);
  }

  /// Hands [m] to whatever draws messages, or keeps it until something does.
  /// The screen counts as taken only when the message was handed over.
  void _offer(InAppMessage m) {
    if (_due.hasListener) {
      _onScreen = m.id;
      _showing = m;
      _due.add(m);
      return;
    }
    final kept = _parked;
    if (kept == null || m.priority > kept.priority) _parked = m;
  }

  void _offerParked() {
    final kept = _parked;
    if (kept == null || _onScreen != null || _waiting || !_due.hasListener) {
      return;
    }
    _parked = null;
    // It may have been paused or changed since.
    final m = _messages.where((m) => m.id == kept.id).firstOrNull;
    if (m != null && _allowed(m, _clock.now())) _offer(m);
  }

  void _answerRecent() {
    final now = _clock.now();
    for (final e in {..._unanswered}.entries) {
      if (now.difference(e.value.at) > _answerWithin) {
        _unanswered.remove(e.key);
      } else {
        _match(e.key, e.value.screen, e.value.at);
      }
    }
  }

  /// Shows Edge AI help for the error the person keeps hitting, built on
  /// the device so it works offline. Each kind of help shows at most once a
  /// day.
  void offerHelp(String code, ({String title, String body}) help) {
    if (_onScreen != null ||
        _waiting ||
        !_due.hasListener ||
        _calm.sensitive) {
      return;
    }
    final id = 'help_$code';
    final seen = _history[id];
    if (seen != null &&
        _clock.now().difference(seen.last) < const Duration(hours: 24)) {
      return;
    }
    _offer(
      InAppMessage(
        id: id,
        essential: true,
        triggerEvent: 'ui.struggle',
        layout: InAppLayout.banner,
        position: InAppPosition.bottom,
        parts: const [InAppPart.title, InAppPart.body],
        title: help.title,
        body: help.body,
      ),
    );
  }

  /// Call for every tracked event. Offers at most one matching message.
  void onEvent(String name, String? screen) {
    if (screen != null) screenChanged(screen);
    if (name.startsWith('inapp.')) return;
    unawaited(
      _calm.note(name).then((moved) {
        if (moved) changed();
      }),
    );
    _match(name, screen, _clock.now());
  }

  /// Offers a message for an event that happened [at]. Kept apart from
  /// [onEvent] so an event answered late does not move the screen back or
  /// start a payment hold again.
  void _match(String name, String? screen, DateTime at) {
    if (_onScreen != null || _waiting) return;
    final now = _clock.now();
    final candidates =
        [
          for (final m in _messages)
            if (m.slot == null &&
                m.triggerEvent == name &&
                (m.triggerScreen == null || m.triggerScreen == screen) &&
                _allowed(m, now))
              m,
        ]..sort((a, b) {
          final byPriority = b.priority.compareTo(a.priority);
          return byPriority != 0
              ? byPriority
              : (b.updatedAt ?? now).compareTo(a.updatedAt ?? now);
        });
    // A held-back message is reported and passed over for the next one.
    for (final m in candidates) {
      if (m.holdout) unawaited(_hold(m));
    }
    final pick = candidates.where((m) => !m.holdout).firstOrNull;
    if (pick == null) {
      if (_unanswered.length < 50 || _unanswered.containsKey(name)) {
        _unanswered[name] = (screen: screen, at: at);
      }
      return;
    }
    _unanswered.remove(name);
    _waiting = true;
    Future<void>.delayed(pick.delay, () {
      _waiting = false;
      if (_onScreen != null || _due.isClosed || !_popupAllowed(pick)) return;
      _offer(pick);
    });
  }

  /// The person is in the holdout for [m]: nothing is shown, and `inapp.held`
  /// is reported the first time only, so the held group can be counted.
  Future<void> _hold(InAppMessage m) async {
    if (!_held.add(m.id)) return;
    await _store.write(heldKey, jsonEncode(_held.toList()));
    await _report('inapp.held', m);
  }

  bool _popupAllowed(InAppMessage m) =>
      _calm.allowsPopup(essential: m.essential);

  bool _allowed(InAppMessage m, DateTime now) {
    if (m.slot == null && !_popupAllowed(m)) return false;
    final seen = _history[m.id];
    if (seen == null) return true;
    if (seen.shows >= m.maxShows) return false;
    return now.difference(seen.last) >= Duration(hours: m.minHoursBetween);
  }

  /// The person saw [m]. Counts towards its limits.
  Future<void> shown(InAppMessage m) async {
    if (!m.essential && m.slot == null) await _calm.popupShown();
    final seen = _history[m.id];
    _history[m.id] = (shows: (seen?.shows ?? 0) + 1, last: _clock.now());
    await _store.write(
      historyKey,
      jsonEncode({
        for (final e in _history.entries)
          e.key: {
            'shows': e.value.shows,
            'last': e.value.last.toIso8601String(),
          },
      }),
    );
    await _report('inapp.shown', m);
  }

  /// The person tapped the button of [m]. Frees the screen for the next one.
  Future<void> clicked(InAppMessage m) => _close('inapp.clicked', m);

  /// What drew [m] went away before the person answered. Frees the screen
  /// without reporting anything.
  void release(InAppMessage m) {
    if (_onScreen != m.id) return;
    _onScreen = null;
    _showing = null;
  }

  /// The person closed [m] without tapping. Frees the screen.
  Future<void> dismissed(InAppMessage m) => _close('inapp.dismissed', m);

  Future<void> _close(String name, InAppMessage m) async {
    if (_onScreen == m.id) {
      _onScreen = null;
      _showing = null;
    }
    await _report(name, m);
  }

  Future<void> _report(
    String name,
    InAppMessage m, [
    Map<String, Object?> props = const {},
  ]) async {
    try {
      await _track(name, props: {'message': m.id, ...props});
    } on Object {
      return;
    }
  }

  Future<void> forget() async {
    _messages = const [];
    _history = {};
    _held = {};
    _onScreen = null;
    _showing = null;
    _parked = null;
    _unanswered.clear();
    await _calm.forget();
    _closed = {};
    _viewed.clear();
    _turn++;
    changed();
    await _store.delete(messagesKey);
    await _store.delete(historyKey);
    await _store.delete(heldKey);
    await _store.delete(closedKey);
  }

  Future<void> dispose() async {
    await _withdrawn.close();
    await _due.close();
  }

  List<InAppMessage>? _parse(String? body) {
    if (body == null) return null;
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      return [
        for (final raw in json['messages'] as List<dynamic>)
          ?InAppMessage.tryParse(raw),
      ];
    } on Object {
      return null;
    }
  }
}
