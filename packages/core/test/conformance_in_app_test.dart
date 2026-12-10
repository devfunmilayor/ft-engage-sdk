import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final fixture =
      jsonDecode(
            File(
              '../contracts/fixtures/conformance/in_app.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final messages = fixture['messages'] as Map<String, dynamic>;
  final start = DateTime.parse(fixture['start'] as String);

  for (final c in fixture['cases'] as List<dynamic>) {
    final name = (c as Map<String, dynamic>)['name'] as String;
    test('conformance: $name', () async {
      final clock = FakeClock(start);
      final body = jsonEncode({
        'messages': [for (final id in c['feed'] as List) messages[id]],
      });
      final tracked = <(String, Object?)>[];
      final engine = InAppEngine(
        store: MemoryStore(),
        clock: clock,
        track: (name, {props = const {}}) async =>
            tracked.add((name, props['message'])),
        fetch: () async => body,
      );
      final seen = <String>[];
      final sub = engine.due.listen((m) => seen.add(m.id));
      final byId = <String, InAppMessage>{};
      Future<void> settle() async {
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }

      for (final s in c['steps'] as List<dynamic>) {
        final step = s as Map<String, dynamic>;
        if (step.containsKey('refresh')) {
          final before = seen.length;
          await engine.refresh(force: true);
          await settle();
          for (final m in engine.messages) {
            byId[m.id] = m;
          }
          expect(
            seen.length > before ? seen.last : null,
            step['expect'],
            reason: 'refresh',
          );
        } else if (step.containsKey('event')) {
          final before = seen.length;
          final heldBefore = tracked.where((t) => t.$1 == 'inapp.held').length;
          engine.onEvent(step['event'] as String, step['screen'] as String?);
          await settle();
          expect(
            seen.length > before ? seen.last : null,
            step['expect'],
            reason: '${step['event']} ${step['screen'] ?? ''}',
          );
          final held = [
            for (final t in tracked.where((t) => t.$1 == 'inapp.held')) t.$2,
          ].skip(heldBefore).toList();
          expect(
            held,
            step.containsKey('reportedHeld') ? [step['reportedHeld']] : isEmpty,
            reason: 'held reports',
          );
        } else if (step.containsKey('shown')) {
          await engine.shown(byId[step['shown']]!);
        } else if (step.containsKey('clicked')) {
          await engine.clicked(byId[step['clicked']]!);
        } else if (step.containsKey('dismissed')) {
          await engine.dismissed(byId[step['dismissed']]!);
        } else if (step.containsKey('advanceHours')) {
          clock.advance(Duration(hours: step['advanceHours'] as int));
        }
      }
      await sub.cancel();
    });
  }

  test('conformance: layouts', () {
    final layouts = fixture['layouts'] as Map<String, dynamic>;
    for (final e in layouts.entries) {
      final m = InAppMessage.tryParse(messages[e.key])!;
      final want = e.value as Map<String, dynamic>;
      expect(m.position.name, want['position'], reason: e.key);
      expect(m.parts.map((p) => p.name).toList(), want['parts'], reason: e.key);
      if (want.containsKey('designPages')) {
        expect(m.design?.pages.length, want['designPages'], reason: e.key);
      }
    }
  });
}
