import type { ChatPut } from './types.ts';

interface Xhr {
  status: number;
  timeout: number;
  upload: { onprogress: ((e: { loaded: number; total: number; lengthComputable: boolean }) => void) | null };
  onload: (() => void) | null;
  onerror: (() => void) | null;
  ontimeout: (() => void) | null;
  open(method: string, url: string): void;
  setRequestHeader(name: string, value: string): void;
  send(body: unknown): void;
}

/** An upload that reports progress, where the platform has XMLHttpRequest (browsers and React Native). */
export const xhrPut = (): ChatPut | undefined => {
  const Request = (globalThis as unknown as { XMLHttpRequest?: new () => Xhr }).XMLHttpRequest;
  if (!Request) return undefined;
  return (url, headers, body, onSent) =>
    new Promise((resolve, reject) => {
      const x = new Request();
      x.open('PUT', url);
      x.timeout = 120_000;
      for (const [name, value] of Object.entries(headers)) x.setRequestHeader(name, value);
      x.upload.onprogress = (e) => {
        if (e.lengthComputable && e.total) onSent(e.loaded / e.total);
      };
      x.onload = () => resolve(x.status);
      x.onerror = x.ontimeout = () => reject(new Error('network'));
      x.send(body);
    });
};
