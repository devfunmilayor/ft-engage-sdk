/** Messages saved without `adapt: 1`, shared by the web and React Native tests that pin how they are drawn. */
const actions = [{ type: 'close' }];
const all = [
  { type: 'heading', text: 'Meet Gold' },
  { type: 'text', text: 'A card with no fees.' },
  { type: 'image', url: 'https://cdn.example.com/a.png', alt: 'Card', aspect: 'wide', hotspots: [{ x: 0.1, y: 0.1, w: 0.5, h: 0.5, label: 'Open', actions }] },
  { type: 'image', url: 'https://cdn.example.com/b.png', alt: '', aspect: 'fit' },
  { type: 'button', label: 'Get it', style: 'primary', actions },
  { type: 'button', label: 'More', style: 'secondary', actions },
  { type: 'button', label: 'Later', style: 'text', actions },
  { type: 'divider' },
  { type: 'spacer', size: 20 },
  { type: 'rating', kind: 'stars', event: 'nps.rated', label: 'Rate us' },
  { type: 'countdown', until: '2020-01-01T00:00:00Z', label: 'Ends' },
  { type: 'code', code: 'GOLD25', label: 'Use code' },
];
const pages = [{ blocks: all }, { blocks: [{ type: 'rating', kind: 'emoji', event: 'mood.rated' }] }];

export const designs: Record<string, unknown> = {
  modal: { layout: 'modal', pages },
  banner: { layout: 'banner', position: 'bottom', pages },
  sheet: { layout: 'sheet', pages },
  fullscreen: { layout: 'fullscreen', pages },
  carousel: { layout: 'carousel', pages },
  image: { layout: 'image', pages },
  styled: {
    layout: 'modal',
    pages,
    style: { background: '#101820', text: '#F0F0F0', accent: '#0B7A5A', buttonText: '#FFFFFF', radius: 8, overlay: 0.3, closeButton: false, animation: 'none', dismissOnTapOutside: false },
  },
  // The new keys without `adapt` change nothing.
  newKeys: {
    layout: 'modal',
    pages: [{ blocks: [{ type: 'text', text: 'Hi', align: 'end' }, { type: 'button', label: 'A', actions, row: 1 }, { type: 'button', label: 'B', actions, row: 1 }] }],
    style: { dark: { accent: '#7BD8C0', buttonText: '#0A0B0E' } },
  },
};

export const message = (id: string, extra: Record<string, unknown> = {}) => ({
  id,
  trigger: { event: 'promo.seen' },
  layout: 'modal',
  title: 'Plain title',
  body: 'Plain body',
  buttonLabel: 'Go',
  imageUrl: 'https://cdn.example.com/p.png',
  delaySeconds: 0,
  maxShows: 5,
  minHoursBetween: 0,
  ...extra,
});

export const cases: Array<[string, Record<string, unknown>]> = [
  ...Object.entries(designs).map(([name, design]): [string, Record<string, unknown>] => [name, message(name, { design })]),
  ['plainModal', message('plainModal')],
  ['plainBanner', message('plainBanner', { layout: 'banner' })],
];
