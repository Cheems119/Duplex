# Build the patched Windows engine with Cygwin GCC 14.4 and Cygwin 3.6.12.
param([string]$CygwinRoot)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
if (!$CygwinRoot) {
    $CygwinRoot = Join-Path (& "$PSScriptRoot/../tool-root.ps1") 'cygwin-build/root'
}
$bin = (Resolve-Path "$CygwinRoot/bin").Path
$compiler = Get-Content "$CygwinRoot/etc/setup/installed.db"
if (!($compiler -match '^gcc-core gcc-core-14\.4\.0-1\.') -or
    !($compiler -match '^cygwin cygwin-3\.6\.12-1\.')) {
    throw 'Expected Cygwin 3.6.12-1 and GCC 14.4.0-1.'
}

$archive = "$root/.tools/iperf.tar.gz"
$src = "$root/.tools/iperf-windows-src"
$out = "$root/.tools/iperf-windows"
New-Item -ItemType Directory -Force "$root/.tools", $src, $out | Out-Null
if (!(Test-Path $archive)) {
    curl.exe -fsSL --retry 3 https://downloads.es.net/pub/iperf/iperf-3.21.tar.gz -o $archive
    if ($LASTEXITCODE) { throw 'Unable to fetch iperf 3.21.' }
}
if ((Get-FileHash $archive).Hash -ne '656E4405EBD620121DE7CECA3EAF43A88F79EA1B857D041A6A0B1314801ACDD8') {
    throw 'Unexpected libiperf source.'
}
tar.exe -xf $archive -C $src --strip-components 1
if ($LASTEXITCODE) { throw 'Unable to extract iperf source.' }
Copy-Item "$PSScriptRoot/iperf_udp_windows.c", "$PSScriptRoot/iperf_udp_windows.h" "$src/src"
Copy-Item "$PSScriptRoot/compile.sh" $src

Push-Location $src
try {
    git apply --check "$PSScriptRoot/iperf-3.21-windows.patch"
    if ($LASTEXITCODE) { throw 'Unexpected libiperf files for the Windows patch.' }
    git apply "$PSScriptRoot/iperf-3.21-windows.patch"
    if ($LASTEXITCODE) { throw 'Unable to apply Windows UDP patch.' }
    & "$PSScriptRoot/../cooperative-engine.ps1" -Source "$src/src"
    & "$bin/bash.exe" --noprofile --norc ./compile.sh
    if ($LASTEXITCODE) { throw 'Windows iperf3 build failed.' }
    Copy-Item 'iperf3.exe', "$bin/cygwin1.dll" $out
}
finally {
    Pop-Location
}
Get-FileHash "$out/iperf3.exe", "$out/cygwin1.dll"
