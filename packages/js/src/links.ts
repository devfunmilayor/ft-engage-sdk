export const CLICK_IDS: Record<string, string> = {
  fbclid: 'meta',
  ttclid: 'tiktok',
  ScCid: 'snapchat',
  sccid: 'snapchat',
  gclid: 'google',
  gbraid: 'google',
  wbraid: 'google',
  twclid: 'x',
  li_fat_id: 'linkedin',
};

export interface LinkSource {
  host: string | null;
  source: string | null;
  medium: string | null;
  campaign: string | null;
  clickIdType: string | null;
  referrer: string | null;
}

const clean = (v: string | null) => (v && /^[A-Za-z0-9_.-]{1,64}$/.test(v) ? v : null);

/** Reads where a person came from out of the link that opened the app. */
export const readLink = (link: string): LinkSource | null => {
  let url: URL;
  try {
    url = new URL(link);
  } catch {
    return null;
  }
  const q = url.searchParams;
  let clickIdType: string | null = null;
  const keep = new URLSearchParams();
  for (const key of ['utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'utm_term']) {
    const v = q.get(key);
    if (v) keep.set(key, v.slice(0, 100));
  }
  for (const [key, network] of Object.entries(CLICK_IDS)) {
    const v = q.get(key);
    if (v && !clickIdType) {
      clickIdType = network;
      keep.set(key, v.slice(0, 500));
    }
  }
  const source = clean(q.get('utm_source')) ?? (clickIdType ? clean(clickIdType) : null);
  if (!source && !clickIdType) return null;
  return {
    host: url.host || null,
    source,
    medium: clean(q.get('utm_medium')) ?? (clickIdType ? 'paid' : null),
    campaign: clean(q.get('utm_campaign')),
    clickIdType,
    referrer: keep.toString().slice(0, 1000) || null,
  };
};
