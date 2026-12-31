import 'package:ft_engage_core/ft_engage_core.dart';

import 'views.dart';

class TourStep {
  const TourStep(
    this.name,
    this.title,
    this.body, {
    this.anchor,
    this.tab,
    this.inChat = false,
  });

  final String name;
  final String title;
  final String body;
  final String? anchor;
  final MessengerTab? tab;
  final bool inChat;
}

List<TourStep> tourSteps(
  MessengerSnapshot s, {
  required bool help,
  required bool calls,
  bool topics = false,
}) {
  final f = s.features;
  final team = s.theme.teamName ?? 'our';
  final tabs = visibleTabs(f, help: help);
  final chats = tabs.contains(MessengerTab.chats);
  final steps = [
    TourStep(
      'welcome',
      'Welcome to $team support',
      f.assistant
          ? 'Message us here. Our assistant answers first, and you can ask '
                'for a person at any time.'
          : 'A quick tour of where everything is. It takes under a minute.',
    ),
    if (chats && f.history)
      const TourStep(
        'history',
        'Every chat is kept',
        'Scroll back through past conversations, or search for a word '
            'someone said.',
        anchor: 'history',
        tab: MessengerTab.chats,
      ),
    if (chats)
      TourStep(
        'newChat',
        'Start a new chat',
        topics
            ? 'Pick a topic and you reach the right team first time.'
            : 'One tap and you are talking to the team.',
        anchor: 'newChat',
        tab: MessengerTab.chats,
      ),
    if (chats)
      TourStep(
        'composer',
        'Say it your way',
        '${f.attachments && f.voiceNotes ? 'Type, send a photo or document, '
                      'or record a voice note.' : 'Type your message and see when it is read.'}'
            ' Card numbers, PINs and codes are hidden.',
        anchor: 'composer',
        tab: MessengerTab.chats,
        inChat: true,
      ),
    if (chats && calls)
      const TourStep(
        'callButton',
        'Call from any chat',
        'The person who answers already knows what you wrote. Calls are '
            'recorded.',
        anchor: 'callButton',
        tab: MessengerTab.chats,
        inChat: true,
      ),
    if (f.screenShare && calls)
      const TourStep(
        'share',
        'Show us what you see',
        'During a call you can share this app\'s screen. Private values stay '
            'hidden and you can stop at any time.',
      ),
    if (tabs.contains(MessengerTab.calls))
      const TourStep(
        'calls',
        'Your calls in one place',
        'Missed, received and dialled calls, each with a call back button.',
        anchor: 'tab-calls',
        tab: MessengerTab.calls,
      ),
    if (tabs.contains(MessengerTab.updates))
      const TourStep(
        'updates',
        'News from us lands here',
        'Offers, safety notices and account news, with a badge when unread.',
        anchor: 'tab-updates',
        tab: MessengerTab.updates,
      ),
    if (tabs.contains(MessengerTab.help))
      const TourStep(
        'help',
        'Answers without waiting',
        'Search short articles. If one does not help, chat with us from the '
            'same page.',
        anchor: 'tab-help',
        tab: MessengerTab.help,
      ),
    const TourStep(
      'done',
      'You are set',
      'You can replay this tour from the More menu at any time.',
    ),
  ];
  return [
    for (final step in steps)
      TourStep(
        step.name,
        step.title,
        f.walkthrough.text[step.name] ?? step.body,
        anchor: step.anchor,
        tab: step.tab,
        inChat: step.inChat,
      ),
  ];
}
