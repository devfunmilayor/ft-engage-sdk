import 'package:flutter/widgets.dart';

import '../chat/engage_chat_screen.dart';
import '../chat/previous_chats.dart';
import '../support/engage_support_chat.dart';

/// The SDK's own chat screens. What is said there is between the person and
/// the team, so it is never read as screen text.
bool holdsConversation(Widget w) =>
    w is EngageChatScreen ||
    w is EngageSupportChat ||
    w is PreviousChatsScreen ||
    w is PreviousChatScreen;
