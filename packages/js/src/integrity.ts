/** App integrity: what the device and the app look like, scored the same way on every platform. */

export type IntegrityCheck =
  | 'root'
  | 'jailbreak'
  | 'emulator'
  | 'simulator'
  | 'debugger'
  | 'hooked'
  | 'tampered'
  | 'untrusted_installer'
  | 'dev_build'
  | 'automation'
  | 'headless';

export const RISK_WEIGHTS: Record<IntegrityCheck, number> = {
  hooked: 45,
  tampered: 40,
  automation: 40,
  root: 35,
  jailbreak: 35,
  headless: 30,
  debugger: 25,
  emulator: 20,
  simulator: 20,
  untrusted_installer: 10,
  dev_build: 5,
};

export type RiskBand = 'low' | 'medium' | 'high';

export const riskOf = (checks: readonly IntegrityCheck[]): number =>
  Math.min(100, [...new Set(checks)].reduce((sum, c) => sum + (RISK_WEIGHTS[c] ?? 0), 0));

export const bandOf = (risk: number): RiskBand => (risk < 30 ? 'low' : risk < 60 ? 'medium' : 'high');

export type IntegrityToken =
  | { kind: 'play_integrity'; value: string }
  | { kind: 'app_attest'; keyId: string; attestation: string }
  | { kind: 'app_attest_assertion'; keyId: string; assertion: string };

/** Gives a platform attestation bound to the server's one-time challenge (Play Integrity, App Attest), or null. */
export type TokenProvider = (nonce: string) => Promise<IntegrityToken | null>;

const AUTOMATION_GLOBALS = ['__nightmare', '_phantom', 'callPhantom', 'domAutomation', 'domAutomationController', '__selenium_unwrapped', '__webdriver_evaluate', '__driver_evaluate', '__webdriver_script_fn', '__playwright', '__pwInitScripts', 'Cypress'];

/** Signs of a browser driven by a script rather than a person. */
export const browserChecks = (w: Record<string, unknown> | undefined = globalThis as unknown as Record<string, unknown>): IntegrityCheck[] => {
  if (!w) return [];
  const out: IntegrityCheck[] = [];
  const nav = (w.navigator ?? {}) as { webdriver?: boolean; userAgent?: string; languages?: readonly string[] };
  const doc = (w.document ?? {}) as Record<string, unknown>;
  const keys = (o: Record<string, unknown>) => {
    try {
      return Object.keys(o);
    } catch {
      return [];
    }
  };
  if (nav.webdriver === true || AUTOMATION_GLOBALS.some((g) => g in w) || [...keys(w), ...keys(doc)].some((k) => /^\$?cdc_|^\$wdc_/.test(k))) {
    out.push('automation');
  }
  if (/HeadlessChrome|PhantomJS|jsdom/i.test(nav.userAgent ?? '') || (Array.isArray(nav.languages) && nav.languages.length === 0)) {
    out.push('headless');
  }
  return out;
};

export interface IntegrityResult {
  risk: number;
  band: RiskBand;
  checks: IntegrityCheck[];
  verified: boolean;
}
