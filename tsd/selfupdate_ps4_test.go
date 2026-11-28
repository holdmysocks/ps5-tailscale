//go:build ps4

package main

import (
	"testing"

	"ps5tailscale/relsig"
)

func TestPS4UpdateAssets(t *testing.T) {
	if got := payloadAssetName("1.2.3"); got != "tailscale-ps4-1.2.3.elf" {
		t.Errorf("payload asset = %q, want tailscale-ps4-1.2.3.elf", got)
	}
	if platformAcceptsPlainAssetName {
		t.Error("the PS4 build must not accept the legacy plain asset name")
	}
	plain := releaseInfo{Version: "1.1.0", Assets: map[string]string{
		"tailscale.elf":     "u1",
		"tailscale.elf.sig": "u2",
	}}
	if canInstall(plain) {
		t.Error("a PS5-only plain asset was accepted on PS4")
	}
}

func TestPS4ReleaseKeyIsSeparate(t *testing.T) {
	if _, err := relsig.ParsePublicKey(platformUpdatePublicKey); err != nil {
		t.Fatalf("platformUpdatePublicKey: %v", err)
	}
	// Keep the PS5 key here as a constant, not a reference: the platform
	// files are mutually exclusive build tags.
	const ps5Key = "HUcHCXGe3vNEeyt4frmoKZUqYDamdA1dzsr+Hsybda0="
	if platformUpdatePublicKey == ps5Key {
		t.Error("the PS4 build reuses the PS5 release key; a renamed PS5 asset could pass as a PS4 update")
	}
}
