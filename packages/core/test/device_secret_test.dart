import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test(
    'one device keeps one secret, sends it, and forgets it with its id',
    () async {
      final store = MemoryStore();
      final transport = ScriptedTransport();
      Future<EngageClient> open() => EngageClient.create(
        config: EngageConfig(
          publicKey: testKey,
          endpoint: Uri.parse('https://api.example.com'),
          flushInterval: null,
        ),
        transport: transport,
        storage: store,
      );
      final client = await open();
      final kept = client.deviceSecret;
      expect(kept, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
      expect((await open()).deviceSecret, kept);
      await client.sendSupportMessage('hi');
      expect(
        transport.to('/v1/support/chat').single.headers[deviceSecretHeader],
        kept,
      );
      await client.forget();
      expect(client.deviceSecret, isNot(kept));
    },
  );
}
