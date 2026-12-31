import 'dart:convert';

import '../storage.dart';
import 'json.dart';

class TourProgress {
  const TourProgress({
    required this.version,
    required this.status,
    required this.step,
    this.synced = false,
  });

  final int version;
  final String status;
  final int step;
  final bool synced;

  bool get done => status != 'started';
}

class TourStore {
  TourStore(this._store, this._owner);

  final KeyValueStore _store;
  final String _owner;

  String get _key => 'messenger.tour.$_owner';

  Future<TourProgress?> read() async {
    final raw = await _store.read(_key);
    if (raw == null) return null;
    final j = asMap(jsonDecode(raw));
    if (j == null) return null;
    return TourProgress(
      version: asInt(j['version']) ?? 1,
      status: j['status'] as String? ?? 'started',
      step: asInt(j['step']) ?? 0,
      synced: j['synced'] == true,
    );
  }

  Future<void> write(TourProgress p) => _store.write(
    _key,
    jsonEncode({
      'version': p.version,
      'status': p.status,
      'step': p.step,
      'synced': p.synced,
    }),
  );
}
