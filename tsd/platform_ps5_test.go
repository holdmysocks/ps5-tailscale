//go:build !ps4

package main

import "testing"

func TestPlatformDefaults(t *testing.T) {
	cfg := defaultConfig()
	if cfg.Hostname != "ps5" {
		t.Errorf("hostname = %q, want ps5", cfg.Hostname)
	}
	if len(cfg.UDPPorts) != 7 {
		t.Errorf("UDP ports = %v, want the seven PS5 Remote Play/Sunshine ports", cfg.UDPPorts)
	}
	if !cfg.CheckUpdates {
		t.Error("PS5 update checks are on by default")
	}
	if !platformSupportsHomeIcon {
		t.Error("the PS5 build keeps its home screen icon")
	}
}
