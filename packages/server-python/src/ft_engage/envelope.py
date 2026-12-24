"""Sealed calls: every request to the API goes through one endpoint with the path, query, secret key and body inside."""
import base64
import json
import os
import time
from typing import Any, Callable, Dict, Optional, Tuple

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

LABEL = b"ft-engage-envelope-v1"
Transport = Callable[[str, str, Dict[str, str], Optional[bytes], float], Tuple[int, bytes]]


def _bucket(n: int) -> int:
    size = 256
    while size < n:
        size *= 2
    return size


def _pad(data: bytes) -> bytes:
    out = bytearray(_bucket(len(data) + 4))
    out[0:4] = len(data).to_bytes(4, "big")
    out[4 : 4 + len(data)] = data
    return bytes(out)


def _derive(secret: bytes, kid: str, direction: str) -> bytes:
    return HKDF(algorithm=hashes.SHA256(), length=32, salt=LABEL, info=f"{kid}|{direction}".encode()).derive(secret)


def seal_call(key: Tuple[str, bytes], call: Dict[str, Any], now_ms: int, private_key: Optional[bytes] = None, iv: Optional[bytes] = None, nonce: Optional[str] = None):
    kid, public = key
    eph = ec.derive_private_key(int.from_bytes(private_key, "big"), ec.SECP256R1()) if private_key else ec.generate_private_key(ec.SECP256R1())
    epk = base64.b64encode(eph.public_key().public_bytes(Encoding.X962, PublicFormat.UncompressedPoint)).decode()
    secret = eph.exchange(ec.ECDH(), ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), public))
    n = nonce or base64.b64encode(os.urandom(12)).decode()
    body: Dict[str, Any] = {"m": call["m"], "p": call["p"]}
    if call.get("h"):
        body["h"] = call["h"]
    if "b" in call:
        body["b"] = call["b"]
    body["t"] = now_ms
    body["n"] = n
    plain = json.dumps(body, separators=(",", ":"), ensure_ascii=False).encode()
    nonce_bytes = iv or os.urandom(12)
    ct = AESGCM(_derive(secret, kid, "req")).encrypt(nonce_bytes, _pad(plain), f"ft-engage-envelope-v1|req|{kid}|{epk}".encode())
    envelope = {"v": 1, "kid": kid, "epk": epk, "iv": base64.b64encode(nonce_bytes).decode(), "ct": base64.b64encode(ct).decode()}

    def open_reply(reply: Dict[str, str]) -> Dict[str, Any]:
        clear = AESGCM(_derive(secret, kid, "res")).decrypt(base64.b64decode(reply["iv"]), base64.b64decode(reply["ct"]), f"ft-engage-envelope-v1|res|{kid}|{epk}|{n}".encode())
        return json.loads(clear[4 : 4 + int.from_bytes(clear[0:4], "big")])

    return envelope, open_reply


def sealed_transport(endpoint: str, base: Transport, clock: Callable[[], float] = time.time, require_sealed: bool = False) -> Transport:
    """Wraps a transport so calls to the API are sealed. Plain only when the server has no key (404); a key that
    cannot be fetched fails the call, so nothing is sent plain by accident. With require_sealed there is no
    fallback, and any reply that is not sealed is refused, whatever its status."""
    root = endpoint.rstrip("/")
    state: Dict[str, Any] = {"key": None, "off": False, "skew": 0}

    def unavailable() -> None:
        if require_sealed:
            raise OSError("envelope_required")
        state["off"] = True

    def load(timeout: float) -> None:
        status, body = base("GET", f"{root}/v1/envelope/key", {}, None, timeout)
        if status == 404:
            unavailable()
            return
        if status != 200:
            raise OSError("envelope_key_unavailable")
        j = json.loads(body)
        if not isinstance(j.get("kid"), str) or not isinstance(j.get("publicKey"), str):
            unavailable()
            return
        state["key"] = (j["kid"], base64.b64decode(j["publicKey"]))
        state["skew"] = int(j["now"] - clock() * 1000) if isinstance(j.get("now"), (int, float)) else 0

    def run(method: str, url: str, headers: Dict[str, str], body: Optional[bytes], timeout: float, retried: bool = False) -> Tuple[int, bytes]:
        if state["off"]:
            return base(method, url, headers, body, timeout)
        if state["key"] is None or retried:
            load(timeout)
            if state["off"]:
                return base(method, url, headers, body, timeout)
        sent = {k.lower(): v for k, v in headers.items() if k.lower() != "content-type"}
        call: Dict[str, Any] = {"m": method, "p": url[len(root) :], "h": sent}
        if body:
            call["b"] = json.loads(body)
        envelope, open_reply = seal_call(state["key"], call, int(clock() * 1000) + state["skew"])
        status, raw = base("POST", f"{root}/v1/x", {"content-type": "application/json"}, json.dumps(envelope).encode(), timeout)
        try:
            wire = json.loads(raw or b"{}")
        except ValueError:
            if not require_sealed:
                raise
            wire = {}
        if require_sealed and not isinstance(wire, dict):
            wire = {}
        if status != 200 or "ct" not in wire or (require_sealed and "iv" not in wire):
            if not retried and wire.get("error") in ("stale_request", "invalid_envelope"):
                return run(method, url, headers, body, timeout, True)
            if require_sealed:
                raise OSError("unsealed_reply")
            return status, raw
        inner = open_reply(wire)
        text = inner["x"].encode() if "x" in inner else json.dumps(inner.get("b", {})).encode()
        return int(inner["s"]), text

    def transport(method: str, url: str, headers: Dict[str, str], body: Optional[bytes], timeout: float) -> Tuple[int, bytes]:
        return run(method, url, headers, body, timeout) if url.startswith(root + "/") else base(method, url, headers, body, timeout)

    return transport
