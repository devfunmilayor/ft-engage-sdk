package ftengage

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"reflect"
	"sync"
	"testing"
	"time"
)

const key = "sk_test_abcdefghijklmnopqrstuvwxyz012345"

type answer struct {
	status int
	body   string
}

type recorded struct {
	method, path, auth string
	body               map[string]any
}

func serve(t *testing.T, answers ...answer) (*Client, *[]recorded, *[]time.Duration) {
	t.Helper()
	var mu sync.Mutex
	calls := []recorded{}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		raw, _ := io.ReadAll(r.Body)
		body := map[string]any{}
		_ = json.Unmarshal(raw, &body)
		calls = append(calls, recorded{r.Method, r.URL.RequestURI(), r.Header.Get("Authorization"), body})
		a := answer{200, "{}"}
		if len(answers) > 0 {
			a, answers = answers[0], answers[1:]
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(a.status)
		_, _ = w.Write([]byte(a.body))
	}))
	t.Cleanup(srv.Close)
	waits := []time.Duration{}
	c, err := New(key, srv.URL+"/", WithoutEncryption(), WithSleep(func(d time.Duration) { waits = append(waits, d) }))
	if err != nil {
		t.Fatal(err)
	}
	return c, &calls, &waits
}

func TestUserHashMatchesSharedVectors(t *testing.T) {
	raw, err := os.ReadFile("../contracts/fixtures/identity_hash_vectors.json")
	if err != nil {
		t.Fatal(err)
	}
	var v struct {
		Cases []struct {
			Secret, UserID, UserHash string
			ExpiresAt                int64
		} `json:"cases"`
	}
	if err := json.Unmarshal(raw, &v); err != nil {
		t.Fatal(err)
	}
	for _, c := range v.Cases {
		if got := UserHash(c.Secret, c.UserID, c.ExpiresAt); got != c.UserHash {
			t.Errorf("%s: got %s want %s", c.UserID, got, c.UserHash)
		}
	}
	s := SignIdentity("idk_test_0123456789abcdef", "user_1001", time.Hour, time.Date(2026, 12, 31, 23, 0, 0, 0, time.UTC))
	if s.UserHashExpiresAt != 1798761600 || s.UserHash != v.Cases[1].UserHash {
		t.Errorf("signed %+v", s)
	}
	if EventIDFrom("a") != EventIDFrom("a") || len(EventIDFrom("a")) != 44 {
		t.Error("event id")
	}
}

func TestRefusesPublicKeysAndBadEndpoints(t *testing.T) {
	var cfg *ConfigError
	if _, err := New("pk_test_abc", "https://api.example.com"); !errors.As(err, &cfg) {
		t.Error("public key accepted")
	}
	if _, err := New(key, "api.example.com"); !errors.As(err, &cfg) {
		t.Error("bad endpoint accepted")
	}
}

func TestTrackBatchesAndOffsetsRejections(t *testing.T) {
	c, calls, _ := serve(t,
		answer{200, `{"accepted":49,"duplicates":0,"rejected":[{"index":3,"errors":["bad"]}]}`},
		answer{200, `{"accepted":10,"duplicates":2,"rejected":[{"index":1,"errors":["bad"]}]}`},
	)
	events := make([]Event, 62)
	for i := range events {
		events[i] = Event{EventID: EventIDFrom(fmt.Sprint("o", i)), Name: "order.shipped", InstallID: "inst_00000001", UserID: "user_1001", At: time.Date(2026, 11, 30, 10, 0, 0, 0, time.UTC), Props: map[string]any{"carrier": "dhl"}}
	}
	r, err := c.Track(context.Background(), events)
	if err != nil {
		t.Fatal(err)
	}
	if len(*calls) != 2 || (*calls)[0].path != "/v1/events" || (*calls)[0].auth != "Bearer "+key {
		t.Fatalf("calls %+v", *calls)
	}
	if n := len((*calls)[0].body["events"].([]any)); n != 50 {
		t.Errorf("first batch %d", n)
	}
	if at := (*calls)[1].body["events"].([]any)[0].(map[string]any)["at"]; at != "2026-11-30T10:00:00.000Z" {
		t.Errorf("at %v", at)
	}
	if r.Accepted != 59 || r.Duplicates != 2 || len(r.Rejected) != 2 || r.Rejected[1].Index != 51 {
		t.Errorf("result %+v", r)
	}
}

func TestNoValidEventsReportsRejections(t *testing.T) {
	c, _, _ := serve(t, answer{422, `{"error":"no_valid_events","accepted":0,"duplicates":0,"rejected":[{"index":0,"errors":["name"]}]}`})
	r, err := c.Track(context.Background(), []Event{{EventID: "evt_00000001", Name: "Bad", InstallID: "inst_00000001"}})
	if err != nil || len(r.Rejected) != 1 {
		t.Fatalf("%v %+v", err, r)
	}
}

