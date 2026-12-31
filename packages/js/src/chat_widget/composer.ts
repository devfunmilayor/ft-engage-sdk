import { ATTACH_ACCEPT, documentMime } from '../chat/documents.ts';
import type { FtEngageChat } from '../chat/engine.ts';
import type { ChatMessage } from '../chat/types.ts';
import { h } from './dom.ts';
import { icons } from './icons.ts';
import { recordVoice, shrinkImage } from './media.ts';
import { replyPreview } from './render.ts';

export interface Composer {
  el: HTMLElement;
  replyTo(m: ChatMessage | null): void;
  focus(): void;
  allow(parts: { attachments: boolean; voiceNotes: boolean }): void;
}

/** The writing area: text, pictures, documents (PDF, Word, Excel, PowerPoint, CSV, text) and voice notes; the mic turns into send as soon as there is text. */
export const composer = (chat: FtEngageChat, onProblem: (text: string) => void = () => undefined): Composer => {
  let reply: ChatMessage | null = null;
  let voiceNotes = true;
  let recorder: Awaited<ReturnType<typeof recordVoice>> | null = null;
  const replying = h('div', { class: 'replying', hidden: true });
  const text = h('textarea', { rows: 1, placeholder: 'Write a message', 'aria-label': 'Message', maxlength: 4000 }) as HTMLTextAreaElement;
  const pick = h('input', { type: 'file', accept: ATTACH_ACCEPT, hidden: true }) as HTMLInputElement;
  const attach = h('button', { class: 'icon', 'aria-label': 'Attach a photo or document', html: icons.attach, onclick: () => pick.click() });
  const primary = h('button', { class: 'primary', 'aria-label': 'Record a voice note', html: icons.mic });
  const bar = h('div', { class: 'bar' }, attach, text, primary);
  const el = h('div', { class: 'composer' }, replying, bar, pick);

  const setReply = (m: ChatMessage | null) => {
    reply = m;
    replying.innerHTML = '';
    replying.hidden = !m;
    if (m) replying.append(replyPreview(m), h('button', { class: 'icon', 'aria-label': 'Cancel reply', html: icons.close, onclick: () => setReply(null) }));
  };

  const morph = () => {
    const has = text.value.trim().length > 0;
    primary.innerHTML = has ? icons.send : icons.mic;
    primary.setAttribute('aria-label', has ? 'Send' : 'Record a voice note');
    primary.hidden = !has && !voiceNotes;
    text.style.height = 'auto';
    text.style.height = `${Math.min(120, text.scrollHeight)}px`;
  };

  const send = () => {
    if (!text.value.trim()) return;
    chat.send(text.value, { replyTo: reply?.id ?? null });
    text.value = '';
    setReply(null);
    morph();
    text.focus();
  };

  const stopRecording = (keep: boolean) => {
    const r = recorder;
    recorder = null;
    bar.replaceChildren(attach, text, primary);
    if (!r) return;
    if (!keep) return r.cancel();
    void r.stop().then((v) => v && chat.sendMedia('voice', v.blob, v.type, { durationMs: v.durationMs, waveform: v.waveform }, '', reply?.id ?? null));
    setReply(null);
  };

  const startRecording = async () => {
    const levels = h('div', { class: 'levels' });
    const time = h('span', {}, '0:00');
    const started = Date.now();
    try {
      recorder = await recordVoice((v) => {
        levels.append(h('i', { style: `height:${4 + 22 * v}px` }));
        while (levels.childElementCount > 40) levels.firstElementChild?.remove();
        const s = Math.floor((Date.now() - started) / 1000);
        time.textContent = `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
        if (s >= 300) stopRecording(true);
      });
    } catch {
      return;
    }
    bar.replaceChildren(
      h('button', { class: 'icon', 'aria-label': 'Cancel voice note', html: icons.trash, onclick: () => stopRecording(false) }),
      h('div', { class: 'recording' }, h('span', { class: 'red' }), time, levels),
      h('button', { class: 'primary', 'aria-label': 'Send voice note', html: icons.send, onclick: () => stopRecording(true) }),
    );
  };

  text.addEventListener('input', () => {
    morph();
    chat.typing();
  });
  text.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && !e.shiftKey) {
      e.preventDefault();
      send();
    }
  });
  primary.addEventListener('click', () => (text.value.trim() ? send() : void startRecording()));
  pick.addEventListener('change', async () => {
    const f = pick.files?.[0];
    pick.value = '';
    if (!f) return;
    const doc = documentMime(f.name, f.type);
    if (doc) return chat.sendMedia('file', f, doc, { name: f.name }, '', reply?.id ?? null);
    if (!/^image\/(jpeg|png|webp)$/.test(f.type)) return onProblem('That file type cannot be sent. Use a photo, PDF, Word, Excel, PowerPoint, CSV or text file.');
    const img = await shrinkImage(f);
    chat.sendMedia('image', img.blob, img.type, { w: img.w, h: img.h, ...(img.thumb ? { thumb: img.thumb } : {}) }, text.value, reply?.id ?? null);
    text.value = '';
    setReply(null);
    morph();
  });
  const allow = (parts: { attachments: boolean; voiceNotes: boolean }) => {
    voiceNotes = parts.voiceNotes;
    attach.hidden = !parts.attachments;
    morph();
  };
  return { el, replyTo: setReply, focus: () => text.focus(), allow };
};
