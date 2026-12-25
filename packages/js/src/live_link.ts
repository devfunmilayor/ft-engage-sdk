import { liveKey, sealedSocket } from './sealed_socket.ts';
import { sealRequired } from './seal_policy.ts';
import type { SealPolicy } from './seal_policy.ts';
export type Socket = { send(data: string): void; close(): void; onopen: (() => void) | null; onmessage: ((e: { data: unknown }) => void) | null; onclose: (() => void) | null };

/**
 * A minimal GraphQL-over-WebSocket (graphql-ws) client for one device: it connects with the public key and install
 * id, runs subscriptions and mutations over the same socket, and closes when the last one is done.
 */
export class LiveLink {
  private socket: Socket | null = null;
  private ready: Promise<void> | null = null;
  private next = 0;
  private handlers = new Map<string, { data: (d: Record<string, unknown>) => void; error: (m: string) => void; once: boolean }>();

  private url: string;
  private publicKey: string;
  private installId: string;
  private deviceSecret: string | undefined;
  private open: (url: string) => Socket;

  constructor(url: string, publicKey: string, installId: string, open?: (url: string) => Socket, policy: SealPolicy = {}, deviceSecret?: string) {
    this.url = url;
    this.publicKey = publicKey;
    this.installId = installId;
    this.deviceSecret = deviceSecret;
    this.open = open ?? ((u) => sealedSocket(new (globalThis as unknown as { WebSocket: new (u: string, p: string) => Socket }).WebSocket(u, 'graphql-transport-ws'), () => liveKey(u, undefined, policy), undefined, sealRequired(policy)));
  }

  /** What the socket signs in with; chat sessions send their own token instead of the public key. */
  protected initPayload(): Record<string, unknown> {
    return { authorization: `Bearer ${this.publicKey}`, installId: this.installId, ...(this.deviceSecret ? { deviceSecret: this.deviceSecret } : {}) };
  }

  private connect(): Promise<void> {
    if (this.ready) return this.ready;
    this.ready = new Promise((resolve, reject) => {
      const ws = (this.socket = this.open(this.url));
      ws.onopen = () => ws.send(JSON.stringify({ type: 'connection_init', payload: this.initPayload() }));
      ws.onclose = () => {
        this.socket = null;
        this.ready = null;
        reject(new Error('closed'));
      };
      ws.onmessage = (e) => {
        const m = JSON.parse(String(e.data)) as { id?: string; type: string; payload?: { data?: Record<string, unknown>; errors?: Array<{ message: string }> } };
        if (m.type === 'connection_ack') return resolve();
        if (m.type === 'ping') return ws.send(JSON.stringify({ type: 'pong' }));
        const h = m.id ? this.handlers.get(m.id) : undefined;
        if (!h) return;
        if (m.type === 'next') {
          if (m.payload?.errors?.length) h.error(m.payload.errors[0]!.message);
          else if (m.payload?.data) h.data(m.payload.data);
          if (h.once) this.done(m.id!);
        } else if (m.type === 'error' || m.type === 'complete') {
          if (m.type === 'error') h.error('refused');
          this.done(m.id!);
        }
      };
    });
    return this.ready;
  }

  private done(id: string) {
    this.handlers.delete(id);
    if (this.handlers.size === 0) {
      this.socket?.close();
      this.socket = null;
      this.ready = null;
    }
  }

  /** Runs a subscription; returns a function that stops it. */
  subscribe(query: string, variables: Record<string, unknown>, onData: (d: Record<string, unknown>) => void, onError: (m: string) => void = () => undefined): () => void {
    const id = String(++this.next);
    this.handlers.set(id, { data: onData, error: onError, once: false });
    this.connect()
      .then(() => this.socket?.send(JSON.stringify({ id, type: 'subscribe', payload: { query, variables } })))
      .catch(() => onError('unreachable'));
    return () => {
      this.socket?.send(JSON.stringify({ id, type: 'complete' }));
      this.done(id);
    };
  }

  /** Runs a mutation and resolves with its data. */
  request(query: string, variables: Record<string, unknown>): Promise<Record<string, unknown>> {
    return new Promise((resolve, reject) => {
      const id = String(++this.next);
      this.handlers.set(id, { data: resolve, error: (m) => reject(new Error(m)), once: true });
      this.connect()
        .then(() => this.socket?.send(JSON.stringify({ id, type: 'subscribe', payload: { query, variables } })))
        .catch(() => reject(new Error('unreachable')));
    });
  }
}
