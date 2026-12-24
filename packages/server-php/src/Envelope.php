<?php

declare(strict_types=1);

namespace FtEngage;

/**
 * Sealed calls: every request to the API goes through one endpoint with the path, query, secret key and body inside
 * (ECDH P-256, HKDF-SHA256, AES-256-GCM). Needs the OpenSSL extension.
 */
final class Envelope
{
    private const LABEL = 'ft-engage-envelope-v1';
    private const SPKI = '3059301306072a8648ce3d020106082a8648ce3d030107034200';
    private const SEC1 = '30770201010420';
    private const SEC1_TAIL = 'a00a06082a8648ce3d030107a14403420';

    private static function pem(string $der, string $label): string
    {
        return "-----BEGIN {$label}-----\n" . chunk_split(base64_encode($der), 64, "\n") . "-----END {$label}-----\n";
    }

    private static function bucket(int $n): int
    {
        $size = 256;
        while ($size < $n) {
            $size *= 2;
        }
        return $size;
    }

    /** @return array{0: \OpenSSLAsymmetricKey, 1: string} the private key and its 65-byte public point */
    private static function ephemeral(?string $rawPrivate, ?string $rawPublic): array
    {
        if ($rawPrivate !== null && $rawPublic !== null) {
            $der = hex2bin(self::SEC1) . $rawPrivate . hex2bin(self::SEC1_TAIL . '0') . $rawPublic;
            $key = openssl_pkey_get_private(self::pem($der, 'EC PRIVATE KEY'));
            return [$key, $rawPublic];
        }
        $key = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']);
        $ec = openssl_pkey_get_details($key)['ec'];
        return [$key, "\x04" . str_pad($ec['x'], 32, "\0", STR_PAD_LEFT) . str_pad($ec['y'], 32, "\0", STR_PAD_LEFT)];
    }

    /**
     * @param array{0: string, 1: string} $key kid and the server's raw 65-byte public key
     * @param array{m: string, p: string, h?: array<string, string>, b?: string} $call b is the body as JSON text
     * @return array{0: array<string, mixed>, 1: callable}
     */
    public static function seal(array $key, array $call, int $nowMs, ?string $rawPrivate = null, ?string $rawPublic = null, ?string $iv = null, ?string $nonce = null): array
    {
        [$kid, $public] = $key;
        [$priv, $point] = self::ephemeral($rawPrivate, $rawPublic);
        $epk = base64_encode($point);
        $peer = openssl_pkey_get_public(self::pem(hex2bin(self::SPKI) . $public, 'PUBLIC KEY'));
        $secret = openssl_pkey_derive($peer, $priv, 32);
        $n = $nonce ?? base64_encode(random_bytes(12));
        $flags = JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE;
        $json = '{"m":' . json_encode($call['m'], $flags) . ',"p":' . json_encode($call['p'], $flags);
        if (!empty($call['h'])) {
            $json .= ',"h":' . json_encode($call['h'], $flags | JSON_FORCE_OBJECT);
        }
        if (isset($call['b']) && $call['b'] !== '') {
            $json .= ',"b":' . $call['b'];
        }
        $json .= ',"t":' . $nowMs . ',"n":' . json_encode($n, $flags) . '}';
        $padded = str_pad(pack('N', strlen($json)) . $json, self::bucket(strlen($json) + 4), "\0");
        $nonceBytes = $iv ?? random_bytes(12);
        $tag = '';
        $ct = openssl_encrypt($padded, 'aes-256-gcm', hash_hkdf('sha256', $secret, 32, "{$kid}|req", self::LABEL), OPENSSL_RAW_DATA, $nonceBytes, $tag, self::LABEL . "|req|{$kid}|{$epk}", 16);
        $envelope = ['v' => 1, 'kid' => $kid, 'epk' => $epk, 'iv' => base64_encode($nonceBytes), 'ct' => base64_encode($ct . $tag)];
        $open = static function (array $reply) use ($secret, $kid, $epk, $n): array {
            $raw = base64_decode($reply['ct'], true);
            $clear = openssl_decrypt(substr($raw, 0, -16), 'aes-256-gcm', hash_hkdf('sha256', $secret, 32, "{$kid}|res", self::LABEL), OPENSSL_RAW_DATA, base64_decode($reply['iv'], true), substr($raw, -16), self::LABEL . "|res|{$kid}|{$epk}|{$n}");
            if ($clear === false) {
                throw new \RuntimeException('FT.Engage reply could not be opened');
            }
            $len = unpack('N', substr($clear, 0, 4))[1];
            return json_decode(substr($clear, 4, $len), true, 512, JSON_THROW_ON_ERROR);
        };
        return [$envelope, $open];
    }

