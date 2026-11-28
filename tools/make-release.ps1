# Build the files of a release into out\release-<version>:
#   tailscale-<version>.elf          the PS5 payload
#   tailscale-<version>.elf.sig      its signature
#   tailscale-ps4-<version>.elf      the PS4 payload
#   tailscale-ps4-<version>.elf.sig  its signature
#   SHA256SUMS.txt
#
#   .\tools\make-release.ps1 -Version 1.2.3
#   .\tools\make-release.ps1 -Version 1.2.3 -Platforms ps5
#   .\tools\make-release.ps1 -Version 1.2.3 -PS4Elf .\tailscale-ps4-1.2.3.elf
#
# The PS5 key is the existing release key. The PS4 key is separate, by default
# ~/.ps4-tailscale/release-signing.key; -PS4SigningKey or TS_SIGNING_KEY names
# another file. The owner of the release keys runs this script.
param(
    [Parameter(Mandatory = $true)][string]$Version,
    [ValidateSet('all', 'ps5', 'ps4')][string]$Platforms = 'all',
    # Sign an already-built PS4 payload instead of building one here. Use a
    # file built from the commit being released, and check its SHA-256.
    [string]$PS4Elf = '',
    [string]$PS4SigningKey = '',
    [string]$PS5SigningKey = '',
    # Also write the PS5 payload and its signature under the plain names
    # tailscale.elf and tailscale.elf.sig, which is what the Install button of
    # 0.6.0 looks for. The PS4 build never accepts those names.
    [switch]$PlainName
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'env.ps1')
$GoTool = if ($GoExe -and (Test-Path $GoExe)) { $GoExe } else { 'go' }

if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "version must look like 1.2.3, not '$Version'" }
if ($Platforms -eq 'ps4' -and $PlainName) { throw '-PlainName is for the PS5 payload only' }
if ($PS4Elf -and $Platforms -eq 'ps5') { throw '-PS4Elf needs -Platforms all or ps4' }

if ($Platforms -in @('all', 'ps4')) {
    $ps4Source = Join-Path $DevRoot 'tsd\platform_ps4.go'
    if (Select-String -Path $ps4Source -SimpleMatch 'PLACEHOLDER_KEY' -Quiet) {
        throw 'platform_ps4.go still has the PS4 release key placeholder; the owner must put the real public key there first'
    }
    # A second guard in case the marker was removed but the key was not.
    $ps4PlaceholderKey = 'placeholder'
    if (Select-String -Path $ps4Source -SimpleMatch $ps4PlaceholderKey -Quiet) {
        throw 'platform_ps4.go still has the placeholder PS4 public key; replace it with the owner key'
    }
}

$rel = Join-Path $DevRoot "out\release-$Version"
New-Item -ItemType Directory -Force $rel | Out-Null

function Invoke-SignRelease {
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [Parameter(Mandatory = $true)][string]$SourceFile,
        [string]$KeyPath = ''
    )
    Push-Location (Join-Path $DevRoot 'tsd')
    $oldTS = $env:TS_SIGNING_KEY
    $oldPS5 = $env:PS5TS_SIGNING_KEY
    try {
        if ($KeyPath) {
            $env:TS_SIGNING_KEY = $KeyPath
            Remove-Item Env:PS5TS_SIGNING_KEY -ErrorAction SilentlyContinue
        } else {
            Remove-Item Env:TS_SIGNING_KEY -ErrorAction SilentlyContinue
        }
        & $GoTool run ./cmd/signrelease sign -version $Version -file $File | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'signing failed' }
        & $GoTool run ./cmd/signrelease verify -file $File | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'the signature does not verify' }
        $pub = (& $GoTool run ./cmd/signrelease pubkey).Trim()
        if ($LASTEXITCODE -ne 0) { throw 'reading the signing key failed' }
        if (-not (Select-String -Path $SourceFile -SimpleMatch $pub -Quiet)) {
            throw "$SourceFile does not have this machine's public key ($pub)"
        }
        return $pub
    } finally {
        if ($null -eq $oldTS) { Remove-Item Env:TS_SIGNING_KEY -ErrorAction SilentlyContinue }
        else { $env:TS_SIGNING_KEY = $oldTS }
        if ($null -eq $oldPS5) { Remove-Item Env:PS5TS_SIGNING_KEY -ErrorAction SilentlyContinue }
        else { $env:PS5TS_SIGNING_KEY = $oldPS5 }
        Pop-Location
    }
}

$files = @()

if ($Platforms -in @('all', 'ps5')) {
    & (Join-Path $PSScriptRoot 'build-payload.ps1') -GoDir tsd -Name tailscale -Version $Version -HomeIcon
    $name = "tailscale-$Version.elf"
    $elf = Join-Path $rel $name
    Copy-Item (Join-Path $DevRoot 'out\tailscale.elf') $elf -Force
    Invoke-SignRelease -File $elf -SourceFile 'platform_ps5.go' -KeyPath $PS5SigningKey | Out-Null
    $files += Get-Item $elf
}

if ($Platforms -in @('all', 'ps4')) {
    if (-not $PS4SigningKey) {
        $PS4SigningKey = Join-Path $HOME '.ps4-tailscale/release-signing.key'
    }
    if (-not (Test-Path $PS4SigningKey)) {
        throw "no PS4 signing key at $PS4SigningKey; pass -PS4SigningKey"
    }

    $name = "tailscale-ps4-$Version.elf"
    $elf = Join-Path $rel $name
    if ($PS4Elf) {
        if (-not (Test-Path $PS4Elf)) { throw "no prebuilt PS4 payload at $PS4Elf" }
        Copy-Item $PS4Elf $elf -Force
    } else {
        & (Join-Path $PSScriptRoot 'build-payload.ps1') -Platform ps4 -GoDir tsd -Name tailscale-ps4 -Version $Version
        Copy-Item (Join-Path $DevRoot 'out\ps4\tailscale-ps4.elf') $elf -Force
    }
    Invoke-SignRelease -File $elf -SourceFile 'platform_ps4.go' -KeyPath $PS4SigningKey | Out-Null
    $files += Get-Item $elf
}

$sums = ''
foreach ($f in $files) {
    $hash = (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower()
    $sums += "$hash  $($f.Name)`n"
}
if ($PlainName) {
    # The same bytes, so the same signature is valid for both.
    $src = Join-Path $rel "tailscale-$Version.elf"
    Copy-Item $src (Join-Path $rel 'tailscale.elf') -Force
    Copy-Item "$src.sig" (Join-Path $rel 'tailscale.elf.sig') -Force
    $hash = (Get-FileHash $src -Algorithm SHA256).Hash.ToLower()
    $sums += "$hash  tailscale.elf`n"
}
[IO.File]::WriteAllText((Join-Path $rel 'SHA256SUMS.txt'), $sums)

Get-ChildItem $rel | Select-Object Name, Length | Format-Table -AutoSize
Write-Host "release files are in $rel"
