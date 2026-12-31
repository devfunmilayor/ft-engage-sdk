import { h } from '../chat_widget/dom.ts';
import type { MessengerSnapshot } from './data.ts';
import { visibleTabs } from './data.ts';
import { tourArt } from './tour_art.ts';
import type { Tab } from './types.ts';

export interface TourStep {
  name: string;
  title: string;
  text: string;
  anchor?: string;
  tab?: Tab;
  inChat?: boolean;
}

export const tourSteps = (s: MessengerSnapshot, help: boolean, calls: boolean): TourStep[] => {
  const f = s.features;
  const team = s.theme?.teamName ?? 'our';
  const tabs = visibleTabs(f, help);
  const chats = tabs.includes('chats') && f.chats;
  const steps: Array<TourStep | false> = [
    { name: 'welcome', title: `Welcome to ${team} support`, text: f.assistant ? 'Message us here. Our assistant answers first, and you can ask for a person at any time.' : 'A quick tour of where everything is. It takes under a minute.' },
    chats && f.history && { name: 'history', title: 'Every chat is kept', text: 'Scroll back through past conversations, or search for a word someone said.', anchor: 'history', tab: 'chats' },
    chats && { name: 'newChat', title: 'Start a new chat', text: 'One tap and you are talking to the team.', anchor: 'newChat', tab: 'chats' },
    chats && { name: 'composer', title: 'Say it your way', text: `${f.attachments && f.voiceNotes ? 'Type, send a photo or document, or record a voice note.' : 'Type your message and see when it is read.'} Card numbers, PINs and codes are hidden.`, anchor: 'composer', tab: 'chats', inChat: true },
    chats && calls && { name: 'callButton', title: 'Call from any chat', text: 'The person who answers already knows what you wrote. Calls are recorded.', anchor: 'callButton', tab: 'chats', inChat: true },
    tabs.includes('calls') && { name: 'calls', title: 'Your calls in one place', text: 'Missed, received and dialled calls, each with a call back button.', anchor: 'tab-calls', tab: 'calls' },
    tabs.includes('updates') && { name: 'updates', title: 'News from us lands here', text: 'Offers, safety notices and account news, with a badge when unread.', anchor: 'tab-updates', tab: 'updates' },
    tabs.includes('help') && { name: 'help', title: 'Answers without waiting', text: 'Search short articles. If one does not help, chat with us from the same page.', anchor: 'tab-help', tab: 'help' },
    { name: 'done', title: 'You are set', text: 'You can replay this tour from the chats list at any time.' },
  ];
  return steps.filter((x): x is TourStep => !!x).map((x) => ({ ...x, text: f.walkthrough.text[x.name] ?? x.text }));
};

export const tourOverlay = (root: HTMLElement, steps: TourStep[], show: (step: TourStep) => void, done: (status: 'completed' | 'skipped', step: number) => void) => {
  let at = 0;
  let paused = false;
  let next: ReturnType<typeof setTimeout> | undefined;
  const still = globalThis.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false;
  const layer = h('div', { class: 'tour', role: 'dialog', 'aria-label': 'Walkthrough', tabindex: -1 });
  const stop = (status: 'completed' | 'skipped') => {
    clearTimeout(next);
    layer.remove();
    done(status, at);
  };
  const go = (to: number) => {
    if (to >= steps.length) return stop('completed');
    at = Math.max(0, to);
    draw();
  };
  const draw = () => {
    clearTimeout(next);
    const step = steps[at]!;
    show(step);
    const target = step.anchor ? (root.querySelector(`[data-tour="${step.anchor}"]`) as HTMLElement | null) : null;
    const box = target?.getBoundingClientRect?.();
    const base = root.getBoundingClientRect?.();
    const hole = h('div', { class: `hole${box && base ? '' : ' none'}` });
    let top = '18%';
    if (box && base) {
      const y = box.top - base.top;
      hole.setAttribute('style', `left:${box.left - base.left - 4}px;top:${y - 4}px;width:${box.width + 8}px;height:${box.height + 8}px`);
      top = y > base.height / 2 ? `${Math.max(8, y - 330)}px` : `${y + box.height + 12}px`;
    }
    const last = at === steps.length - 1;
    const art = h('div', { class: 'demo', html: (tourArt[step.name] ?? tourArt.done!)() });
    const card = h(
      'div',
      { class: 'coach', style: `top:${top}` },
      art,
      h(
        'div',
        { class: 'tx' },
        h('div', { class: 'prog' }, ...steps.map((_, i) => h('i', { class: i < at ? 'done' : i === at ? 'now' : '' }))),
        h('h3', {}, step.title),
        h('p', { 'aria-live': 'polite' }, step.text),
        h(
          'div',
          { class: 'row2' },
          !last && h('button', { class: 'skip', onclick: () => stop('skipped') }, 'Skip'),
          h('span', { class: 'sp' }),
          !still && h('button', { class: 'ghost-btn pause', onclick: () => ((paused = !paused), draw()) }, paused ? 'Play' : 'Pause'),
          at > 0 && h('button', { class: 'ghost-btn', 'aria-label': 'Previous step', onclick: () => go(at - 1) }, 'Back'),
          h('button', { class: 'primary-btn next', onclick: () => go(at + 1) }, at === 0 ? 'Show me' : last ? 'Start chatting' : 'Next'),
        ),
      ),
    );
    layer.setAttribute('class', `tour${paused || still ? ' paused' : ''}`);
    layer.replaceChildren(hole, card);
    if (!paused && !still && !last) next = setTimeout(() => go(at + 1), 5000);
  };
  layer.addEventListener('keydown', (e) => (e as KeyboardEvent).key === 'Escape' && stop('skipped'));
  root.append(layer);
  draw();
  return () => {
    clearTimeout(next);
    layer.remove();
  };
};
