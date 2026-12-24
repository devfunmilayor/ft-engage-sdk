package ftengage

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"
)

const SDKVersion = "0.31.0"

const batchSize = 50

// Revenue is money an event earned. Amount is in the smallest unit of the currency (kobo, cents),
// from 0 to 1,000,000,000,000. Currency is a three letter ISO code in capitals.
type Revenue struct {
	Amount   int64  `json:"amount"`
	Currency string `json:"currency"`
}

var currencyCode = regexp.MustCompile(`^[A-Z]{3}$`)

func (r Revenue) check() error {
	if r.Amount < 0 || r.Amount > 1_000_000_000_000 {
		return &ConfigError{"revenue amount must be a whole number of the currency's smallest unit, from 0 to 1,000,000,000,000"}
	}
	if !currencyCode.MatchString(r.Currency) {
		return &ConfigError{"revenue currency must be a three letter ISO code in capitals, such as NGN"}
	}
	return nil
}

type Event struct {
	EventID   string         `json:"eventId"`
	Name      string         `json:"name"`
	InstallID string         `json:"installId"`
	UserID    string         `json:"userId,omitempty"`
	At        time.Time      `json:"-"`
	Screen    string         `json:"screen,omitempty"`
	Props     map[string]any `json:"props"`
	Revenue   *Revenue       `json:"revenue,omitempty"`
}

type Rejection struct {
	Index   int    `json:"index"`
	EventID string `json:"eventId,omitempty"`
	Errors  []any  `json:"errors"`
}

type TrackResult struct {
	Accepted   int         `json:"accepted"`
	Duplicates int         `json:"duplicates"`
	Rejected   []Rejection `json:"rejected"`
}

type Identify struct {
	InstallID string            `json:"installId"`
	UserID    string            `json:"userId"`
	Email     string            `json:"email,omitempty"`
	Phone     string            `json:"phone,omitempty"`
	Traits    map[string]any    `json:"traits,omitempty"`
	Consent   map[string]string `json:"consent,omitempty"`
}

type PortalSessionInput struct {
	UserLabel      string `json:"userLabel"`
	Role           string `json:"role,omitempty"`
	SessionMinutes int    `json:"sessionMinutes,omitempty"`
}

type PortalSession struct {
	Code           string  `json:"code"`
	URL            *string `json:"url"`
	CodeExpiresAt  string  `json:"codeExpiresAt"`
	SessionMinutes int     `json:"sessionMinutes"`
	Role           string  `json:"role"`
}

type Client struct {
	key      string
	endpoint string
	http     *http.Client
	retries  int
	sleep    func(time.Duration)
	plain    bool
	custom   bool

	requireSealed bool
}

type Option func(*Client)

func WithHTTPClient(c *http.Client) Option { return func(x *Client) { x.http = c; x.custom = true } }
func WithRetries(n int) Option             { return func(x *Client) { x.retries = n } }

// WithRequireSealed never sends or accepts anything unsealed. A server without a key fails the call, and so does any
// reply that is not sealed, whatever its status. It overrides WithoutEncryption and seals through a custom HTTP client.
func WithRequireSealed() Option { return func(x *Client) { x.requireSealed = true } }

// WithoutEncryption sends plain calls instead of sealed ones.
func WithoutEncryption() Option              { return func(x *Client) { x.plain = true } }
func WithSleep(f func(time.Duration)) Option { return func(x *Client) { x.sleep = f } }
func WithTimeout(d time.Duration) Option {
	return func(x *Client) { x.http = &http.Client{Timeout: d} }
}

func New(secretKey, endpoint string, options ...Option) (*Client, error) {
	if !strings.HasPrefix(secretKey, "sk_test_") && !strings.HasPrefix(secretKey, "sk_live_") {
		return nil, &ConfigError{"FT.Engage server libraries need a secret key (sk_test_ or sk_live_). Public keys belong in apps."}
	}
	if !strings.HasPrefix(endpoint, "http://") && !strings.HasPrefix(endpoint, "https://") {
		return nil, &ConfigError{"endpoint must be an http or https URL"}
	}
	c := &Client{key: secretKey, endpoint: strings.TrimRight(endpoint, "/"), http: &http.Client{Timeout: 10 * time.Second}, retries: 2, sleep: time.Sleep}
	for _, o := range options {
		o(c)
	}
	if c.requireSealed {
		// A copy, so the caller's own client is left as it was.
		sealed := *c.http
		transport := newSealingTransport(c.http.Transport, c.endpoint)
		transport.required = true
		sealed.Transport = transport
		c.http = &sealed
	} else if !c.plain && !c.custom {
		c.http = &http.Client{Timeout: c.http.Timeout, Transport: newSealingTransport(c.http.Transport, c.endpoint)}
	}
	return c, nil
}

