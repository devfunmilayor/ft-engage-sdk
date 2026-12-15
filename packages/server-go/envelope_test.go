package ftengage

import (
	"context"
	"crypto/ecdh"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
)

func vector(t *testing.T) map[string]any {
	raw, err := os.ReadFile("testdata/envelope_vector.json")
	if err != nil {
		t.Fatal(err)
	}
	var v map[string]any
	if err := json.Unmarshal(raw, &v); err != nil {
		t.Fatal(err)
	}
	return v
}

func b64(t *testing.T, s any) []byte {
	out, err := base64.StdEncoding.DecodeString(s.(string))
	if err != nil {
		t.Fatal(err)
	}
	return out
}

func TestSealsExactlyTheBytesTheServerCodeMakesAndOpensItsReply(t *testing.T) {
	v := vector(t)
	key := envelopeKey{kid: v["kid"].(string), public: b64(t, v["serverPublicKey"])}
	eph, err := ecdh.P256().NewPrivateKey(b64(t, v["ephemeralPrivate"]))
	if err != nil {
		t.Fatal(err)
	}
	call := v["call"].(map[string]any)
	h := map[string]string{}
	for k, val := range call["h"].(map[string]any) {
		h[k] = val.(string)
	}
	sealed, err := sealEnvelope(key, callBody{M: call["m"].(string), P: call["p"].(string), H: h, N: v["nonce"].(string)}, int64(call["t"].(float64)), eph, b64(t, v["iv"]))
	if err != nil {
		t.Fatal(err)
	}
	want := v["request"].(map[string]any)
	if sealed.envelope["ct"] != want["ct"] || sealed.envelope["epk"] != want["epk"] {
		t.Fatalf("sealed bytes differ from the server's: %v", sealed.envelope["ct"])
	}
	reply := v["reply"].(map[string]any)
	got, err := sealed.open(reply["iv"].(string), reply["ct"].(string))
	if err != nil {
		t.Fatal(err)
	}
	var s int
	_ = json.Unmarshal(got["s"], &s)
	if s != 200 {
		t.Fatalf("status %d", s)
	}
}

func fakeServer(t *testing.T, keyStatus int, log *[]string, inner *[]map[string]any) *httptest.Server {
	priv, _ := ecdh.P256().NewPrivateKey(make32(7))
	kid := "testkey000000001"
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		*log = append(*log, r.Method+" "+r.URL.Path)
		switch {
		case r.URL.Path == "/v1/envelope/key":
			if keyStatus != 200 {
				w.WriteHeader(keyStatus)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{"kid": kid, "publicKey": base64.StdEncoding.EncodeToString(priv.PublicKey().Bytes()), "now": 1})
		case r.URL.Path == "/v1/x":
			body, _ := io.ReadAll(r.Body)
			var sealed map[string]string
			_ = json.Unmarshal(body, &sealed)
			peer, _ := ecdh.P256().NewPublicKey(b64(t, sealed["epk"]))
			secret, _ := priv.ECDH(peer)
			a, _ := gcmFor(derive(secret, kid, "req"))
			clear, err := a.Open(nil, b64(t, sealed["iv"]), b64(t, sealed["ct"]), []byte(envelopeLabel+"|req|"+kid+"|"+sealed["epk"]))
			if err != nil {
				t.Errorf("server could not open: %v", err)
				return
			}
			n := binary.BigEndian.Uint32(clear)
			var call map[string]any
			_ = json.Unmarshal(clear[4:4+n], &call)
			*inner = append(*inner, call)
			answer := []byte(`{"s":202,"b":{"accepted":1}}`)
			padded := make([]byte, 256)
			binary.BigEndian.PutUint32(padded, uint32(len(answer)))
			copy(padded[4:], answer)
			ra, _ := gcmFor(derive(secret, kid, "res"))
			iv := make([]byte, 12)
			iv[0] = 1
			ct := ra.Seal(nil, iv, padded, []byte(envelopeLabel+"|res|"+kid+"|"+sealed["epk"]+"|"+call["n"].(string)))
			_ = json.NewEncoder(w).Encode(map[string]string{"iv": base64.StdEncoding.EncodeToString(iv), "ct": base64.StdEncoding.EncodeToString(ct)})
		default:
			*inner = append(*inner, map[string]any{"plain": true, "path": r.URL.Path})
			w.WriteHeader(202)
			_, _ = w.Write([]byte(`{"ok":true}`))
		}
	}))
}

func make32(b byte) []byte {
	out := make([]byte, 32)
	for i := range out {
		out[i] = b
	}
	return out
}

func TestCallsGoSealedThroughOneEndpoint(t *testing.T) {
	var log []string
	var inner []map[string]any
	srv := fakeServer(t, 200, &log, &inner)
	defer srv.Close()
	c, _ := New("sk_test_abc", srv.URL)
	var out map[string]any
	if err := c.Do(context.Background(), http.MethodPost, "/v1/identify?x=1", map[string]string{"userId": "u"}, &out); err != nil {
		t.Fatal(err)
	}
	if out["accepted"] != float64(1) {
		t.Fatalf("answer %v", out)
	}
	if len(log) != 2 || log[0] != "GET /v1/envelope/key" || log[1] != "POST /v1/x" {
		t.Fatalf("calls %v", log)
	}
	if inner[0]["p"] != "/v1/identify?x=1" || inner[0]["h"].(map[string]any)["authorization"] != "Bearer sk_test_abc" {
		t.Fatalf("inner %v", inner[0])
	}
}

func TestWithoutAServerKeyItCarriesOnPlainAndWithoutEncryptionNeverAsks(t *testing.T) {
	var log []string
	var inner []map[string]any
	srv := fakeServer(t, 404, &log, &inner)
	defer srv.Close()
	c, _ := New("sk_test_abc", srv.URL)
	_ = c.Do(context.Background(), http.MethodPost, "/v1/identify", map[string]string{}, nil)
	if inner[0]["plain"] != true {
		t.Fatalf("expected plain: %v", inner)
	}
	log = nil
	plain, _ := New("sk_test_abc", srv.URL, WithoutEncryption())
	_ = plain.Do(context.Background(), http.MethodPost, "/v1/identify", map[string]string{}, nil)
	for _, l := range log {
		if l == "GET /v1/envelope/key" {
			t.Fatal("asked for a key although encryption is off")
		}
	}
}
