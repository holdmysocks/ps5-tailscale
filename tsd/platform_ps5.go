//go:build !ps4

package main

import "slices"

// The PS5 build keeps the behaviour described in README.md. The PS4 build
// selects its own values in platform_ps4.go with -tags ps4.

const (
	platformName             = "PS5"
	platformProductName      = "ps5-tailscale"
	platformDefaultHostname  = "ps5"
	platformSupportsHomeIcon = true
)

var platformDefaultUDPPorts = slices.Concat(remotePlayUDPPorts, sunshineHostUDPPorts)

// platformUpdatePublicKey is the public half of the PS5 release key.
var platformUpdatePublicKey = "HUcHCXGe3vNEeyt4frmoKZUqYDamdA1dzsr+Hsybda0="

// platformAcceptsPlainAssetName keeps the legacy tailscale.elf name working
// for PS5 releases up to 0.6.0. The PS4 build must never accept it.
const platformAcceptsPlainAssetName = true

func platformUpdateAssetName(ver string) string { return "tailscale-" + ver + ".elf" }
