/// App integrity: what the device and the app look like, scored the same way
/// on every platform.
const riskWeights = {
  'hooked': 45,
  'tampered': 40,
  'automation': 40,
  'root': 35,
  'jailbreak': 35,
  'headless': 30,
  'debugger': 25,
  'emulator': 20,
  'simulator': 20,
  'untrusted_installer': 10,
  'dev_build': 5,
};

int riskOf(Iterable<String> checks) => checks
    .toSet()
    .fold<int>(0, (sum, c) => sum + (riskWeights[c] ?? 0))
    .clamp(0, 100);

String bandOf(int risk) => risk < 30
    ? 'low'
    : risk < 60
    ? 'medium'
    : 'high';

/// Gives a platform attestation bound to the server's one-time challenge, as
/// the report's `token` (for example from a Play Integrity or App Attest
/// plugin), or null.
typedef IntegrityTokenProvider =
    Future<Map<String, Object?>?> Function(String nonce);

class IntegrityResult {
  const IntegrityResult({
    required this.risk,
    required this.band,
    required this.checks,
    required this.verified,
  });

  final int risk;
  final String band;
  final List<String> checks;
  final bool verified;
}
