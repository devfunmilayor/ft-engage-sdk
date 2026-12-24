import json
import pathlib
import threading
import unittest
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer

from ft_engage import EngageApiError, EngageConfigError, FtEngage, event_id_from, issue_id_from, sign_identity, user_hash

KEY = "sk_test_abcdefghijklmnopqrstuvwxyz012345"
VECTORS = pathlib.Path(__file__).resolve().parents[2] / "contracts" / "fixtures" / "identity_hash_vectors.json"


def fake(answers):
    calls, waits = [], []

    def transport(method, url, headers, body, timeout):
        calls.append({"method": method, "url": url, "headers": headers, "body": json.loads(body) if body else None})
        status, payload = answers.pop(0) if answers else (200, {})
        return status, payload.encode() if isinstance(payload, str) else json.dumps(payload).encode()

    client = FtEngage(KEY, "https://api.example.com/", transport=transport, sleep=waits.append)
    return client, calls, waits


class IdentityTest(unittest.TestCase):
    def test_hash_matches_the_shared_vectors(self):
        for case in json.loads(VECTORS.read_text())["cases"]:
            self.assertEqual(user_hash(case["secret"], case["userId"], case.get("expiresAt")), case["userHash"])
        signed = sign_identity("idk_test_0123456789abcdef", "user_1001", 3600, now=datetime(2026, 12, 31, 23, tzinfo=timezone.utc).timestamp())
        self.assertEqual(signed["userHashExpiresAt"], 1798761600)

    def test_event_ids_are_stable(self):
        self.assertEqual(event_id_from("order:991:shipped"), event_id_from("order:991:shipped"))
        self.assertRegex(event_id_from("x"), r"^evt_[0-9a-f]{40}$")


