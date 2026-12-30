import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'names_model.dart';

/// Engage Edge AI: small models that run on the device and send only labels
/// and scores, never text. The recipe is in packages/contracts/EDGE_AI.md
/// and every SDK reproduces it exactly.

const _foldLetters = {
  'a': 'àáâãäåāăąǎ',
  'e': 'èéêëēĕėęěẹẽ',
  'i': 'ìíîïĩīĭįịǐ',
  'o': 'òóôõöōŏőọǒ',
  'u': 'ùúûüũūŭůűųụǔ',
  'n': 'ñńņňǹṅ',
  's': 'śŝşšṣ',
  'c': 'çćĉċč',
  'y': 'ýÿŷƴ',
  'b': 'ɓ',
  'd': 'ɗđ',
  'k': 'ƙ',
  'g': 'ĝğġģ',
  'z': 'źżž',
};

final Map<int, String> _fold = {
  for (final e in _foldLetters.entries)
    for (final r in e.value.runes) r: e.key,
};

/// Lowercases, drops accents, turns digits into 0 and everything else that
/// is not a to z into single spaces.
String normaliseText(String text) {
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    if (rune >= 0x300 && rune <= 0x36f) continue;
    final ch = _fold[rune] ?? String.fromCharCode(rune);
    final c = ch.codeUnitAt(0);
    if (ch.length == 1 && c >= 0x30 && c <= 0x39 || ch == '•') {
      out.write('0');
    } else if (ch.length == 1 && c >= 0x61 && c <= 0x7a) {
      out.write(ch);
    } else {
      out.write(' ');
    }
  }
  return out.toString().split(' ').where((w) => w.isNotEmpty).join(' ');
}

List<String> textFeatures(String text) {
  final n = normaliseText(text);
  final words = n.isEmpty ? const <String>[] : n.split(' ');
  final out = [for (final w in words) 'w:$w'];
  for (var i = 0; i + 1 < words.length; i++) {
    out.add('b:${words[i]} ${words[i + 1]}');
  }
  for (final w in words) {
    final s = '<$w>';
    for (final size in const [3, 4]) {
      for (var i = 0; i + size <= s.length; i++) {
        out.add('c:${s.substring(i, i + size)}');
      }
    }
  }
  return out;
}