    /**
     * Wraps a transport so calls to the API are sealed. Plain only when the server has no key (404); a key that
     * cannot be fetched fails the call, so nothing is sent plain by accident. With $requireSealed there is no
     * fallback, and any reply that is not sealed is refused, whatever its status.
     *
     * @param callable(string, string, array<string, string>, ?string, float): array{0: int, 1: string} $base
     */
    public static function sealedTransport(string $endpoint, callable $base, ?callable $clock = null, bool $requireSealed = false): callable
    {
        $root = rtrim($endpoint, '/');
        $now = $clock ?? static fn (): int => (int) round(microtime(true) * 1000);
        $state = ['key' => null, 'off' => false, 'skew' => 0];
        $unavailable = static function () use (&$state, $requireSealed): void {
            if ($requireSealed) {
                throw new \RuntimeException('envelope_required');
            }
            $state['off'] = true;
        };
        $load = static function (float $timeout) use (&$state, $unavailable, $base, $root, $now): void {
            [$status, $body] = $base('GET', $root . '/v1/envelope/key', [], null, $timeout);
            if ($status === 404) {
                $unavailable();
                return;
            }
            if ($status !== 200) {
                throw new \RuntimeException('FT.Engage could not fetch the envelope key');
            }
            $j = json_decode($body, true);
            if (!is_array($j) || !is_string($j['kid'] ?? null) || !is_string($j['publicKey'] ?? null)) {
                $unavailable();
                return;
            }
            $state['key'] = [$j['kid'], base64_decode($j['publicKey'], true)];
            $state['skew'] = isset($j['now']) ? (int) $j['now'] - $now() : 0;
        };
        $run = null;
        $run = static function (string $method, string $url, array $headers, ?string $body, float $timeout, bool $retried) use (&$run, &$state, &$load, $base, $root, $now, $requireSealed): array {
            if ($state['off']) {
                return $base($method, $url, $headers, $body, $timeout);
            }
            if ($state['key'] === null || $retried) {
                $load($timeout);
                if ($state['off']) {
                    return $base($method, $url, $headers, $body, $timeout);
                }
            }
            $sent = [];
            foreach ($headers as $name => $value) {
                if (strtolower($name) !== 'content-type') {
                    $sent[strtolower($name)] = $value;
                }
            }
            $call = ['m' => $method, 'p' => substr($url, strlen($root)), 'h' => $sent];
            if ($body !== null && trim($body) !== '') {
                $call['b'] = $body;
            }
            [$envelope, $open] = self::seal($state['key'], $call, $now() + $state['skew']);
            [$status, $raw] = $base('POST', $root . '/v1/x', ['content-type' => 'application/json'], json_encode($envelope), $timeout);
            $wire = json_decode($raw, true);
            if ($status !== 200 || !is_array($wire) || !isset($wire['ct']) || ($requireSealed && !isset($wire['iv']))) {
                $code = is_array($wire) ? ($wire['error'] ?? null) : null;
                if (!$retried && ($code === 'stale_request' || $code === 'invalid_envelope')) {
                    return $run($method, $url, $headers, $body, $timeout, true);
                }
                if ($requireSealed) {
                    throw new \RuntimeException('unsealed_reply');
                }
                return [$status, $raw];
            }
            $inner = $open($wire);
            return [(int) $inner['s'], $inner['x'] ?? json_encode($inner['b'] ?? new \stdClass(), JSON_UNESCAPED_SLASHES)];
        };
        return static fn (string $method, string $url, array $headers, ?string $body, float $timeout): array => str_starts_with($url, $root . '/')
            ? $run($method, $url, $headers, $body, $timeout, false)
            : $base($method, $url, $headers, $body, $timeout);
    }
}
