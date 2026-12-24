<?php

declare(strict_types=1);

spl_autoload_register(static function (string $class): void {
    $file = __DIR__ . '/../src/' . substr($class, strlen('FtEngage\\')) . '.php';
    if (str_starts_with($class, 'FtEngage\\') && is_file($file)) {
        require $file;
    }
});

use FtEngage\ApiError;
use FtEngage\Client;
use FtEngage\ConfigError;
use FtEngage\Identity;

const KEY = 'sk_test_abcdefghijklmnopqrstuvwxyz012345';

$failures = 0;
$tests = 0;
function check(bool $ok, string $what): void
{
    global $failures, $tests;
    $tests++;
    if (!$ok) {
        $failures++;
        fwrite(STDERR, "FAIL: {$what}\n");
    }
}

function fake(array $answers, array &$calls, array &$waits): Client
{
    $transport = static function (string $method, string $url, array $headers, ?string $body) use (&$answers, &$calls): array {
        $calls[] = ['method' => $method, 'url' => $url, 'headers' => $headers, 'body' => $body === null ? null : json_decode($body, true)];
        [$status, $payload] = array_shift($answers) ?? [200, []];
        return [$status, is_string($payload) ? $payload : json_encode($payload)];
    };
    return new Client(KEY, 'https://api.example.com/', transport: $transport, sleep: static function (int $ms) use (&$waits): void {
        $waits[] = $ms;
    });
}

$vectors = json_decode((string) file_get_contents(__DIR__ . '/../../contracts/fixtures/identity_hash_vectors.json'), true);
foreach ($vectors['cases'] as $case) {
    check(Identity::userHash($case['secret'], $case['userId'], $case['expiresAt'] ?? null) === $case['userHash'], 'hash vector ' . $case['userId']);
}
$signed = Identity::sign('idk_test_0123456789abcdef', 'user_1001', 3600, 1798758000);
check($signed['userHashExpiresAt'] === 1798761600 && $signed['userHash'] === $vectors['cases'][1]['userHash'], 'signed identity');
check(Identity::eventIdFrom('a') === Identity::eventIdFrom('a') && preg_match('/^evt_[0-9a-f]{40}$/', Identity::eventIdFrom('a')) === 1, 'event id');

foreach ([['pk_test_abc', 'https://api.example.com'], [KEY, 'api.example.com']] as [$k, $e]) {
    try {
        new Client($k, $e);
        check(false, "refuses {$k} {$e}");
    } catch (ConfigError) {
        check(true, 'refused');
    }
}

$calls = [];
$waits = [];
$client = fake([
    [200, ['accepted' => 49, 'duplicates' => 0, 'rejected' => [['index' => 3, 'errors' => ['bad']]]]],
    [200, ['accepted' => 10, 'duplicates' => 2, 'rejected' => [['index' => 1, 'errors' => ['bad']]]]],
], $calls, $waits);
$events = [];
for ($i = 0; $i < 62; $i++) {
    $events[] = ['eventId' => Identity::eventIdFrom("o{$i}"), 'name' => 'order.shipped', 'installId' => 'inst_00000001', 'userId' => 'user_1001', 'at' => new DateTimeImmutable('2026-11-30T11:00:00+01:00'), 'props' => ['carrier' => 'dhl']];
}
$r = $client->track($events);
check(count($calls) === 2 && $calls[0]['url'] === 'https://api.example.com/v1/events', 'two batches');
check($calls[0]['headers']['Authorization'] === 'Bearer ' . KEY, 'secret key header');
check(count($calls[0]['body']['events']) === 50, 'batch of 50');
check($calls[1]['body']['events'][0]['at'] === '2026-11-30T10:00:00.000Z', 'time in UTC');
check($r === ['accepted' => 59, 'duplicates' => 2, 'rejected' => [['index' => 3, 'errors' => ['bad']], ['index' => 51, 'errors' => ['bad']]]], 'totals and offsets');

$calls = [];
$client = fake([[422, ['error' => 'no_valid_events', 'accepted' => 0, 'duplicates' => 0, 'rejected' => [['index' => 0, 'errors' => ['name']]]]]], $calls, $waits);
check($client->track([['eventId' => 'evt_00000001', 'name' => 'Bad', 'installId' => 'inst_00000001']])['rejected'] === [['index' => 0, 'errors' => ['name']]], 'no valid events');
$raw = json_encode(['props' => (object) []]);
check($raw === '{"props":{}}', 'empty props are an object');

$calls = [];
$client = fake([[200, []], [200, []], [204, ''], [201, ['code' => 'c', 'url' => 'u']], [200, []], [200, []]], $calls, $waits);
$client->identify(['installId' => 'inst_00000001', 'userId' => 'user_42', 'email' => 'ada@example.com', 'consent' => ['email' => 'granted']]);
$client->setConsent('user_42', 'whatsapp', 'denied');
$client->erasePerson('user_42');
check($client->portalSession('ada@yourcompany.example')['url'] === 'u', 'portal url');
$client->person('a b');
$client->get('/v1/people', ['q' => 'user_1', 'limit' => 20, 'missing' => null]);
$routes = array_map(static fn ($c) => $c['method'] . ' ' . str_replace('https://api.example.com', '', $c['url']), $calls);
check($routes === ['POST /v1/identify', 'PUT /v1/people/user_42/consent/whatsapp', 'DELETE /v1/people/user_42', 'POST /v1/portal/sessions', 'GET /v1/people/a%20b', 'GET /v1/people?q=user_1&limit=20'], 'routes: ' . implode(', ', $routes));
check($calls[1]['body'] === ['status' => 'denied'], 'consent body');
check($calls[3]['body'] === ['userLabel' => 'ada@yourcompany.example', 'role' => 'viewer', 'sessionMinutes' => 60], 'portal body');

