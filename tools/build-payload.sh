#!/usr/bin/env bash
# Build a Go program for the PS5 and wrap it in the launcher payload.
#   ./tools/build-payload.sh --go-dir tsd --name tailscale --version 0.7.6 --home-icon
#   ./tools/build-payload.sh --go-dir probe-go --name probe --debug-loader --watchdog 120 --send

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Usage: build-payload.sh --go-dir DIR --name NAME [options]

Options:
  --go-dir DIR         Go module directory relative to repo root (required)
  --name NAME          Output base name (required, produces out/<name>.elf)
  --package PKG        Go package to build (default: .)
  --tags TAGS          Go build tags
  --version VER        Sets main.version in the Go program
  --set KEY=VAL        Extra Go -X linker variable (repeatable)
  --max-procs N        GOMAXPROCS for the Go program (launcher default: 4)
  --go-debug VAL       GODEBUG value baked into the launcher
  --watchdog SEC       Test builds: kill the process after SEC seconds
  --home-icon          Embed the helper that adds the home screen icon on first run
  --debug-loader       Print loader details and early crash registers
  --keep-symbols       Do not strip symbols from the Go binary
  --send               Send the built payload to the console with ps5send.sh
  --seconds N          Listen timeout when --send is set (default: 60)
  -h, --help           Show this help
EOF
}

GO_DIR=""
NAME=""
PACKAGE="."
TAGS=""
VERSION=""
SET_VARS=()
MAX_PROCS=""
GO_DEBUG=""
WATCHDOG=0
HOME_ICON=0
DEBUG_LOADER=0
KEEP_SYMBOLS=0
SEND=0
SECONDS_WAIT=60

while [[ $# -gt 0 ]]; do
  case "$1" in
    --go-dir)       GO_DIR="$2"; shift 2 ;;
    --name)         NAME="$2"; shift 2 ;;
    --package)      PACKAGE="$2"; shift 2 ;;
    --tags)         TAGS="$2"; shift 2 ;;
    --version)      VERSION="$2"; shift 2 ;;
    --set)          SET_VARS+=("$2"); shift 2 ;;
    --max-procs)    MAX_PROCS="$2"; shift 2 ;;
    --go-debug)     GO_DEBUG="$2"; shift 2 ;;
    --watchdog)     WATCHDOG="$2"; shift 2 ;;
    --home-icon)    HOME_ICON=1; shift ;;
    --debug-loader) DEBUG_LOADER=1; shift ;;
    --keep-symbols) KEEP_SYMBOLS=1; shift ;;
    --send)         SEND=1; shift ;;
    --seconds)      SECONDS_WAIT="$2"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *)              echo "build-payload.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "${GO_DIR}" || -z "${NAME}" ]]; then
  echo "build-payload.sh: --go-dir and --name are required" >&2
  usage >&2
  exit 2
fi

# shellcheck source=env.sh
source "${SCRIPT_DIR}/env.sh"

OUT="${DEV_ROOT}/out"
mkdir -p "${OUT}"
BIN="${OUT}/${NAME}.bin"
ELF="${OUT}/${NAME}.elf"

LDFLAGS=()
if [[ "${KEEP_SYMBOLS}" -eq 0 ]]; then
  LDFLAGS+=("-s" "-w")
fi
if [[ -n "${VERSION}" ]]; then
  LDFLAGS+=("-X" "main.version=${VERSION}")
fi
for s in ${SET_VARS[@]+"${SET_VARS[@]}"}; do
  LDFLAGS+=("-X" "${s}")
done

GO_ARGS=("build" "-buildmode=pie" "-trimpath")
if [[ "${#LDFLAGS[@]}" -gt 0 ]]; then
  GO_ARGS+=("-ldflags=${LDFLAGS[*]}")
fi
GO_ARGS+=("-o" "${BIN}")
if [[ -n "${TAGS}" ]]; then
  GO_ARGS+=("-tags=${TAGS}")
fi
GO_ARGS+=("${PACKAGE}")

(
  cd "${DEV_ROOT}/${GO_DIR}"
  ps5_go "${GO_ARGS[@]}"
)

CC_ARGS=("-O2" "-Wall" "-DGO_IMAGE=\"${BIN}\"" "-DPROCESS_NAME=\"${NAME}.elf\"")
if [[ "${DEBUG_LOADER}" -eq 1 ]]; then
  CC_ARGS+=("-DGOLOAD_DEBUG")
fi
if [[ "${WATCHDOG}" -gt 0 ]]; then
  CC_ARGS+=("-DGOLOAD_WATCHDOG=${WATCHDOG}")
fi
if [[ -n "${MAX_PROCS}" ]]; then
  CC_ARGS+=("-DGO_MAXPROCS=\"${MAX_PROCS}\"")
fi
if [[ -n "${GO_DEBUG}" ]]; then
  CC_ARGS+=("-DGO_DEBUG=\"${GO_DEBUG}\"")
fi
if [[ "${HOME_ICON}" -eq 1 ]]; then
  # The icon helper is a payload of its own. The app installer library only
  # loads when these come with it, in this order (as in the SDK's
  # install_app sample); with libSceAppInstUtil alone the payload is never
  # started.
  HELPER="${OUT}/appicon.elf"
  ASSETS="${DEV_ROOT}/appicon"
  ps5_cc -O2 -Wall "-DASSET_DIR=\"${ASSETS}\"" \
    -lSceIpmi -lSceAppInstUtil -lSceUserService -lSceSystemService \
    -o "${HELPER}" "${DEV_ROOT}/appicon/main.c"
  CC_ARGS+=("-DICON_HELPER=\"${HELPER}\"")
fi

CC_ARGS+=(
  "-o" "${ELF}"
  "${DEV_ROOT}/launcher/main.c"
  "${DEV_ROOT}/launcher/goload.c"
  "${DEV_ROOT}/launcher/homeicon.c"
  "${DEV_ROOT}/launcher/report.c"
)
ps5_cc "${CC_ARGS[@]}"

SIZE_BYTES="$(wc -c < "${ELF}" | tr -d ' ')"
awk -v f="${ELF}" -v b="${SIZE_BYTES}" 'BEGIN { printf "built %s (%.1f MB)\n", f, b / 1048576.0 }'

if [[ "${SEND}" -eq 1 ]]; then
  "${SCRIPT_DIR}/ps5send.sh" --file "${ELF}" --seconds "${SECONDS_WAIT}"
fi
