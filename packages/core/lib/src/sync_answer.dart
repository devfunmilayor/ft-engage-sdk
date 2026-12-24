import 'dart:convert';

/// The persisted Sync operation id. Devices send only this id, never query text.
const syncOperation = 'Sync.v1';

/// What one Sync request did.
class SyncAnswer {
  const SyncAnswer.failed()
    : failed = true,
      register = false,
      logout = false,
      identify = false,
      consents = 0,
      issues = 0,
      events = false,
      eventsStatus = 0,
      stoppedStatus = null,
      identityRefused = null;

  const SyncAnswer.done({
    required this.register,
    required this.logout,
    required this.identify,
    required this.consents,
    required this.issues,
    required this.events,
    required this.eventsStatus,
    required this.stoppedStatus,
    this.identityRefused,
  }) : failed = false;

  final bool failed;
  final bool register;
  final bool logout;
  final bool identify;
  final int consents;
  final int issues;
  final bool events;
  final int eventsStatus;

  /// Set when the server stopped at a step that should be retried later.
  final int? stoppedStatus;

  /// Why the identity proof was refused for good, when it was.
  final String? identityRefused;
}

/// Reads a Sync response, or returns null when the server has no Sync so the SDK uses the REST calls instead.
SyncAnswer? readSyncAnswer(int status, String body) {
  if (status == 404) return null;
  if (status >= 500 || status == 429 || status == 401 || status == 403) {
    return const SyncAnswer.failed();
  }
  Object? parsed;
  try {
    parsed = jsonDecode(body);
  } on FormatException {
    return status == 200 ? null : const SyncAnswer.failed();
  }
  final data = parsed is Map ? parsed['data'] : null;
  final sync = data is Map ? data['sync'] : null;
  final done = sync is Map ? sync['done'] : null;
  if (status == 200 && done is Map && done['consents'] is int) {
    final stopped = sync['stopped'];
    final atIdentify =
        stopped is Map &&
        stopped['step'] == 'identify' &&
        stopped['status'] == 401;
    return SyncAnswer.done(
      register: done['register'] == true,
      logout: done['logout'] == true,
      identify: done['identify'] == true,
      consents: done['consents'] as int,
      issues: (done['issues'] as int?) ?? 0,
      events: done['events'] == true,
      eventsStatus: (done['eventsStatus'] as int?) ?? 200,
      stoppedStatus: stopped is Map && !atIdentify
          ? (stopped['status'] as int?) ?? 500
          : null,
      identityRefused:
          done['identifyError'] as String? ??
          (atIdentify ? 'identity_unverified' : null),
    );
  }
  if (status == 200 ||
      status == 400 ||
      (parsed is Map && parsed['errors'] != null)) {
    return null;
  }
  return const SyncAnswer.failed();
}
