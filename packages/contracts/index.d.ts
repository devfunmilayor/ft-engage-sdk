export interface ValidationResult {
  valid: boolean;
  errors: string[];
}

export interface EngageEvent {
  eventId: string;
  name: string;
  installId: string;
  userId?: string;
  screen?: string;
  at: string;
  /** Money earned by this event, in the smallest unit of the currency, such as kobo or cents. */
  revenue?: { amount: number; currency: string };
  props?: Record<string, string | number | boolean | null>;
}

export interface RegisterPayload {
  installId: string;
  platform: 'ios' | 'android' | 'web';
  appVersion?: string;
  /** The app's package name (Android), bundle id (iOS) or site hostname (web). */
  appId?: string;
  sdkVersion?: string;
  timezone?: string;
  locale?: string;
  deviceModel?: string;
  pushStatus?: 'granted' | 'denied' | 'unknown';
  pushToken?: string;
  pushButtons?: boolean;
  /** When the phone says the app was first installed (UTC). */
  installedAt?: string;
  /** When the phone says the app was last updated (UTC). */
  appUpdatedAt?: string;
}

export interface BatchPayload {
  sentAt?: string;
  events: unknown[];
}

export type TraitValue = string | number | boolean | null;
export type ConsentChannel = 'email' | 'whatsapp' | 'sms';

export interface AttributionInstallPayload {
  installId: string;
  referrer?: string;
  appleToken?: string;
}

export interface UnlinkPayload {
  installId: string;
}

export interface IdentifyPayload {
  installId: string;
  userId: string;
  userHash?: string;
  userHashExpiresAt?: number;
  email?: string;
  phone?: string;
  traits?: Record<string, TraitValue>;
  consent?: Partial<Record<ConsentChannel, 'granted' | 'denied'>>;
}

export const validateEvent: (value: unknown) => ValidationResult;
export const validateRegister: (value: unknown) => ValidationResult;
export const validateBatch: (value: unknown) => ValidationResult;
export const validateIdentify: (value: unknown) => ValidationResult;
export const validateUnlink: (value: unknown) => ValidationResult;
export const validateAttributionOpen: (value: unknown) => ValidationResult;
export const validateAttributionInstall: (value: unknown) => ValidationResult;

export type IssueKind =
  | 'sign_in_failed'
  | 'sign_up_failed'
  | 'payment_failed'
  | 'transfer_failed'
  | 'kyc_failed'
  | 'otp_failed'
  | 'request_failed'
  | 'app_error'
  | 'custom';

export interface IssuePayload {
  issueId: string;
  installId?: string;
  userId?: string;
  kind: IssueKind;
  code?: string;
  reason?: string;
  message?: string;
  screen?: string;
  httpStatus?: number;
  requestId?: string;
  attemptedEmail?: string;
  attemptedPhone?: string;
  at: string;
  props?: Record<string, string | number | boolean | null>;
}

export const validateIssue: (value: unknown) => ValidationResult;

export interface ReplayFramePayload {
  installId: string;
  sid: string;
  id: string;
  mime: 'image/webp' | 'image/jpeg' | 'image/png' | 'application/vnd.ft-engage.dom+json';
  data: string;
  w: number;
  h: number;
  mv: number;
}

export const validateReplayFrame: (value: unknown) => ValidationResult;
export const validateIntegrity: (value: unknown) => ValidationResult;
export const validateInboxAction: (value: unknown) => ValidationResult;
/** POST /v1/chat/session body: open a chat session with the chat key. */
export const validateChatSessionRequest: (value: unknown) => ValidationResult;
export const validateChatRating: (value: unknown) => ValidationResult;
/** The chat session the server returns: token, look, options and this device's chats. */
export const validateChatSession: (value: unknown) => ValidationResult;
/** POST /v1/chat/messages body: text, or a picture, voice note or PDF already uploaded. */
export const validateChatSend: (value: unknown) => ValidationResult;
/** A chat message as the server sends it. */
export const validateChatMessage: (value: unknown) => ValidationResult;
/** A chat as the server sends it. */
export const validateChatConversation: (value: unknown) => ValidationResult;
/** One live event on the chatEvents subscription. */
export const validateChatEvent: (value: unknown) => ValidationResult;
export const validateAppLook: (value: unknown) => ValidationResult;
export const validateSlotReport: (value: unknown) => ValidationResult;
export const validateInAppDesign: (value: unknown) => ValidationResult;
export const validateConsentRecord: (value: unknown) => ValidationResult;
export const MAX_BATCH_SIZE: number;

