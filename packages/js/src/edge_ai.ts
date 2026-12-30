/**
 * Engage Edge AI: small models that run on the device and send only labels and scores, never text.
 * The recipe is in packages/contracts/EDGE_AI.md and every SDK reproduces it exactly.
 */
import { NAMES_MODEL } from './names_model.ts';

const FOLD: Record<string, string> = {};
for (const [base, letters] of Object.entries({
  a: 'àáâãäåāăąǎ', e: 'èéêëēĕėęěẹẽ', i: 'ìíîïĩīĭįịǐ', o: 'òóôõöōŏőọǒ', u: 'ùúûüũūŭůűųụǔ',
  n: 'ñńņňǹṅ', s: 'śŝşšṣ', c: 'çćĉċč', y: 'ýÿŷƴ', b: 'ɓ', d: 'ɗđ', k: 'ƙ', g: 'ĝğġģ', z: 'źżž',
})) {
  for (const ch of letters) FOLD[ch] = base;
}

/** Lowercases, drops accents, turns digits into 0 and everything else that is not a to z into single spaces. */
export const normalise = (text: string): string => {
  let out = '';
  for (const raw of text.toLowerCase()) {
    const cp = raw.codePointAt(0)!;
    if (cp >= 0x300 && cp <= 0x36f) continue;
    const ch = FOLD[raw] ?? raw;
    if ((ch >= '0' && ch <= '9') || ch === '•') out += '0';
    else if (ch >= 'a' && ch <= 'z') out += ch;
    else out += ' ';
  }
  return out.split(' ').filter((w) => w !== '').join(' ');
};

export const features = (text: string): string[] => {
  const n = normalise(text);
  const words = n === '' ? [] : n.split(' ');
  const out = words.map((w) => `w:${w}`);
  for (let i = 0; i + 1 < words.length; i++) out.push(`b:${words[i]} ${words[i + 1]}`);
  for (const w of words) {
    const s = `<${w}>`;
    for (const size of [3, 4]) for (let i = 0; i + size <= s.length; i++) out.push(`c:${s.slice(i, i + size)}`);
  }
  return out;
};

const utf8 = new TextEncoder();

