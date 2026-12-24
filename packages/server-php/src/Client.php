<?php

declare(strict_types=1);

namespace FtEngage;

final class Client
{
    public const SDK_VERSION = '0.31.0';
    private const BATCH = 50;

    private string $endpoint;
    /** @var callable(string, string, array<string, string>, ?string, float): array{0: int, 1: string} */
    private $transport;
    /** @var callable(int): void */
    private $sleep;

    public function __construct(
        private string $secretKey,
        string $endpoint,
        private float $timeout = 10.0,
        private int $retries = 2,
        ?callable $transport = null,
        ?callable $sleep = null,
        bool $requireSealed = false,
    ) {
        if (!preg_match('/^sk_(test|live)_/', $secretKey)) {
            throw new ConfigError('FT.Engage server libraries need a secret key (sk_test_ or sk_live_). Public keys belong in apps.');
        }
        if (!preg_match('#^https?://#', $endpoint)) {
            throw new ConfigError('endpoint must be an http or https URL');
        }
        $this->endpoint = rtrim($endpoint, '/');
        // requireSealed seals through a custom transport too, and refuses every reply that is not sealed.
        $this->transport = $requireSealed || $transport === null
            ? Envelope::sealedTransport($this->endpoint, $transport ?? [self::class, 'streamTransport'], requireSealed: $requireSealed)
            : $transport;
        $this->sleep = $sleep ?? static function (int $ms): void {
            usleep($ms * 1000);
        };
    }

    /**
     * An event that earned money carries `revenue`: ['amount' => 250000, 'currency' => 'NGN'], the amount a
     * whole number in the smallest unit of the currency (kobo, cents).
     *
     * @param list<array<string, mixed>> $events
     * @return array{accepted: int, duplicates: int, rejected: list<array<string, mixed>>}
     */
    public function track(array $events): array
    {
        $total = ['accepted' => 0, 'duplicates' => 0, 'rejected' => []];
        // Checked before the first batch goes, so a bad amount never leaves a list half sent.
        foreach ($events as $e) {
            if (isset($e['revenue'])) {
                self::checkRevenue($e['revenue']);
            }
        }
        foreach (array_chunk($events, self::BATCH) as $n => $chunk) {
            $start = $n * self::BATCH;
            $batch = [];
            foreach ($chunk as $e) {
                $event = [
                    'eventId' => $e['eventId'],
                    'name' => $e['name'],
                    'installId' => $e['installId'],
                    'at' => self::iso($e['at'] ?? null),
                    'props' => (object) ($e['props'] ?? []),
                ];
                if (!empty($e['userId'])) {
                    $event['userId'] = $e['userId'];
                }
                if (!empty($e['screen'])) {
                    $event['screen'] = $e['screen'];
                }
                if (isset($e['revenue'])) {
                    $event['revenue'] = ['amount' => $e['revenue']['amount'], 'currency' => $e['revenue']['currency']];
                }
                $batch[] = $event;
            }
            try {
                $body = $this->request('POST', '/v1/events', ['events' => $batch]);
            } catch (ApiError $error) {
                if ($error->errorCode !== 'no_valid_events') {
                    throw $error;
                }
                $body = $error->body;
            }
            $total['accepted'] += (int) ($body['accepted'] ?? 0);
            $total['duplicates'] += (int) ($body['duplicates'] ?? 0);
            foreach ($body['rejected'] ?? [] as $r) {
                $r['index'] += $start;
                $total['rejected'][] = $r;
            }
        }
        return $total;
    }

    /**
     * @param array{installId: string, userId: string, email?: string, phone?: string, traits?: array<string, mixed>, consent?: array<string, string>} $input
     * @return array<string, mixed>
     */
    public function identify(array $input): array
    {
        return $this->request('POST', '/v1/identify', $input);
    }

    /**
     * Reports why a request really failed. Send the same requestId the app reports and FT.Engage joins the
     * two; when your reason disagrees with what the app told the person, the issue is marked misleading.
     * Needs a userId, an installId or a requestId.
     *
     * @param array{kind: string, reason?: string, requestId?: string, userId?: string, installId?: string, httpStatus?: int, message?: string, issueId?: string, at?: \DateTimeInterface|string} $input
     */
    public function reportIssue(array $input): array
    {
        if (empty($input['userId']) && empty($input['installId']) && empty($input['requestId'])) {
            throw new ConfigError('An issue needs a userId, an installId or a requestId.');
        }
        $kind = (string) ($input['kind'] ?? '');
        $id = $input['issueId'] ?? (isset($input['requestId'])
            ? Identity::issueIdFrom('request:' . $input['requestId'] . ':' . $kind)
            : Identity::issueIdFrom(bin2hex(random_bytes(16))));
        $body = ['issueId' => $id, 'kind' => $kind];
        foreach (['reason', 'requestId', 'userId', 'installId', 'httpStatus', 'message'] as $field) {
            if (isset($input[$field])) {
                $body[$field] = $input[$field];
            }
        }
        $body['at'] = self::iso($input['at'] ?? null);
        return $this->request('POST', '/v1/issues', $body);
    }

