package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/mux"
	"github.com/stretchr/testify/assert"
)

// fakeAux serves /bulk/get and DELETE /data/{key} from a fixed key set.
func fakeAux(data map[string]string, deleteDelay time.Duration) *httptest.Server {
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodPost && r.URL.Path == "/bulk/get":
			var keys []string
			json.NewDecoder(r.Body).Decode(&keys)
			out := map[string]string{}
			for _, k := range keys {
				if v, ok := data[k]; ok {
					out[k] = v
				}
			}
			json.NewEncoder(w).Encode(out)
		case r.Method == http.MethodDelete:
			time.Sleep(deleteDelay)
			if _, ok := data[strings.TrimPrefix(r.URL.Path, "/data/")]; ok {
				w.WriteHeader(http.StatusOK)
				return
			}
			http.NotFound(w, r)
		}
	}))
}

// A key present on only one replica must always be found, whichever replica
// the random first pass happens to pick.
func TestBulkGet_FindsKeyOnEitherReplica(t *testing.T) {
	for _, holder := range []int{0, 1} {
		servers := []*httptest.Server{fakeAux(map[string]string{}, 0), fakeAux(map[string]string{}, 0)}
		servers[holder].Close()
		servers[holder] = fakeAux(map[string]string{"k": "v"}, 0)
		m := newTestMaster(strings.TrimPrefix(servers[0].URL, "http://"), strings.TrimPrefix(servers[1].URL, "http://"))

		for i := 0; i < 30; i++ {
			rec := httptest.NewRecorder()
			m.BulkGet(rec, httptest.NewRequest(http.MethodPost, "/data/bulk/get", strings.NewReader(`["k","missing"]`)))
			var got map[string]string
			json.NewDecoder(rec.Body).Decode(&got)
			assert.Equal(t, map[string]string{"k": "v"}, got, "holder=%d iteration=%d", holder, i)
		}
		servers[0].Close()
		servers[1].Close()
	}
}

func TestDelete_RepliesInParallel(t *testing.T) {
	a := fakeAux(map[string]string{"k": "v"}, 300*time.Millisecond)
	b := fakeAux(map[string]string{}, 300*time.Millisecond)
	defer a.Close()
	defer b.Close()
	m := newTestMaster(strings.TrimPrefix(a.URL, "http://"), strings.TrimPrefix(b.URL, "http://"))

	req := mux.SetURLVars(httptest.NewRequest(http.MethodDelete, "/data/k", nil), map[string]string{"key": "k"})
	rec := httptest.NewRecorder()
	start := time.Now()
	m.Delete(rec, req)

	assert.Equal(t, http.StatusOK, rec.Code)
	assert.Less(t, time.Since(start), 550*time.Millisecond, "replica deletes should overlap, not run back to back")
}
