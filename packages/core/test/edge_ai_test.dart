import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

const _dir = '../contracts/fixtures/edge_ai';
String _read(String name) => File('$_dir/$name').readAsStringSync();
Map<String, Object?> _json(String name) =>
    jsonDecode(_read(name)) as Map<String, Object?>;

class _Source implements ModelSource {
  _Source(this.files, this.manifestBody);

  final Map<String, String> files;
  String? manifestBody;
  int status = 200;
  bool offline = false;
  int downloads = 0;
  final Map<String, String> kept = {};

  @override
  Future<({int status, String? body})> manifest() async {
    if (offline) throw const SocketException('offline');
    return (status: status, body: status == 200 ? manifestBody : null);
  }

  @override
  Future<String?> model(String name, int version) async {
    downloads += 1;
    return files[name];
  }

  @override
  Future<String?> read(String key) async => kept[key];

  @override
  Future<void> write(String key, String value) async => kept[key] = value;

  @override
  Future<void> delete(String key) async => kept.remove(key);
}

_Source _serving({bool breakNames = false}) {
  final files = <String, String>{};
  final models = [
    for (final name in [
      'error-meaning',
      'screen-kind',
      'person-name',
      'struggle',
    ])
      {
        'name': name,
        'version': 1,
        'sha256': (breakNames && name == 'person-name')
            ? '0' * 64
            : sha256
                  .convert(utf8.encode(files[name] = _read('$name.json')))
                  .toString(),
      },
  ];
  return _Source(
    files,
    jsonEncode({
      'models': models,
      'help': {
        'network': {'title': 'Offline?', 'body': 'Try again on Wi-Fi.'},
      },
    }),
  );
}

void main() {
  helpAgentTests();
  test('features match the shared vectors exactly', () {
    final fixture = _json('features.json');
    final size = fixture['buckets']! as int;
    for (final raw in fixture['vectors']! as List) {
      final v = raw as Map<String, Object?>;
      final text = v['text']! as String;
      expect(normaliseText(text), v['normalised'], reason: text);
      expect(textFeatures(text), v['features'], reason: text);
      expect(textBuckets(text, size), v['buckets'], reason: text);
    }
  });

  for (final name in ['error-meaning', 'screen-kind', 'person-name']) {
    test('$name gives the shared labels and confidences', () {
      final model = TextModel(_json('$name.json'));
      for (final raw in _json('$name.cases.json')['cases']! as List) {
        final c = raw as Map<String, Object?>;
        final p = model.predict(c['text']! as String);
        expect(p.label, c['label'], reason: c['text'] as String);
        expect(
          p.confidence,
          closeTo((c['confidence']! as num).toDouble(), 1e-4),
          reason: c['text'] as String,
        );
      }
    });
  }

  test('struggle scores match the shared cases', () {
    final model = StruggleModel(_json('struggle.json'));
    for (final raw in _json('struggle.cases.json')['cases']! as List) {
      final c = raw as Map<String, Object?>;
      final f = (c['features']! as Map).cast<String, num>();
      expect(model.score(f), closeTo((c['score']! as num).toDouble(), 1e-4));
    }
  });

  test('names are masked in runs or after a greeting only', () {
    final names = TextModel(_json('person-name.json'));
    expect(
      maskNames(names, 'Hi Chiamaka, welcome back'),
      'Hi ••••••••, welcome back',
    );
    expect(
      maskNames(names, 'Paid to Adeyemi Okonkwo today'),
      'Paid to ••••••• ••••••• today',
    );
    expect(
      maskNames(names, 'Transfer Balance Settings'),
      'Transfer Balance Settings',
    );
  });

  test(
    'models are checked, kept for offline use and removed when the project turns AI off',
    () async {
      final source = _serving(breakNames: true);
      final first = await loadModels(source);
      expect(first?.errors, isNotNull);
      expect(first?.screens, isNotNull);
      expect(first?.struggle, isNotNull);
      expect(
        first?.names,
        isNull,
        reason: 'a file failing its check is never used',
      );
      expect(first?.help['network']?.title, 'Offline?');
      expect(first?.help['server']?.title, 'It is not you, it is us');
      final before = source.downloads;
      source.offline = true;
      final offline = await loadModels(source);
      expect(
        offline?.errors?.predict('No internet connection').label,
        'network',
      );
      expect(source.downloads, before + 1);
      source
        ..offline = false
        ..status = 403;
      expect(await loadModels(source), isNull);
      expect(
        source.kept.keys.where((k) => k.startsWith('ft_engage.ai.')),
        isEmpty,
      );
    },
  );

  test(
    'with Edge AI on, events carry labels, names stay on the device and struggle gets help',
    () async {
      final clock = FakeClock(epoch);
      final events = <(String, Map<String, Object?>)>[];
      final recorder = InsightsRecorder(
        config: const InsightsConfig(),
        clock: clock,
        random: Random(1),
        track: (name, {props = const {}, screen, at}) async {
          events.add((name, props));
        },
      );
      recorder.ai = await loadModels(_serving());
      final helped = <String>[];
      recorder.onHelp = (code, help) => helped.add(help.title);
      recorder.screenViewed('LoginPage');
      recorder.content(
        ScreenDigest(
          title: 'Welcome back Chiamaka Okonkwo',
          fields: [
            ScreenField(label: 'Email address', filled: true),
            ScreenField(label: 'Password', filled: true),
          ],
          buttons: ['Sign in', 'Forgot password?'],
        ),
      );
      for (final (wait, where, message) in [
        (20, 'banner', 'Incorrect email or password'),
        (60, 'field', 'Your password no correct'),
        (90, 'dialog', 'Incorrect email or password'),
      ]) {
        clock.advance(Duration(seconds: wait));
        recorder.content(
          ScreenDigest(
            title: 'Welcome back Chiamaka Okonkwo',
            buttons: ['Sign in'],
            errors: [ScreenError(where: where, message: message)],
          ),
        );
      }
      final changed = events.firstWhere((e) => e.$1 == 'screen.changed').$2;
      expect(changed['ai_kind'], 'sign_in');
      expect(changed['ai_v'], 'screen-kind@1');
      expect(
        jsonEncode([for (final e in events) e.$2]),
        isNot(contains('Chiamaka')),
      );
      expect(
        [
          for (final e in events)
            if (e.$1 == 'ui.error_shown') e.$2['ai_code'],
        ],
        ['wrong_credentials', 'wrong_credentials', 'wrong_credentials'],
      );
      final struggle = [
        for (final e in events)
          if (e.$1 == 'ui.struggle') e.$2,
      ];
      expect(struggle, hasLength(1));
      expect(struggle.single['ai_code'], 'wrong_credentials');
      expect(struggle.single['score'] as double, greaterThanOrEqualTo(0.7));
      expect(helped, ['Trouble signing in?']);
    },
  );
}

