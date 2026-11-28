package main

import (
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// If the old page accepts /api/quit but keeps its port open, the caller must
// not report that it stopped the instance: main falls back to the pid file.
func TestStopRunningInstancePortStillOpen(t *testing.T) {
	oldPoll := stopInstancePoll
	stopInstancePoll = 10 * time.Millisecond
	defer func() { stopInstancePoll = oldPoll }()

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/ping":
			io.WriteString(w, platformProductName+" 1.2.3\n")
		case "/api/quit":
			io.WriteString(w, "stopping\n")
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	if stopRunningInstance(srv.Listener.Addr().String()) {
		t.Error("reported the instance stopped although its port stayed open")
	}
}
