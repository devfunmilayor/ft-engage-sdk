import json
import re
import time
from .envelope import sealed_transport
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from typing import Any, Callable, Dict, Iterable, Optional, Tuple

from .errors import EngageApiError, EngageConfigError
from .identity import issue_id_from

SDK_VERSION = "0.31.0"
BATCH = 50

Transport = Callable[[str, str, Dict[str, str], Optional[bytes], float], Tuple[int, bytes]]


def _urllib_transport(method: str, url: str, headers: Dict[str, str], body: Optional[bytes], timeout: float) -> Tuple[int, bytes]:
    request = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def _iso(at: Any) -> str:
    if at is None:
        at = datetime.now(timezone.utc)
    if isinstance(at, datetime):
        if at.tzinfo is None:
            at = at.replace(tzinfo=timezone.utc)
        return at.astimezone(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
    return str(at)


def _revenue(value: Any) -> Dict[str, Any]:
    amount = value.get("amount") if isinstance(value, dict) else None
    currency = value.get("currency") if isinstance(value, dict) else None
    if type(amount) is not int or not 0 <= amount <= 10**12:
        raise EngageConfigError("revenue amount must be a whole number of the currency's smallest unit, from 0 to 1,000,000,000,000")
    if not isinstance(currency, str) or not re.fullmatch(r"[A-Z]{3}", currency):
        raise EngageConfigError("revenue currency must be a three letter ISO code in capitals, such as NGN")
    return {"amount": amount, "currency": currency}


class FtEngage:
    def __init__(
        self,
        secret_key: str,
        endpoint: str,
        timeout: float = 10.0,
        retries: int = 2,
        transport: Optional[Transport] = None,
        sleep: Callable[[float], None] = time.sleep,
        require_sealed: bool = False,
    ):
        if not re.match(r"^sk_(test|live)_", secret_key or ""):
            raise EngageConfigError("FT.Engage server libraries need a secret key (sk_test_ or sk_live_). Public keys belong in apps.")
        if not re.match(r"^https?://", endpoint or ""):
            raise EngageConfigError("endpoint must be an http or https URL")
        self._key = secret_key
        self._endpoint = endpoint.rstrip("/")
        self._timeout = timeout
        self._retries = retries
        # require_sealed seals through a custom transport too, and refuses every reply that is not sealed.
        if require_sealed or transport is None:
            transport = sealed_transport(self._endpoint, transport or _urllib_transport, require_sealed=require_sealed)
        self._transport = transport
        self._sleep = sleep

    def track(self, events: Iterable[Dict[str, Any]]) -> Dict[str, Any]:
        items = list(events)
        # Checked before the first batch goes, so a bad amount never leaves a list half sent.
        revenues = [None if e.get("revenue") is None else _revenue(e["revenue"]) for e in items]
        total: Dict[str, Any] = {"accepted": 0, "duplicates": 0, "rejected": []}
        for start in range(0, len(items), BATCH):
            batch = []
            for i, e in enumerate(items[start : start + BATCH], start):
                event = {"eventId": e["eventId"], "name": e["name"], "installId": e["installId"], "at": _iso(e.get("at")), "props": e.get("props") or {}}
                if e.get("userId"):
                    event["userId"] = e["userId"]
                if e.get("screen"):
                    event["screen"] = e["screen"]
                if revenues[i] is not None:
                    event["revenue"] = revenues[i]
                batch.append(event)
            try:
                body = self.request("POST", "/v1/events", {"events": batch})
            except EngageApiError as error:
                if error.code != "no_valid_events":
                    raise
                body = error.body
            total["accepted"] += body.get("accepted", 0)
            total["duplicates"] += body.get("duplicates", 0)
            for r in body.get("rejected", []):
                total["rejected"].append({**r, "index": r["index"] + start})
        return total

    def identify(self, install_id: str, user_id: str, email: Optional[str] = None, phone: Optional[str] = None, traits: Optional[Dict[str, Any]] = None, consent: Optional[Dict[str, str]] = None) -> Dict[str, Any]:
        body: Dict[str, Any] = {"installId": install_id, "userId": user_id}
        for name, value in (("email", email), ("phone", phone), ("traits", traits), ("consent", consent)):
            if value is not None:
                body[name] = value
        return self.request("POST", "/v1/identify", body)

    def report_issue(
        self,
        kind: str,
        reason: Optional[str] = None,
        request_id: Optional[str] = None,
        user_id: Optional[str] = None,
        install_id: Optional[str] = None,
        http_status: Optional[int] = None,
        message: Optional[str] = None,
        issue_id: Optional[str] = None,
        at: Any = None,
    ) -> Dict[str, Any]:
        """Reports why a request really failed. Send the same request id the app reports and FT.Engage joins
        the two; when your reason disagrees with what the app told the person, the issue is marked misleading."""
        if not (user_id or install_id or request_id):
            raise EngageConfigError("An issue needs a user_id, an install_id or a request_id.")
        if issue_id is None:
            issue_id = issue_id_from(f"request:{request_id}:{kind}" if request_id else f"{time.time()}:{id(self)}")
        body: Dict[str, Any] = {"issueId": issue_id, "kind": kind}
        for name, value in (("reason", reason), ("requestId", request_id), ("userId", user_id), ("installId", install_id), ("httpStatus", http_status), ("message", message)):
            if value is not None:
                body[name] = value
        body["at"] = _iso(at if at is not None else datetime.now(timezone.utc))
        return self.request("POST", "/v1/issues", body)

    def set_consent(self, user_id: str, channel: str, status: str) -> None:
        self.request("PUT", f"/v1/people/{urllib.parse.quote(user_id, safe='')}/consent/{channel}", {"status": status})

    def erase_person(self, user_id: str) -> None:
        self.request("DELETE", f"/v1/people/{urllib.parse.quote(user_id, safe='')}")

    def portal_session(self, user_label: str, role: str = "viewer", session_minutes: int = 60) -> Dict[str, Any]:
        return self.request("POST", "/v1/portal/sessions", {"userLabel": user_label, "role": role, "sessionMinutes": session_minutes})

    def person(self, user_id: str) -> Dict[str, Any]:
        return self.get(f"/v1/people/{urllib.parse.quote(user_id, safe='')}")

    def get(self, path: str, query: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
        pairs = [(k, str(v)) for k, v in (query or {}).items() if v is not None]
        return self.request("GET", path + ("?" + urllib.parse.urlencode(pairs) if pairs else ""))

    def request(self, method: str, path: str, body: Any = None) -> Any:
        headers = {
            "Authorization": f"Bearer {self._key}",
            "Content-Type": "application/json",
            "User-Agent": f"ft-engage-python/{SDK_VERSION}",
        }
        data = None if body is None else json.dumps(body).encode()
        attempt = 0
        while True:
            try:
                status, raw = self._transport(method, self._endpoint + path, headers, data, self._timeout)
            except (urllib.error.URLError, OSError):
                if attempt >= self._retries:
                    raise
                self._sleep(0.25 * 2**attempt)
                attempt += 1
                continue
            try:
                parsed = json.loads(raw) if raw else {}
            except ValueError:
                parsed = {"error": "invalid_response"}
            if 200 <= status < 300:
                return parsed
            code = parsed.get("error", "http_error") if isinstance(parsed, dict) else "http_error"
            retryable = status >= 500 or (status == 429 and code != "quota_exceeded")
            if not retryable or attempt >= self._retries:
                raise EngageApiError(status, code, parsed)
            self._sleep(0.25 * 2**attempt)
            attempt += 1
