import { createHash, createHmac } from 'node:crypto';

export const userHash = (secret: string, userId: string, expiresAt?: number): string =>
  createHmac('sha256', secret).update(expiresAt === undefined ? userId : `${userId}\n${expiresAt}`).digest('hex');

export const signIdentity = (secret: string, userId: string, ttlSeconds = 86_400, now: Date = new Date()) => {
  const userHashExpiresAt = Math.floor(now.getTime() / 1000) + ttlSeconds;
  return { userHash: userHash(secret, userId, userHashExpiresAt), userHashExpiresAt };
};

export const eventIdFrom = (source: string): string => `evt_${createHash('sha256').update(source).digest('hex').slice(0, 40)}`;

export const issueIdFrom = (source: string): string => `iss_${createHash('sha256').update(source).digest('hex').slice(0, 40)}`;
