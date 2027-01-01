import { hideNames } from './edge_ai.ts';
import { fnv } from './ids.ts';
import { redactText } from './redact.ts';

export class Trail {
  private readonly steps: string[] = [];
  private readonly size: number;

  constructor(size = 12) {
    this.size = size;
  }

  add(step: string): void {
    const clean = redactText(step, 60);
    if (!clean || this.steps[this.steps.length - 1] === clean) return;
    this.steps.push(clean);
    if (this.steps.length > this.size) this.steps.shift();
  }

  describe(): string | null {
    let out = '';
    for (let i = this.steps.length - 1; i >= 0; i--) {
      const next = out === '' ? this.steps[i]! : `${this.steps[i]} > ${out}`;
      if (next.length > 256) break;
      out = next;
    }
    return out === '' ? null : out;
  }

  clear(): void {
    this.steps.length = 0;
  }
}

const FRAME = /^\s*at\s+(?:(.+?)\s+\()?(.+?):(\d+):\d+\)?$|^\s*(.*?)@(.+?):(\d+):\d+$/;
const SKIP = /(node_modules|@ft-engage|webpack|<anonymous>|native|internal\/)/;

const short = (path: string) => path.split(/[\\/]/).pop()?.split('?')[0] ?? path;

export interface ErrorProps extends Record<string, string | boolean> {
  type: string;
  message: string;
  signature: string;
  fatal: boolean;
  source: string;
}

const parts = (text: string): string[] => {
  const out: string[] = [];
  let rest = text;
  while (rest.length > 256 && out.length < 2) {
    const space = rest.lastIndexOf(' ', 256);
    const cut = space > 0 ? space : 256;
    out.push(rest.slice(0, cut));
    rest = rest.slice(cut).trimStart();
  }
  out.push(rest.slice(0, 256));
  return out;
};

export const errorReport = (error: unknown, fatal: boolean, trail: string | null, source: string): ErrorProps => {
  const err = error instanceof Error ? error : new Error(typeof error === 'string' ? error : 'Non-error thrown');
  const type = (err.name || 'Error').slice(0, 120);
  const full = redactText(hideNames(err.message || type), 768) ?? type;
  const message = Array.from(full).slice(0, 200).join('');
  const [first = type, second, third] = parts(full);
  const frames: string[] = [];
  for (const line of (err.stack ?? '').split('\n')) {
    const m = FRAME.exec(line);
    if (!m) continue;
    const fn = m[1] ?? m[4] ?? '';
    const file = m[2] ?? m[5] ?? '';
    const lineNo = m[3] ?? m[6] ?? '';
    if (SKIP.test(file)) continue;
    frames.push(`${fn || 'anonymous'} (${short(file)}:${lineNo})`);
    if (frames.length === 5) break;
  }
  const joined = frames.join(' < ').slice(0, 256);
  return {
    type,
    message: first,
    ...(second ? { message_2: second } : {}),
    ...(third ? { message_3: third } : {}),
    signature: fnv(`${type}@${frames[0] ?? message}`),
    fatal,
    source,
    ...(joined ? { frames: joined } : {}),
    ...(trail ? { trail } : {}),
  };
};
