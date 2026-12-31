import { ChatProblem } from '../chat/api.ts';
import { SupportCall } from '../support_call.ts';
import type { MessengerData } from './data.ts';

export type CallPhase = 'ringing' | 'connecting' | 'connected' | 'ended' | 'refused';

export type MakeCall = (data: MessengerData, callId: string, iceServers: unknown, onEnd: () => Promise<void>) => Pick<SupportCall, 'start' | 'mute' | 'hangUp'> & { onConnected?: (fn: () => void) => void };

type Answer = { call: { id: string }; iceServers: Array<{ urls: string[]; username?: string; credential?: string }>; merged?: boolean };

const webrtc: MakeCall = (data, callId, iceServers, onEnd) => {
  const call = new SupportCall(data.link!, callId, iceServers as Answer['iceServers'], onEnd);
  return Object.assign(call, {
    onConnected: (fn: () => void) => {
      if (call.audio) call.audio.onplaying = fn;
      else call.onLive = fn;
    },
  });
};

export class MessengerCall {
  phase: CallPhase;
  refusal: string | null = null;
  connectedAt: number | null = null;
  muted = false;
  onChange: () => void = () => undefined;
  private peer: ReturnType<MakeCall> | null = null;
  readonly data: MessengerData;
  private readonly make: MakeCall;
  callId: string | null;
  readonly name: string;

  constructor(data: MessengerData, name: string, ringingId: string | null = null, make: MakeCall = webrtc) {
    this.data = data;
    this.name = name;
    this.make = make;
    this.callId = ringingId;
    this.phase = ringingId ? 'ringing' : 'connecting';
  }

  private to(phase: CallPhase) {
    if (this.phase === 'ended') return;
    this.phase = phase;
    this.onChange();
  }

  private action(id: string, action: string) {
    return this.data.chat.messenger.api.call('POST', `/v1/chat/calls/${encodeURIComponent(id)}/${action}`, {});
  }

  private async answered(id: string): Promise<Answer> {
    for (let attempt = 0; ; attempt++) {
      try {
        return (await this.action(id, 'answer')) as unknown as Answer;
      } catch (e) {
        if (!(e instanceof ChatProblem) || e.message !== 'not_ready' || attempt > 7) throw e;
        await new Promise((r) => setTimeout(r, 500));
      }
    }
  }

  private async open(place: () => Promise<{ answer: Answer; offerer: boolean }>) {
    try {
      const { answer, offerer } = await place();
      const peer = (this.peer = this.make(this.data, this.callId!, answer.iceServers, async () => {
        await this.end(true);
      }));
      peer.onConnected?.(() => {
        this.connectedAt ??= Date.now();
        this.to('connected');
      });
      await peer.start(offerer);
    } catch (e) {
      this.refusal = e instanceof ChatProblem ? e.message : 'unavailable';
      this.to('refused');
      if (this.peer) await this.peer.hangUp().catch(() => undefined);
    }
  }

  start(conversationId: string): Promise<void> {
    return this.open(async () => {
      const made = (await this.data.chat.messenger.api.call('POST', '/v1/chat/calls', { conversationId })) as unknown as Answer;
      this.callId = made.call.id;
      return made.merged ? { answer: await this.answered(made.call.id), offerer: true } : { answer: made, offerer: false };
    });
  }

  answer(): Promise<void> {
    this.to('connecting');
    return this.open(async () => ({ answer: await this.answered(this.callId!), offerer: true }));
  }

  mute(muted: boolean): void {
    this.muted = muted;
    this.peer?.mute(muted);
    this.onChange();
  }

  async end(remote = false, action: 'end' | 'decline' = 'end'): Promise<void> {
    if (this.phase === 'ended' || this.phase === 'refused') return;
    this.to('ended');
    if (!remote) await this.peer?.hangUp().catch(() => undefined);
    if (this.callId) await this.action(this.callId, action).catch(() => undefined);
  }
}
