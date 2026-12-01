import type { FtEngage } from './client.ts';

/** A purpose people can accept or decline in the banner. */
export interface BannerPurpose {
  key: string;
  label: string;
  description?: string;
}

export interface ConsentBannerOptions {
  /** Who controls the data, shown in the banner. */
  organisation: string;
  /** Purposes beyond what the site needs to work, such as analytics or marketing. */
  purposes: BannerPurpose[];
  policyUrl?: string;
  text?: string;
  language?: string;
  document?: Document;
  /** Called with the choices once the person decides. */
  onDecided?: (choices: Record<string, boolean>) => void;
}

const KEY = 'ft_engage.consent.choices';

const read = (doc: Document): Record<string, boolean> | null => {
  try {
    return JSON.parse(doc.defaultView?.localStorage.getItem(KEY) ?? 'null');
  } catch {
    return null;
  }
};

/**
 * A cookie and tracking consent banner that follows the NDPA GAID (Article 19): shown at the top of the page without
 * scrolling, with Accept and Reject given equal weight, a choice per purpose, the organisation responsible, a link to
 * the privacy policy and a way to change your mind later. Each choice is recorded as a consent receipt. Returns a
 * function that reopens the banner, for a "Privacy choices" link.
 */
export const mountConsentBanner = (engage: FtEngage, options: ConsentBannerOptions): (() => void) => {
  const doc = options.document ?? document;
  const decide = (choices: Record<string, boolean>) => {
    doc.defaultView?.localStorage.setItem(KEY, JSON.stringify(choices));
    host.remove();
    if (engage.config.requireConsent) void engage.setConsent(Object.values(choices).some(Boolean));
    void engage.recordConsent(choices, options.language ? { language: options.language } : {});
    options.onDecided?.(choices);
  };
  const host = doc.createElement('div');
  host.setAttribute('data-engage-consent', '');
  host.setAttribute('role', 'dialog');
  host.setAttribute('aria-label', 'Privacy choices');
  host.style.cssText = 'position:fixed;top:0;left:0;right:0;z-index:2147483646;';
  const root = host.attachShadow ? host.attachShadow({ mode: 'open' }) : (host as unknown as ShadowRoot);
  const show = (choices: Record<string, boolean> | null) => {
    const ticks = options.purposes
      .map((p) => `<label class="p"><input type="checkbox" data-key="${p.key}" ${choices?.[p.key] ? 'checked' : ''}><span><b></b><small></small></span></label>`)
      .join('');
    root.innerHTML = `<style>.b{font:14px/1.45 system-ui,sans-serif;background:#fff;color:#1d1f24;border-bottom:1px solid #d9dce3;box-shadow:0 6px 20px rgba(0,0,0,.12);padding:16px 20px}.r{display:flex;gap:10px;flex-wrap:wrap;margin-top:12px}button{font:inherit;padding:9px 16px;border-radius:8px;border:1px solid #1f3b8f;cursor:pointer}.a,.n{min-width:120px}.a{background:#1f3b8f;color:#fff}.n{background:#1f3b8f;color:#fff}.c{background:#fff;color:#1f3b8f}.p{display:flex;gap:8px;margin:8px 0}.p span{display:flex;flex-direction:column}small{color:#5b6170}.x{display:none}.open .x{display:block}a{color:#1f3b8f}</style>
<div class="b"><p class="t"></p><div class="x">${ticks}</div><div class="r"><button class="a" data-act="all">Accept all</button><button class="n" data-act="none">Reject all</button><button class="c" data-act="choose">Choose</button></div></div>`;
    const words = options.text ?? `${options.organisation} uses cookies and similar tools that are needed for this site to work. With your permission we also use them for the purposes below. You can change your choice at any time.`;
    root.querySelector('.t')!.textContent = words;
    if (options.policyUrl) {
      const link = doc.createElement('a');
      link.href = options.policyUrl;
      link.textContent = ' Privacy policy';
      link.rel = 'noopener';
      root.querySelector('.t')!.appendChild(link);
    }
    options.purposes.forEach((p, i) => {
      const row = root.querySelectorAll('.p')[i]!;
      row.querySelector('b')!.textContent = p.label;
      row.querySelector('small')!.textContent = p.description ?? '';
    });
    const all = (value: boolean) => Object.fromEntries(options.purposes.map((p) => [p.key, value]));
    root.querySelector('[data-act="all"]')!.addEventListener('click', () => decide(all(true)));
    root.querySelector('[data-act="none"]')!.addEventListener('click', () => decide(all(false)));
    root.querySelector('[data-act="choose"]')!.addEventListener('click', (e) => {
      const box = root.querySelector('.b')!;
      if (!box.classList.contains('open')) {
        box.classList.add('open');
        (e.target as HTMLElement).textContent = 'Save my choices';
        return;
      }
      const picked: Record<string, boolean> = {};
      root.querySelectorAll<HTMLInputElement>('input[data-key]').forEach((input) => (picked[input.dataset.key!] = input.checked === true));
      decide(picked);
    });
    doc.body.prepend(host);
  };
  const saved = read(doc);
  if (!saved) show(null);
  return () => show(read(doc));
};

/** The choices the person made in the banner, or null before they decide. */
export const consentChoices = (doc: Document = document): Record<string, boolean> | null => read(doc);
