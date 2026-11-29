import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

/// Reports Flutter framework errors and uncaught errors to FT.Engage as
/// `app.error`, then hands them on to whatever handled them before, so
/// Crashlytics or Sentry keep working.
class ErrorWatch {
  ErrorWatch(this._recorder);

  final InsightsRecorder _recorder;
  FlutterExceptionHandler? _previousFlutter;
  ErrorCallback? _previousPlatform;
  bool _installed = false;

  void install() {
    if (_installed) return;
    _installed = true;
    _previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      _recorder.error(details.exception, details.stack, source: 'flutter');
      final previous = _previousFlutter;
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    _previousPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      _recorder.error(error, stack, fatal: true, source: 'platform');
      return _previousPlatform?.call(error, stack) ?? false;
    };
  }

  void uninstall() {
    if (!_installed) return;
    _installed = false;
    FlutterError.onError = _previousFlutter;
    PlatformDispatcher.instance.onError = _previousPlatform;
  }
}
