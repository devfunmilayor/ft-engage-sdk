import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'clock.dart';
import 'edge_ai.dart';
import 'error_report.dart';
import 'field_policy.dart';
import 'screen_digest.dart';
import 'screen_rules.dart';
import 'screen_text.dart';
import 'storage.dart';
import 'trail.dart';

class InsightsConfig {
  const InsightsConfig({
    this.screens = true,
    this.taps = true,
    this.scroll = true,
    this.maxTapsPerScreen = 300,
    this.sampleRate = 1.0,
    this.rageTaps = 3,
    this.rageWindow = const Duration(seconds: 1),
    this.rageRadius = 48,
    this.sessionGap = const Duration(minutes: 30),
    this.normalizeScreens = true,
    this.screenName,
    this.forms = true,
    this.screenContent = true,
    this.contentInterval = const Duration(milliseconds: 1500),
    this.errors = true,
  }) : assert(sampleRate >= 0 && sampleRate <= 1, 'sampleRate is 0 to 1'),
       assert(rageTaps >= 2, 'a rage burst is at least 2 taps');

  final bool screens;
  final bool taps;
  final bool scroll;
  final int maxTapsPerScreen;
  final double sampleRate;
  final int rageTaps;
  final Duration rageWindow;
  final double rageRadius;
  final Duration sessionGap;
  final bool normalizeScreens;
  final String Function(String)? screenName;
  final bool forms;

  /// Reads what is on screen (title, text, buttons, fields, visible errors)
  /// and sends it, masked, as `screen.changed` when it changes.
  final bool screenContent;
  final Duration contentInterval;

  /// Reports uncaught errors as `app.error` with the trail that led to them.
  final bool errors;
}

class TapRecord {
  const TapRecord({
    required this.x,
    required this.y,
    required this.dead,
    required this.rage,
  });

  final double x;
  final double y;
  final bool dead;
  final bool rage;
}

abstract class InsightsListener {
  const InsightsListener();

  void sessionStarted(String sid) {}

  void screenChanged(String name) {}

  void tapped(TapRecord tap) {}

  /// Secret entry (a PIN pad, a secure field, a sensitive area) began inside
  /// [zone]. No position inside it is ever kept.
  void zoneStarted(SecureZone zone) {}

  /// Secret entry inside [zone] ended.
  void zoneEnded(SecureZone zone) {}

  void scrolled(double offset, double contentHeight) {}

  /// What is on screen changed meaningfully.
  void contentChanged() {}

  /// An error was shown to the person, or the app hit one, with its masked
  /// message.
  void errorShown(String message) {}
}

/// An area where secrets are entered, as a whole. Touches in it are recorded
/// as the area only, once when entry starts and once when it ends.
class SecureZone {
  const SecureZone(this.x, this.y, this.width, this.height);

  final int x;
  final int y;
  final int width;
  final int height;

  List<int> get wire => [x, y, width, height];

  @override
  bool operator ==(Object other) =>
      other is SecureZone &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);
}

class TapSample {
  const TapSample({
    required this.x,
    required this.y,
    required this.viewportWidth,
    required this.viewportHeight,
    this.dead = false,
    this.target,
    this.label,
    this.role,
  });

  final double x;
  final double y;
  final double viewportWidth;
  final double viewportHeight;
  final bool dead;
  final String? target;
  final String? label;
  final String? role;
}

typedef InsightTrack =
    Future<void> Function(
      String name, {
      Map<String, Object?> props,
      String? screen,
      DateTime? at,
    });

final _digits = RegExp(r'^\d+$');
final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);
final _hex = RegExp(r'^[0-9a-fA-F]{12,}$');
final _token = RegExp(r'^[A-Za-z0-9_-]{16,}$');

bool looksLikeId(String segment) {
  if (_digits.hasMatch(segment) ||
      _uuid.hasMatch(segment) ||
      _hex.hasMatch(segment)) {
    return true;
  }
  return _token.hasMatch(segment) &&
      segment.contains(RegExp(r'\d')) &&
      segment.contains(RegExp(r'[A-Za-z]'));
}

