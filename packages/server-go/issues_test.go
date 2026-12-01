package ftengage

import (
	"context"
	"errors"
	"reflect"
	"regexp"
	"testing"
	"time"
)

func TestReportIssueSendsTheRealReasonWithAStableID(t *testing.T) {
	c, calls, _ := serve(t, answer{200, `{"ok":true,"issue":"i1","misleading":true,"contacted":[],"spike":false}`})
	at := time.Date(2026, 12, 1, 9, 30, 1, 0, time.UTC)
	res, err := c.ReportIssue(context.Background(), Issue{Kind: "sign_in_failed", Reason: "upstream_timeout", RequestID: "req_7f3a91", UserID: "ada", HTTPStatus: 504, At: at})
	if err != nil || !res.Misleading || res.Issue != "i1" {
		t.Fatalf("%v %+v", err, res)
	}
	call := (*calls)[0]
	if call.method+" "+call.path != "POST /v1/issues" {
		t.Fatalf("route %s %s", call.method, call.path)
	}
	want := map[string]any{
		"issueId":    IssueIDFrom("request:req_7f3a91:sign_in_failed"),
		"kind":       "sign_in_failed",
		"reason":     "upstream_timeout",
		"requestId":  "req_7f3a91",
		"userId":     "ada",
		"httpStatus": float64(504),
		"at":         "2026-12-01T09:30:01Z",
	}
	if !reflect.DeepEqual(call.body, want) {
		t.Errorf("body %v", call.body)
	}
	if !regexp.MustCompile(`^iss_[0-9a-f]{40}$`).MatchString(IssueIDFrom("x")) {
		t.Error("issue id shape")
	}
	var cfg *ConfigError
	if _, err := c.ReportIssue(context.Background(), Issue{Kind: "app_error"}); !errors.As(err, &cfg) {
		t.Errorf("want a config error, got %v", err)
	}
}
