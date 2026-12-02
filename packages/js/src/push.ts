/** The FT.Engage send a notification belongs to, or null when it is not one of ours or is a silent uninstall check. */
export const pushSend = (data: Record<string, unknown> | null | undefined): string | null => {
  if (!data || 'probe' in data) return null;
  const id = data.stepId;
  return typeof id === 'string' && id.length > 0 && id.length <= 64 ? id : null;
};

export const PUSH_PARAM = 'ft_push';

/** Where a notification asks the app to go when tapped: a URL or an in-app path set on the campaign, or null. */
export const pushLink = (data: Record<string, unknown> | null | undefined): string | null => {
  const link = data?.deepLink;
  return typeof link === 'string' && link.length > 0 && link.length <= 500 ? link : null;
};

export const BUTTON_PARAM = 'ft_button';

/** A button on a notification: its id, the label shown, and where it opens, if anywhere. */
export interface PushButton {
  id: string;
  label: string;
  link: string | null;
}

const BUTTON_ID = /^[a-z0-9_-]{1,16}$/;
const LINK = /^\S{1,500}$/;

/** The buttons a notification of ours carries, up to 3. Entries that are not valid are left out. */
export const pushButtons = (data: Record<string, unknown> | null | undefined): PushButton[] => {
  if (pushSend(data) === null || typeof data?.buttons !== 'string') return [];
  let list: unknown;
  try {
    list = JSON.parse(data.buttons);
  } catch {
    return [];
  }
  if (!Array.isArray(list)) return [];
  const out: PushButton[] = [];
  for (const entry of list) {
    if (out.length === 3) break;
    if (!entry || typeof entry !== 'object') continue;
    const { id, label, link } = entry as Record<string, unknown>;
    if (typeof id !== 'string' || !BUTTON_ID.test(id)) continue;
    if (typeof label !== 'string' || label.trim().length === 0 || label.length > 40) continue;
    out.push({ id, label, link: typeof link === 'string' && LINK.test(link) ? link : null });
  }
  return out;
};

/** Where a tap opens: the tapped button's own link, or the notification's deep link. Null when the push is not ours. */
export const pushTarget = (data: Record<string, unknown> | null | undefined, button?: string | null): string | null => {
  if (pushSend(data) === null) return null;
  const tapped = button ? pushButtons(data).find((b) => b.id === button) : undefined;
  return tapped?.link ?? pushLink(data);
};
