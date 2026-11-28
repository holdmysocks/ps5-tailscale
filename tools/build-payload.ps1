# Build a Go program for a console and wrap it in the launcher payload.
#   .\tools\build-payload.ps1 -GoDir tsd -Name tailscale -Version 0.5.2 -HomeIcon
#   .\tools\build-payload.ps1 -Platform ps4 -GoDir tsd -Name tailscale-ps4 -Version 0.1.0
#   .\tools\build-payload.ps1 -GoDir probe-go -Name probe [-DebugLoader] [-Watchdog 120] [-Send]
param(
    [ValidateSet('ps5', 'ps4')][string]$Platform = 'ps5',
    [Parameter(Mandatory = $true)][string]$GoDir,
    [Parameter(Mandatory = $true)][string]$Name,
    [string]$Package = '.',
    [string]$Tags = '',
    [string]$Version = '',     # sets main.version in the Go program
    [string[]]$Set = @(),      # extra Go variables, e.g. -Set main.releasesAPI=http://127.0.0.1:18099/latest.json
    [string]$MaxProcs = '',    # GOMAXPROCS for the Go program (launcher default: 4)
    [string]$GoDebug = '',     # GODEBUG value baked into the launcher
    [int]$Watchdog = 0,        # test builds: kill the process after this many seconds
    [switch]$HomeIcon,         # embed the helper that adds the home screen icon on first run
    [switch]$DebugLoader,      # print loader details and early crash registers
    [switch]$Strip,            # strip the Go and launcher symbols
    [switch]$Send,
    [int]$Seconds = 60
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'env.ps1') -Platform $Platform

$out = if ($Platform -eq 'ps4') {
    Join-Path (Join-Path $DevRoot 'out') 'ps4'
} else {
    Join-Path $DevRoot 'out'
}
New-Item -ItemType Directory -Force $out | Out-Null
$bin = Join-Path $out "$Name.bin"
$elf = Join-Path $out "$Name.elf"

$ldflags = @()
if ($Strip) { $ldflags += '-s', '-w' }
if ($Version) { $ldflags += "-X main.version=$Version" }
foreach ($s in $Set) { $ldflags += "-X $s" }
if ($Platform -eq 'ps4') {
    $Tags = if ($Tags) { "$Tags,ps4" } else { 'ps4' }
}
$goArgs = @('build', '-buildmode=pie', '-trimpath', '-o', $bin)
if ($ldflags.Count -gt 0) { $goArgs += "-ldflags=$($ldflags -join ' ')" }
if ($Tags) { $goArgs += "-tags=$Tags" }
$goArgs += $Package

Push-Location (Join-Path $DevRoot $GoDir)
try { Invoke-PS5Go @goArgs } finally { Pop-Location }

$img = $bin -replace '\\', '/'
$ccArgs = @('-O2', '-Wall', "-DGO_IMAGE=`"$img`"", "-DPROCESS_NAME=`"$Name.elf`"")
if ($Platform -eq 'ps4') { $ccArgs += '-DPLATFORM_PS4' }
if ($DebugLoader) { $ccArgs += '-DGOLOAD_DEBUG' }
if ($Watchdog -gt 0) { $ccArgs += "-DGOLOAD_WATCHDOG=$Watchdog" }
if ($MaxProcs) { $ccArgs += "-DGO_MAXPROCS=`"$MaxProcs`"" }
if ($GoDebug) { $ccArgs += "-DGO_DEBUG=`"$GoDebug`"" }
if ($HomeIcon -and $Platform -eq 'ps4') {
    throw '-HomeIcon is PS5-only: the PS4 build has no home screen icon helper'
}
if ($HomeIcon) {
    # The icon helper is a payload of its own. The app installer library only
    # loads when these come with it, in this order (as in the SDK's
    # install_app sample); with libSceAppInstUtil alone the payload is never
    # started.
    $helper = Join-Path $out 'appicon.elf'
    $assets = (Join-Path $DevRoot 'appicon') -replace '\\', '/'
    Invoke-PS5CC -O2 -Wall "-DASSET_DIR=`"$assets`"" `
        -lSceIpmi -lSceAppInstUtil -lSceUserService -lSceSystemService `
        -o $helper (Join-Path $DevRoot 'appicon\main.c')
    $ccArgs += "-DICON_HELPER=`"$($helper -replace '\\', '/')`""
}
$platformSource = if ($Platform -eq 'ps4') { 'launcher\platform_ps4.c' } else { 'launcher\platform_ps5.c' }
$ccArgs += @('-o', $elf, (Join-Path $DevRoot 'launcher\main.c'), (Join-Path $DevRoot 'launcher\goload.c'),
    (Join-Path $DevRoot 'launcher\homeicon.c'), (Join-Path $DevRoot $platformSource),
    (Join-Path $DevRoot 'launcher\report.c'))
Invoke-PS5CC @ccArgs
if ($Strip) {
    $stripExe = Join-Path $LlvmBin ("llvm-strip" + $ExeSuffix)
    if (Test-Path $stripExe) {
        & $stripExe --strip-all $elf
        if ($LASTEXITCODE -ne 0) { throw 'llvm-strip failed' }
    }
}

Write-Host ("built {0} ({1:N1} MB)" -f $elf, ((Get-Item $elf).Length / 1MB))
if ($Send) {
    & (Join-Path $PSScriptRoot 'ps5send.ps1') -File $elf -Seconds $Seconds
}
