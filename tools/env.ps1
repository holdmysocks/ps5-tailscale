# Dot-source this file to get the console cross-build helpers.
#   . .\tools\env.ps1
#   . .\tools\env.ps1 -Platform ps4
#
# The PS5 and PS4 SDKs live side by side under toolchain\. The patched Go tree
# is shared; only the compiler target, SDK headers and build tag differ.

param(
    [ValidateSet('ps5', 'ps4')][string]$Platform = 'ps5'
)

$script:ConsolePlatform = $Platform
$script:DevRoot = Split-Path -Parent $PSScriptRoot
if ($Platform -eq 'ps4') {
    $script:SdkRoot = Join-Path $DevRoot 'toolchain\ps4-payload-sdk'
} else {
    $script:SdkRoot = Join-Path $DevRoot 'toolchain\ps5-payload-sdk'
}
$script:LlvmBin = Join-Path $DevRoot 'toolchain\llvm\bin'
$script:GoRoot = Join-Path $DevRoot 'goroot'

# Windows PowerShell and PowerShell Core on Linux/macOS use different
# executable suffixes and PATH separators. Keep the same scripts usable in
# both without making the Windows path the only one that works.
$script:ExeSuffix = if ([IO.Path]::DirectorySeparatorChar -eq '\') { '.exe' } else { '' }
$script:ClangExe = Join-Path $LlvmBin ("clang" + $ExeSuffix)
$script:GoExe = Join-Path $GoRoot ("bin/go" + $ExeSuffix)

# clang >= 20 links the target's crt objects itself. Older compilers need
# crt1.o on the command line; the PS5 branch below adds it when needed.
$script:ClangMajor = 0
if (Test-Path $ClangExe) {
    $clangVersionLine = (& $ClangExe --version 2>$null | Select-Object -First 1)
    if ($clangVersionLine -match 'clang version (\d+)') {
        $script:ClangMajor = [int]$Matches[1]
    }
}

if ($Platform -eq 'ps4') {
    $env:PS4_PAYLOAD_SDK = $SdkRoot
} else {
    $env:PS5_PAYLOAD_SDK = $SdkRoot
}
if ($env:PATH -notlike "*$LlvmBin*") {
    # The SDK ships host tools in bin/ on POSIX and in win/ on Windows, e.g.
    # prospero-lld.exe, so both have to be reachable from PATH.
    $sdkTools = @($LlvmBin, (Join-Path $SdkRoot 'win'), (Join-Path $SdkRoot 'bin'), $SdkRoot)
    $env:PATH = (($sdkTools + $env:PATH) -join [IO.Path]::PathSeparator)
}

# Compile and link C sources into a console payload ELF. The PS5 flags are the
# same as the SDK's prospero-clang wrapper; the PS4 flags are the same as
# orbis-clang, with crt1.o passed explicitly because this is not a wrapper.
function Invoke-PS5CC {
    # Plain $args on purpose: a param() block would make PowerShell try to bind
    # compiler flags such as -o to common parameters.
    $CcArgs = $args
    if ($ConsolePlatform -eq 'ps4') {
        $env:PS4_PAYLOAD_SDK = $SdkRoot
        & $ClangExe `
            --start-no-unused-arguments `
            -target x86_64-scie-ps4 `
            -fvisibility-nodllstorageclass=default `
            -isysroot $SdkRoot `
            -isystem (Join-Path $SdkRoot 'target/include') `
            -L (Join-Path $SdkRoot 'target/lib') `
            -fno-stack-protector -fno-plt -femulated-tls `
            -lc `
            --end-no-unused-arguments `
            @CcArgs `
            --start-no-unused-arguments `
            --sysroot $SdkRoot `
            (Join-Path $SdkRoot 'target/lib/crt1.o') `
            -lkernel_web -lSceLibcInternal -lSceNet `
            --end-no-unused-arguments
    } else {
        # clang >= 20 links the crt objects itself and finds them through this
        # variable. Older clang needs crt1.o passed explicitly.
        $env:SCE_PROSPERO_SDK_DIR = $SdkRoot
        $ps5Crt = @()
        if ($ClangMajor -lt 20) {
            $ps5Crt = @((Join-Path $SdkRoot 'target/lib/crt1.o'))
        }
        & $ClangExe `
            --start-no-unused-arguments `
            -target x86_64-sie-ps5 `
            -fvisibility-nodllstorageclass=default `
            -isysroot $SdkRoot `
            -isystem (Join-Path $SdkRoot 'target/include') `
            -L (Join-Path $SdkRoot 'target/lib') `
            -fno-stack-protector -fno-plt -femulated-tls `
            -lc `
            --end-no-unused-arguments `
            @CcArgs `
            --start-no-unused-arguments `
            --sysroot $SdkRoot `
            @ps5Crt `
            '-Wl,--hash-style=gnu' `
            -lkernel_web -lSceLibcInternal -lSceNet `
            --end-no-unused-arguments
    }
    if ($LASTEXITCODE -ne 0) { throw "clang failed ($LASTEXITCODE)" }
}

# Run the patched Go toolchain for a console (FreeBSD/amd64 ABI).
function Invoke-PS5Go {
    $GoArgs = $args
    $old = @{ GOROOT = $env:GOROOT; GOOS = $env:GOOS; GOARCH = $env:GOARCH; CGO_ENABLED = $env:CGO_ENABLED
              GOTOOLCHAIN = $env:GOTOOLCHAIN; GOTMPDIR = $env:GOTMPDIR; GOCACHE = $env:GOCACHE; GOFLAGS = $env:GOFLAGS }
    try {
        $env:GOROOT = $GoRoot
        $env:GOOS = 'freebsd'
        $env:GOARCH = 'amd64'
        $env:CGO_ENABLED = '0'
        $env:GOTOOLCHAIN = 'local'
        $env:GOTMPDIR = Join-Path $DevRoot '.gotmp'
        $env:GOCACHE = Join-Path $DevRoot '.gocache'
        New-Item -ItemType Directory -Force $env:GOTMPDIR, $env:GOCACHE | Out-Null
        & $GoExe @GoArgs
        if ($LASTEXITCODE -ne 0) { throw "go failed ($LASTEXITCODE)" }
    } finally {
        foreach ($k in $old.Keys) { Set-Item "env:$k" $old[$k] }
    }
}