    public function setConsent(string $userId, string $channel, string $status): void
    {
        $this->request('PUT', '/v1/people/' . rawurlencode($userId) . '/consent/' . $channel, ['status' => $status]);
    }

    public function erasePerson(string $userId): void
    {
        $this->request('DELETE', '/v1/people/' . rawurlencode($userId));
    }

    /** @return array<string, mixed> */
    public function portalSession(string $userLabel, string $role = 'viewer', int $sessionMinutes = 60): array
    {
        return $this->request('POST', '/v1/portal/sessions', ['userLabel' => $userLabel, 'role' => $role, 'sessionMinutes' => $sessionMinutes]);
    }

    /** @return array<string, mixed> */
    public function person(string $userId): array
    {
        return $this->get('/v1/people/' . rawurlencode($userId));
    }

    /**
     * @param array<string, scalar|null> $query
     * @return array<string, mixed>
     */
    public function get(string $path, array $query = []): array
    {
        $query = array_filter($query, static fn ($v) => $v !== null);
        return $this->request('GET', $path . ($query ? '?' . http_build_query($query, '', '&', PHP_QUERY_RFC3986) : ''));
    }

    /** @return array<string, mixed> */
    public function request(string $method, string $path, mixed $body = null): array
    {
        $headers = [
            'Authorization' => 'Bearer ' . $this->secretKey,
            'Content-Type' => 'application/json',
            'User-Agent' => 'ft-engage-php/' . self::SDK_VERSION,
        ];
        $payload = $body === null ? null : json_encode($body, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
        for ($attempt = 0; ; $attempt++) {
            try {
                [$status, $raw] = ($this->transport)($method, $this->endpoint . $path, $headers, $payload, $this->timeout);
            } catch (\RuntimeException $error) {
                if ($error instanceof ApiError || $attempt >= $this->retries) {
                    throw $error;
                }
                ($this->sleep)(250 * 2 ** $attempt);
                continue;
            }
            $parsed = $raw === '' ? [] : json_decode($raw, true);
            if (!is_array($parsed)) {
                $parsed = ['error' => 'invalid_response'];
            }
            if ($status >= 200 && $status < 300) {
                return $parsed;
            }
            $code = is_string($parsed['error'] ?? null) ? $parsed['error'] : 'http_error';
            $retryable = $status >= 500 || ($status === 429 && $code !== 'quota_exceeded');
            if (!$retryable || $attempt >= $this->retries) {
                throw new ApiError($status, $code, $parsed);
            }
            ($this->sleep)(250 * 2 ** $attempt);
        }
    }

    /**
     * @param array<string, string> $headers
     * @return array{0: int, 1: string}
     */
    public static function streamTransport(string $method, string $url, array $headers, ?string $body, float $timeout): array
    {
        $lines = [];
        foreach ($headers as $name => $value) {
            $lines[] = "{$name}: {$value}";
        }
        $context = stream_context_create(['http' => [
            'method' => $method,
            'header' => implode("\r\n", $lines),
            'content' => $body ?? '',
            'timeout' => $timeout,
            'ignore_errors' => true,
        ]]);
        $raw = @file_get_contents($url, false, $context);
        $responseHeaders = function_exists('http_get_last_response_headers') ? (http_get_last_response_headers() ?? []) : ($http_response_header ?? []);
        if ($raw === false || $responseHeaders === []) {
            throw new \RuntimeException('FT.Engage could not be reached');
        }
        preg_match('#^HTTP/\S+\s+(\d{3})#', (string) $responseHeaders[0], $m);
        return [(int) ($m[1] ?? 0), $raw];
    }

    private static function checkRevenue(mixed $revenue): void
    {
        $amount = is_array($revenue) ? ($revenue['amount'] ?? null) : null;
        $currency = is_array($revenue) ? ($revenue['currency'] ?? null) : null;
        if (!is_int($amount) || $amount < 0 || $amount > 1_000_000_000_000) {
            throw new ConfigError('revenue amount must be a whole number of the currency\'s smallest unit, from 0 to 1,000,000,000,000');
        }
        if (!is_string($currency) || !preg_match('/^[A-Z]{3}$/D', $currency)) {
            throw new ConfigError('revenue currency must be a three letter ISO code in capitals, such as NGN');
        }
    }

    private static function iso(mixed $at): string
    {
        if ($at === null) {
            $at = new \DateTimeImmutable('now', new \DateTimeZone('UTC'));
        }
        if ($at instanceof \DateTimeInterface) {
            return \DateTimeImmutable::createFromInterface($at)->setTimezone(new \DateTimeZone('UTC'))->format('Y-m-d\TH:i:s.v\Z');
        }
        return (string) $at;
    }
}
