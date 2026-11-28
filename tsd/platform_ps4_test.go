//go:build ps4

package main

import "testing"

func TestPlatformDefaults(t *testing.T) {
	cfg := defaultConfig()
	if cfg.Hostname != "ps4" {
		t.Errorf("hostname = %q, want ps4", cfg.Hostname)
	}
	if len(cfg.UDPPorts) != 3 || cfg.UDPPorts[0] != 987 || cfg.UDPPorts[1] != 9296 || cfg.UDPPorts[2] != 9297 {
		t.Errorf("UDP ports = %v, want the PS4 Remote Play profile [987 9296 9297]", cfg.UDPPorts)
	}
	if !cfg.CheckUpdates {
		t.Error("PS4 update checks are on by default")
	}
	if platformSupportsHomeIcon {
		t.Error("the PS4 build has no home screen icon")
	}
}
