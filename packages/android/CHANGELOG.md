# Changelog

## 0.45.0

- Messenger: the help articles your team published fill the Help tab, with search and a way to say whether an article helped. A help source you pass is still used instead.
- Messenger: customers pick one of the project's topics before a new chat, which places it in the right queue. Topics you pass in the options are used instead.
- Messenger: one chat can be muted on its own.
- Messenger: a signed in customer can have a chat emailed to them (Email me a copy).
- All four are off unless the project switches them on, and need a server with these endpoints.
- `send` takes a `topicId`.
- Screen replay marks the tap that completes a rage burst, as Flutter does. A rage burst is now the same on every SDK: three taps within a second and 48 logical pixels, reported once until the taps pause.
- This changes when `ui.rage_tap` is sent, so rage tap counts may differ from earlier releases.

## 0.44.0

- Messenger: customers see the tickets the team raised on their chats, with status, expected time, history and a way back to the chat.
- Customers can react to a message and see the team's reaction.
- Needs a server with these endpoints, and the project switches Tickets and Reactions, which are off by default.
- The call card in a chat says how the call went (missed, declined, cancelled or not answered).
- Messenger: pinned chats sit at the top of the list. Pins are kept on the device, for each signed in person.
- Messenger: search inside a chat, with the words marked, a match count and a button for earlier messages.
- A picture, voice note or file that is being sent shows how much has gone. A custom `ChatHttp` can override `putReporting` to report it.
- Messenger: on tablets and other windows 720 wide or more, the list and the open chat sit side by side.
- Error reports keep more of a long message: up to three parts (`message`, `message_2`, `message_3`) of 256 characters, masked and grouped as before.

## 0.43.0

- Nothing on the messenger is read as screen text, and a tap there carries no words. Replay pictures are not changed by this.
- New messenger in `ftengage-chat`: `EngageMessenger.open(context, chat)` shows chats, calls, updates and help in one place, with a first-run walkthrough. Voice calls use `EngageCallAudio` from `ftengage-calls`. Customers can share this app's screen from a call, after agreeing, with a red Stop bar; the team can point and highlight. `EngageChatScreen` works as before. The messenger needs a server with the messenger endpoints; the older chat screens work with the server you have.
- A new project setting, off by default, masks names and addresses in screen text more strictly. While it is off, screen text, tap labels, field names and list rows are read and masked as before. While it is on, an address drops the whole piece of text and any capitalised word that is not a common interface word is covered (so product names, places and unusual words are covered too, and apps written in other languages will show little screen text), and words in list rows are not read. Until a new install has read the setting it sends no screen contents, so deploy a server with `GET /v1/sdk/settings` before shipping this. A custom transport must implement `get`, or screen contents are never sent.
- Taps and rage taps now carry the window size (`vw`, `vh`), so the console can place them on a screen picture. It is left out when unknown.
- `taskStarted`, `taskFinished` and `taskFailed` say where a task of yours begins and ends, so the console can show where people stop in it. Name the task, never the person or what they typed.
- Each part of an in-app message (heading, text, picture, button, divider, spacer, rating, countdown, code) can have its own width, height and space above, chosen in the console. No part's size changes another's. A part is never wider than the screen, and words in a fixed height scroll. Messages without these sizes are drawn as before.

## 0.42.0

- Names of people are masked on the device whether or not Edge AI is on, using a small model carried in the package: in screen titles, texts, button labels, field names, errors, dialogs, tap labels, error explanations and crash report messages. A single name that does not follow a greeting can still be missed.
- A tap on a text field no longer reports what was typed in it, and taps on list rows carry no label.

## 0.41.0

- Inbox cards: `InboxMessage` carries `buttons`, `category`, `pinned` and `expiresAt` for your own inbox screen.
- Messages can be sized from the console: width and height as a share of the safe screen with limits in points, corner radius, padding, position and picture fit, with separate values for wide screens. Messages without a size draw as before. Slot views keep their usual size.
- Attention limits from the console are kept on the device: the daily pop-up limit, screens where nothing shows (also `inApp.sensitiveScreens`), and promotions held after a failed payment.

## 0.40.0

- A design saved without `adapt: 1` is now drawn in a slot as saved, as on web, React Native and Flutter, not adapted to the app.
- In-app messages, banners and slots draw the font, weight, size, spacing and italic set in the console (`InAppFont`), with the system text size. A named font is a `res/font` name. `InboxMessage` carries `titleFont` and `bodyFont`.
- Replay privacy: a touch on a PIN pad, a secure field or a sensitive area is kept as that area only (`zonetap`), once when entry starts and once when it ends. No key, position, label or keypad digit leaves the device. Touches elsewhere on the same screen are now recorded.
- New `engageSecureEntry` and `engageVisible` view properties.
- Replay masking: hidden values are replaced by placeholders in the shape of what was there, in place of dark boxes, and amounts of money are hidden unless the project switches them on. Needs a server that accepts `masks` and `zonetap` (deploy the server before shipping this).
- Dates with times and number ranges are no longer covered.
- Messages set to match your app are now drawn that way: the activity theme's colours and font, light or dark, the text size, `EngageDesign`, alignment, columns, the window size, right to left, reduced motion and high contrast. Messages saved without this setting look as they did.
- Slots: `EngageSlotView(context, engage, "home_top")` puts a banner or carousel from the console inside your screen, in Views or through `AndroidView` in Compose. Slot messages never appear over the app, and the slots you show are reported so the console can offer them.
- The app's brand colours, font names and shapes are reported for console previews. New `EngageConfig(shareDesign = false)` turns the upload off.
