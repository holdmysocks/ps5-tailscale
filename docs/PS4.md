# Tailscale for PS4

Puts a jailbroken PS4 on your [Tailscale](https://tailscale.com) network.

- **Reach the console from anywhere.** FTP, the payload loader, web tools:
  whatever listens on the console is available at its tailnet address from
  your other Tailscale devices.
- **Remote Play over Tailscale.** The console's Remote Play service is
  reachable at its tailnet address, without port forwarding on your router.
- **Receive files with Taildrop.** Send a file from another device logged in
  as the same user; it appears in `/data/tailscale/received` and on the
  status page.
- **Update from the status page.** Later releases can be installed without
  sending the payload by hand again.

It runs the real Tailscale client code (v1.104.0) as a single payload.

> **Unofficial and experimental.** This project is not affiliated with or
> endorsed by Tailscale Inc. or Sony. It has been tested on one console. It
> runs homebrew with full privileges on a jailbroken system; use it at your
> own risk.

## What it is not

The PS4 kernel has no tunnel device, so Tailscale cannot become a system-wide
VPN here. It runs inside one process:

- Games and PSN traffic do **not** go through Tailscale.
- Apps and the browser on the console cannot open tailnet addresses, and the
  console's own IP address does not change. They can reach a device on your
  tailnet through an address on the console itself.
- The console does not act as a subnet router, and has no Tailscale SSH or
  Funnel. Taildrop works for receiving files, not for sending them.
- The console cannot use an exit node, and it does not offer itself as one.
- The home screen icon is PS5-only and is not included here.

## Requirements

- A jailbroken PS4 with GoldHEN.
- An ELF loader listening on port 9021. GoldHEN's BinLoader on 9090 can load
  one after each boot.
- A Tailscale account.

Tested on firmware 6.72 with GoldHEN. Other firmware has not been tested.

## Install

1. Start your ELF loader on the console. It only needs to be loaded once per
   boot. GoldHEN's BinLoader on 9090 can load it.
2. Send the payload to 9021:

   ```bash
   socat -t 60 - TCP:<ps4-ip>:9021 < out/ps4/tailscale-ps4.elf
   ```

3. Open `http://<ps4-ip>:8090` on a phone or PC. Scan the QR code or follow
   the login link. If your tailnet uses device approval, approve the console
   in the admin console.
4. The console now has a tailnet address, shown on the status page.

Sending the payload again replaces the running instance. The login and
settings are kept in `/data/tailscale`; the process itself does not survive a
reboot, so send the payload again after the jailbreak, or add it to a payload
manager/autoloader.

## Using it

### Reaching the console

Connect to the console's tailnet address or MagicDNS name on the port you
want, for example FTP on 2121 or the payload loader on 9021.

- Every TCP port that something on the console listens on is forwarded.
  Ports with no listener refuse the connection.
- UDP ports have to be listed, under **Settings** on the status page. The
  PS4 starts with Remote Play's ports: 987, 9296 and 9297.
- To keep a TCP port off the tailnet, list it under "TCP ports never
  exposed" in the settings.

### Remote Play

The console's Remote Play service is reachable at its tailnet address. TCP
9295 is forwarded like any other TCP port; UDP 987, 9296 and 9297 are
listened on for the tailnet. Set the console's own proxy setting to "Do Not
Use"; the daemon does not change it.

### Taildrop

Files sent to the console with Taildrop wait in `/data/tailscale/received`
and are listed on the status page. Taildrop only works between devices
logged in as the same user; that is Tailscale's rule. Sending files from the
console is not implemented.

## Updates

The PS4 build uses the same GitHub release as the PS5, but its payload is
`tailscale-ps4-<version>.elf` and it is signed with a separate PS4 release
key. The PS4 build never accepts the plain `tailscale.elf` name, so a PS5
payload cannot be installed by accident.

The first self-update build has to be sent to the console by hand once. After
it starts:

1. Open the status page and enable **Check GitHub for new releases** once.
2. The page checks immediately and then twice a day.
3. **Install** downloads the new `tailscale-ps4-<version>.elf`, verifies its
   signature and version, and hands it to the ELF loader on port 9021.

The ELF loader must still be running on 9021 during the install. Keep a copy
of the previous payload: if a new build does not start, send the old one by
hand. If **Payload file to keep up to date** is set, the update replaces that
file too; keep a backup of it.

Existing `config.json` files written before self-update existed contain
`"checkUpdates": false`. That value is preserved, so enable the checkbox once
after installing the first self-update build. New installations default to
on.

## Configuration

The file is the same as on the PS5: `/data/tailscale/config.json`. The PS4
defaults differ in two places:

- `hostname` is `ps4`;
- `udpPorts` starts as `[987, 9296, 9297]`.

Everything else, including `allowFrom`, `blockedPorts`, `forwards`,
`acceptRoutes`, `priority`, `receiveDir`, and the status-page password, is
unchanged.

Do not copy `/data/tailscale/state/` from a PS5. Tailscale's machine identity
belongs to one console; a second copy fights over the same node.

## Troubleshooting

- `/data/tailscale/launcher.log` — what the C launcher did before Go
  started.
- `/data/tailscale/tailscale.log` — the daemon.
- `/data/tailscale/tailscale-debug.log` — Tailscale's own log.
- The status page has **Download diagnostics**; it scrubs addresses, keys,
  and the password, but not device names.

Nothing happens when the payload is sent: check `launcher.log` and the
notification on screen. If it ends with "starting the Go program", the next
lines are the Go crash report. If the status page does not open on the
console but does from a PC, check that the PS4's proxy setting is "Do Not
Use".

## Security and rollback

The payload runs as root outside the sandbox. The status page and every
listening TCP port, including GoldHEN 9090 and the ELF loader 9021, become
reachable from the tailnet if your ACLs allow it. Set a status-page password
and consider `allowFrom: "own"`; use `blockedPorts` for loaders you do not
want exposed.

There is no installer and nothing is written outside `/data/tailscale` (and
the process's memory). To roll back, reboot or stop the daemon, delete
`/data/tailscale` if you want a clean login, remove the autoload entry, and
remove the device in the Tailscale admin console. Nothing is flashed.

## License

The project is GPL-3.0-or-later; the SDK's startup code and Tailscale's code
keep their own licenses. A fork that distributes PS4 binaries must publish
the corresponding source.
