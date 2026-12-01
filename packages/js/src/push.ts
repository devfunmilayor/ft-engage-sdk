/** The FT.Engage send a notification belongs to, or null when it is not one of ours or is a silent uninstall check. */
export const pushSend = (data: Record<string, unknown> | null | undefined): string | null => {
  if (!data || 'probe' in data) return null;
  const id = data.stepId;
  return typeof id === 'string' && id.length > 0 && id.length <= 64 ? id : null;
};

export const PUSH_PARAM = 'ft_push';
