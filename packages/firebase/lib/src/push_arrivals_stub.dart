import 'push_arrivals.dart';

class FilePushArrivals implements PushArrivals {
  @override
  Future<void> keep(String send) async {}

  @override
  Future<List<String>> take() async => const [];
}