export type ReplayNodeKind = 't' | 'i' | 'b' | 'f' | 'x' | 'm';
export type ReplayNode = [ReplayNodeKind, number, number, number, number] | [ReplayNodeKind, number, number, number, number, number];

export interface ReplayMask {
  k: 'text' | 'amount' | 'field' | 'card' | 'otp' | 'keypad' | 'surface' | 'image';
  x: number;
  y: number;
  w: number;
  h: number;
  r?: number;
}

export type ReplayEvent =
  | { t: number; k: 'snap'; w: number; h: number; so?: number; n: ReplayNode[] }
  | { t: number; k: 'tap'; x: number; y: number; dead?: true; rage?: true }
  | { t: number; k: 'scroll'; so: number; ch?: number }
  | { t: number; k: 'zonetap'; zone: [number, number, number, number] }
  | { t: number; k: 'swipe'; x: number; y: number; x2: number; y2: number; d: number }
  | {
      t: number;
      k: 'frame';
      id: string;
      w: number;
      h: number;
      why: 'screen' | 'error' | 'before_error' | 'change';
      mv: number;
      pl?: 'sensitive' | 'inputs' | 'text' | 'structure';
      ph?: string;
      kind?: 'image' | 'dom';
      err?: string;
      masks?: ReplayMask[];
    }
  | { t: number; k: 'screen'; name: string }
  | { t: number; k: 'bg' | 'fg' | 'focus' };

export interface ReplayChunk {
  installId: string;
  sid: string;
  seq: number;
  startedAt: string;
  platform?: 'ios' | 'android' | 'web';
  end?: boolean;
  events: ReplayEvent[];
}

export const validateReplay: (value: unknown) => ValidationResult;
export const validateChatFeatures: (value: unknown) => ValidationResult;
export const validateChatBadges: (value: unknown) => ValidationResult;
export const validateChatCallItem: (value: unknown) => ValidationResult;
export const validateChatHistoryItem: (value: unknown) => ValidationResult;
export const validateChatHistory: (value: unknown) => ValidationResult;
export const validateChatReaction: (value: unknown) => ValidationResult;
export const validateChatTicketItem: (value: unknown) => ValidationResult;
export const validateChatTickets: (value: unknown) => ValidationResult;
export const validateChatHelp: (value: unknown) => ValidationResult;
export const validateChatMuteRequest: (value: unknown) => ValidationResult;
export const validateChatHelpArticle: (value: unknown) => ValidationResult;
export const validateChatCalls: (value: unknown) => ValidationResult;
export const validateChatCallsSeen: (value: unknown) => ValidationResult;
export const validateChatCallsRemoved: (value: unknown) => ValidationResult;
export const validateChatCallStart: (value: unknown) => ValidationResult;
export const validateChatCallAction: (value: unknown) => ValidationResult;
export const validateChatState: (value: unknown) => ValidationResult;
export const validateChatOverview: (value: unknown) => ValidationResult;
export const validateChatInbox: (value: unknown) => ValidationResult;
export const validateChatInboxAction: (value: unknown) => ValidationResult;
export const validateChatOk: (value: unknown) => ValidationResult;
export const validateChatTourRequest: (value: unknown) => ValidationResult;
export const validateChatTour: (value: unknown) => ValidationResult;
export const validateChatScreenRequest: (value: unknown) => ValidationResult;
