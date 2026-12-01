import hashlib
import hmac
import time
from typing import Optional


def user_hash(secret: str, user_id: str, expires_at: Optional[int] = None) -> str:
    message = user_id if expires_at is None else f"{user_id}\n{expires_at}"
    return hmac.new(secret.encode(), message.encode(), hashlib.sha256).hexdigest()


def sign_identity(secret: str, user_id: str, ttl_seconds: int = 86_400, now: Optional[float] = None) -> dict:
    expires_at = int(time.time() if now is None else now) + ttl_seconds
    return {"userHash": user_hash(secret, user_id, expires_at), "userHashExpiresAt": expires_at}


def event_id_from(source: str) -> str:
    return "evt_" + hashlib.sha256(source.encode()).hexdigest()[:40]


def issue_id_from(source: str) -> str:
    return "iss_" + hashlib.sha256(source.encode()).hexdigest()[:40]
