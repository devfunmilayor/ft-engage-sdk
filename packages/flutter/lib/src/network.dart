import 'package:connectivity_plus/connectivity_plus.dart';

/// Whether the device is on Wi-Fi or a wired network, where frames that are
/// not about an error may be sent. Mobile data, or not knowing, is false.
Future<bool> onUnmeteredNetwork() async {
  try {
    final now = await Connectivity().checkConnectivity();
    return now.contains(ConnectivityResult.wifi) ||
        now.contains(ConnectivityResult.ethernet);
  } on Object {
    return false;
  }
}
