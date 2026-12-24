package ftengage

import (
	"errors"
	"fmt"
)

// With WithRequireSealed, calls fail with one of these. Test with errors.Is.
var (
	ErrEnvelopeRequired = errors.New("envelope_required")
	ErrUnsealedReply    = errors.New("unsealed_reply")
)

type ConfigError struct{ Message string }

func (e *ConfigError) Error() string { return e.Message }

type APIError struct {
	Status int
	Code   string
	Body   map[string]any
}

func (e *APIError) Error() string { return fmt.Sprintf("FT.Engage answered %d %s", e.Status, e.Code) }
