import 'exceptions.dart';
import 'seal_policy.dart';

const sdkVersion = '0.39.0';
const maxBatchSize = 50;

class EngageConfig {
  EngageConfig({
    required this.publicKey,
    required this.endpoint,
    this.requireConsent = false,
    int batchSize = maxBatchSize,
    this.maxQueueSize = 1000,
    this.flushInterval,
    this.appVersion,
    this.appId,
    this.liveEndpoint,
    this.sync = true,
    this.probableMatching = true,
    this.seal = const SealPolicy(),
    this.renderer,
    this.shareDesign = true,
  }) : batchSize = batchSize.clamp(1, maxBatchSize) {
    if (publicKey.startsWith('sk_')) {
      throw const EngageConfigException(
        'A secret key (sk_) must never be placed in an app. Use the public key (pk_).',
      );
    }
    if (!RegExp(r'^pk_(live|test)_[A-Za-z0-9_-]{20,}$').hasMatch(publicKey)) {
      throw const EngageConfigException(
        'publicKey must look like pk_live_... or pk_test_...',
      );
    }
    final id = appId;
    if (id != null && !RegExp(r'^[A-Za-z0-9._-]{1,150}$').hasMatch(id)) {
      throw const EngageConfigException(
        'appId may use letters, digits, dots, dashes and underscores (up to 150).',
      );
    }
    final local = const {'localhost', '127.0.0.1', '10.0.2.2'};
    if (endpoint.scheme != 'https' &&
        !(endpoint.scheme == 'http' && local.contains(endpoint.host))) {
      throw const EngageConfigException(
        'endpoint must be https (http is allowed only for localhost).',
      );
    }
  }

  final String publicKey;
  final Uri endpoint;
  final bool requireConsent;
  final int batchSize;
  final int maxQueueSize;
  final Duration? flushInterval;
  final String? appVersion;
  final String? appId;

  /// The live socket (`wss://.../v1/graphql/ws`) for support chat. Without it, chat still works but replies arrive
  /// when the app asks, not the moment they are sent.
  final Uri? liveEndpoint;

  /// Send each flush as one GraphQL Sync request (default). False keeps the
  /// older one-request-per-kind REST calls.
  final bool sync;

  /// On an iPhone first open with nothing else to go on, ask FT.Engage to match
  /// the install to a recent link click by network and OS version. Matches are
  /// labelled `probable`. Turn off to attribute only on exact signals.
  final bool probableMatching;

  /// Whether calls must be sealed, and to which server keys.
  final SealPolicy seal;

  /// What the package drawing in-app messages can draw (1: adaptive designs,
  /// alignment and columns; 2: also slots), told to the server with the in-app feed. Null
  /// when nothing here draws them.
  final int? renderer;

  /// Send the app's brand colours, type and shape so the console can preview
  /// messages in them. False stops the upload; messages still adapt.
  final bool shareDesign;
}
