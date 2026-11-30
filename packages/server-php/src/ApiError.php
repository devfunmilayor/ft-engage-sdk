<?php

declare(strict_types=1);

namespace FtEngage;

final class ApiError extends \RuntimeException
{
    /** @param array<string, mixed> $body */
    public function __construct(public readonly int $status, public readonly string $errorCode, public readonly array $body)
    {
        parent::__construct("FT.Engage answered {$status} {$errorCode}");
    }
}
