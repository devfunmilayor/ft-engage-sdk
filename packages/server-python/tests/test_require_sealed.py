import base64
import json
import unittest

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

from ft_engage import FtEngage

SERVER = ec.generate_private_key(ec.SECP256R1())
PUBLIC = base64.b64encode(SERVER.public_key().public_bytes(Encoding.X962, PublicFormat.UncompressedPoint)).decode()


def answer(body, reply):
    """Opens a sealed call as the server does and seals the answer to it."""
    e = json.loads(body)
    secret = SERVER.exchange(ec.ECDH(), ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), base64.b64decode(e["epk"])))

    def key(direction):
        return HKDF(algorithm=hashes.SHA256(), length=32, salt=b"ft-engage-envelope-v1", info=f"k1|{direction}".encode()).derive(secret)

    clear = AESGCM(key("req")).decrypt(base64.b64decode(e["iv"]), base64.b64decode(e["ct"]), f"ft-engage-envelope-v1|req|k1|{e['epk']}".encode())
    call = json.loads(clear[4 : 4 + int.from_bytes(clear[:4], "big")])
    out = json.dumps(reply).encode()
    iv = bytes(12)
    ct = AESGCM(key("res")).encrypt(iv, len(out).to_bytes(4, "big") + out, f"ft-engage-envelope-v1|res|k1|{e['epk']}|{call['n']}".encode())
    return json.dumps({"iv": base64.b64encode(iv).decode(), "ct": base64.b64encode(ct).decode()}).encode()


def make(replies, key_status=200, **options):
    calls = []

    def transport(method, url, headers, body, timeout):
        calls.append(f"{method} {url.replace('https://api.example.com', '')}")
        if url.endswith("/v1/envelope/key"):
            return key_status, json.dumps({"kid": "k1", "publicKey": PUBLIC}).encode()
        reply = replies.pop(0) if len(replies) > 1 else replies[0]
        if reply == "sealed":
            return 200, answer(body, {"s": 200, "b": {"ok": True}})
        return reply[0], reply[1]

    client = FtEngage("sk_test_abc", "https://api.example.com", transport=transport, sleep=lambda s: None, **options)
    return client, calls


UNSEALED = [(200, b'{"ok":true}'), (200, b"<html>"), (200, b""), (200, b"null"), (200, b'{"ct":"AAAA"}'), (400, b'{"error":"invalid_identify"}'), (404, b'{"error":"not_found"}'), (429, b'{"error":"rate_limited"}'), (502, b"<html>")]


class RequireSealedTest(unittest.TestCase):
    def test_every_unsealed_reply_is_refused_whatever_its_status(self):
        for reply in UNSEALED:
            client, calls = make([reply], require_sealed=True)
            with self.assertRaisesRegex(OSError, "unsealed_reply", msg=str(reply)):
                client.request("POST", "/v1/identify", {})
            self.assertEqual(calls.count("POST /v1/x"), 3)

    def test_a_custom_transport_is_sealed_and_a_sealed_reply_is_accepted(self):
        client, calls = make(["sealed"], require_sealed=True)
        self.assertEqual(client.request("POST", "/v1/identify", {}), {"ok": True})
        self.assertEqual(calls, ["GET /v1/envelope/key", "POST /v1/x"])

    def test_a_server_without_a_key_fails_the_call_and_nothing_goes_plain(self):
        client, calls = make(["sealed"], key_status=404, require_sealed=True)
        with self.assertRaisesRegex(OSError, "envelope_required"):
            client.request("POST", "/v1/identify", {})
        self.assertEqual(set(calls), {"GET /v1/envelope/key"})

    def test_a_stale_key_is_fetched_again_once_and_the_retry_must_be_sealed(self):
        client, calls = make([(400, b'{"error":"stale_request"}'), "sealed"], require_sealed=True)
        self.assertEqual(client.request("POST", "/v1/identify", {}), {"ok": True})
        self.assertEqual(len(calls), 4)

    def test_off_by_default_a_custom_transport_stays_plain(self):
        client, calls = make([(200, b'{"ok":true}')])
        self.assertEqual(client.request("POST", "/v1/identify", {}), {"ok": True})
        self.assertEqual(calls, ["POST /v1/identify"])


if __name__ == "__main__":
    unittest.main()
