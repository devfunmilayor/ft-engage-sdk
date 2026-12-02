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
