import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../chat/chat_api.dart';
import '../chat/chat_engine.dart';
import '../chat/chat_models.dart';
import '../inbox.dart';
import 'api.dart';
import 'features.dart';
import 'items.dart';
import 'json.dart';
import 'snapshot.dart';
import 'socket.dart';
import 'tour_store.dart';

part 'messenger_extras.dart';
part 'messenger_lists.dart';
part 'messenger_pins.dart';
part 'messenger_sync.dart';
part 'messenger_tour.dart';

class EngageMessengerData {
  EngageMessengerData(
    this.chat, {
    MessengerSocket? socket,
    Duration Function()? jitter,
    this.presenceFor = const Duration(seconds: 90),
  }) : api = MessengerApi(chat.messengerApi),
       _jitter =
           jitter ?? (() => Duration(milliseconds: Random().nextInt(3000))) {
    chat.messengerApi.messenger = true;
    final url = chat.messengerLiveUrl;
    _socket =
        socket ??
        (url == null
            ? null
            : MessengerSocket(url, api.token, seal: chat.messengerSeal));
    _tour = TourStore(chat.messengerStore, chat.messengerUserId ?? '');
  }

  final FtEngageChat chat;
  final MessengerApi api;
  final Duration presenceFor;
  Timer? _teamStale;
  Timer? _agentsStale;
  final Duration Function() _jitter;
  late final TourStore _tour;
  MessengerSocket? _socket;
  MessengerSnapshot _snap = const MessengerSnapshot();
  final _changes = StreamController<MessengerSnapshot>.broadcast();
  void Function()? _stopOverview;
  Timer? _later;
  final _dirty = <String>{};
  final _cache = <String, dynamic>{};
  bool _disposed = false;

  /// The server refused the lists of this customer, whatever else it answers.
  bool _listRefused = false;
  int _searches = 0;

  MessengerSnapshot get snapshot => _snap;

  MessengerSocket? get socket => _socket;

  Stream<MessengerSnapshot> get changes async* {
    yield _snap;
    yield* _changes.stream;
  }

  void _set(MessengerSnapshot s) {
    if (_disposed) return;
    _snap = _listRefused && s.status == 'ready'
        ? s.copyWith(status: 'signin')
        : s;
    _changes.add(_snap);
  }

  void _ageTeam() {
    _teamStale?.cancel();
    if (_snap.teamOnline == null) return;
    _teamStale = Timer(
      presenceFor,
      () => _set(_snap.copyWith(teamOnline: () => null)),
    );
  }

  void _ageAgents() {
    _agentsStale?.cancel();
    final history = _snap.history;
    if (history == null || !history.any((h) => h.agentOnline != null)) return;
    _agentsStale = Timer(
      presenceFor,
      () => _set(
        _snap.copyWith(
          history: [
            for (final h in _snap.history ?? history) h.withoutPresence,
          ],
        ),
      ),
    );
  }
}
