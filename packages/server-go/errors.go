package ftengage

import "fmt"

type ConfigError struct{ Message string }

func (e *ConfigError) Error() string { return e.Message }

type APIError struct {
	Status int
	Code   string
	Body   map[string]any
}

func (e *APIError) Error() string { return fmt.Sprintf("FT.Engage answered %d %s", e.Status, e.Code) }
