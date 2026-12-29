#!/usr/bin/env bash
# Send an ELF payload to the PS5 ELF loader and print whatever it writes back.
#   PS5_HOST=192.168.1.50 ./tools/ps5send.sh out/tailscale.elf [--seconds 20]

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ps5send.sh [options] FILE

Options:
  --file FILE          Payload file to send (or pass as positional argument)
  --host HOST          Console IP/hostname (default: $PS5_HOST)
  --port PORT          ELF loader TCP port (default: 9021)
  --seconds N          Stop listening after N seconds (default: 20)
  --idle-seconds N     If > 0, also stop after N quiet seconds (default: 0)
  -h, --help           Show this help
EOF
}

FILE=""
HOST="${PS5_HOST:-}"
PORT=9021
SECONDS_WAIT=20
IDLE_SECONDS=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --file)         FILE="$2"; shift 2 ;;
    --host)         HOST="$2"; shift 2 ;;
    --port)         PORT="$2"; shift 2 ;;
    --seconds)      SECONDS_WAIT="$2"; shift 2 ;;
    --idle-seconds) IDLE_SECONDS="$2"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    -*)             echo "ps5send.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
    *)              FILE="$1"; shift ;;
  esac
done

if [[ -z "${FILE}" ]]; then
  echo "ps5send.sh: payload file is required" >&2
  usage >&2
  exit 2
fi
if [[ -z "${HOST}" ]]; then
  echo "ps5send.sh: set PS5_HOST or pass --host with the console's address" >&2
  exit 2
fi
if [[ ! -f "${FILE}" ]]; then
  echo "ps5send.sh: file not found: ${FILE}" >&2
  exit 2
fi

python3 - "${FILE}" "${HOST}" "${PORT}" "${SECONDS_WAIT}" "${IDLE_SECONDS}" <<'PY'
import socket
import sys
import time
from pathlib import Path

path = Path(sys.argv[1]).resolve()
host = sys.argv[2]
port = int(sys.argv[3])
seconds = float(sys.argv[4])
idle_seconds = float(sys.argv[5])

data = path.read_bytes()
with socket.create_connection((host, port), timeout=10) as sock:
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    sock.settimeout(120)
    sock.sendall(data)
    sock.shutdown(socket.SHUT_WR)
    print(f"[sent {len(data):,} bytes to {host}:{port}]", flush=True)

    deadline = time.monotonic() + seconds
    last_data = time.monotonic()
    closed = False
    while True:
        now = time.monotonic()
        remaining = deadline - now
        if remaining <= 0:
            break
        if idle_seconds > 0:
            idle_rem = idle_seconds - (now - last_data)
            if idle_rem <= 0:
                break
            timeout = min(remaining, idle_rem)
        else:
            timeout = remaining
        sock.settimeout(timeout)
        try:
            chunk = sock.recv(65536)
        except socket.timeout:
            if idle_seconds > 0 and (time.monotonic() - last_data) >= idle_seconds:
                break
            continue
        except OSError:
            closed = True
            break
        if not chunk:
            closed = True
            break
        sys.stdout.write(chunk.decode("utf-8", "replace"))
        sys.stdout.flush()
        last_data = time.monotonic()

    print()
    print("[connection closed by PS5]" if closed else "[stopped listening]")
PY