String normalizeScreenName(String name) {
  var path = name.trim();
  for (final cut in ['?', '#']) {
    final at = path.indexOf(cut);
    if (at >= 0) path = path.substring(0, at);
  }
  if (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return path
      .split('/')
      .map((s) => s.isNotEmpty && looksLikeId(s) ? ':id' : s)
      .join('/');
}

const _pendingKey = 'ft_engage.insights.pending';

class _Tap {
  const _Tap(this.at, this.x, this.y);

  final DateTime at;
  final double x;
  final double y;
}

class InsightsRecorder {
  InsightsRecorder({
    required this.config,
    required InsightTrack track,
    Clock clock = const SystemClock(),
    Random? random,
    EngageStorage? storage,
    this.listener,
  }) : _track = track,
       _storage = storage,
       _clock = clock,
       _random = random ?? Random.secure();

  final InsightsConfig config;
  final InsightTrack _track;
  final Clock _clock;
  final Random _random;
  final EngageStorage? _storage;
  final InsightsListener? listener;
  ScreenRules rules = ScreenRules(strict: false);
  String? _sid;
  bool _sampled = true;
  DateTime? _lastActivity;
  String? _screen;
  int _tapsOnScreen = 0;
  double? _maxScroll;
  double? _persistedScroll;
  double? _scrollOffset;
  double? _contentHeight;
  final List<_Tap> _recent = [];
  final Trail trail = Trail();
  String? _fingerprint;
  int _contentOnScreen = 0;
  final Set<String> _errorsShown = {};
  SecureZone? _zone;
  Timer? _zoneIdle;
  final Map<String, DateTime> _reported = {};
  int _reportedInSession = 0;
  bool _rageActive = false;
  final StruggleTracker _struggle = StruggleTracker();
  String? _lastCode;

  /// The Edge AI models in use, or null until they load or when Edge AI is
  /// off.
  EdgeModels? ai;

  /// Called when Edge AI sees the person struggling, with the help to show.
  void Function(String code, HelpText help)? onHelp;

  /// Whether a secret is being entered right now.
  bool get entering => _zone != null;

  /// A touch inside a secure zone. Its position is never passed in.
  void zoneTap(SecureZone zone) {
    if (!config.taps || !_hasScreen()) return;
    _active();
    if (_zone != zone) {
      endZone();
      _zone = zone;
      _recent.clear();
      trail.add('secure entry');
      listener?.zoneStarted(zone);
    }
    _zoneIdle?.cancel();
    _zoneIdle = Timer(zoneIdle, endZone);
  }

  /// Ends secret entry, after a pause or on leaving the screen.
  void endZone() {
    final zone = _zone;
    _zone = null;
    _zoneIdle?.cancel();
    _zoneIdle = null;
    if (zone != null) listener?.zoneEnded(zone);
  }

  /// Forgets an open secure zone without reporting it, when the SDK closes.
  void dropZone() {
    _zone = null;
    _zoneIdle?.cancel();
    _zoneIdle = null;
  }

  static const zoneIdle = Duration(seconds: 2);

  String? get screen => _screen;
  String? get sessionId => _sid;

  /// The screen taken when the app reports none: replay and insights start
  /// from the first thing the person does, not from the first route name.
  static const fallbackScreen = 'app';

  bool _hasScreen() {
    if (_screen == null) screenViewed(fallbackScreen);
    return _screen != null;
  }

  bool _active() {
    final now = _clock.now();
    final last = _lastActivity;
    if (_sid == null ||
        last == null ||
        now.difference(last) > config.sessionGap) {
      _sid =
          's${List.generate(4, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
      _sampled =
          config.sampleRate >= 1 || _random.nextDouble() < config.sampleRate;
      _lastActivity = now;
      _reportedInSession = 0;
      _reported.clear();
      listener?.sessionStarted(_sid!);
    }
    _lastActivity = now;
    return _sampled;
  }

  void _emit(
    String name,
    Map<String, Object?> props, {
    String? screen,
    DateTime? at,
  }) {
    unawaited(
      _track(
        name,
        props: props,
        screen: screen ?? _screen,
        at: at,
      ).catchError((Object _) {}),
    );
  }

  void screenViewed(String name) {
    final custom = config.screenName;
    final named = custom != null
        ? custom(name)
        : config.normalizeScreens
        ? normalizeScreenName(name)
        : name;
    final clean = named.trim();
    if (clean.isEmpty || clean.length > 128 || clean == _screen) return;
    leaveScreen();
    final sampled = _active();
    final previous = _screen;
    _screen = clean;
    _tapsOnScreen = 0;
    _scrollOffset = null;
    _contentHeight = null;
    _recent.clear();
    _rageActive = false;
    _fingerprint = null;
    _contentOnScreen = 0;
    _errorsShown.clear();
    trail.add(clean);
    listener?.screenChanged(clean);
    if (config.screens && sampled) {
      _emit('screen.viewed', {'sid': _sid, 'from': ?previous});
    }
    _checkStruggle(here: false);
    _struggle.enter(clean, _clock.now().millisecondsSinceEpoch);
    _lastCode = null;
  }

  /// Records what is on the current screen. Sends `screen.changed` the first
  /// time and whenever the screen meaningfully changes, and `ui.error_shown`
  /// for each error that newly appears.
  void content(ScreenDigest digest) {
    if (entering || digest.isEmpty || !_hasScreen() || !_sampled) return;
    if (!rules.known) return;
    final print = digest.fingerprint;
    if (print == _fingerprint || _contentOnScreen >= 30) return;
    _fingerprint = print;
    _contentOnScreen += 1;
    _active();
    final at = _clock.now().millisecondsSinceEpoch;
    final models = ai;
    final props = digest.toProps();
    final names = models?.names;
    if (names != null) {
      for (final k in const [
        'title',
        'texts',
        'buttons',
        'fields',
        'errors',
        'dialog',
      ]) {
        final v = props[k];
        if (v is String) props[k] = maskNames(names, v);
      }
    }
    final screens = models?.screens;
    if (screens != null) {
      final text = [
        for (final k in const ['title', 'fields', 'buttons', 'texts', 'errors'])
          if (props[k] is String) props[k]! as String,
      ].join(' | ');
      final kind = screens.predict(text);
      if (_struggle.kind == null || kind.label != 'other') {
        _struggle.kind = kind.label;
      }
      props['ai_kind'] = kind.label;
      props['ai_v'] = screens.tag;
    }
    if (config.screens) {
      _emit('screen.changed', {'sid': _sid, ...props});
    }
    String? newError;
    for (final error in digest.errors) {
      if (!_errorsShown.add(error.key)) continue;
      newError ??= names == null
          ? error.message
          : maskNames(names, error.message);
      final message = names == null
          ? error.message
          : maskNames(names, error.message);
      final field = names == null || error.field == null
          ? error.field
          : maskNames(names, error.field!);
      trail.add('saw $message');
      final errors = models?.errors;
      if (errors != null) _lastCode = errors.predict(error.message).label;
      _emit('ui.error_shown', {
        'sid': _sid,
        'where': error.where,
        'message': message,
        'field': ?field,
        if (errors != null) ...{
          'ai_code': _lastCode,
          'ai_v': errors.tag,
          'ai_kind': ?_struggle.kind,
        },
      });
      _struggle.error(error.message, at);
    }
    if (newError == null) _struggle.changed(at);
    _checkStruggle(here: true);
    if (newError != null) {
      listener?.errorShown(newError);
    } else {
      listener?.contentChanged();
    }
  }

  void _checkStruggle({required bool here}) {
    final model = ai?.struggle;
    if (model == null || _screen == null || _sid == null) return;
    final score = model.score(
      _struggle.input(_clock.now().millisecondsSinceEpoch),
    );
    if (!_struggle.crossed(score)) return;
    final code = _lastCode ?? 'unknown';
    _emit('ui.struggle', {
      'sid': _sid,
      'score': (score * 1000).round() / 1000,
      'ai_v': model.tag,
      'ai_code': code,
      'ai_kind': ?_struggle.kind,
    });
    final help = ai?.help[code];
    if (here && help != null) onHelp?.call(code, help);
  }

  /// Reports an uncaught error with the trail of what the person did. The
  /// same error is reported at most once a minute and 25 times a session.
  void error(
    Object error,
    StackTrace? stack, {
    bool fatal = false,
    String source = 'app',
  }) {
    final report = ErrorReport.from(
      error,
      stack,
      fatal: fatal,
      trail: trail.describe(),
      source: source,
    );
    final now = _clock.now();
    final last = _reported[report.signature];
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    if (_reportedInSession >= 25) return;
    _reported[report.signature] = now;
    _reportedInSession += 1;
    _active();
    _emit('app.error', {'sid': _sid, ...report.props});
    if (!fatal) {
      listener?.errorShown(report.props['message']?.toString() ?? 'Error');
    }
  }

  double _unit(double value) => (value.clamp(0.0, 1.0) * 1000).round() / 1000;

  String _withoutNames(String text) {
    final names = ai?.names;
    final hidden = hideNames(text);
    return names == null ? hidden : maskNames(names, hidden);
  }

  void tap(TapSample sample) {
    if (!config.taps || !_hasScreen()) return;
    if (sample.viewportWidth <= 0 || sample.viewportHeight <= 0) return;
    final sampled = _active();
    final burst = _detectRage(sample);
    final label = FieldPolicy.label(sample.label);
    final tapLabel = label == null
        ? null
        : shownText(label, strict: rules.strict, max: 32, names: _withoutNames);
    trail.add(tapLabel == null ? 'tap' : 'tap $tapLabel');
    listener?.tapped(
      TapRecord(
        x: sample.x,
        y: sample.y,
        dead: sample.dead,
        rage: burst != null,
      ),
    );
    if (!sampled || _tapsOnScreen >= config.maxTapsPerScreen) return;
    _tapsOnScreen += 1;
    final props = <String, Object?>{
      'x': _unit(sample.x / sample.viewportWidth),
      'y': _unit(sample.y / sample.viewportHeight),
      'vw': sample.viewportWidth.round(),
      'vh': sample.viewportHeight.round(),
      'sid': _sid,
      if (_contentHeight != null) 'so': (_scrollOffset ?? 0).round(),
      if (_contentHeight != null) 'ch': _contentHeight!.round(),
      if (sample.dead) 'dead': true,
      'target': ?sample.target,
      'label': ?tapLabel,
      'role': ?sample.role,
    };
    _emit('ui.tap', props);
    if (burst != null) {
      _emit('ui.rage_tap', {
        'x': props['x'],
        'y': props['y'],
        'vw': props['vw'],
        'vh': props['vh'],
        'sid': props['sid'],
        'so': ?props['so'],
        'ch': ?props['ch'],
        'taps': burst,
        'target': ?props['target'],
        'label': ?props['label'],
        'role': ?props['role'],
      });
    }
  }

  int? _detectRage(TapSample sample) {
    final now = _clock.now();
    _recent.removeWhere((t) => now.difference(t.at) > config.rageWindow);
    if (_recent.isEmpty) _rageActive = false;
    _recent.add(_Tap(now, sample.x, sample.y));
    final cluster = _recent
        .where(
          (t) =>
              sqrt(pow(t.x - sample.x, 2) + pow(t.y - sample.y, 2)) <=
              config.rageRadius,
        )
        .length;
    if (cluster >= config.rageTaps && !_rageActive) {
      _rageActive = true;
      return cluster;
    }
    return null;
  }

  void metrics({required double offset, required double contentHeight}) {
    if (!offset.isFinite ||
        !contentHeight.isFinite ||
        contentHeight <= 0 ||
        !_hasScreen()) {
      return;
    }
    _scrollOffset = offset < 0 ? 0 : offset;
    _contentHeight = contentHeight;
    listener?.scrolled(_scrollOffset!, contentHeight);
  }

  void scroll(double fraction, {double? offset, double? contentHeight}) {
    if (offset != null && contentHeight != null) {
      metrics(offset: offset, contentHeight: contentHeight);
    }
    if (!config.scroll || !fraction.isFinite || !_hasScreen()) return;
    if (!_active()) return;
    final value = fraction.clamp(0.0, 1.0);
    if (_maxScroll == null || value > _maxScroll!) {
      _maxScroll = value;
      _persist(value);
    }
  }

  void _persist(double value) {
    final store = _storage;
    final last = _persistedScroll;
    if (store == null || (last != null && value - last < 0.1 && value < 1)) {
      return;
    }
    _persistedScroll = value;
    unawaited(
      store
          .write(
            _pendingKey,
            jsonEncode({
              'screen': _screen,
              'sid': _sid,
              'depth': (value * 100).round(),
              'at': _clock.now().toUtc().toIso8601String(),
            }),
          )
          .catchError((Object _) {}),
    );
  }

  Future<void> recover() async {
    final store = _storage;
    if (store == null || !config.scroll) return;
    try {
      final raw = await store.read(_pendingKey);
      if (raw == null) return;
      await store.delete(_pendingKey);
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final screen = saved['screen'];
      final depth = saved['depth'];
      final at = DateTime.tryParse('${saved['at']}');
      if (screen is! String ||
          depth is! int ||
          depth < 0 ||
          depth > 100 ||
          at == null) {
        return;
      }
      _emit(
        'ui.scroll_depth',
        {'sid': saved['sid'], 'depth': depth, 'recovered': true},
        screen: screen,
        at: at,
      );
    } on Object {
      await store.delete(_pendingKey).catchError((Object _) {});
    }
  }

  void leaveScreen() {
    endZone();
    final depth = _maxScroll;
    _maxScroll = null;
    _persistedScroll = null;
    final store = _storage;
    if (store != null && depth != null) {
      unawaited(store.delete(_pendingKey).catchError((Object _) {}));
    }
    if (depth == null || !config.scroll || !_sampled || _screen == null) return;
    _emit('ui.scroll_depth', {'sid': _sid, 'depth': (depth * 100).round()});
  }
}
