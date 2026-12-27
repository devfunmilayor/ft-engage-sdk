class PushState {
  const PushState({required this.status, this.token});

  final String status;
  final String? token;

  static const unknown = PushState(status: 'unknown');

  @override
  bool operator ==(Object other) =>
      other is PushState && other.status == status && other.token == token;

  @override
  int get hashCode => Object.hash(status, token);
}

abstract interface class PushSource {
  Future<PushState> read();
}

/// A source that can also say which notifications arrived and were tapped, as
/// each payload's `data`. `FtEngage.init` reports them, so campaigns show
/// deliveries and opens without more code. It does not cover the tap that
/// launched a closed app: the platform hands that out once, and the app needs
/// it to choose the screen.
abstract interface class PushReceipts {
  Stream<Map<String, Object?>> get received;

  Stream<Map<String, Object?>> get opened;
}

abstract interface class PushChanges {
  Stream<void> get changes;
}

abstract interface class PushPermission {
  Future<PushState> request();
}
