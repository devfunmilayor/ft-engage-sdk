import { LiveLink, type Socket } from '../live_link.ts';
import type { SealPolicy } from '../seal_policy.ts';

/** The live socket for a chat session: it signs in with the session token, never with a key. */
export class ChatLink extends LiveLink {
  private token: () => string;

  constructor(url: string, token: () => string, open?: (url: string) => Socket, policy: SealPolicy = {}) {
    super(url, '', '', open, policy);
    this.token = token;
  }

  protected override initPayload(): Record<string, unknown> {
    return { chatToken: this.token() };
  }
}
