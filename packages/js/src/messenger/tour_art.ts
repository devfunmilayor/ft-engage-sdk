const svg = (body: string) => `<svg viewBox="0 0 320 118" aria-hidden="true">${body}</svg>`;
const pop = (delay: number, body: string) => `<g class="pop" style="animation-delay:${delay}s">${body}</g>`;
const bar = (x: number, y: number, w: number, fill: string, h = 8, more = '') => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="4" fill="${fill}"${more}/>`;
const faint = ' opacity=".4"';

const call = () => `<circle cx="160" cy="59" r="46" fill="var(--accent)" opacity=".18"/><circle cx="160" cy="59" r="30" fill="var(--accent)"/><g class="wig"><path transform="translate(148 47)" d="M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.1 1 .4 1.9.7 2.8a2 2 0 0 1-.5 2.1L8.1 9.9a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.4c.9.3 1.8.6 2.8.7a2 2 0 0 1 1.7 2Z" fill="none" stroke="var(--on-accent)" stroke-width="2"/></g>`;

export const tourArt: Record<string, () => string> = {
  welcome: () => svg(pop(0.2, `<rect x="24" y="18" width="170" height="34" rx="12" fill="var(--card)"/>${bar(38, 31, 120, 'var(--muted)', 8, faint)}`) + pop(0.9, `<rect x="128" y="62" width="168" height="34" rx="12" fill="var(--accent)"/>${bar(142, 75, 110, 'var(--on-accent)', 8, ' opacity=".75"')}`)),
  history: () => svg(`<rect x="40" y="24" width="240" height="30" rx="10" fill="var(--card)"/><circle cx="58" cy="39" r="6" fill="none" stroke="var(--accent)" stroke-width="3"/>${pop(0.5, bar(74, 35, 70, 'var(--accent)'))}${[66, 88].map((y, i) => pop(1 + i * 0.3, `<circle cx="56" cy="${y + 6}" r="9" fill="var(--accent)" opacity=".4"/>${bar(74, y + 2, 180 - i * 50, 'var(--muted)', 8, faint)}`)).join('')}`),
  newChat: () => svg([0, 1, 2].map((i) => pop(0.2 + i * 0.35, `<rect x="60" y="${14 + i * 32}" width="200" height="26" rx="13" fill="var(--card)"/><circle cx="76" cy="${27 + i * 32}" r="7" fill="var(--accent)"/>${bar(92, 23 + i * 32, 110, 'var(--muted)', 8, faint)}`)).join('')),
  composer: () => svg([0, 1, 2, 3].map((i) => pop(0.2 + i * 0.25, `<rect x="${44 + i * 64}" y="36" width="46" height="46" rx="14" fill="var(--card)"/><circle cx="${67 + i * 64}" cy="59" r="9" fill="none" stroke="var(--accent)" stroke-width="2"/>`)).join('')),
  callButton: () => svg(call()),
  calls: () => svg(call()),
  share: () => svg(pop(0, `<rect x="118" y="10" width="84" height="100" rx="12" fill="var(--card)"/>${bar(128, 24, 64, 'var(--accent)', 12)}${bar(128, 49, 56, 'var(--muted)', 8, faint)}${bar(128, 71, 40, 'var(--muted)', 8, faint)}`) + pop(0.7, '<circle cx="186" cy="96" r="16" fill="none" stroke="var(--accent)" stroke-width="4"/>')),
  updates: () => svg(`<g class="wig"><path transform="translate(130 24) scale(2.6)" d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9m4.3 13a1.9 1.9 0 0 0 3.4 0" fill="none" stroke="var(--accent)" stroke-width="1.6"/></g>${pop(0.6, '<circle cx="182" cy="32" r="9" fill="#c8322b"/>')}`),
  help: () => svg([0, 1, 2].map((i) => pop(0.2 + i * 0.25, `<rect x="${56 + i * 74}" y="28" width="60" height="70" rx="10" fill="var(--card)"/>${bar(66 + i * 74, 42, 40, 'var(--accent)', 7)}${bar(66 + i * 74, 58, 34, 'var(--muted)', 5, faint)}${bar(66 + i * 74, 70, 38, 'var(--muted)', 5, faint)}`)).join('')),
  done: () => svg(pop(0, '<circle cx="160" cy="59" r="36" fill="var(--accent)"/>') + pop(0.4, '<path d="M143 60l12 12 23-25" stroke="var(--on-accent)" stroke-width="7" fill="none" stroke-linecap="round" stroke-linejoin="round"/>')),
};
