<?php

declare(strict_types=1);

require __DIR__ . '/../src/Envelope.php';

use FtEngage\Envelope;

$v = json_decode((string) file_get_contents(__DIR__ . '/fixtures/envelope_vector.json'), true);
$key = [$v['kid'], base64_decode($v['serverPublicKey'])];
$call = ['m' => $v['call']['m'], 'p' => $v['call']['p'], 'h' => $v['call']['h']];
[$envelope, $open] = Envelope::seal($key, $call, $v['call']['t'], base64_decode($v['ephemeralPrivate']), base64_decode($v['ephemeralPublic']), base64_decode($v['iv']), $v['nonce']);
$ok = $envelope === $v['request'];
echo $ok ? "ok seals the server's exact bytes\n" : "FAIL envelope differs\n" . json_encode($envelope) . "\n" . json_encode($v['request']) . "\n";
$answer = $open($v['reply']);
$ok2 = $answer === $v['answer'];
echo $ok2 ? "ok opens its reply\n" : "FAIL reply " . json_encode($answer) . "\n";
[$a] = Envelope::seal($key, ['m' => 'GET', 'p' => '/v1/me'], 1);
[$b] = Envelope::seal($key, ['m' => 'GET', 'p' => '/v1/me'], 1);
$ok3 = $a['epk'] !== $b['epk'] && strlen(base64_decode($a['ct'])) === 256 + 16;
echo $ok3 ? "ok fresh keys and padded size\n" : "FAIL fresh/padded\n";
exit($ok && $ok2 && $ok3 ? 0 : 1);
