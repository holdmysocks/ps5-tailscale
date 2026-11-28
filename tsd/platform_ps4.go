//go:build ps4

package main

// The PS4 port starts with the same daemon as the PS5 one. These values are
// the differences that matter: no icon helper, its own Remote Play UDP
// profile, and a separate release key so a renamed PS5 asset cannot pass as
// a PS4 update.
const (
	platformName             = "PS4"
	platformProductName      = "ps4-tailscale"
	platformDefaultHostname  = "ps4"
	platformSupportsHomeIcon = false
)

// platformUpdatePublicKey is the public half of the PS4 release key.
//
// PLACEHOLDER_KEY: generated with the private half discarded. The project
// owner generates the real key, puts its public half here, and removes this
// marker before the PR is merged or a release is built.
var platformUpdatePublicKey = "placeholder"

// platformAcceptsPlainAssetName is false on PS4: the legacy tailscale.elf
// name belongs to the PS5 build. Accepting it could install a PS5 payload.
const platformAcceptsPlainAssetName = false

// PlayStation's Remote Play documentation gives TCP 9295 and UDP 9296/9297
// for the PS4, plus UDP 987 for LAN discovery. 9302 is the PS5 discovery port
// and does not answer on the PS4 test console. Remote Play has been tested
// with a real client on the PS4.
var platformDefaultUDPPorts = []uint16{987, 9296, 9297}

func platformUpdateAssetName(ver string) string { return "tailscale-ps4-" + ver + ".elf" }
