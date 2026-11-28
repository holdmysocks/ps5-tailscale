#!/usr/bin/env bash
# Build a PS4 payload: a Go program built for FreeBSD/amd64, wrapped in the
# C launcher from launcher/. The PS4 SDK supplies crt1.o and libkernel.
#
#   PS4_PAYLOAD_SDK=/opt/ps4-payload-sdk ./tools/build-ps4.sh
#   PS4_PAYLOAD_SDK=/opt/ps4-payload-sdk ./tools/build-ps4.sh \
#       --godir probe-go --name probe --watchdog 120 --debug-loader
#
# Linux or WSL. The PowerShell scripts remain for the PS5 toolchain on Windows.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODIR="tsd"
NAME="tailscale-ps4"
PACKAGE="."
TAGS=""
VERSION=""
SETS=()
MAXPROCS=""
GO_DEBUG=""
WATCHDOG=""
DEBUG_LOADER=0
STRIP=0
OUTDIR="$ROOT/out/ps4"

usage() {
  cat <<'EOF'
usage: build-ps4.sh [options]

  --godir DIR        Go module directory (default: tsd)
  --name NAME        output name, without .elf (default: tailscale-ps4)
  --package PKG      Go package inside the module (default: .)
  --tags TAGS        extra Go build tags; ps4 is always added
  --version VERSION  sets main.version with -ldflags -X
  --set KEY=VALUE    sets another Go variable with -ldflags -X (repeatable)
  --maxprocs N       sets GOMAXPROCS in the launcher (default: 4)
  --go-debug VALUE   sets GODEBUG in the launcher
  --watchdog SEC     test builds: kill the process after SEC seconds
  --debug-loader     print loader details and early crash registers
  --strip            strip symbols (default: keep them)
  --out DIR          output directory (default: out/ps4)

Environment:
  PS4_PAYLOAD_SDK    path to ps4-payload-sdk (required)
  PS4_CC             compiler wrapper (default: $PS4_PAYLOAD_SDK/bin/orbis-clang)
  GO                 go command (default: $GOROOT/bin/go, then go)
  GOROOT             patched Go tree (recommended)
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --godir) GODIR="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --package) PACKAGE="$2"; shift 2 ;;
    --tags) TAGS="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --set) SETS+=("-X" "$2"); shift 2 ;;
    --maxprocs) MAXPROCS="$2"; shift 2 ;;
    --go-debug) GO_DEBUG="$2"; shift 2 ;;
    --watchdog) WATCHDOG="$2"; shift 2 ;;
    --debug-loader) DEBUG_LOADER=1; shift ;;
    --strip) STRIP=1; shift ;;
    --out) OUTDIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "${PS4_PAYLOAD_SDK:-}" ]; then
  echo "PS4_PAYLOAD_SDK is not set" >&2
  exit 2
fi

if [ ! -x "$PS4_PAYLOAD_SDK/bin/orbis-clang" ]; then
  echo "no compiler wrapper at $PS4_PAYLOAD_SDK/bin/orbis-clang" >&2
  exit 2
fi

if [ -n "${GO:-}" ]; then
  GO_BIN="$GO"
elif [ -n "${GOROOT:-}" ] && [ -x "$GOROOT/bin/go" ]; then
  GO_BIN="$GOROOT/bin/go"
elif command -v go >/dev/null 2>&1; then
  GO_BIN="$(command -v go)"
else
  echo "no go command; set GO or GOROOT" >&2
  exit 2
fi

CC="${PS4_CC:-$PS4_PAYLOAD_SDK/bin/orbis-clang}"
mkdir -p "$OUTDIR"
BIN="$OUTDIR/$NAME.bin"
ELF="$OUTDIR/$NAME.elf"

if [ -n "$TAGS" ]; then
  GO_TAGS="$TAGS,ps4"
else
  GO_TAGS="ps4"
fi

LDFLAGS=()
if [ "$STRIP" -eq 1 ]; then
  LDFLAGS+=("-s" "-w")
fi
if [ -n "$VERSION" ]; then
  LDFLAGS+=("-X" "main.version=$VERSION")
fi
if [ ${#SETS[@]} -gt 0 ]; then
  LDFLAGS+=("${SETS[@]}")
fi

echo "==> go build ($GODIR -> $BIN)"
GO_ARGS=(build -buildmode=pie -trimpath -tags "$GO_TAGS" -o "$BIN")
if [ ${#LDFLAGS[@]} -gt 0 ]; then
  GO_ARGS+=("-ldflags" "${LDFLAGS[*]}")
fi
GO_ARGS+=("$PACKAGE")
(
  cd "$ROOT/$GODIR"
  GOOS=freebsd GOARCH=amd64 CGO_ENABLED=0 GOTOOLCHAIN=local \
    "$GO_BIN" "${GO_ARGS[@]}"
)

CCARGS=(
  -O2 -Wall
  "-DGO_IMAGE=\"$BIN\""
  "-DPROCESS_NAME=\"$NAME.elf\""
  -DPLATFORM_PS4
  "-I$ROOT/launcher"
)
if [ "$DEBUG_LOADER" -eq 1 ]; then
  CCARGS+=(-DGOLOAD_DEBUG)
fi
if [ -n "$WATCHDOG" ]; then
  CCARGS+=("-DGOLOAD_WATCHDOG=$WATCHDOG")
fi
if [ -n "$MAXPROCS" ]; then
  CCARGS+=("-DGO_MAXPROCS=\"$MAXPROCS\"")
fi
if [ -n "$GO_DEBUG" ]; then
  CCARGS+=("-DGO_DEBUG=\"$GO_DEBUG\"")
fi

echo "==> C launcher ($ELF)"
"$CC" "${CCARGS[@]}" -o "$ELF" \
  "$ROOT/launcher/main.c" \
  "$ROOT/launcher/goload.c" \
  "$ROOT/launcher/homeicon.c" \
  "$ROOT/launcher/platform_ps4.c" \
  "$ROOT/launcher/report.c"

if [ "$STRIP" -eq 1 ]; then
  STRIP_BIN="${PS4_STRIP:-$PS4_PAYLOAD_SDK/bin/orbis-strip}"
  if [ -x "$STRIP_BIN" ]; then
    "$STRIP_BIN" --strip-all "$ELF"
  fi
fi

size="$(stat -c %s "$ELF" 2>/dev/null || stat -f %z "$ELF")"
printf 'built %s (%s bytes)\n' "$ELF" "$size"
printf 'send: socat -t 60 - TCP:<ps4>:%s < %s\n' "${PS4_PORT:-9021}" "$ELF"
