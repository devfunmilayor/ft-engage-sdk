import 'dart:ui';

import 'push_arrivals.dart';
import 'push_arrivals_stub.dart' if (dart.library.io) 'push_arrivals_io.dart';
import 'push_tracker.dart';

Future<void> keepBackgroundPush(
  Map<String, Object?> data, {
  PushArrivals? arrivals,
}) async {
  final send = PushTracker.sendOf(data);
  if (send == null || PushTracker.chatOf(data) != null) return;
  try {
    if (arrivals == null) DartPluginRegistrant.ensureInitialized();
    await (arrivals ?? FilePushArrivals()).keep(send);
  } on Object {
    return;
  }
}
