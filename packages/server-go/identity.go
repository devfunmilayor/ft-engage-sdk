package ftengage

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"strconv"
	"time"
)

func UserHash(secret, userID string, expiresAt int64) string {
	message := userID
	if expiresAt > 0 {
		message = userID + "\n" + strconv.FormatInt(expiresAt, 10)
	}
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(message))
	return hex.EncodeToString(mac.Sum(nil))
}

type SignedIdentity struct {
	UserHash          string `json:"userHash"`
	UserHashExpiresAt int64  `json:"userHashExpiresAt"`
}

func SignIdentity(secret, userID string, ttl time.Duration, now time.Time) SignedIdentity {
	expiresAt := now.Unix() + int64(ttl/time.Second)
	return SignedIdentity{UserHash: UserHash(secret, userID, expiresAt), UserHashExpiresAt: expiresAt}
}

func EventIDFrom(source string) string {
	sum := sha256.Sum256([]byte(source))
	return "evt_" + hex.EncodeToString(sum[:])[:40]
}

// IssueIDFrom turns your own key, such as a request id, into a stable issue id so a retry is recorded once.
func IssueIDFrom(source string) string {
	sum := sha256.Sum256([]byte(source))
	return "iss_" + hex.EncodeToString(sum[:])[:40]
}
