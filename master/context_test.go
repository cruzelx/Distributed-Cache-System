package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/mux"
	"github.com/stretchr/testify/assert"
)

// newTestMaster returns a primary master whose ring contains the given aux addrs.
func newTestMaster(auxAddrs ...string) *Master {
	m := NewMaster("primary", "")
	for _, a := range auxAddrs {
		m.hashring.AddNode(a)
	}
	return m
}

func TestGet_StopsWhenClientCancels(t *testing.T) {
	var hits atomic.Int32
	slow := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		select {
		case <-r.Context().Done():
		case <-time.After(3 * time.Second):
		}
		http.NotFound(w, r)
	}))
	defer slow.Close()
	addr := strings.TrimPrefix(slow.URL, "http://")
	m := newTestMaster(addr)

	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()
	req := httptest.NewRequest(http.MethodGet, "/data/k", nil).WithContext(ctx)
	req = mux.SetURLVars(req, map[string]string{"key": "k"})

	start := time.Now()
	m.Get(httptest.NewRecorder(), req)

	assert.Less(t, time.Since(start), time.Second, "Get should return soon after the client cancels")
	assert.Equal(t, int32(1), hits.Load())
}

func TestPut_FinishesAllReplicasAfterClientCancels(t *testing.T) {
	var writes atomic.Int32
	aux := func() *httptest.Server {
		return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			select {
			case <-time.After(200 * time.Millisecond):
				writes.Add(1) // only counts writes whose caller stayed connected
				w.WriteHeader(http.StatusOK)
			case <-r.Context().Done():
			}
		}))
	}
	a1, a2 := aux(), aux()
	defer a1.Close()
	defer a2.Close()
	m := newTestMaster(strings.TrimPrefix(a1.URL, "http://"), strings.TrimPrefix(a2.URL, "http://"))

	ctx, cancel := context.WithCancel(context.Background())
	req := httptest.NewRequest(http.MethodPost, "/data", strings.NewReader(`{"key":"k","value":"v"}`)).WithContext(ctx)
	go func() { time.Sleep(50 * time.Millisecond); cancel() }()

	rec := httptest.NewRecorder()
	m.Put(rec, req)

	assert.Equal(t, http.StatusOK, rec.Code)
	assert.Equal(t, int32(2), writes.Load(), "both replicas must receive the write despite cancellation")
}

func TestPut_SkippedWhenClientAlreadyGone(t *testing.T) {
	var writes atomic.Int32
	aux := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		writes.Add(1)
	}))
	defer aux.Close()
	m := newTestMaster(strings.TrimPrefix(aux.URL, "http://"))

	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	req := httptest.NewRequest(http.MethodPost, "/data", strings.NewReader(`{"key":"k","value":"v"}`)).WithContext(ctx)
	m.Put(httptest.NewRecorder(), req)

	assert.Equal(t, int32(0), writes.Load())
}
