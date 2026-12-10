package main

import (
	"io"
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
