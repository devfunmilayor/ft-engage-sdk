import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/src/insights/screen_inference.dart';

class WalletScreen extends StatelessWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('wallet')));
}

void main() {
  testWidgets('a route with no name is still named, from its page widget', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Text('start')));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const WalletScreen()));
    await tester.pumpAndSettle();
    final route = ModalRoute.of(tester.element(find.byType(WalletScreen)))!;
    expect(route.settings.name, isNull);
    expect(inferScreenName(route), 'WalletScreen');
  });

  testWidgets('a page whose key is a path is named by that path', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Text('start')));
    final context = tester.element(find.byType(Text));
    final page = MaterialPage<void>(
      key: const ValueKey('/send-money'),
      child: const WalletScreen(),
    );
    expect(screenKeyName(page.createRoute(context)), '/send-money');
    final plain = MaterialPageRoute<void>(builder: (_) => const Text('x'));
    expect(screenKeyName(plain), isNull);
  });
}