func (c *Client) Track(ctx context.Context, events []Event) (TrackResult, error) {
	total := TrackResult{Rejected: []Rejection{}}
	// Checked before the first batch goes, so a bad amount never leaves a list half sent.
	for _, e := range events {
		if e.Revenue != nil {
			if err := e.Revenue.check(); err != nil {
				return total, err
			}
		}
	}
	for start := 0; start < len(events); start += batchSize {
		end := min(start+batchSize, len(events))
		batch := make([]map[string]any, 0, end-start)
		for _, e := range events[start:end] {
			at := e.At
			if at.IsZero() {
				at = time.Now()
			}
			props := e.Props
			if props == nil {
				props = map[string]any{}
			}
			item := map[string]any{"eventId": e.EventID, "name": e.Name, "installId": e.InstallID, "at": at.UTC().Format("2006-01-02T15:04:05.000Z"), "props": props}
			if e.UserID != "" {
				item["userId"] = e.UserID
			}
			if e.Screen != "" {
				item["screen"] = e.Screen
			}
			if e.Revenue != nil {
				item["revenue"] = e.Revenue
			}
			batch = append(batch, item)
		}
		var body TrackResult
		err := c.Do(ctx, http.MethodPost, "/v1/events", map[string]any{"events": batch}, &body)
		var apiErr *APIError
		if errors.As(err, &apiErr) && apiErr.Code == "no_valid_events" {
			raw, _ := json.Marshal(apiErr.Body)
			_ = json.Unmarshal(raw, &body)
		} else if err != nil {
			return total, err
		}
		total.Accepted += body.Accepted
		total.Duplicates += body.Duplicates
		for _, r := range body.Rejected {
			r.Index += start
			total.Rejected = append(total.Rejected, r)
		}
	}
	return total, nil
}

func (c *Client) Identify(ctx context.Context, in Identify) (map[string]any, error) {
	out := map[string]any{}
	return out, c.Do(ctx, http.MethodPost, "/v1/identify", in, &out)
}

func (c *Client) SetConsent(ctx context.Context, userID, channel, status string) error {
	return c.Do(ctx, http.MethodPut, "/v1/people/"+url.PathEscape(userID)+"/consent/"+channel, map[string]string{"status": status}, nil)
}

func (c *Client) ErasePerson(ctx context.Context, userID string) error {
	return c.Do(ctx, http.MethodDelete, "/v1/people/"+url.PathEscape(userID), nil, nil)
}

func (c *Client) PortalSession(ctx context.Context, in PortalSessionInput) (PortalSession, error) {
	var out PortalSession
	return out, c.Do(ctx, http.MethodPost, "/v1/portal/sessions", in, &out)
}

func (c *Client) Person(ctx context.Context, userID string) (map[string]any, error) {
	return c.Get(ctx, "/v1/people/"+url.PathEscape(userID), nil)
}

func (c *Client) Get(ctx context.Context, path string, query url.Values) (map[string]any, error) {
	if len(query) > 0 {
		path += "?" + query.Encode()
	}
	out := map[string]any{}
	return out, c.Do(ctx, http.MethodGet, path, nil, &out)
}

func (c *Client) Do(ctx context.Context, method, path string, body any, out any) error {
	var payload []byte
	if body != nil {
		var err error
		if payload, err = json.Marshal(body); err != nil {
			return err
		}
	}
	for attempt := 0; ; attempt++ {
		var reader io.Reader
		if payload != nil {
			reader = bytes.NewReader(payload)
		}
		req, err := http.NewRequestWithContext(ctx, method, c.endpoint+path, reader)
		if err != nil {
			return err
		}
		req.Header.Set("Authorization", "Bearer "+c.key)
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("User-Agent", "ft-engage-go/"+SDKVersion)
		res, err := c.http.Do(req)
		if err != nil {
			if attempt >= c.retries || ctx.Err() != nil {
				return err
			}
			c.sleep(time.Duration(250<<attempt) * time.Millisecond)
			continue
		}
		raw, _ := io.ReadAll(res.Body)
		res.Body.Close()
		parsed := map[string]any{}
		if len(raw) > 0 && json.Unmarshal(raw, &parsed) != nil {
			parsed = map[string]any{"error": "invalid_response"}
		}
		if res.StatusCode >= 200 && res.StatusCode < 300 {
			if out != nil && len(raw) > 0 {
				return json.Unmarshal(raw, out)
			}
			return nil
		}
		code, _ := parsed["error"].(string)
		if code == "" {
			code = "http_error"
		}
		retryable := res.StatusCode >= 500 || (res.StatusCode == 429 && code != "quota_exceeded")
		if !retryable || attempt >= c.retries {
			return &APIError{Status: res.StatusCode, Code: code, Body: parsed}
		}
		c.sleep(time.Duration(250<<attempt) * time.Millisecond)
	}
}
