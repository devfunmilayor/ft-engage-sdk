<?php

declare(strict_types=1);

spl_autoload_register(static function (string $class): void {
    $file = __DIR__ . '/../src/' . substr($class, strlen('FtEngage\\')) . '.php';
    if (str_starts_with($class, 'FtEngage\\') && is_file($file)) {
        require $file;
    }
});

use FtEngage\Client;

$server = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']);
$ec = openssl_pkey_get_details($server)['ec'];
$public = base64_encode("\x04" . str_pad($ec['x'], 32, "\0", STR_PAD_LEFT) . str_pad($ec['y'], 32, "\0", STR_PAD_LEFT));

/** Opens a sealed call as the server does and seals the answer to it. */
$answer = static function (string $body, array $reply) use ($server): string {
    $e = json_decode($body, true);
    $spki = hex2bin('3059301306072a8648ce3d020106082a8648ce3d030107034200') . base64_decode($e['epk']);
    $peer = openssl_pkey_get_public("-----BEGIN PUBLIC KEY-----\n" . chunk_split(base64_encode($spki), 64, "\n") . "-----END PUBLIC KEY-----\n");
    $secret = openssl_pkey_derive($peer, $server, 32);
    $key = static fn (string $d): string => hash_hkdf('sha256', $secret, 32, "k1|{$d}", 'ft-engage-envelope-v1');
    $raw = base64_decode($e['ct']);
    $clear = openssl_decrypt(substr($raw, 0, -16), 'aes-256-gcm', $key('req'), OPENSSL_RAW_DATA, base64_decode($e['iv']), substr($raw, -16), "ft-engage-envelope-v1|req|k1|{$e['epk']}");
    $call = json_decode(substr($clear, 4, unpack('N', substr($clear, 0, 4))[1]), true);
    $out = json_encode($reply);
    $iv = str_repeat("\1", 12);
    $tag = '';
    $ct = openssl_encrypt(pack('N', strlen($out)) . $out, 'aes-256-gcm', $key('res'), OPENSSL_RAW_DATA, $iv, $tag, "ft-engage-envelope-v1|res|k1|{$e['epk']}|{$call['n']}", 16);
    return json_encode(['iv' => base64_encode($iv), 'ct' => base64_encode($ct . $tag)]);
};

$failures = 0;
$tests = 0;
$check = static function (bool $ok, string $what) use (&$failures, &$tests): void {
    $tests++;
    if (!$ok) {
        $failures++;
        fwrite(STDERR, "FAIL: {$what}\n");
    }
};

$make = static function (array $replies, array &$calls, bool $require, int $keyStatus = 200) use ($answer, $public): Client {
    $transport = static function (string $method, string $url, array $headers, ?string $body) use (&$replies, &$calls, $answer, $public, $keyStatus): array {
        $calls[] = $method . ' ' . str_replace('https://api.example.com', '', $url);
        if (str_ends_with($url, '/v1/envelope/key')) {
            return [$keyStatus, json_encode(['kid' => 'k1', 'publicKey' => $public])];
        }
        $reply = count($replies) > 1 ? array_shift($replies) : $replies[0];
        return $reply === 'sealed' ? [200, $answer((string) $body, ['s' => 200, 'b' => ['ok' => true]])] : $reply;
    };
    return new Client('sk_test_abc', 'https://api.example.com', transport: $transport, sleep: static function (int $ms): void {
    }, requireSealed: $require);
};

$call = static function (Client $client): array|string {
    try {
        return $client->request('POST', '/v1/identify', ['userId' => 'u']);
    } catch (\RuntimeException $e) {
        return $e->getMessage();
    }
};

$unsealed = [[200, '{"ok":true}'], [200, '<html>'], [200, ''], [200, 'null'], [200, '{"ct":"AAAA"}'], [400, '{"error":"invalid_identify"}'], [404, '{"error":"not_found"}'], [429, '{"error":"rate_limited"}'], [502, '<html>']];
foreach ($unsealed as $reply) {
    $calls = [];
    $got = $call($make([$reply], $calls, true));
    $check($got === 'unsealed_reply' && count(array_keys($calls, 'POST /v1/x', true)) === 3, 'refuses ' . json_encode($reply) . ': ' . json_encode($got));
}

$calls = [];
$check($call($make(['sealed'], $calls, true)) === ['ok' => true] && $calls === ['GET /v1/envelope/key', 'POST /v1/x'], 'custom transport is sealed and a sealed reply accepted');

$calls = [];
$check($call($make(['sealed'], $calls, true, 404)) === 'envelope_required' && array_unique($calls) === ['GET /v1/envelope/key'], 'no key fails the call');

$calls = [];
$check($call($make([[400, '{"error":"stale_request"}'], 'sealed'], $calls, true)) === ['ok' => true] && count($calls) === 4, 'stale key retried once');

$calls = [];
$check($call($make([[200, '{"ok":true}']], $calls, false)) === ['ok' => true] && $calls === ['POST /v1/identify'], 'off by default');

echo "{$tests} checks, {$failures} failed\n";
exit($failures === 0 ? 0 : 1);
