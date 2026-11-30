class EngageConfigError(ValueError):
    pass


class EngageApiError(Exception):
    def __init__(self, status: int, code: str, body: object):
        super().__init__(f"FT.Engage answered {status} {code}")
        self.status = status
        self.code = code
        self.body = body
