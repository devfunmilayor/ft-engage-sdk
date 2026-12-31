import 'package:flutter/widgets.dart';

import '../chat/engage_chat_screen.dart';
import '../chat/previous_chats.dart';
import '../messenger/engage_messenger.dart';
import '../support/engage_support_chat.dart';
import 'engage_marker.dart';

/// The SDK's own chat screens. What is said there is between the person and
/// the team, so it is never read as screen text.
bool holdsConversation(Widget w) =>
    w is ConversationContent ||
    w is EngageMessenger ||
    w is EngageChatScreen ||
    w is EngageSupportChat ||
    w is PreviousChatsScreen ||
    w is PreviousChatScreen;

/// The messenger, and the sheets and cards it draws outside itself. Nothing
/// inside is read as screen text, and a tap there carries no words.
class ConversationContent extends SingleChildRenderObjectWidget {
  const ConversationContent({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderEngageMarker(MarkerKind.conversation, null, false);
}
