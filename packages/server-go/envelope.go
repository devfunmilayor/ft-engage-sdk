package ftengage

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"sync"
	"time"
)

const envelopeLabel = "ft-engage-envelope-v1"

type envelopeKey struct {
	kid    string
	public []byte
	skew   int64
}

type sealedCall struct {
	envelope map[string]any
	open     func(iv, ct string) (map[string]json.RawMessage, error)
}

func derive(secret []byte, kid, direction string) []byte {
	extract := hmac.New(sha256.New, []byte(envelopeLabel))
	extract.Write(secret)
	expand := hmac.New(sha256.New, extract.Sum(nil))
	expand.Write([]byte(kid + "|" + direction))
	expand.Write([]byte{1})
	return expand.Sum(nil)
}

func bucket(n int) int {
	size := 256
	for size < n {
		size *= 2
	}
	return size
}

func gcmFor(key []byte) (cipher.AEAD, error) {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}

type callBody struct {
	M string            `json:"m"`
	P string            `json:"p"`
	H map[string]string `json:"h,omitempty"`
	B json.RawMessage   `json:"b,omitempty"`
	T int64             `json:"t"`
	N string            `json:"n"`
}

func sealEnvelope(key envelopeKey, call callBody, nowMs int64, ephemeral *ecdh.PrivateKey, iv []byte) (*sealedCall, error) {
	curve := ecdh.P256()
	if ephemeral == nil {
		var err error
		if ephemeral, err = curve.GenerateKey(rand.Reader); err != nil {
			return nil, err
		}
	}
	server, err := curve.NewPublicKey(key.public)
	if err != nil {
		return nil, err
	}
	secret, err := ephemeral.ECDH(server)
	if err != nil {
		return nil, err
	}
	epk := base64.StdEncoding.EncodeToString(ephemeral.PublicKey().Bytes())
	if call.N == "" {
		n := make([]byte, 12)
		_, _ = rand.Read(n)
		call.N = base64.StdEncoding.EncodeToString(n)
	}
	call.T = nowMs
	plain, err := json.Marshal(call)
	if err != nil {
		return nil, err
	}
	padded := make([]byte, bucket(len(plain)+4))
	binary.BigEndian.PutUint32(padded, uint32(len(plain)))
	copy(padded[4:], plain)
	if iv == nil {
		iv = make([]byte, 12)
		_, _ = rand.Read(iv)
	}
	aead, err := gcmFor(derive(secret, key.kid, "req"))
	if err != nil {
		return nil, err
	}
	ct := aead.Seal(nil, iv, padded, []byte(envelopeLabel+"|req|"+key.kid+"|"+epk))
	nonce := call.N
	return &sealedCall{
		envelope: map[string]any{"v": 1, "kid": key.kid, "epk": epk, "iv": base64.StdEncoding.EncodeToString(iv), "ct": base64.StdEncoding.EncodeToString(ct)},
		open: func(riv, rct string) (map[string]json.RawMessage, error) {
			ivb, err1 := base64.StdEncoding.DecodeString(riv)
			raw, err2 := base64.StdEncoding.DecodeString(rct)
			if err1 != nil || err2 != nil {
				return nil, errors.New("bad reply")
			}
			a, err := gcmFor(derive(secret, key.kid, "res"))
			if err != nil {
				return nil, err
			}
			clear, err := a.Open(nil, ivb, raw, []byte(envelopeLabel+"|res|"+key.kid+"|"+epk+"|"+nonce))
			if err != nil {
				return nil, err
			}
			n := binary.BigEndian.Uint32(clear)
			var out map[string]json.RawMessage
			return out, json.Unmarshal(clear[4:4+n], &out)
		},
	}, nil
}

// sealingTransport sends every call to the API sealed through one endpoint. It falls back to plain calls only when
// the server has no key (404); a key that cannot be fetched fails the call, so nothing is sent plain by accident.
// When required, there is no fallback and any reply that is not sealed is refused, whatever its status.
type sealingTransport struct {
	base http.RoundTripper
	host string
	root string
	now  func() time.Time
	mu   sync.Mutex
	key  *envelopeKey
	off  bool

	required bool
}

func newSealingTransport(base http.RoundTripper, endpoint string) *sealingTransport {
	if base == nil {
		base = http.DefaultTransport
	}
	host := strings.TrimPrefix(strings.TrimPrefix(endpoint, "https://"), "http://")
	return &sealingTransport{base: base, host: strings.SplitN(host, "/", 2)[0], root: endpoint, now: time.Now}
}

