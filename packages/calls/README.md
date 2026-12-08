# ft_engage_calls

Voice calls over the internet between your app's customers and your team, on FT.Engage support chat. Audio goes
peer to peer over WebRTC; the call is set up through FT.Engage's live socket.

```yaml
dependencies:
  ft_engage_flutter: ^0.24.0
  ft_engage_calls: ^0.24.0
```

```dart
final engage = await FtEngage.init(
  publicKey: 'pk_live_…',
  endpoint: Uri.parse('https://api.example.com'),
  liveEndpoint: Uri.parse('wss://live.example.com/v1/graphql/ws'),
);

// Call the team once an agent has the chat.
final call = await SupportCall.call(engage.client);

// Or answer the agent's ringing call, from the live chat.
engage.client.watchSupportChat().listen((chat) async {
  final ringing = chat?.call;
  if (ringing != null && ringing.status == 'ringing' && ringing.startedBy == 'agent') {
    final call = await SupportCall.answer(engage.client, ringing.id);
  }
});

call?.mute(true);
await call?.hangUp();
```

Add microphone permission: `NSMicrophoneUsageDescription` in iOS `Info.plist`, and `RECORD_AUDIO` on Android (asked at
runtime). Each agent seat includes 500 call minutes a month.
