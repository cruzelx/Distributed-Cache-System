package main

import (
	"bytes"
	"context"
	"io"
	"net/http"
	"os"
	"strings"
)

func getAuxServers() []string {
	var result []string
	for _, s := range strings.Split(os.Getenv("AUX_SERVERS"), ",") {
		if s = strings.TrimSpace(s); s != "" {
			result = append(result, s)
		}
	}
	return result
}

// drainAndClose reads any unread response body before closing it. Go's HTTP
// client only returns a connection to the pool when the body was read to EOF;
// closing an unread body (e.g. a 404 "key not found" message) discards the
// connection and forces a new TCP dial on the next request. The read is capped
// so an unexpectedly large body can't stall the caller.
func drainAndClose(body io.ReadCloser) {
	io.Copy(io.Discard, io.LimitReader(body, 64<<10))
	body.Close()
}

// auxRequest sends a request to an aux node bound to ctx, so the call is
// abandoned as soon as ctx is cancelled (e.g. the client or nginx gave up).
func (m *Master) auxRequest(ctx context.Context, method, url string, body []byte) (*http.Response, error) {
	var reader io.Reader
	if body != nil {
		reader = bytes.NewReader(body)
	}
	req, err := http.NewRequestWithContext(ctx, method, url, reader)
	if err != nil {
		return nil, err
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	return m.client.Do(req)
}

// writeContext returns the context for fanning a write out to replicas, or
// false if the client has already gone and the write should be skipped. Once a
// write starts it is detached from client cancellation so every replica
// receives it; cancelling halfway would leave replicas inconsistent.
func writeContext(r *http.Request) (context.Context, bool) {
	if r.Context().Err() != nil {
		return nil, false
	}
	return context.WithoutCancel(r.Context()), true
}
