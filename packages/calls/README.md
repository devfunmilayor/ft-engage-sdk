# ft_engage_calls

Voice calls over the internet between your app's customers and your team, on FT.Engage support chat. Audio goes
peer to peer over WebRTC; the call is set up through FT.Engage's live socket.

```yaml
dependencies:
  ft_engage_flutter: ^0.34.1
  ft_engage_calls: ^0.34.1
```

```dart
final engage = await FtEngage.init(
  publicKey: 'pk_live_…',
  endpoint: Uri.parse('https://api.example.com'),
  liveEndpoint: Uri.parse('wss://live.example.com/v1/graphql/ws'),
);

// The ready-made call screen: asks the customer to accept the recording, calls, and shows mute, speaker and end.
await showSupportCall(context, engage.client);

// Put a Call button in the chat header.
await EngageChatScreen.open(
  context,
  chat,
  onCall: (context) => showSupportCall(context, engage.client),
);

// Or place the call yourself, and learn why when there is none.
final placed = await SupportCall.place(engage.client);
// placed.call is the call; placed.refusal is CallRefusal.needsAgent, minutesUsedUp, notRecordable, noChat or unavailable.

// Or answer the agent's ringing call, from the live chat.
engage.client.watchSupportChat().listen((chat) async {
  final ringing = chat?.call;
  if (ringing != null && ringing.status == 'ringing' && ringing.startedBy == 'agent') {
    await showSupportCall(context, engage.client, answerCallId: ringing.id);
  }
});

placed.call?.mute(true);
await placed.call?.hangUp();
```

## Every call is recorded

Calls with the team are always recorded, both voices. The team's console does the recording and plays a short
spoken notice, "This call is being recorded", as soon as someone picks up, so you hear it as well. The call screen
says so before it dials, asks the customer to accept, and shows a "This call is recorded" badge for the whole call.
If the team's side cannot record, the call is refused (`CallRefusal.notRecordable`) instead of being made unrecorded.
The customer can still talk to a person through chat. Your team plays the recordings back from the chat in the
console.

When no agent is on the chat yet, `CallRefusal.needsAgent` is returned and the call screen offers *Talk to a
person*.

Add microphone permission: `NSMicrophoneUsageDescription` in iOS `Info.plist`, and `RECORD_AUDIO` on Android (asked at
runtime). Each agent seat includes 500 call minutes a month.
