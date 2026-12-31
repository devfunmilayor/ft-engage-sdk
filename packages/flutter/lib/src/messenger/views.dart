import 'package:ft_engage_core/ft_engage_core.dart';

List<MessengerTab> visibleTabs(MessengerFeatures f, {required bool help}) {
  bool shown(MessengerTab t) => switch (t) {
    MessengerTab.chats => f.chats,
    MessengerTab.calls => f.calls && f.history,
    MessengerTab.updates => f.inbox,
    MessengerTab.help => f.help && help,
  };
  final tabs = [...f.order.where(shown)];
  return tabs.isEmpty ? const [MessengerTab.chats] : tabs;
}

String tabTitle(MessengerTab t) => switch (t) {
  MessengerTab.chats => 'Chats',
  MessengerTab.calls => 'Calls',
  MessengerTab.updates => 'Updates',
  MessengerTab.help => 'Help',
};
