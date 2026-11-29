package main

import "testing"

func TestValidEndpoints(t *testing.T) {
	var logged []string
	logf := func(f string, a ...any) { logged = append(logged, f) }
	got := validEndpoints([]string{" 192.168.1.148:41641 ", "", "nonsense", "10.0.0.1:1"}, logf)
	if want := "192.168.1.148:41641,10.0.0.1:1"; got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
	if len(logged) != 1 {
		t.Fatalf("logged %d, want 1 (the invalid one)", len(logged))
	}
	if got := validEndpoints(nil, logf); got != "" {
		t.Fatalf("nil: got %q", got)
	}
}