func TestRoutes(t *testing.T) {
	c, calls, _ := serve(t, answer{200, `{}`}, answer{200, `{}`}, answer{204, ``}, answer{201, `{"code":"c","url":"u","sessionMinutes":60,"role":"viewer"}`}, answer{200, `{}`}, answer{200, `{}`})
	ctx := context.Background()
	if _, err := c.Identify(ctx, Identify{InstallID: "inst_00000001", UserID: "user_42", Email: "ada@example.com", Consent: map[string]string{"email": "granted"}}); err != nil {
		t.Fatal(err)
	}
	if err := c.SetConsent(ctx, "user_42", "whatsapp", "denied"); err != nil {
		t.Fatal(err)
	}
	if err := c.ErasePerson(ctx, "user_42"); err != nil {
		t.Fatal(err)
	}
	s, err := c.PortalSession(ctx, PortalSessionInput{UserLabel: "ada@yourcompany.example", Role: "viewer", SessionMinutes: 60})
	if err != nil || s.URL == nil || *s.URL != "u" {
		t.Fatalf("%v %+v", err, s)
	}
	_, _ = c.Person(ctx, "a b")
	_, _ = c.Get(ctx, "/v1/people", url.Values{"q": {"user_1"}, "limit": {"20"}})
	got := []string{}
	for _, call := range *calls {
		got = append(got, call.method+" "+call.path)
	}
	want := []string{"POST /v1/identify", "PUT /v1/people/user_42/consent/whatsapp", "DELETE /v1/people/user_42", "POST /v1/portal/sessions", "GET /v1/people/a%20b", "GET /v1/people?limit=20&q=user_1"}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %v", got)
	}
	if !reflect.DeepEqual((*calls)[1].body, map[string]any{"status": "denied"}) {
		t.Errorf("consent body %v", (*calls)[1].body)
	}
}

func TestRetries(t *testing.T) {
	c, _, waits := serve(t, answer{503, `{"error":"unavailable"}`}, answer{429, `{"error":"rate_limited"}`}, answer{200, `{"accepted":1,"duplicates":0,"rejected":[]}`})
	r, err := c.Track(context.Background(), []Event{{EventID: "evt_00000001", Name: "a.b", InstallID: "inst_00000001"}})
	if err != nil || r.Accepted != 1 || !reflect.DeepEqual(*waits, []time.Duration{250 * time.Millisecond, 500 * time.Millisecond}) {
		t.Fatalf("%v %+v %v", err, r, *waits)
	}
	var api *APIError
	c2, calls2, _ := serve(t, answer{400, `{"error":"invalid_identify"}`})
	if _, err := c2.Identify(context.Background(), Identify{InstallID: "inst_00000001"}); !errors.As(err, &api) || api.Status != 400 || api.Code != "invalid_identify" || len(*calls2) != 1 {
		t.Errorf("400: %v", err)
	}
	c3, _, _ := serve(t, answer{429, `{"error":"quota_exceeded"}`})
	if err := c3.ErasePerson(context.Background(), "x"); !errors.As(err, &api) || api.Code != "quota_exceeded" {
		t.Errorf("quota: %v", err)
	}
	c4, calls4, _ := serve(t, answer{502, `<html>`}, answer{502, `<html>`}, answer{502, `<html>`})
	if _, err := c4.Person(context.Background(), "x"); !errors.As(err, &api) || api.Code != "invalid_response" || len(*calls4) != 3 {
		t.Errorf("502: %v", err)
	}
}

func TestRevenueIsSentBesidePropsAndCheckedBeforeSending(t *testing.T) {
	c, calls, _ := serve(t, answer{200, `{"accepted":2,"duplicates":0,"rejected":[]}`})
	event := Event{EventID: "evt_00000001", Name: "purchase.completed", InstallID: "inst_00000001"}
	paid := event
	paid.Revenue = &Revenue{Amount: 250000, Currency: "NGN"}
	if _, err := c.Track(context.Background(), []Event{paid, event}); err != nil {
		t.Fatal(err)
	}
	sent := (*calls)[0].body["events"].([]any)
	first, second := sent[0].(map[string]any), sent[1].(map[string]any)
	if !reflect.DeepEqual(first["revenue"], map[string]any{"amount": float64(250000), "currency": "NGN"}) || !reflect.DeepEqual(first["props"], map[string]any{}) {
		t.Errorf("sent %+v", first)
	}
	if _, ok := second["revenue"]; ok {
		t.Error("revenue sent for an event that earned nothing")
	}
	for _, r := range []Revenue{{-1, "NGN"}, {1_000_000_000_001, "NGN"}, {100, "naira"}, {100, "ngn"}, {100, ""}} {
		events := make([]Event, 52)
		for i := range events {
			events[i] = event
		}
		events[51].Revenue = &r
		var cfg *ConfigError
		if _, err := c.Track(context.Background(), events); !errors.As(err, &cfg) {
			t.Errorf("%+v accepted: %v", r, err)
		}
	}
	if len(*calls) != 1 {
		t.Errorf("%d calls", len(*calls))
	}
}
