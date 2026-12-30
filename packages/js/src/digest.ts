import { hideNames } from './edge_ai.ts';
import { redactText } from './redact.ts';

export interface ScreenField {
  label: string;
  filled: boolean;
  error?: string | null;
}

export interface ScreenError {
  where: 'field' | 'dialog' | 'snackbar' | 'banner' | 'inline' | 'toast';
  message: string;
  field?: string | null;
}

export interface ScreenContent {
  title?: string | null;
  texts?: string[];
  buttons?: string[];
  fields?: ScreenField[];
  errors?: ScreenError[];
  images?: number;
  listItems?: number;
  dialog?: string | null;
}

const hidden = (value: string, max = 120) => redactText(hideNames(value), max);

const clean = (items: string[] | undefined, cap: number) => {
  const out: string[] = [];
  for (const raw of items ?? []) {
    const t = hidden(raw, 60);
    if (t && !out.includes(t)) out.push(t);
    if (out.length >= cap) break;
  }
  return out;
};

const join = (parts: string[]) => {
  let out = '';
  for (const p of parts) {
    const next = out === '' ? p : `${out} | ${p}`;
    if (next.length > 256) break;
    out = next;
  }
  return out === '' ? undefined : hideNames(out);
};

export const normaliseContent = (c: ScreenContent) => {
  const fields = (c.fields ?? []).slice(0, 16).map((f) => ({
    label: hidden(f.label, 60) ?? 'Field',
    filled: f.filled,
    error: f.error ? hidden(f.error) : null,
  }));
  const errors = (c.errors ?? []).slice(0, 8).flatMap((e) => {
    const message = hidden(e.message);
    return message ? [{ where: e.where, message, field: e.field ? hidden(e.field, 60) : null }] : [];
  });
  const texts = clean(c.texts, 24);
  const buttons = clean(c.buttons, 16);
  const title = c.title ? hidden(c.title) : null;
  const dialog = c.dialog ? hidden(c.dialog) : null;
  const fieldText = fields.map((f) => `${f.label} (${f.filled ? 'filled' : 'empty'}${f.error ? ', error' : ''})`);
  const props: Record<string, string | number> = {
    text_count: texts.length,
    button_count: buttons.length,
    field_count: fields.length,
    error_count: errors.length,
    image_count: c.images ?? 0,
    list_items: c.listItems ?? 0,
  };
  const add = (k: string, v: string | null | undefined) => {
    if (v) props[k] = v;
  };
  add('title', title);
  add('texts', join(texts));
  add('buttons', join(buttons));
  add('fields', join(fieldText));
  add('errors', join(errors.map((e) => e.message)));
  add('dialog', dialog);
  const fingerprint = [title ?? '', buttons.join(','), fieldText.join(','), errors.map((e) => `${e.where}|${e.field ?? ''}|${e.message}`).join(','), dialog ?? '', texts.slice(0, 4).join(',')].join('#');
  const empty = !title && !dialog && errors.length === 0 && texts.length === 0 && buttons.length === 0 && fields.length === 0;
  return { props, errors, fingerprint, empty };
};