// unavailable handles a server with no usable key. The caller holds the lock.
func (t *sealingTransport) unavailable() error {
	if t.required {
		return ErrEnvelopeRequired
	}
	t.off = true
	return nil
}

func (t *sealingTransport) load(req *http.Request, fresh bool) (*envelopeKey, error) {
	t.mu.Lock()
	defer t.mu.Unlock()
	if t.off {
		return nil, nil
	}
	if t.key != nil && !fresh {
		return t.key, nil
	}
	get, _ := http.NewRequestWithContext(req.Context(), http.MethodGet, t.root+"/v1/envelope/key", nil)
	res, err := t.base.RoundTrip(get)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	body, _ := io.ReadAll(res.Body)
	if res.StatusCode == http.StatusNotFound {
		return nil, t.unavailable()
	}
	if res.StatusCode != http.StatusOK {
		return nil, errors.New("envelope_key_unavailable")
	}
	var j struct {
		Kid       string `json:"kid"`
		PublicKey string `json:"publicKey"`
		Now       int64  `json:"now"`
	}
	if json.Unmarshal(body, &j) != nil || j.Kid == "" || j.PublicKey == "" {
		return nil, t.unavailable()
	}
	pub, err := base64.StdEncoding.DecodeString(j.PublicKey)
	if err != nil {
		return nil, err
	}
	t.key = &envelopeKey{kid: j.Kid, public: pub, skew: j.Now - t.now().UnixMilli()}
	return t.key, nil
}

func (t *sealingTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	if t.required && req.URL.Host != t.host {
		return nil, ErrUnsealedReply
	}
	if req.URL.Host != t.host || req.URL.Path == "/v1/envelope/key" {
		return t.base.RoundTrip(req)
	}
	return t.sealed(req, false)
}

func (t *sealingTransport) sealed(req *http.Request, retried bool) (*http.Response, error) {
	key, err := t.load(req, retried)
	if err != nil {
		return nil, err
	}
	if key == nil {
		return t.base.RoundTrip(req)
	}
	var body []byte
	if req.GetBody != nil {
		rc, _ := req.GetBody()
		body, _ = io.ReadAll(rc)
	} else if req.Body != nil {
		body, _ = io.ReadAll(req.Body)
	}
	headers := map[string]string{}
	for name, values := range req.Header {
		if l := strings.ToLower(name); l != "content-type" && l != "content-length" && l != "user-agent" && len(values) > 0 {
			headers[l] = values[0]
		}
	}
	call := callBody{M: req.Method, P: req.URL.RequestURI(), H: headers}
	if len(bytes.TrimSpace(body)) > 0 {
		call.B = json.RawMessage(body)
	}
	sealed, err := sealEnvelope(*key, call, t.now().UnixMilli()+key.skew, nil, nil)
	if err != nil {
		return nil, err
	}
	payload, _ := json.Marshal(sealed.envelope)
	post, _ := http.NewRequestWithContext(req.Context(), http.MethodPost, t.root+"/v1/x", bytes.NewReader(payload))
	post.Header.Set("content-type", "application/json")
	res, err := t.base.RoundTrip(post)
	if err != nil {
		return nil, err
	}
	raw, _ := io.ReadAll(res.Body)
	res.Body.Close()
	var wire struct{ Error, Iv, Ct string }
	_ = json.Unmarshal(raw, &struct {
		Error *string `json:"error"`
		Iv    *string `json:"iv"`
		Ct    *string `json:"ct"`
	}{&wire.Error, &wire.Iv, &wire.Ct})
	if res.StatusCode != http.StatusOK || wire.Ct == "" || (t.required && wire.Iv == "") {
		if !retried && (wire.Error == "stale_request" || wire.Error == "invalid_envelope") {
			return t.sealed(req, true)
		}
		if t.required {
			return nil, ErrUnsealedReply
		}
		res.Body = io.NopCloser(bytes.NewReader(raw))
		return res, nil
	}
	inner, err := sealed.open(wire.Iv, wire.Ct)
	if err != nil {
		return nil, err
	}
	var status int
	_ = json.Unmarshal(inner["s"], &status)
	out := inner["b"]
	if x, ok := inner["x"]; ok {
		var s string
		_ = json.Unmarshal(x, &s)
		out = json.RawMessage(s)
	}
	if out == nil {
		out = json.RawMessage("{}")
	}
	return &http.Response{StatusCode: status, Status: http.StatusText(status), Header: http.Header{"Content-Type": []string{"application/json"}}, Body: io.NopCloser(bytes.NewReader(out)), ContentLength: int64(len(out)), Request: req, Proto: "HTTP/1.1", ProtoMajor: 1, ProtoMinor: 1}, nil
}
