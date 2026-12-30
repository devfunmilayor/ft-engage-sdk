# Engage Edge AI

Small models that run inside your app, on the person's device. They read what a screen is for, what an error
means, spot names to mask and notice when someone is stuck. Only labels and scores are sent to FT.Engage, never
text.

| Model | What it gives you |
|---|---|
| Screen kind | `ai_kind` on `screen.changed`: sign in, sign up, KYC, OTP, payment, transfer, error, empty, loading, home, settings or other. Issues are raised on every screen that is part of a flow, whatever you named the route. |
| Error meaning | `ai_code` on `ui.error_shown`: wrong credentials, network, timeout, server, insufficient funds, validation, blocked, expired or unknown. Reads English, Nigerian Pidgin, Yoruba, Hausa and Igbo. Issues are grouped by meaning instead of exact wording. |
| Person name | Names on screen are masked on the device before anything is sent, on top of the usual masking of emails, amounts and long numbers. This works with Edge AI off too: every SDK carries a copy of this model. |
| Struggle | `ui.struggle` with a score when a visit looks stuck (repeated errors, going back and forth, long pauses). While the person is still there, the SDK shows help for that error as a banner, even offline. |

## Turn it on

Flutter: `FtEngage.init(..., ai: true)`. Web and React: `FtEngage.init({ ..., ai: true })`. React Native:
`initEngage({ ..., ai: true })`. iOS: `config.ai = true`. Android: `EngageConfig(..., ai = true)`.

The SDK downloads the models once (about 23 KB each, compressed), checks each file against its SHA-256 and keeps
them on the device, so they work offline. If the project turns Edge AI off in the console, the SDK removes them.

## Help text

Set the words shown for each error meaning in the console, under Edge AI. Until you do, the SDK uses short
built-in English text.

## How well they work

Measured on text the models never saw in training: error meaning 99%, screen kind 12 of 12 real screens, person
names 81% of words (names are only masked when two appear together or after a greeting, so an occasional miss
leaves a single word). Names are masked in screen text, button and field names, errors, dialogs, tap labels and crash
report messages. Every platform gives exactly the same labels; the shared test cases are in
`packages/contracts/fixtures/edge_ai`.

## Explain an error in plain words

`explain(message)` returns a title and a short answer for an error the person sees, for your own help button or
chat. Where the device has its own language model (Chrome's built-in model, Apple Intelligence on iOS 26, Gemini
Nano on Android when your app adds `com.google.mlkit:genai-prompt`), it writes the answer in the language of the
error, guided only by your help text. Otherwise the prepared help is returned. The text never leaves the device,
and an answer containing numbers is never shown.
