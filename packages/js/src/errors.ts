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

export const errorReport = (error: unknown, fatal: boolean, trail: string | null, source: string): ErrorProps => {
  const err = error instanceof Error ? error : new Error(typeof error === 'string' ? error : 'Non-error thrown');
  const type = (err.name || 'Error').slice(0, 120);
  const message = redactText(hideNames(err.message || type), 200) ?? type;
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
    message,
    signature: fnv(`${type}@${frames[0] ?? message}`),
    fatal,
    source,
    ...(joined ? { frames: joined } : {}),
    ...(trail ? { trail } : {}),
  };
};