class _Model implements OnDeviceModel {
  _Model(this.reply);

  final Future<String?> Function() reply;
  final List<String> asked = [];

  @override
  Future<String?> answer(String instructions, String prompt) {
    asked.addAll([instructions, prompt]);
    return reply();
  }
}

void helpAgentTests() {
  test(
    'the help agent builds the shared prompt and keeps only clean answers',
    () {
      final fixture = _json('help_agent.json');
      expect(helpInstructions, fixture['instructions']);
      expect(codeWords, fixture['codeWords']);
      for (final raw in fixture['prompts']! as List) {
        final c = raw as Map<String, Object?>;
        final h = c['help']! as Map<String, Object?>;
        expect(
          helpPrompt(c['message']! as String, c['code']! as String, (
            title: h['title']! as String,
            body: h['body']! as String,
          )),
          c['prompt'],
        );
      }
      for (final raw in fixture['answers']! as List) {
        final c = raw as Map<String, Object?>;
        expect(cleanAnswer(c['text'] as String?), c['clean']);
      }
    },
  );

  test(
    'the help agent asks with masked text and falls back to the prepared help',
    () async {
      final models = EdgeModels(
        errors: TextModel(_json('error-meaning.json')),
        names: TextModel(_json('person-name.json')),
        help: {
          ...defaultHelp,
          'wrong_credentials': (
            title: 'Forgot your PIN?',
            body: 'Tap Forgot PIN to reset it.',
          ),
        },
      );
      final model = _Model(
        () async => ' Your PIN was not accepted.  Tap Forgot PIN. ',
      );
      final written = await explainError(
        'Hi Chiamaka, your PIN no correct',
        models,
        model,
      );
      expect(written.source, 'device_model');
      expect(written.answer, 'Your PIN was not accepted. Tap Forgot PIN.');
      expect(written.code, 'wrong_credentials');
      expect(model.asked[1], isNot(contains('Chiamaka')));
      final leaky = await explainError(
        'Your PIN no correct',
        models,
        _Model(() async => 'Your PIN 1234 is wrong'),
      );
      expect(leaky.source, 'prepared');
      final slow = await explainError(
        'Your PIN no correct',
        models,
        _Model(
          () => Future.delayed(const Duration(milliseconds: 200), () => 'late'),
        ),
        timeout: const Duration(milliseconds: 20),
      );
      expect(slow.answer, 'Tap Forgot PIN to reset it.');
      final none = await explainError('Something went wrong', null, null);
      expect([none.code, none.source], ['unknown', 'prepared']);
    },
  );
}
