export class EngageConfigError extends Error {
  override name = 'EngageConfigError';
}

export class EngageApiError extends Error {
  override name = 'EngageApiError';
  readonly status: number;
  readonly code: string;
  readonly body: unknown;

  constructor(status: number, code: string, body: unknown) {
    super(`FT.Engage answered ${status} ${code}`);
    this.status = status;
    this.code = code;
    this.body = body;
  }
}