$calls = [];
$waits = [];
$client = fake([[503, ['error' => 'unavailable']], [429, ['error' => 'rate_limited']], [200, ['accepted' => 1, 'duplicates' => 0, 'rejected' => []]]], $calls, $waits);
check($client->track([['eventId' => 'evt_00000001', 'name' => 'a.b', 'installId' => 'inst_00000001']])['accepted'] === 1 && $waits === [250, 500], 'retries with backoff');
$errorCases = [
    ['answers' => [[400, ['error' => 'invalid_identify']]], 'calls' => 1, 'status' => 400, 'code' => 'invalid_identify'],
    ['answers' => [[429, ['error' => 'quota_exceeded']]], 'calls' => 1, 'status' => 429, 'code' => 'quota_exceeded'],
    ['answers' => [[502, '<html>'], [502, '<html>'], [502, '<html>']], 'calls' => 3, 'status' => 502, 'code' => 'invalid_response'],
];
foreach ($errorCases as $case) {
    $answers = $case['answers'];
    $expectCalls = $case['calls'];
    $status = $case['status'];
    $code = $case['code'];
    $calls = [];
    $client = fake($answers, $calls, $waits);
    try {
        $client->person('x');
        check(false, "throws {$code}");
    } catch (ApiError $e) {
        check($e->status === $status && $e->errorCode === $code && count($calls) === $expectCalls, "error {$code}");
    }
}

$port = 18000 + random_int(0, 999);
$server = proc_open([PHP_BINARY, '-S', "127.0.0.1:{$port}", __DIR__ . '/echo_server.php'], [1 => ['file', '/dev/null', 'w'], 2 => ['file', '/dev/null', 'w']], $pipes);
for ($i = 0; $i < 50 && !@fsockopen('127.0.0.1', $port); $i++) {
    usleep(100000);
}
try {
    $client = new Client(KEY, "http://127.0.0.1:{$port}");
    $seen = $client->request('POST', '/v1/identify', ['installId' => 'inst_00000001', 'userId' => 'u'])['seen'];
    check($seen === ['path' => '/v1/identify', 'auth' => 'Bearer ' . KEY, 'body' => ['installId' => 'inst_00000001', 'userId' => 'u']], 'real server: ' . json_encode($seen));
    try {
        $client->erasePerson('nobody');
        check(false, 'real 404');
    } catch (ApiError $e) {
        check($e->status === 404 && $e->errorCode === 'not_found', 'real 404');
    }
} finally {
    proc_terminate($server);
}

$calls = [];
$waits = [];
$client = fake([[200, ['ok' => true, 'issue' => 'i1', 'misleading' => true]]], $calls, $waits);
$r = $client->reportIssue(['kind' => 'sign_in_failed', 'reason' => 'upstream_timeout', 'requestId' => 'req_7f3a91', 'userId' => 'ada', 'httpStatus' => 504, 'at' => new DateTimeImmutable('2026-12-01T09:30:01Z')]);
check($r['misleading'] === true, 'issue result');
check($calls[0]['url'] === 'https://api.example.com/v1/issues', 'issue route');
check($calls[0]['body'] === ['issueId' => Identity::issueIdFrom('request:req_7f3a91:sign_in_failed'), 'kind' => 'sign_in_failed', 'reason' => 'upstream_timeout', 'requestId' => 'req_7f3a91', 'userId' => 'ada', 'httpStatus' => 504, 'at' => '2026-12-01T09:30:01.000Z'], 'issue body');
check(preg_match('/^iss_[0-9a-f]{40}$/', Identity::issueIdFrom('x')) === 1, 'issue id');
try {
    $client->reportIssue(['kind' => 'app_error']);
    check(false, 'issue needs someone');
} catch (ConfigError) {
    check(true, 'issue needs someone');
}

$calls = [];
$waits = [];
$client = fake([[200, ['accepted' => 2, 'duplicates' => 0, 'rejected' => []]]], $calls, $waits);
$event = ['eventId' => 'evt_00000001', 'name' => 'purchase.completed', 'installId' => 'inst_00000001'];
$client->track([$event + ['revenue' => ['amount' => 250000, 'currency' => 'NGN']], $event]);
check($calls[0]['body']['events'][0]['revenue'] === ['amount' => 250000, 'currency' => 'NGN'], 'revenue sent');
check(!isset($calls[0]['body']['events'][1]['revenue']), 'no revenue unless given');
foreach ([[-1, 'NGN'], [12.5, 'NGN'], ['100', 'NGN'], [1_000_000_000_001, 'NGN'], [100, 'naira'], [100, 'ngn'], [100, "NGN\n"], [100, null]] as [$amount, $currency]) {
    try {
        $client->track(array_merge(array_fill(0, 51, $event), [$event + ['revenue' => ['amount' => $amount, 'currency' => $currency]]]));
        check(false, 'refuses revenue ' . var_export([$amount, $currency], true));
    } catch (ConfigError) {
        check(true, 'revenue refused');
    }
}
check(count($calls) === 1, 'nothing sent for bad revenue');

echo "{$tests} checks, {$failures} failed\n";
exit($failures === 0 ? 0 : 1);