int fnv1a32(String text) {
  var h = 0x811c9dc5;
  for (final byte in utf8.encode(text)) {
    h ^= byte;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

List<int> textBuckets(String text, int size) => [
  for (final f in textFeatures(text)) fnv1a32(f) % size,
];

class Prediction {
  const Prediction(this.label, this.confidence);

  final String label;
  final double confidence;
}

const _fallback = {
  'error-meaning': 'unknown',
  'screen-kind': 'other',
  'person-name': 'other',
};

/// A hashed n-gram linear classifier, weights stored as int8.
class TextModel {
  TextModel(Map<String, Object?> json)
    : name = json['name']! as String,
      version = (json['version']! as num).toInt(),
      labels = List<String>.from(json['labels']! as List),
      _size = (json['buckets']! as num).toInt(),
      _scale = (json['scale']! as num).toDouble(),
      _bias = [for (final b in json['bias']! as List) (b as num).toDouble()],
      _min = ((json['minConfidence'] ?? 0) as num).toDouble(),
      _weights = Int8List.view(
        base64Decode(json['weights']! as String).buffer,
      ) {
    if (json['kind'] != 'ngram-linear') {
      throw const FormatException('not an n-gram model');
    }
    if (_weights.length != _size * labels.length) {
      throw const FormatException('model weights do not match its size');
    }
  }

  final String name;
  final int version;
  final List<String> labels;
  final int _size;
  final double _scale;
  final List<double> _bias;
  final double _min;
  final Int8List _weights;

  String get tag => '$name@$version';

  Prediction predict(String text) {
    final n = labels.length;
    final fallback = _fallback[name] ?? labels.last;
    final hits = textBuckets(text, _size);
    if (hits.isEmpty) return Prediction(fallback, 0);
    final sums = List<int>.filled(n, 0);
    for (final k in hits) {
      for (var j = 0; j < n; j++) {
        sums[j] += _weights[k * n + j];
      }
    }
    final z = [for (var j = 0; j < n; j++) sums[j] * _scale + _bias[j]];
    final top = z.reduce(math.max);
    final e = [for (final v in z) math.exp(v - top)];
    final total = e.reduce((a, b) => a + b);
    var best = 0;
    for (var j = 1; j < n; j++) {
      if (e[j] > e[best]) best = j;
    }
    final confidence = e[best] / total;
    return confidence < _min
        ? Prediction(fallback, confidence)
        : Prediction(labels[best], confidence);
  }
}

const struggleFeatures = [
  'errors',
  'repeats',
  'backtracks',
  'edits',
  'seconds',
  'idle',
  'same_error',
  'flow',
];

/// Logistic regression over what happened on one screen visit.
class StruggleModel {
  StruggleModel(Map<String, Object?> json)
    : version = (json['version']! as num).toInt(),
      _weights = [
        for (final w in json['weights']! as List) (w as num).toDouble(),
      ],
      _bias = (json['bias']! as num).toDouble() {
    if (json['kind'] != 'logistic') {
      throw const FormatException('not a logistic model');
    }
  }

  final int version;
  final List<double> _weights;
  final double _bias;

  String get tag => 'struggle@$version';

  double score(Map<String, num> f) {
    double l(num v) => math.log(1 + math.max(0, v.toDouble()));
    final x = [
      l(f['errors'] ?? 0),
      l(f['repeats'] ?? 0),
      l(f['backtracks'] ?? 0),
      l(f['edits'] ?? 0) / 3,
      l(math.min(f['seconds'] ?? 0, 600)) / 6,
      l(math.min(f['idle'] ?? 0, 300)) / 6,
      (f['same_error'] ?? 0) != 0 ? 1.0 : 0.0,
      (f['flow'] ?? 0) != 0 ? 1.0 : 0.0,
    ];
    var z = _bias;
    for (var i = 0; i < x.length; i++) {
      z += _weights[i] * x[i];
    }
    return 1 / (1 + math.exp(-z));
  }
}

const flowKinds = {'sign_in', 'sign_up', 'kyc', 'otp', 'payment', 'transfer'};

final _word = RegExp(r"[\p{L}'’-]+", unicode: true);
final _upper = RegExp(r'^\p{Lu}', unicode: true);
final _greeting = RegExp(
  r'^(hi|hello|hey|dear|welcome|good morning|good afternoon|good evening|ẹ káàárọ̀|ina kwana|nnọọ)(?=[\s,!.]|$)',
  caseSensitive: false,
  unicode: true,
);

/// Masks words a person-name model reads as names: two or more in a row, or
/// one right after a greeting.
String maskNames(TextModel model, String text) {
  final words = _word.allMatches(text).toList();
  final named = [
    for (final w in words)
      w[0]!.length >= 3 &&
          _upper.hasMatch(w[0]!) &&
          model.predict(w[0]!).label == 'name',
  ];
  bool joined(int a, int b) =>
      text.substring(words[a].end, words[b].start).trim().isEmpty;
  final out = StringBuffer();
  var at = 0;
  for (var i = 0; i < words.length; i++) {
    if (!named[i]) continue;
    final run =
        (i > 0 && named[i - 1] && joined(i - 1, i)) ||
        (i + 1 < words.length && named[i + 1] && joined(i, i + 1));
    final before = text.substring(0, words[i].start).trim();
    final greeted = before.isNotEmpty && i <= 3 && _greeting.hasMatch(before);
    if (!run && !greeted) continue;
    out
      ..write(text.substring(at, words[i].start))
      ..write('•' * words[i][0]!.runes.length);
    at = words[i].end;
  }
  out.write(text.substring(at));
  return out.toString();
}

final _bundledNames = TextModel(
  jsonDecode(namesModelJson) as Map<String, Object?>,
);

/// Names are masked with the model in the package, whether or not Edge AI is on.
String hideNames(String text) => maskNames(_bundledNames, text);

/// What happened on the current screen visit, kept to score struggle.
class StruggleTracker {
  List<({String screen, int at})> _visits = [];
  final Set<String> _seenErrors = {};
  int _errors = 0;
  int _edits = 0;
  bool _sameError = false;
  int _startedAt = 0;
  int _changedAt = 0;
  bool _reported = false;
  String? kind;

  void enter(String screen, int at) {
    _visits = [
      ..._visits.where((v) => at - v.at <= 300000),
      (screen: screen, at: at),
    ];
    _errors = 0;
    _edits = 0;
    _startedAt = at;
    _changedAt = at;
    _reported = false;
    kind = null;
  }

  void changed(int at) {
    _edits += 1;
    _changedAt = at;
  }

  void error(String message, int at) {
    _errors += 1;
    _changedAt = at;
    if (!_seenErrors.add(message)) _sameError = true;
  }

  Map<String, num> input(int at) {
    final names = [for (final v in _visits) v.screen];
    final screen = names.isEmpty ? null : names.last;
    var backtracks = 0;
    for (var i = 2; i < names.length; i++) {
      if (names[i] == names[i - 2] && names[i] != names[i - 1]) backtracks += 1;
    }
    return {
      'errors': _errors,
      'repeats': math.max(0, names.where((n) => n == screen).length - 1),
      'backtracks': backtracks,
      'edits': _edits,
      'seconds': math.max(0, (at - _startedAt) / 1000),
      'idle': math.max(0, (at - _changedAt) / 1000),
      'same_error': _sameError ? 1 : 0,
      'flow': kind != null && flowKinds.contains(kind) ? 1 : 0,
    };
  }

  /// True the first time on a visit that the score crosses the line.
  bool crossed(double score) {
    if (_reported || score < 0.7) return false;
    _reported = true;
    return true;
  }

  void forget() {
    _visits = [];
    _seenErrors.clear();
    _sameError = false;
  }
}

typedef HelpText = ({String title, String body});

const Map<String, HelpText> defaultHelp = {
  'wrong_credentials': (
    title: 'Trouble signing in?',
    body: 'Check the details you typed, or reset your password or PIN.',
  ),
  'network': (
    title: 'You seem to be offline',
    body: 'Check your data or Wi-Fi, then try again. Nothing was lost.',
  ),
  'timeout': (
    title: 'This is taking a while',
    body: 'Your network may be slow. Wait a moment, then try again.',
  ),
  'server': (
    title: 'It is not you, it is us',
    body: 'Something failed on our side. Please try again in a few minutes.',
  ),
  'insufficient_funds': (
    title: 'Not enough money for this',
    body: 'Add money to your account or try a smaller amount.',
  ),
  'validation': (
    title: 'Something needs fixing',
    body: 'Check the field marked in red, then try again.',
  ),
  'blocked': (
    title: 'This is on hold',
    body: 'For your safety this was stopped. Contact support to sort it out.',
  ),
  'expired': (
    title: 'That has expired',
    body: 'Ask for a new code or sign in again to carry on.',
  ),
  'unknown': (
    title: 'Need a hand?',
    body:
        'It looks like this is not going smoothly. Our support team can help.',
  ),
};

class EdgeModels {
  const EdgeModels({
    this.errors,
    this.screens,
    this.names,
    this.struggle,
    this.help = defaultHelp,
  });

  final TextModel? errors;
  final TextModel? screens;
  final TextModel? names;
  final StruggleModel? struggle;
  final Map<String, HelpText> help;
}

/// Where models come from and where they are kept.
abstract class ModelSource {
  Future<({int status, String? body})> manifest();
  Future<String?> model(String name, int version);
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

const _modelNames = ['error-meaning', 'screen-kind', 'person-name', 'struggle'];

String _sha(String text) => sha256.convert(utf8.encode(text)).toString();

/// Fetches the manifest, downloads any model that changed, checks each
/// file's SHA-256 against the manifest and keeps it on the device. Works
/// offline from what was kept. A 403 means the project turned Edge AI off,
/// so everything kept is removed.
Future<EdgeModels?> loadModels(ModelSource source) async {
  Map<String, Object?>? manifest;
  try {
    final r = await source.manifest();
    if (r.status == 403) {
      for (final n in [..._modelNames, 'manifest']) {
        await source.delete('ft_engage.ai.$n');
      }
      return null;
    }
    if (r.status == 200 && r.body != null) {
      manifest = jsonDecode(r.body!) as Map<String, Object?>;
      await source.write('ft_engage.ai.manifest', r.body!);
    }
  } on Object {
    manifest = null;
  }
  if (manifest == null) {
    final kept = await source.read('ft_engage.ai.manifest');
    if (kept == null) return null;
    manifest = jsonDecode(kept) as Map<String, Object?>;
  }
  final loaded = <String, Object>{};
  for (final raw in (manifest['models'] as List?) ?? const []) {
    try {
      final entry = raw as Map<String, Object?>;
      final name = entry['name']! as String;
      final want = entry['sha256']! as String;
      var text = await source.read('ft_engage.ai.$name');
      if (text == null || _sha(text) != want) {
        text = await source.model(name, (entry['version']! as num).toInt());
        if (text == null || _sha(text) != want) continue;
        await source.write('ft_engage.ai.$name', text);
      }
      final json = jsonDecode(text) as Map<String, Object?>;
      loaded[name] = name == 'struggle' ? StruggleModel(json) : TextModel(json);
    } on Object {
      continue;
    }
  }
  final help = <String, HelpText>{...defaultHelp};
  final custom = manifest['help'];
  if (custom is Map) {
    for (final e in custom.entries) {
      final v = e.value;
      if (v is Map && v['title'] is String && v['body'] is String) {
        help[e.key as String] = (
          title: v['title'] as String,
          body: v['body'] as String,
        );
      }
    }
  }
  return EdgeModels(
    errors: loaded['error-meaning'] as TextModel?,
    screens: loaded['screen-kind'] as TextModel?,
    names: loaded['person-name'] as TextModel?,
    struggle: loaded['struggle'] as StruggleModel?,
    help: help,
  );
}

/// A [ModelSource] built from functions: how to fetch the manifest and a
/// model, and the key-value store to keep them in.
class FunctionModelSource implements ModelSource {
  FunctionModelSource({
    required Future<({int status, String? body})> Function([
      String? name,
      int? version,
    ])
    fetch,
    required Future<String?> Function(String key) read,
    required Future<void> Function(String key, String value) write,
    required Future<void> Function(String key) delete,
  }) : _fetch = fetch,
       _read = read,
       _write = write,
       _delete = delete;

  final Future<({int status, String? body})> Function([
    String? name,
    int? version,
  ])
  _fetch;
  final Future<String?> Function(String key) _read;
  final Future<void> Function(String key, String value) _write;
  final Future<void> Function(String key) _delete;

  @override
  Future<({int status, String? body})> manifest() => _fetch();

  @override
  Future<String?> model(String name, int version) async =>
      (await _fetch(name, version)).body;

  @override
  Future<String?> read(String key) => _read(key);

  @override
  Future<void> write(String key, String value) => _write(key, value);

  @override
  Future<void> delete(String key) => _delete(key);
}

/// What the on-device help agent is told. The same words on every platform.
const helpInstructions =
    'You help people using a mobile or web app. A screen just showed them an error. In at most two short sentences, in the same language as the error, say what it most likely means and what to do next. Use only the guidance given. Never ask for, repeat or mention passwords, PINs, one-time codes, card numbers or account numbers. If you are unsure, suggest contacting support.';

const codeWords = {
  'wrong_credentials': 'the details typed were not accepted',
  'network': 'the device is offline or the network is weak',
  'timeout': 'the request took too long',
  'server': 'the app had a problem on its side',
  'insufficient_funds': 'there is not enough money for this',
  'validation': 'a field needs fixing',
  'blocked': 'it was blocked, declined or locked',
  'expired': 'a code, link or session expired',
  'unknown': 'not clear',
};

String helpPrompt(String message, String code, HelpText help) =>
    'Error: $message\nMeaning: ${codeWords[code] ?? codeWords['unknown']}\nGuidance: ${help.title}. ${help.body}';

final _spaces = RegExp(r'\s+');
final _numbers = RegExp(r'\d[\d\s-]{3,}\d|\d{4,}');
final _tailWord = RegExp(r'\s+\S*$');

/// Keeps a model's answer short and plain, or null when it cannot be shown.
String? cleanAnswer(String? text) {
  final t = (text ?? '').replaceAll(_spaces, ' ').trim();
  if (t.isEmpty || _numbers.hasMatch(t)) return null;
  if (t.length <= 320) return t;
  return '${t.substring(0, 317).replaceFirst(_tailWord, '')}...';
}

/// A language model that runs on the device.
abstract interface class OnDeviceModel {
  Future<String?> answer(String instructions, String prompt);
}

class Explanation {
  const Explanation({
    required this.code,
    required this.title,
    required this.answer,
    required this.source,
  });

  final String code;
  final String title;
  final String answer;

  /// `device_model` when the device's own language model wrote the answer,
  /// `prepared` for the project's help text.
  final String source;
}

/// Explains an error in plain words: the device's language model when it has
/// one, the prepared help otherwise.
Future<Explanation> explainError(
  String message,
  EdgeModels? models,
  OnDeviceModel? model, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final names = models?.names;
  final masked = names == null
      ? hideNames(message)
      : maskNames(names, hideNames(message));
  final code = models?.errors?.predict(message).label ?? 'unknown';
  final help =
      models?.help[code] ?? defaultHelp[code] ?? defaultHelp['unknown']!;
  final prepared = Explanation(
    code: code,
    title: help.title,
    answer: help.body,
    source: 'prepared',
  );
  if (model == null) return prepared;
  try {
    final written = cleanAnswer(
      await model
          .answer(helpInstructions, helpPrompt(masked, code, help))
          .then<String?>((v) => v)
          .timeout(timeout, onTimeout: () => null),
    );
    return written == null
        ? prepared
        : Explanation(
            code: code,
            title: help.title,
            answer: written,
            source: 'device_model',
          );
  } on Object {
    return prepared;
  }
}
