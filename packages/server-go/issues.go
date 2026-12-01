package ftengage

import (
	"context"
	"fmt"
	"net/http"
	"time"
)

// Issue is why a request really failed, reported from your server. Send the same RequestID the app
// reports and FT.Engage joins the two; when Reason disagrees with what the app told the person, the
// issue is marked misleading.
type Issue struct {
	IssueID    string    `json:"issueId"`
	Kind       string    `json:"kind"`
	Reason     string    `json:"reason,omitempty"`
	RequestID  string    `json:"requestId,omitempty"`
	UserID     string    `json:"userId,omitempty"`
	InstallID  string    `json:"installId,omitempty"`
	HTTPStatus int       `json:"httpStatus,omitempty"`
	Message    string    `json:"message,omitempty"`
	At         time.Time `json:"-"`
}

// IssueContact is how one channel did when FT.Engage tried to reach the person.
type IssueContact struct {
	Channel string `json:"channel"`
	Outcome string `json:"outcome"`
	Detail  string `json:"detail"`
}

// IssueResult is what the API recorded.
type IssueResult struct {
	OK         bool           `json:"ok"`
	Issue      string         `json:"issue"`
	Misleading bool           `json:"misleading"`
	Contacted  []IssueContact `json:"contacted"`
	Spike      bool           `json:"spike"`
	Duplicate  bool           `json:"duplicate"`
}

// ReportIssue sends an issue. It needs a UserID, an InstallID or a RequestID.
func (c *Client) ReportIssue(ctx context.Context, in Issue) (IssueResult, error) {
	var out IssueResult
	if in.UserID == "" && in.InstallID == "" && in.RequestID == "" {
		return out, &ConfigError{Message: "an issue needs a UserID, an InstallID or a RequestID"}
	}
	if in.IssueID == "" {
		if in.RequestID != "" {
			in.IssueID = IssueIDFrom("request:" + in.RequestID + ":" + in.Kind)
		} else {
			in.IssueID = IssueIDFrom(fmt.Sprintf("%d:%p", time.Now().UnixNano(), &in))
		}
	}
	at := in.At
	if at.IsZero() {
		at = time.Now()
	}
	type wire struct {
		Issue
		At string `json:"at"`
	}
	return out, c.Do(ctx, http.MethodPost, "/v1/issues", wire{in, at.UTC().Format(time.RFC3339Nano)}, &out)
}
