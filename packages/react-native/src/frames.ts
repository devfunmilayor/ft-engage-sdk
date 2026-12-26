import type { CapturedFrame, FrameReason, FtEngage, PrivacyLevel } from '@ft-engage/sdk';

export type FrameCapture = (level: PrivacyLevel, budgetMs: number, showAmounts?: boolean) => Promise<CapturedFrame | null>;

let capture: FrameCapture | null = null;

/** Set by `initEngage` from the native module that ships with this package. */
export const useFrameCapture = (fn: FrameCapture | null) => {
  capture = fn;
};

/** The native masked capture, when this package's native module is installed. */
export const frameCapture = (): FrameCapture | null => capture;

/** Takes a masked frame through the native module and records it. Does nothing when replay is off. */
export const takeFrame = async (engage: FtEngage, why: FrameReason, error?: string, delayMs = 0): Promise<void> => {
  const frames = engage.config.frames;
  if (!capture || !frames || !engage.recordingFrames) return;
  if (delayMs > 0) await new Promise((r) => setTimeout(r, delayMs));
  try {
    const shot = await capture(frames.level ?? 'sensitive', frames.maskBudgetMs ?? 600, engage.showAmounts);
    if (shot) await engage.frameTaken(shot, why, error);
  } catch {
    return;
  }
};
