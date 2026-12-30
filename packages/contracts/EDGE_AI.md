# Engage Edge AI: the shared recipe

Every SDK runs the same small models on the device and must give the same answers. The models, test cases and
feature vectors are in `fixtures/edge_ai/`. Each SDK's test suite reads them.

## Models

| Name | Kind | Input | Labels |
|---|---|---|---|
| `error-meaning` | `ngram-linear` | the error text a person sees | `wrong_credentials`, `network`, `timeout`, `server`, `insufficient_funds`, `validation`, `blocked`, `expired`, `unknown` |
| `screen-kind` | `ngram-linear` | the screen text (see below) | `sign_in`, `sign_up`, `kyc`, `otp`, `payment`, `transfer`, `error`, `empty`, `loading`, `home`, `settings`, falling back to `other` |
| `person-name` | `ngram-linear` | one word | `name`, `other` |
| `struggle` | `logistic` | eight numbers about one screen visit | a score from 0 to 1 |

## Turning text into features

1. Lowercase the whole string with the platform's default, locale-free lowercasing.
2. For each code point: drop combining marks (U+0300 to U+036F); fold the accented letters listed in `FOLD`
   (Yoruba, Hausa, Igbo and Latin accents) to their base letter; map ASCII digits and the masking dot `•` to `0`;
   keep `a` to `z`; turn anything else into a space.
3. Split on spaces, dropping empty pieces.
4. Features, in this order: `w:` + each word; `b:` + each word, a space and the next word; then for each word,
   `c:` + every 3-letter piece and then every 4-letter piece of `<` + word + `>`.
5. Each feature is hashed with 32-bit FNV-1a over its UTF-8 bytes, and the bucket is the hash modulo `buckets`.

`FOLD` is: a àáâãäåāăąǎ, e èéêëēĕėęěẹẽ, i ìíîïĩīĭįịǐ, o òóôõöōŏőọǒ, u ùúûüũūŭůűųụǔ, n ñńņňǹṅ, s śŝşšṣ,
c çćĉċč, y ýÿŷƴ, b ɓ, d ɗđ, k ƙ, g ĝğġģ, z źżž.

## Predicting with an `ngram-linear` model

`weights` is base64 of `buckets × labels` signed bytes, row by bucket. For every feature bucket `k` (repeats
counted each time), add row `k` to integer sums. Then `z[j] = sums[j] × scale + bias[j]`, take the softmax and
pick the highest, lowest index first on ties. If there are no features, or the top probability is below
`minConfidence`, the answer is the fallback label (`unknown`, `other` or `other`). Labels must match the test cases
exactly; confidences within 0.0001.

## Screen text

The values of `title`, `fields`, `buttons`, `texts` and `errors` from the `screen.changed` properties, the ones
present, joined with ` | `. Names are masked first.

## Names

Words matching `[\p{L}'’-]+` that are at least 3 letters, start with a capital and that `person-name` labels
`name` are masked with one `•` per character when two or more are next to each other (only spaces between them),
or when one comes within the first four words, right after a greeting (hi, hello, hey, dear, welcome, good
morning, good afternoon, good evening, ẹ káàárọ̀, ina kwana, nnọọ). Names are masked in `title`, `texts`, `buttons`,
`fields`, `errors`, `dialog`, error messages and tap labels before anything is queued.

Name masking does not depend on Edge AI. Each SDK carries a copy of `person-name` in its own code, made with
`node tool/names_model.mjs` from `fixtures/edge_ai/person-name.json`, and applies it to every item on the screen.
A downloaded model is applied as well.

## Struggle

Kept for the current screen visit: `errors` shown, `repeats` (times this screen was opened in the last 5 minutes,
minus one), `backtracks` (returns to the screen before the last one in that window), `edits` (content changes
that were not errors), `seconds` on the visit, `idle` (seconds since the last change), `same_error` (1 when the same
error text was shown twice this session) and `flow` (1 when the screen kind is sign in, sign up, KYC, OTP, payment
or transfer). The model input is `ln(1+errors)`, `ln(1+repeats)`, `ln(1+backtracks)`, `ln(1+edits)/3`,
`ln(1+min(seconds,600))/6`, `ln(1+min(idle,300))/6`, `same_error`, `flow`; the score is the logistic of
`bias + Σ weight × input`.

The score is checked after each content change and when the person leaves the screen. The first time on a visit
it reaches 0.7, the SDK sends `ui.struggle` with `score`, `ai_code` (the last error meaning, or `unknown`),
`ai_kind` and `ai_v`, and, while the person is still on the screen, shows the help for that code as a bottom
banner, at most once a day per code. The help comes from the manifest, or the built-in English text.

## Events

| Event | Added properties |
|---|---|
| `screen.changed` | `ai_kind`, `ai_v` (`screen-kind@1`) |
| `ui.error_shown` | `ai_code`, `ai_v` (`error-meaning@1`), `ai_kind` |
| `ui.struggle` | `score`, `ai_code`, `ai_kind`, `ai_v` (`struggle@1`) |

Only labels and scores are added. No text is ever sent because of Edge AI.

## Delivery

`GET /v1/models` with the public key returns `{ models: [{ name, version, sha256, bytes }], help: { code: { title,
body } } }`, or 403 when the project turned Edge AI off, in which case the SDK deletes every model it kept.
`GET /v1/models/{name}/{version}` returns the model file. The SDK checks each file's SHA-256 against the manifest,
never uses a file that fails, keeps files on the device and works offline from them. About 23 KB gzipped per model.

## Help agent

`explain(message)` turns an error into plain words on the device. The message is masked (`redactText`, then names),
its meaning is read with `error-meaning`, and the help for that meaning is looked up. When the device has a language
model, it is given `instructions` and the prompt `Error: {masked}\nMeaning: {code words}\nGuidance: {title}. {body}`,
exactly as in `fixtures/edge_ai/help_agent.json`. Its answer has its whitespace collapsed, is refused if it holds a
run of four or more digits, and is cut to 320 characters. A missing, refused, failed or late answer (8 seconds)
falls back to the prepared help. Nothing is sent anywhere.

| Platform | Device model |
|---|---|
| Web | Chrome's built-in Prompt API, when the model is already downloaded |
| iOS | Apple Foundation Models (Apple Intelligence, iOS 26 and later) |
| Android | Gemini Nano through ML Kit's Prompt API, when the app adds `com.google.mlkit:genai-prompt` |
| Flutter, React Native | Any `OnDeviceModel` the app passes; otherwise the prepared help |
