# Source this file to get the PS5 cross-build helpers on macOS and Linux.
#   . ./tools/env.sh

_ps5_env_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_ROOT="$(cd "${_ps5_env_dir}/.." && pwd)"
SDK_ROOT="${PS5_PAYLOAD_SDK:-${DEV_ROOT}/toolchain/ps5-payload-sdk}"
GO_ROOT="${PS5_GOROOT:-${DEV_ROOT}/goroot}"

_ps5_find_llvm() {
  local brew_llvm="" brew_lld="" ver=""

  if [[ -n "${CLANG:-}" ]] && command -v "${CLANG}" >/dev/null 2>&1; then
    CLANG="$(command -v "${CLANG}")"
    LLVM_BIN="$(cd "$(dirname "${CLANG}")" && pwd)"
  elif [[ -x "${DEV_ROOT}/toolchain/llvm/bin/clang" ]]; then
    LLVM_BIN="${DEV_ROOT}/toolchain/llvm/bin"
    CLANG="${LLVM_BIN}/clang"
  elif [[ -n "${LLVM_CONFIG:-}" ]] && command -v "${LLVM_CONFIG}" >/dev/null 2>&1; then
    LLVM_CONFIG="$(command -v "${LLVM_CONFIG}")"
    LLVM_BIN="$("${LLVM_CONFIG}" --bindir)"
    CLANG="${LLVM_BIN}/clang"
  else
    if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
      brew_llvm="$(brew --prefix llvm 2>/dev/null || true)"
      if [[ -n "${brew_llvm}" && -x "${brew_llvm}/bin/clang" ]]; then
        LLVM_BIN="${brew_llvm}/bin"
        CLANG="${LLVM_BIN}/clang"
      fi
    fi
    if [[ -z "${CLANG:-}" ]]; then
      for ver in 23 22 21 20 19 18 ""; do
        local cand="clang${ver:+-${ver}}"
        if command -v "${cand}" >/dev/null 2>&1; then
          CLANG="$(command -v "${cand}")"
          LLVM_BIN="$(cd "$(dirname "${CLANG}")" && pwd)"
          break
        fi
      done
    fi
  fi

  if [[ -z "${CLANG:-}" || ! -x "${CLANG}" ]]; then
    echo "env.sh: clang not found (set CLANG or LLVM_CONFIG, or install LLVM 20+)" >&2
    return 1
  fi

  if [[ -z "${LLVM_CONFIG:-}" ]]; then
    if [[ -x "${LLVM_BIN}/llvm-config" ]]; then
      LLVM_CONFIG="${LLVM_BIN}/llvm-config"
    else
      for ver in 23 22 21 20 19 18 ""; do
        local lc="llvm-config${ver:+-${ver}}"
        if command -v "${lc}" >/dev/null 2>&1; then
          LLVM_CONFIG="$(command -v "${lc}")"
          break
        fi
      done
    fi
  fi

  LLD_BIN=""
  if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
    brew_lld="$(brew --prefix lld 2>/dev/null || true)"
    if [[ -n "${brew_lld}" && -d "${brew_lld}/bin" ]]; then
      LLD_BIN="${brew_lld}/bin"
    fi
  fi

  export LLVM_BIN CLANG LLD_BIN
  if [[ -n "${LLVM_CONFIG:-}" ]]; then
    export LLVM_CONFIG
  fi
}

_ps5_find_llvm || return 1 2>/dev/null || exit 1

export PS5_PAYLOAD_SDK="${SDK_ROOT}"

# Compile and link C sources into a PS5 payload ELF (same flags as tools/env.ps1
# and the SDK's prospero-clang wrapper).
ps5_cc() {
  local clang_major="" crt_args=()
  local tool_path="${SDK_ROOT}/bin:${LLVM_BIN}"
  if [[ -n "${LLD_BIN:-}" ]]; then
    tool_path="${tool_path}:${LLD_BIN}"
  fi

  # clang >= 20 links the crt objects itself via SCE_PROSPERO_SDK_DIR;
  # older clang versions need crt1.o passed explicitly.
  clang_major="$("${CLANG}" --version | sed -nE 's/.*version ([0-9]+)\..*/\1/p' | head -n 1)"
  if [[ -n "${clang_major}" && "${clang_major}" -lt 20 ]]; then
    crt_args=("${SDK_ROOT}/target/lib/crt1.o")
  fi

  PATH="${tool_path}:${PATH}" \
  SCE_PROSPERO_SDK_DIR="${SDK_ROOT}" \
  "${CLANG}" \
    --start-no-unused-arguments \
    -target x86_64-sie-ps5 \
    -fvisibility-nodllstorageclass=default \
    -isysroot "${SDK_ROOT}" \
    -isystem "${SDK_ROOT}/target/include" \
    -L "${SDK_ROOT}/target/lib" \
    -fno-stack-protector -fno-plt -femulated-tls \
    -lc \
    --end-no-unused-arguments \
    "$@" \
    --start-no-unused-arguments \
    --sysroot "${SDK_ROOT}" \
    -Wl,--hash-style=gnu \
    ${crt_args[@]+"${crt_args[@]}"} \
    -lkernel_web -lSceLibcInternal -lSceNet \
    --end-no-unused-arguments
}

# Run the patched Go toolchain for the PS5 (FreeBSD/amd64 ABI).
ps5_go() {
  local gotmp="${GOTMPDIR:-${DEV_ROOT}/.gotmp}"
  local gocache="${GOCACHE:-${DEV_ROOT}/.gocache}"
  mkdir -p "${gotmp}" "${gocache}"
  GOROOT="${GO_ROOT}" \
  GOOS=freebsd \
  GOARCH=amd64 \
  CGO_ENABLED=0 \
  GOTOOLCHAIN=local \
  GOTMPDIR="${gotmp}" \
  GOCACHE="${gocache}" \
  "${GO_ROOT}/bin/go" "$@"
}
