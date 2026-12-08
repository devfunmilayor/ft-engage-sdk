import { h } from './dom.ts';
import { FACES, WORDS } from './render.ts';

/** Google Noto Animated Emoji (CC BY 4.0), as animated WebP; a static emoji shows until it loads or when offline. */
const CODES = ['1f620', '1f615', '1f610', '1f642', '1f60d'];
export const DEFAULT_EMOJI_BASE = 'https://fonts.gstatic.com/s/e/notoemoji/latest';

export const ratingSheet = (onRate: (rating: number, comment: string) => void, emojiBase = DEFAULT_EMOJI_BASE): HTMLElement => {
  let chosen = 0;
  const word = h('div', { class: 'word' });
  const comment = h('textarea', { placeholder: 'Anything to add? (optional)', maxlength: 1000, hidden: true }) as HTMLTextAreaElement;
  const send = h('button', { class: 'cta', hidden: true }, 'Send') as HTMLButtonElement;
  const faces = h('div', { class: 'faces', role: 'radiogroup', 'aria-label': 'How was this chat?' });
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  FACES.forEach((emoji, i) => {
    const still = h('span', {}, emoji);
    const button = h('button', { role: 'radio', 'aria-label': WORDS[i], 'aria-checked': 'false' }, still);
    if (!reduce) {
      const anim = new Image(48, 48);
      anim.alt = WORDS[i]!;
      anim.onload = () => still.replaceWith(anim);
      anim.src = `${emojiBase}/${CODES[i]}/512.webp`;
    }
    button.onclick = () => {
      chosen = i + 1;
      faces.classList.add('chosen');
      faces.querySelectorAll('button').forEach((b, j) => {
        b.classList.toggle('on', j === i);
        b.setAttribute('aria-checked', String(j === i));
      });
      word.textContent = WORDS[i]!;
      comment.hidden = false;
      send.hidden = false;
      navigator.vibrate?.(8);
    };
    faces.append(button);
  });
  const sheet = h('div', { class: 'sheet', role: 'dialog', 'aria-label': 'Rate this chat' }, h('h3', {}, 'How was this chat?'), h('p', {}, 'Your rating helps the team.'), faces, word, comment, h('div', { class: 'actions' }, send));
  send.onclick = () => {
    if (!chosen) return;
    onRate(chosen, comment.value.trim());
    sheet.innerHTML = '';
    sheet.append(h('div', { class: 'empty' }, h('b', {}, `${FACES[chosen - 1]} Thank you!`), 'Your rating was sent.'));
    setTimeout(() => sheet.classList.remove('open'), 1400);
  };
  requestAnimationFrame(() => sheet.classList.add('open'));
  return sheet;
};
