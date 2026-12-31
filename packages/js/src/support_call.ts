import type { LiveLink } from './live_link.ts';

const SEND = 'mutation ($c: ID!, $k: String!, $d: String!) { sendCallSignal(callId: $c, kind: $k, data: $d) }';
const WATCH = 'subscription ($c: ID!) { callSignals(callId: $c) { kind data } }';

type IceServer = { urls: string[]; username?: string; credential?: string };

/** A voice call with the app's team, peer to peer over WebRTC, set up through the live socket. */
export class SupportCall {
  private pc: RTCPeerConnection;
  private local: MediaStream | null = null;
  private stop: () => void = () => undefined;
  private pending: RTCIceCandidateInit[] = [];
  private ended = false;
  readonly audio: HTMLAudioElement | null;

  private link: LiveLink;
  readonly callId: string;
  private onEnd: () => Promise<void>;
  /** Called when the team raises (true) or lowers (false) a hand on the call. */
  onTeamHand: (up: boolean) => void = () => undefined;
  /** Called once voice can flow, for platforms with no audio element (React Native). */
  onLive: () => void = () => undefined;

  constructor(link: LiveLink, callId: string, iceServers: IceServer[], onEnd: () => Promise<void>) {
    this.link = link;
    this.callId = callId;
    this.onEnd = onEnd;
    this.pc = new RTCPeerConnection({ iceServers });
    this.audio = typeof document === 'undefined' ? null : Object.assign(document.createElement('audio'), { autoplay: true });
    this.pc.onicecandidate = (e) => {
      if (e.candidate) void this.send('candidate', JSON.stringify(e.candidate.toJSON()));
    };
    this.pc.onconnectionstatechange = () => {
      if (this.pc.connectionState === 'connected') this.onLive();
    };
    this.pc.ontrack = (e) => {
      if (this.audio && e.streams[0]) this.audio.srcObject = e.streams[0];
    };
  }

  private send(kind: string, data: string) {
    return this.link.request(SEND, { c: this.callId, k: kind, d: data });
  }

  /**
   * Captures the microphone and starts listening for the other side. The side that answers sends the offer: the
   * caller is already listening by then, while an offer sent by the caller before anyone answered would be lost.
   */
  async start(offerer: boolean): Promise<void> {
    this.local = await navigator.mediaDevices.getUserMedia({ audio: true });
    for (const t of this.local.getAudioTracks()) this.pc.addTrack(t, this.local);
    this.stop = this.link.subscribe(WATCH, { c: this.callId }, (d) => void this.handle(d.callSignals as { kind: string; data: string }));
    if (offerer) {
      const offer = await this.pc.createOffer();
      await this.pc.setLocalDescription(offer);
      await this.send('offer', JSON.stringify({ type: 'offer', sdp: offer.sdp }));
    }
  }

  private async handle(s: { kind: string; data: string }) {
    const m = JSON.parse(s.data) as { sdp?: string } & RTCIceCandidateInit;
    if (s.kind === 'offer') {
      await this.pc.setRemoteDescription({ type: 'offer', sdp: m.sdp! });
      const answer = await this.pc.createAnswer();
      await this.pc.setLocalDescription(answer);
      await this.send('answer', JSON.stringify({ type: 'answer', sdp: answer.sdp }));
      await this.flush();
    } else if (s.kind === 'answer') {
      await this.pc.setRemoteDescription({ type: 'answer', sdp: m.sdp! });
      await this.flush();
    } else if (s.kind === 'candidate') {
      if (this.pc.remoteDescription) await this.pc.addIceCandidate(m);
      else this.pending.push(m);
    } else if (s.kind === 'hand') {
      this.onTeamHand((m as { on?: boolean }).on === true);
    } else if (s.kind === 'hangup') {
      await this.hangUp(true);
    }
  }

  private async flush() {
    for (const c of this.pending.splice(0)) await this.pc.addIceCandidate(c);
  }

  /** Raises or lowers this side's hand so the team sees it. */
  raiseHand(up: boolean): Promise<unknown> {
    return this.send('hand', JSON.stringify({ on: up }));
  }

  mute(muted: boolean): void {
    for (const t of this.local?.getAudioTracks() ?? []) t.enabled = !muted;
  }

  async hangUp(remote = false): Promise<void> {
    if (this.ended) return;
    this.ended = true;
    if (!remote) await this.send('hangup', '{}').catch(() => undefined);
    this.stop();
    for (const t of this.local?.getTracks() ?? []) t.stop();
    this.pc.close();
    await this.onEnd();
  }
}
