part of 'messenger.dart';

extension MessengerTour on EngageMessengerData {
  Future<void> saveTour(String status, int step) async {
    final version = _snap.features.walkthrough.version;
    await _tour.write(
      TourProgress(version: version, status: status, step: step),
    );
    await _pushTour();
  }

  Future<void> _pushTour() async {
    final p = await _tour.read();
    if (p == null || p.synced) return;
    try {
      await api.tour(p.version, p.status, p.step);
      await _tour.write(
        TourProgress(
          version: p.version,
          status: p.status,
          step: p.step,
          synced: true,
        ),
      );
    } on Object {
      return;
    }
  }

  Future<bool> tourDue() async {
    final w = _snap.features.walkthrough;
    if (!w.on || w.done) return false;
    final local = await _tour.read();
    return local == null || local.version < w.version || !local.done;
  }
}
