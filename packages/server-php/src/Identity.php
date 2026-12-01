<?php

declare(strict_types=1);

namespace FtEngage;

final class Identity
{
    public static function userHash(string $secret, string $userId, ?int $expiresAt = null): string
    {
        $message = $expiresAt === null ? $userId : $userId . "\n" . $expiresAt;
        return hash_hmac('sha256', $message, $secret);
    }

    /** @return array{userHash: string, userHashExpiresAt: int} */
    public static function sign(string $secret, string $userId, int $ttlSeconds = 86400, ?int $now = null): array
    {
        $expiresAt = ($now ?? time()) + $ttlSeconds;
        return ['userHash' => self::userHash($secret, $userId, $expiresAt), 'userHashExpiresAt' => $expiresAt];
    }

    public static function eventIdFrom(string $source): string
    {
        return 'evt_' . substr(hash('sha256', $source), 0, 40);
    }

    public static function issueIdFrom(string $source): string
    {
        return 'iss_' . substr(hash('sha256', $source), 0, 40);
    }
}
