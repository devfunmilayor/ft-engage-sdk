import { h } from '../chat_widget/dom.ts';
import type { MessengerCall } from './call.ts';
import { refusalText, timer } from './format.ts';

export const consent = (root: HTMLElement) =>
  new Promise<boolean>((resolve) => {
    const close = (yes: boolean) => {
      sheet.remove();
      resolve(yes);
    };
    const sheet = h(
      'div',
      { class: 'sheet', role: 'dialog', 'aria-label': 'This call is recorded' },
      h('div', {}, h('b', {}, 'This call is recorded'), h('p', {}, 'We keep recordings to check the quality of our help. Never say your PIN or a one-time code.'), h('div', { class: 'acts' }, h('button', { class: 'ghost-btn no', onclick: () => close(false) }, 'Not now'), h('button', { class: 'primary-btn yes', onclick: () => close(true) }, 'Agree and call'))),
    );
    root.append(sheet);
  });

export const callScreen = (call: MessengerCall, closed: () => void, minimise: () => void) => {
  const name = h('h2', {}, call.name);
  const status = h('p', { 'aria-live': 'polite' });
  const acts = h('div', { class: 'acts' });
  const el = h('div', { class: 'callscreen', role: 'dialog', 'aria-label': 'Voice call' }, name, status, acts);
  let tick: ReturnType<typeof setInterval> | undefined;
  const hang = (label: string, action: () => void) => h('button', { class: 'hang', onclick: action }, label);
  const draw = () => {
    const seconds = call.connectedAt ? Math.floor((Date.now() - call.connectedAt) / 1000) : 0;
    status.textContent = { ringing: 'Calling you', connecting: 'Connecting', connected: `${timer(seconds)}, recorded`, ended: 'Call ended', refused: refusalText(call.refusal ?? '') }[call.phase];
  };
  const render = () => {
    draw();
    clearInterval(tick);
    if (call.phase === 'connected') tick = setInterval(draw, 1000);
    if (call.phase === 'ringing') acts.replaceChildren(hang('Decline', () => void call.end(false, 'decline')), h('button', { class: 'primary-btn answer', onclick: () => void call.answer() }, 'Answer'));
    else if (call.phase === 'refused') acts.replaceChildren(h('button', { class: 'ghost-btn', onclick: close }, 'Close'));
    else if (call.phase === 'ended') close();
    else
      acts.replaceChildren(
        h('button', { class: 'ghost-btn', 'aria-pressed': String(call.muted), onclick: () => call.mute(!call.muted) }, call.muted ? 'Unmute' : 'Mute'),
        h('button', { class: 'ghost-btn', onclick: minimise }, 'Back to chat'),
        hang('End call', () => void call.end()),
      );
  };
  const close = () => {
    clearInterval(tick);
    el.remove();
    closed();
  };
  call.onChange = render;
  return { el, render, close };
};
