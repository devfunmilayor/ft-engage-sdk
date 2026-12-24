package ftengage

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func noSleep(time.Duration) {}

func TestRequireSealedRefusesEveryUnsealedReply(t *testing.T) {
	replies := []struct {
		status int
		body   string
	}{
		{200, `{"ok":true}`}, {200, "<html>sign in</html>"}, {400, `{"error":"invalid_identify"}`}, {404, `{"error":"not_found"}`},
		{429, `{"error":"rate_limited"}`}, {502, "<html>bad gateway</html>"}, {200, `{"ct":"AAAA"}`}, {302, ""},
	}
	for _, reply := range replies {
		var log []string
		var inner []map[string]any
		keys := fakeServer(t, 200, &log, &inner)
		posts := 0
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path == "/v1/envelope/key" {
				res, err := http.Get(keys.URL + r.URL.Path)
				if err != nil {
					t.Error(err)
					return
				}
				defer res.Body.Close()
				_, _ = io.Copy(w, res.Body)
				return
			}
			posts++
			w.WriteHeader(reply.status)
			_, _ = w.Write([]byte(reply.body))
		}))
		c, _ := New("sk_test_abc", srv.URL, WithRequireSealed(), WithSleep(noSleep))
		err := c.Do(context.Background(), http.MethodPost, "/v1/identify", map[string]string{}, nil)
		if !errors.Is(err, ErrUnsealedReply) || posts != 3 {
			t.Fatalf("%d %q: %v after %d calls", reply.status, reply.body, err, posts)
		}
		srv.Close()
		keys.Close()
	}
}

func TestRequireSealedNeverGoesPlainAndOverridesTheOtherOptions(t *testing.T) {
	var log []string
	var inner []map[string]any
	missing := fakeServer(t, 404, &log, &inner)
	defer missing.Close()
	c, _ := New("sk_test_abc", missing.URL, WithRequireSealed(), WithoutEncryption(), WithSleep(noSleep))
	err := c.Do(context.Background(), http.MethodPost, "/v1/identify", map[string]string{}, nil)
	if !errors.Is(err, ErrEnvelopeRequired) || len(inner) != 0 {
		t.Fatalf("%v, inner %v", err, inner)
	}

	log, inner = nil, nil
	srv := fakeServer(t, 200, &log, &inner)
	defer srv.Close()
	mine := &http.Client{}
	c, _ = New("sk_test_abc", srv.URL, WithHTTPClient(mine), WithoutEncryption(), WithRequireSealed())
	out := map[string]any{}
	if err := c.Do(context.Background(), http.MethodPost, "/v1/identify", map[string]string{}, &out); err != nil {
		t.Fatal(err)
	}
	if out["accepted"] != float64(1) || len(log) != 2 || log[1] != "POST /v1/x" || mine.Transport != nil {
		t.Fatalf("answer %v, calls %v, transport %v", out, log, mine.Transport)
	}
}

func TestRequireSealedRetriesAStaleKeyOnceAndAcceptsTheSealedRetry(t *testing.T) {
	var log []string
	var inner []map[string]any
	good := fakeServer(t, 200, &log, &inner)
	defer good.Close()
	posts := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/v1/x" {
			if posts++; posts == 1 {
				w.WriteHeader(400)
				_, _ = w.Write([]byte(`{"error":"stale_request"}`))
				return
			}
		}
		req, _ := http.NewRequest(r.Method, good.URL+r.URL.Path, r.Body)
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Error(err)
			return
		}
		defer res.Body.Close()
		_, _ = io.Copy(w, res.Body)
	}))
	defer srv.Close()
	c, _ := New("sk_test_abc", srv.URL, WithRequireSealed(), WithRetries(0))
	if err := c.Do(context.Background(), http.MethodPost, "/v1/identify", map[string]string{}, nil); err != nil {
		t.Fatal(err)
	}
	if posts != 2 {
		t.Fatalf("posts %d", posts)
	}
}
