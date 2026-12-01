import { newEventId } from './ids.ts';
import { redactText } from './redact.ts';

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

export interface IssueDetails {
  code?: string;
  message?: string;
  screen?: string;
  httpStatus?: number;
  requestId?: string;
  attemptedEmail?: string;
  attemptedPhone?: string;
  props?: Record<string, unknown>;
}

const KINDS = new Set<string>(['sign_in_failed', 'sign_up_failed', 'payment_failed', 'transfer_failed', 'kyc_failed', 'otp_failed', 'request_failed', 'app_error', 'custom']);
const CODE = /^[a-z][a-z0-9_.]{0,63}$/;
const REQUEST = /^[A-Za-z0-9_.:-]{1,128}$/;
const EMAIL = /^[^@\s]{1,64}@[^@\s]{1,255}$/;
const PHONE = /^\+[1-9][0-9]{6,14}$/;
const KEY = /^[a-z][a-z0-9_]{0,39}$/;
const BLOCKED_KEY =
  /(^|_)(amount|amounts|fee|fees|rate|rates|price|prices|balance|balances|revenue|volume|usd|total|cost|salary|pin|pins|password|passwords|passcode|passcodes|pwd|secret|secrets|token|tokens|otp|cvv|cvc|csc|card|cards|ssn|bvn|nin|iban|account|accounts|routing|security|credential|credentials|mnemonic|seed|passport)($|_)/;

export const buildIssue = (installId: string, kind: IssueKind, details: IssueDetails, at: Date): Record<string, unknown> => {
  if (!KINDS.has(kind)) throw new Error(`Unknown issue kind "${kind}".`);
  if (details.code !== undefined && !CODE.test(details.code)) {
    throw new Error(`Issue code "${details.code}" must be lowercase letters, digits, dots and underscores.`);
  }
  const props: Record<string, string | number | boolean | null> = {};
  for (const [k, v] of Object.entries(details.props ?? {})) {
    if (!KEY.test(k)) throw new Error(`Property key "${k}" must be lowercase snake_case.`);
    if (BLOCKED_KEY.test(k)) throw new Error(`Property key "${k}" looks like a secret or money. FT.Engage does not accept it.`);
    if (Object.keys(props).length >= 20) throw new Error('An issue can have at most 20 properties.');
    if (typeof v === 'string') props[k] = redactText(v, 200);
    else if ((typeof v === 'number' && Number.isFinite(v)) || typeof v === 'boolean' || v === null) props[k] = v;
  }
  const email = details.attemptedEmail?.trim().toLowerCase();
  const phone = details.attemptedPhone?.replace(/[\s()-]/g, '');
  const message = details.message ? redactText(details.message, 300) : null;
  const screen = details.screen?.trim().slice(0, 128);
  const status = details.httpStatus;
  return {
    issueId: newEventId().replace(/^evt_/, 'iss_'),
    installId,
    kind,
    ...(details.code ? { code: details.code } : {}),
    ...(message ? { message } : {}),
    ...(screen ? { screen } : {}),
    ...(status !== undefined && Number.isInteger(status) && status >= 100 && status <= 599 ? { httpStatus: status } : {}),
    ...(details.requestId && REQUEST.test(details.requestId) ? { requestId: details.requestId } : {}),
    ...(email && email.length <= 320 && EMAIL.test(email) ? { attemptedEmail: email } : {}),
    ...(phone && PHONE.test(phone) ? { attemptedPhone: phone } : {}),
    ...(Object.keys(props).length > 0 ? { props } : {}),
    at: at.toISOString(),
  };
};
