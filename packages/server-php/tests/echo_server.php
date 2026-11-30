<?php

header('Content-Type: application/json');
if ($_SERVER['REQUEST_METHOD'] === 'DELETE') {
    http_response_code(404);
    echo '{"error":"not_found"}';
    return;
}
echo json_encode(['seen' => [
    'path' => $_SERVER['REQUEST_URI'],
    'auth' => $_SERVER['HTTP_AUTHORIZATION'] ?? (getallheaders()['Authorization'] ?? null),
    'body' => json_decode((string) file_get_contents('php://input'), true),
]]);
