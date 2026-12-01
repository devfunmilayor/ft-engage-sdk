/**
 * Engage Edge AI: small models that run on the device and send only labels and scores, never text.
 * The recipe is in packages/contracts/EDGE_AI.md and every SDK reproduces it exactly.
 */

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

const sha256 = async (bytes: Uint8Array<ArrayBuffer>): Promise<string> => {
  const digest = await globalThis.crypto.subtle.digest('SHA-256', bytes);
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
