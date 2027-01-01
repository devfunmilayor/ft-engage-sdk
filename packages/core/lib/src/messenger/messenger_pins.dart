part of 'messenger.dart';

/// Pinned chats are kept on this device, for the signed in person.
extension MessengerPins on EngageMessengerData {
  String get _pinsKey => 'messenger.pins.${chat.messengerUserId ?? ''}';

  Future<void> _loadPins() async {
    final raw =
        await chat.messengerStore.read(_pinsKey) ??
        await chat.messengerStore.read('messenger.pins');
    if (raw == null) return;
    try {
      _set(
        _snap.copyWith(
          pins: {...(jsonDecode(raw) as List).whereType<String>()},
        ),
      );
    } on Object {
      return;
    }
  }

  Future<void> togglePin(String conversationId) async {
    final pins = {..._snap.pins};
    if (!pins.remove(conversationId)) pins.add(conversationId);
    _set(_snap.copyWith(pins: pins));
    await chat.messengerStore.write(_pinsKey, jsonEncode(pins.toList()));
    await chat.messengerStore.delete('messenger.pins');
  }
}
