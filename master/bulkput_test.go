package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
)

func auxWithStatus(code int) *httptest.Server {
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(code)
	}))
}

func bulkPut(m *Master) int {
	rec := httptest.NewRecorder()
	body := `[{"key":"a","value":"1"},{"key":"b","value":"2"},{"key":"c","value":"3"}]`
	m.BulkPut(rec, httptest.NewRequest(http.MethodPost, "/data/bulk", strings.NewReader(body)))
	return rec.Code
}

// With replication factor 2 every entry has a copy on both nodes, so one
// failed node must not fail the whole batch (same rule as single Put).
func TestBulkPut_SucceedsWhenOneReplicaFails(t *testing.T) {
	good, down := auxWithStatus(http.StatusOK), auxWithStatus(http.StatusOK)
	defer good.Close()
	down.Close() // unreachable: connection refused
	m := newTestMaster(strings.TrimPrefix(good.URL, "http://"), strings.TrimPrefix(down.URL, "http://"))
	assert.Equal(t, http.StatusOK, bulkPut(m))
}

func TestBulkPut_FailsWhenEntryLandsNowhere(t *testing.T) {
	bad1, bad2 := auxWithStatus(http.StatusInternalServerError), auxWithStatus(http.StatusInternalServerError)
	defer bad1.Close()
	defer bad2.Close()
	m := newTestMaster(strings.TrimPrefix(bad1.URL, "http://"), strings.TrimPrefix(bad2.URL, "http://"))
	assert.Equal(t, http.StatusInternalServerError, bulkPut(m))
}
