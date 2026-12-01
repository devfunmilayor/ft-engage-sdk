import type { FtEngage, InAppMessage } from '@ft-engage/sdk';

const safeLink = (url: string | null): string | null =>
  url && !/^\s*(javascript|data):/i.test(url) ? url : null;

/** The state behind `<EngageInApp/>`: which message is up, and what the person did with it. */
export const inAppController = (engage: FtEngage, open: (url: string) => void) => {
  const engine = engage.inApp;
  return {
    watch(onChange: (m: InAppMessage | null) => void): () => void {
      if (!engine) return () => undefined;
      return engine.subscribe((m) => {
        onChange(m);
        void engine.shown(m);
      });
    },
    act(m: InAppMessage, how: 'clicked' | 'dismissed', onChange: (m: InAppMessage | null) => void) {
      onChange(null);
      if (!engine) return;
      if (how === 'dismissed') return engine.dismissed(m);
      engine.clicked(m);
      const link = safeLink(m.actionUrl);
      if (link) open(link);
    },
  };
};
