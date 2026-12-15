import base64
import json
import pathlib
import unittest

from ft_engage.envelope import seal_call

V = json.loads((pathlib.Path(__file__).parent / "fixtures" / "envelope_vector.json").read_text())


class EnvelopeTest(unittest.TestCase):
    def test_seals_exactly_the_bytes_the_server_code_makes_and_opens_its_reply(self):
        key = (V["kid"], base64.b64decode(V["serverPublicKey"]))
        call = {"m": V["call"]["m"], "p": V["call"]["p"], "h": V["call"]["h"]}
        envelope, open_reply = seal_call(key, call, V["call"]["t"], base64.b64decode(V["ephemeralPrivate"]), base64.b64decode(V["iv"]), V["nonce"])
        self.assertEqual(envelope, V["request"])
        self.assertEqual(open_reply(V["reply"]), V["answer"])


if __name__ == "__main__":
    unittest.main()