class ClientTest(unittest.TestCase):
    def test_public_keys_and_bad_endpoints_are_refused(self):
        with self.assertRaises(EngageConfigError):
            FtEngage("pk_test_abc", "https://api.example.com")
        with self.assertRaises(EngageConfigError):
            FtEngage(KEY, "api.example.com")

    def test_events_go_in_batches_of_50_and_rejections_keep_their_place(self):
        client, calls, _ = fake([
            (200, {"accepted": 49, "duplicates": 0, "rejected": [{"index": 3, "errors": ["bad"]}]}),
            (200, {"accepted": 10, "duplicates": 2, "rejected": [{"index": 1, "errors": ["bad"]}]}),
        ])
        events = [{"eventId": event_id_from(f"o{i}"), "name": "order.shipped", "installId": "inst_00000001", "userId": "user_1001", "at": datetime(2026, 11, 30, 10, tzinfo=timezone.utc), "props": {"carrier": "dhl"}} for i in range(62)]
        result = client.track(events)
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0]["url"], "https://api.example.com/v1/events")
        self.assertEqual(calls[0]["headers"]["Authorization"], f"Bearer {KEY}")
        self.assertEqual(len(calls[0]["body"]["events"]), 50)
        self.assertEqual(calls[1]["body"]["events"][0]["at"], "2026-11-30T10:00:00.000Z")
        self.assertEqual(result, {"accepted": 59, "duplicates": 2, "rejected": [{"index": 3, "errors": ["bad"]}, {"index": 51, "errors": ["bad"]}]})

    def test_a_batch_with_no_valid_events_reports_rejections(self):
        client, _, _ = fake([(422, {"error": "no_valid_events", "accepted": 0, "duplicates": 0, "rejected": [{"index": 0, "errors": ["name"]}]})])
        self.assertEqual(client.track([{"eventId": "evt_00000001", "name": "Bad", "installId": "inst_00000001"}])["rejected"], [{"index": 0, "errors": ["name"]}])

    def test_revenue_is_sent_beside_the_props_and_checked_before_anything_is_sent(self):
        client, calls, _ = fake([(200, {"accepted": 2, "duplicates": 0, "rejected": []})])
        event = {"eventId": "evt_00000001", "name": "purchase.completed", "installId": "inst_00000001"}
        client.track([{**event, "revenue": {"amount": 250000, "currency": "NGN"}}, {**event, "eventId": "evt_00000002"}])
        sent = calls[0]["body"]["events"]
        self.assertEqual(sent[0]["revenue"], {"amount": 250000, "currency": "NGN"})
        self.assertEqual(sent[0]["props"], {})
        self.assertNotIn("revenue", sent[1])
        bad = [(-1, "NGN"), (12.5, "NGN"), (True, "NGN"), (10**12 + 1, "NGN"), (100, "naira"), (100, "ngn"), (100, "NGN\n"), (100, None)]
        for amount, currency in bad:
            with self.assertRaises(EngageConfigError):
                client.track([event] * 51 + [{**event, "revenue": {"amount": amount, "currency": currency}}])
        self.assertEqual(len(calls), 1)

    def test_routes(self):
        client, calls, _ = fake([(200, {}), (200, {}), (204, ""), (201, {"code": "c", "url": "u"}), (200, {}), (200, {})])
        client.identify("inst_00000001", "user_42", email="ada@example.com", consent={"email": "granted"})
        client.set_consent("user_42", "whatsapp", "denied")
        client.erase_person("user_42")
        self.assertEqual(client.portal_session("ada@yourcompany.example")["url"], "u")
        client.person("a b")
        client.get("/v1/people", {"q": "user_1", "limit": 20, "missing": None})
        self.assertEqual([f"{c['method']} {c['url'].replace('https://api.example.com', '')}" for c in calls], [
            "POST /v1/identify",
            "PUT /v1/people/user_42/consent/whatsapp",
            "DELETE /v1/people/user_42",
            "POST /v1/portal/sessions",
            "GET /v1/people/a%20b",
            "GET /v1/people?q=user_1&limit=20",
        ])
        self.assertEqual(calls[0]["body"], {"installId": "inst_00000001", "userId": "user_42", "email": "ada@example.com", "consent": {"email": "granted"}})
        self.assertEqual(calls[3]["body"], {"userLabel": "ada@yourcompany.example", "role": "viewer", "sessionMinutes": 60})

    def test_report_issue_sends_the_real_reason_with_a_stable_id(self):
        client, calls, _ = fake([(200, {"ok": True, "issue": "i1", "misleading": True})])
        result = client.report_issue("sign_in_failed", reason="upstream_timeout", request_id="req_7f3a91", user_id="ada", http_status=504, at=datetime(2026, 12, 1, 9, 30, 1, tzinfo=timezone.utc))
        self.assertTrue(result["misleading"])
        self.assertEqual(calls[0]["url"], "https://api.example.com/v1/issues")
        self.assertEqual(calls[0]["body"], {
            "issueId": issue_id_from("request:req_7f3a91:sign_in_failed"),
            "kind": "sign_in_failed",
            "reason": "upstream_timeout",
            "requestId": "req_7f3a91",
            "userId": "ada",
            "httpStatus": 504,
            "at": calls[0]["body"]["at"],
        })
        self.assertTrue(calls[0]["body"]["at"].startswith("2026-12-01T09:30:01"))
        with self.assertRaises(EngageConfigError):
            client.report_issue("app_error")

    def test_retries(self):
        client, _, waits = fake([(503, {"error": "unavailable"}), (429, {"error": "rate_limited"}), (200, {"accepted": 1, "duplicates": 0, "rejected": []})])
        self.assertEqual(client.track([{"eventId": "evt_00000001", "name": "a.b", "installId": "inst_00000001"}])["accepted"], 1)
        self.assertEqual(waits, [0.25, 0.5])
        client, calls, _ = fake([(400, {"error": "invalid_identify"})])
        with self.assertRaises(EngageApiError) as caught:
            client.identify("inst_00000001", "")
        self.assertEqual((caught.exception.status, caught.exception.code, len(calls)), (400, "invalid_identify", 1))
        client, _, _ = fake([(429, {"error": "quota_exceeded"})])
        with self.assertRaises(EngageApiError):
            client.erase_person("x")
        client, calls, _ = fake([(502, "<html>"), (502, "<html>"), (502, "<html>")])
        with self.assertRaises(EngageApiError) as caught:
            client.person("x")
        self.assertEqual((caught.exception.code, len(calls)), ("invalid_response", 3))


class RealServerTest(unittest.TestCase):
    def test_against_a_real_http_server(self):
        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                body = self.rfile.read(int(self.headers["Content-Length"]))
                out = json.dumps({"seen": {"path": self.path, "auth": self.headers["Authorization"], "body": json.loads(body)}}).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(out)

            def do_GET(self):
                self.send_response(404)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(b'{"error":"not_found"}')

            def do_DELETE(self):
                self.send_response(404)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(b'{"error":"not_found"}')

            def log_message(self, *args):
                pass

        server = HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            client = FtEngage(KEY, f"http://127.0.0.1:{server.server_port}")
            seen = client.request("POST", "/v1/identify", {"installId": "inst_00000001", "userId": "u"})["seen"]
            self.assertEqual(seen, {"path": "/v1/identify", "auth": f"Bearer {KEY}", "body": {"installId": "inst_00000001", "userId": "u"}})
            with self.assertRaises(EngageApiError) as caught:
                client.erase_person("nobody")
            self.assertEqual(caught.exception.status, 404)
        finally:
            server.shutdown()


if __name__ == "__main__":
    unittest.main()
