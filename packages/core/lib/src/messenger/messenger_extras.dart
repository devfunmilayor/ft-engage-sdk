part of 'messenger.dart';

extension MessengerExtras on EngageMessengerData {
  /// Silences one chat on this phone. Shown at once and put back if refused.
  Future<bool> setChatMuted(String conversationId, bool muted) async {
    void show(bool on) {
      final next = {..._snap.features.mutedChats};
      on ? next.add(conversationId) : next.remove(conversationId);
      _set(_snap.copyWith(features: _snap.features.withMuted(next)));
    }

    show(muted);
    try {
      await api.muteChat(conversationId, muted);
      return true;
    } on Object {
      show(!muted);
      return false;
    }
  }

  /// Asks for a copy by email. Returns the line to show the customer.
  Future<String> emailChat(String conversationId) async {
    try {
      await api.emailChat(conversationId);
      return 'Sent. Check your email.';
    } on ChatProblem catch (e) {
      return switch (e.code) {
        'no_email' => 'There is no email address on your account.',
        'rate_limited' =>
          'A copy was sent a little while ago. Try again later.',
        _ => 'The copy could not be sent.',
      };
    } on Object {
      return 'The copy could not be sent. Check your network.';
    }
  }
}