export const fnv1a = (text: string): number => {
  let h = 0x811c9dc5;
  for (const byte of utf8.encode(text)) {
    h ^= byte;
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h >>> 0;
};

export const buckets = (text: string, size: number): number[] => features(text).map((f) => fnv1a(f) % size);

export interface Prediction {
  label: string;
  confidence: number;
}

const decode = (b64: string): Int8Array => {
  const bin = typeof atob === 'function' ? atob(b64) : Buffer.from(b64, 'base64').toString('binary');
  const out = new Int8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = (bin.charCodeAt(i) << 24) >> 24;
  return out;
};

const FALLBACK: Record<string, string> = { 'error-meaning': 'unknown', 'screen-kind': 'other', 'person-name': 'other' };

/** A hashed n-gram linear classifier, weights stored as int8. */
export class TextModel {
  readonly name: string;
  readonly version: number;
  readonly labels: string[];
  private readonly size: number;
  private readonly scale: number;
  private readonly bias: number[];
  private readonly weights: Int8Array;
  private readonly min: number;

  constructor(json: Record<string, unknown>) {
    if (json.kind !== 'ngram-linear') throw new Error('not an n-gram model');
    this.name = String(json.name);
    this.version = Number(json.version);
    this.labels = json.labels as string[];
    this.size = Number(json.buckets);
    this.scale = Number(json.scale);
    this.bias = json.bias as number[];
    this.min = Number(json.minConfidence ?? 0);
    this.weights = decode(String(json.weights));
    if (this.weights.length !== this.size * this.labels.length) throw new Error('model weights do not match its size');
  }

  get tag(): string {
    return `${this.name}@${this.version}`;
  }

  predict(text: string): Prediction {
    const n = this.labels.length;
    const sums = new Array<number>(n).fill(0);
    const hits = buckets(text, this.size);
    const fallback = FALLBACK[this.name] ?? this.labels[this.labels.length - 1]!;
    if (hits.length === 0) return { label: fallback, confidence: 0 };
    for (const k of hits) for (let j = 0; j < n; j++) sums[j]! += this.weights[k * n + j]!;
    const z = sums.map((s, j) => s * this.scale + this.bias[j]!);
    const top = Math.max(...z);
    const e = z.map((v) => Math.exp(v - top));
    const total = e.reduce((a, b) => a + b, 0);
    let best = 0;
    for (let j = 1; j < n; j++) if (e[j]! > e[best]!) best = j;
    const confidence = e[best]! / total;
    return confidence < this.min ? { label: fallback, confidence } : { label: this.labels[best]!, confidence };
  }
}

export const STRUGGLE_FEATURES = ['errors', 'repeats', 'backtracks', 'edits', 'seconds', 'idle', 'same_error', 'flow'] as const;
export type StruggleInput = Record<(typeof STRUGGLE_FEATURES)[number], number>;

/** Logistic regression over what happened on one screen visit. */
export class StruggleModel {
  readonly version: number;
  private readonly weights: number[];
  private readonly bias: number;

  constructor(json: Record<string, unknown>) {
    if (json.kind !== 'logistic') throw new Error('not a logistic model');
    this.version = Number(json.version);
    this.weights = json.weights as number[];
    this.bias = Number(json.bias);
  }

  get tag(): string {
    return `struggle@${this.version}`;
  }

  score(f: StruggleInput): number {
    const l = (v: number) => Math.log(1 + Math.max(0, v));
    const x = [l(f.errors), l(f.repeats), l(f.backtracks), l(f.edits) / 3, l(Math.min(f.seconds, 600)) / 6, l(Math.min(f.idle, 300)) / 6, f.same_error ? 1 : 0, f.flow ? 1 : 0];
    let z = this.bias;
    for (let i = 0; i < x.length; i++) z += this.weights[i]! * x[i]!;
    return 1 / (1 + Math.exp(-z));
  }
}

export const FLOW_KINDS = new Set(['sign_in', 'sign_up', 'kyc', 'otp', 'payment', 'transfer']);
const GREETING = /^(hi|hello|hey|dear|welcome|good morning|good afternoon|good evening|ẹ káàárọ̀|ina kwana|nnọọ)(?=[\s,!.]|$)/iu;

/** Masks words a person-name model reads as names: two or more in a row, or one right after a greeting. */
export const maskNames = (model: TextModel, text: string): string => {
  const words = [...text.matchAll(/[\p{L}'’-]+/gu)].map((m) => ({ start: m.index!, end: m.index! + m[0].length, word: m[0] }));
  const named = words.map((w) => w.word.length >= 3 && /^\p{Lu}/u.test(w.word) && model.predict(w.word).label === 'name');
  const joined = (a: number, b: number) => text.slice(words[a]!.end, words[b]!.start).trim() === '';
  let out = '';
  let at = 0;
  words.forEach((w, i) => {
    if (!named[i]) return;
    const run = (i > 0 && named[i - 1] && joined(i - 1, i)) || (i + 1 < words.length && named[i + 1] && joined(i, i + 1));
    const before = text.slice(0, w.start).trim();
    const greeted = before !== '' && i <= 3 && GREETING.test(before);
    if (!run && !greeted) return;
    out += text.slice(at, w.start) + '•'.repeat([...w.word].length);
    at = w.end;
  });
  return out + text.slice(at);
};

let bundled: TextModel | null = null;

/** Names are masked with the model in the package, whether or not Edge AI is on. */
export const hideNames = (text: string): string => maskNames((bundled ??= new TextModel(NAMES_MODEL)), text);

/** What happened on the current screen visit, kept to score struggle. */
export class StruggleTracker {
  private visits: Array<{ screen: string; at: number }> = [];
  private seenErrors = new Set<string>();
  private errors = 0;
  private edits = 0;
  private sameError = false;
  private startedAt = 0;
  private changedAt = 0;
  private reported = false;
  kind: string | null = null;

  enter(screen: string, at: number) {
    this.visits = [...this.visits.filter((v) => at - v.at <= 300_000), { screen, at }];
    this.errors = 0;
    this.edits = 0;
    this.startedAt = at;
    this.changedAt = at;
    this.reported = false;
    this.kind = null;
  }

  changed(at: number) {
    this.edits += 1;
    this.changedAt = at;
  }

  error(message: string, at: number) {
    this.errors += 1;
    this.changedAt = at;
    if (this.seenErrors.has(message)) this.sameError = true;
    this.seenErrors.add(message);
  }

  input(at: number): StruggleInput {
    const screen = this.visits[this.visits.length - 1]?.screen;
    const names = this.visits.map((v) => v.screen);
    let backtracks = 0;
    for (let i = 2; i < names.length; i++) if (names[i] === names[i - 2] && names[i] !== names[i - 1]) backtracks += 1;
    return {
      errors: this.errors,
      repeats: Math.max(0, names.filter((n) => n === screen).length - 1),
      backtracks,
      edits: this.edits,
      seconds: Math.max(0, (at - this.startedAt) / 1000),
      idle: Math.max(0, (at - this.changedAt) / 1000),
      same_error: this.sameError ? 1 : 0,
      flow: this.kind !== null && FLOW_KINDS.has(this.kind) ? 1 : 0,
    };
  }

  /** True the first time on a visit that the score crosses the line. */
  crossed(score: number): boolean {
    if (this.reported || score < 0.7) return false;
    this.reported = true;
    return true;
  }

  forget() {
    this.visits = [];
    this.seenErrors.clear();
    this.sameError = false;
  }
}

export interface HelpText {
  title: string;
  body: string;
}

export const DEFAULT_HELP: Record<string, HelpText> = {
  wrong_credentials: { title: 'Trouble signing in?', body: 'Check the details you typed, or reset your password or PIN.' },
  network: { title: 'You seem to be offline', body: 'Check your data or Wi-Fi, then try again. Nothing was lost.' },
  timeout: { title: 'This is taking a while', body: 'Your network may be slow. Wait a moment, then try again.' },
  server: { title: 'It is not you, it is us', body: 'Something failed on our side. Please try again in a few minutes.' },
  insufficient_funds: { title: 'Not enough money for this', body: 'Add money to your account or try a smaller amount.' },
  validation: { title: 'Something needs fixing', body: 'Check the field marked in red, then try again.' },
  blocked: { title: 'This is on hold', body: 'For your safety this was stopped. Contact support to sort it out.' },
  expired: { title: 'That has expired', body: 'Ask for a new code or sign in again to carry on.' },
  unknown: { title: 'Need a hand?', body: 'It looks like this is not going smoothly. Our support team can help.' },
};

export interface EdgeModels {
  errors: TextModel | null;
  screens: TextModel | null;
  names: TextModel | null;
  struggle: StruggleModel | null;
  help: Record<string, HelpText>;
}

const K = new Uint32Array([
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
]);

/** SHA-256 in plain JavaScript, for runtimes without WebCrypto such as React Native. */
export const sha256Plain = (bytes: Uint8Array): string => {
  const bitLength = bytes.length * 8;
  const padded = new Uint8Array(Math.ceil((bytes.length + 9) / 64) * 64);
  padded.set(bytes);
  padded[bytes.length] = 0x80;
  const view = new DataView(padded.buffer);
  view.setUint32(padded.length - 8, Math.floor(bitLength / 0x100000000));
  view.setUint32(padded.length - 4, bitLength >>> 0);
  const h = new Uint32Array([0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]);
  const w = new Uint32Array(64);
  const rotr = (x: number, n: number) => (x >>> n) | (x << (32 - n));
  for (let off = 0; off < padded.length; off += 64) {
    for (let i = 0; i < 16; i++) w[i] = view.getUint32(off + i * 4);
    for (let i = 16; i < 64; i++) {
      const s0 = rotr(w[i - 15]!, 7) ^ rotr(w[i - 15]!, 18) ^ (w[i - 15]! >>> 3);
      const s1 = rotr(w[i - 2]!, 17) ^ rotr(w[i - 2]!, 19) ^ (w[i - 2]! >>> 10);
      w[i] = (w[i - 16]! + s0 + w[i - 7]! + s1) >>> 0;
    }
    let [a, b, c, d, e, f, g, hh] = [h[0]!, h[1]!, h[2]!, h[3]!, h[4]!, h[5]!, h[6]!, h[7]!];
    for (let i = 0; i < 64; i++) {
      const t1 = (hh + (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) + ((e & f) ^ (~e & g)) + K[i]! + w[i]!) >>> 0;
      const t2 = ((rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c))) >>> 0;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) >>> 0;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) >>> 0;
    }
    const add = [a, b, c, d, e, f, g, hh];
    for (let i = 0; i < 8; i++) h[i] = (h[i]! + add[i]!) >>> 0;
  }
  return [...h].map((x) => x.toString(16).padStart(8, '0')).join('');
};

const sha256 = async (bytes: Uint8Array<ArrayBuffer>): Promise<string> => {
  const subtle = globalThis.crypto?.subtle;
  if (!subtle) return sha256Plain(bytes);
  const digest = await subtle.digest('SHA-256', bytes);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
};

export interface ModelSource {
  manifest: () => Promise<{ status: number; body: string | null }>;
  model: (name: string, version: number) => Promise<string | null>;
  get: (key: string) => Promise<string | null>;
  set: (key: string, value: string) => Promise<void>;
  remove: (key: string) => Promise<void>;
}

interface ManifestEntry {
  name: string;
  version: number;
  sha256: string;
}

const build = (name: string, text: string): TextModel | StruggleModel => {
  const json = JSON.parse(text) as Record<string, unknown>;
  return name === 'struggle' ? new StruggleModel(json) : new TextModel(json);
};

/**
 * Fetches the manifest, downloads any model that changed, checks each file's SHA-256 against the manifest and
 * keeps it on the device. Works offline from what was kept. A 403 means the project turned Edge AI off, so
 * everything kept is removed.
 */
export const loadModels = async (source: ModelSource): Promise<EdgeModels | null> => {
  let manifest: { models: ManifestEntry[]; help?: Record<string, HelpText> } | null = null;
  try {
    const r = await source.manifest();
    if (r.status === 403) {
      for (const n of ['error-meaning', 'screen-kind', 'person-name', 'struggle', 'manifest']) await source.remove(`ai.${n}`);
      return null;
    }
    if (r.status === 200 && r.body) {
      manifest = JSON.parse(r.body);
      await source.set('ai.manifest', r.body);
    }
  } catch {
    manifest = null;
  }
  if (manifest === null) {
    const kept = await source.get('ai.manifest');
    if (!kept) return null;
    manifest = JSON.parse(kept);
  }
  const loaded: Record<string, TextModel | StruggleModel> = {};
  for (const entry of manifest!.models ?? []) {
    try {
      let text = await source.get(`ai.${entry.name}`);
      if (text === null || (await sha256(utf8.encode(text))) !== entry.sha256) {
        text = await source.model(entry.name, entry.version);
        if (text === null || (await sha256(utf8.encode(text))) !== entry.sha256) continue;
        await source.set(`ai.${entry.name}`, text);
      }
      loaded[entry.name] = build(entry.name, text);
    } catch {
      continue;
    }
  }
  return {
    errors: (loaded['error-meaning'] as TextModel | undefined) ?? null,
    screens: (loaded['screen-kind'] as TextModel | undefined) ?? null,
    names: (loaded['person-name'] as TextModel | undefined) ?? null,
    struggle: (loaded.struggle as StruggleModel | undefined) ?? null,
    help: { ...DEFAULT_HELP, ...(manifest!.help ?? {}) },
  };
};

/** What the on-device help agent is told. The same words on every platform. */
export const HELP_INSTRUCTIONS =
  'You help people using a mobile or web app. A screen just showed them an error. In at most two short sentences, in the same language as the error, say what it most likely means and what to do next. Use only the guidance given. Never ask for, repeat or mention passwords, PINs, one-time codes, card numbers or account numbers. If you are unsure, suggest contacting support.';

export const CODE_WORDS: Record<string, string> = {
  wrong_credentials: 'the details typed were not accepted',
  network: 'the device is offline or the network is weak',
  timeout: 'the request took too long',
  server: 'the app had a problem on its side',
  insufficient_funds: 'there is not enough money for this',
  validation: 'a field needs fixing',
  blocked: 'it was blocked, declined or locked',
  expired: 'a code, link or session expired',
  unknown: 'not clear',
};

export const helpPrompt = (message: string, code: string, help: HelpText): string =>
  `Error: ${message}\nMeaning: ${CODE_WORDS[code] ?? CODE_WORDS.unknown}\nGuidance: ${help.title}. ${help.body}`;

/** Keeps a model's answer short and plain, or null when it cannot be shown. */
export const cleanAnswer = (text: string | null | undefined): string | null => {
  const t = (text ?? '').replace(/\s+/g, ' ').trim();
  if (t === '' || /\d[\d\s-]{3,}\d|\d{4,}/.test(t)) return null;
  return t.length <= 320 ? t : `${t.slice(0, 317).replace(/\s+\S*$/, '')}...`;
};

/** A language model that runs on the device. */
export interface OnDeviceModel {
  answer(instructions: string, prompt: string): Promise<string | null>;
}

interface BrowserLanguageModel {
  availability(): Promise<string>;
  create(options: { initialPrompts: Array<{ role: string; content: string }> }): Promise<{ prompt(text: string): Promise<string>; destroy?(): void }>;
}

/** The browser's built-in model (Chrome's Prompt API) when it is already downloaded, or null. */
export const browserModel = (): OnDeviceModel | null => {
  const lm = (globalThis as { LanguageModel?: BrowserLanguageModel }).LanguageModel;
  if (!lm) return null;
  return {
    async answer(instructions, prompt) {
      if ((await lm.availability()) !== 'available') return null;
      const session = await lm.create({ initialPrompts: [{ role: 'system', content: instructions }] });
      try {
        return await session.prompt(prompt);
      } finally {
        session.destroy?.();
      }
    },
  };
};

export interface Explanation {
  code: string;
  title: string;
  answer: string;
  /** `device_model` when the device's own language model wrote the answer, `prepared` for the project's help text. */
  source: 'device_model' | 'prepared';
}

/** Explains an error in plain words: the device's language model when it has one, the prepared help otherwise. */
export const explainError = async (
  message: string,
  models: EdgeModels | null,
  model: OnDeviceModel | null,
  timeoutMs = 8000,
): Promise<Explanation> => {
  const hidden = hideNames(message);
  const masked = models?.names ? maskNames(models.names, hidden) : hidden;
  const code = models?.errors?.predict(message).label ?? 'unknown';
  const help = models?.help[code] ?? DEFAULT_HELP[code] ?? DEFAULT_HELP.unknown!;
  const prepared: Explanation = { code, title: help.title, answer: help.body, source: 'prepared' };
  if (!model) return prepared;
  try {
    const timer = new Promise<null>((resolve) => setTimeout(() => resolve(null), timeoutMs));
    const written = cleanAnswer(await Promise.race([model.answer(HELP_INSTRUCTIONS, helpPrompt(masked, code, help)), timer]));
    return written ? { code, title: help.title, answer: written, source: 'device_model' } : prepared;
  } catch {
    return prepared;
  }
};
