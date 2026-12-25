# Run after flutter build windows --release from a Visual Studio C++ desktop machine.
param([ValidatePattern('^Duplex-Windows-x64(?:-[0-9.]+)?$')][string]$BundleName='Duplex-Windows-x64')
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$release=Join-Path $root 'app/build/windows/x64/runner/Release'
$dist=Join-Path $root 'dist'
$bundle=Join-Path $dist $BundleName
if (!(Test-Path "$release/Duplex.exe")) {throw 'Build the Windows release first.'}
if (Test-Path $bundle) {throw 'Archive or rename the previous bundle before packaging.'}
New-Item -ItemType Directory -Force $dist | Out-Null
New-Item -ItemType Directory -Path $bundle | Out-Null
# Incremental builds can leave the old runner alongside Duplex.exe.
Get-ChildItem -LiteralPath $release -Exclude 'iperf_gui.exe' |
    Copy-Item -Destination $bundle -Recurse
$locator="${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs=& $locator -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$crt=Get-ChildItem "$vs/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT" -Directory | Sort-Object FullName -Descending | Select-Object -First 1
if (!$crt) {throw 'Visual C++ x64 redistributables are missing.'}
foreach($lib in 'msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll'){
    Copy-Item -LiteralPath (Join-Path $crt.FullName $lib) -Destination $bundle
}
Copy-Item -LiteralPath "$root/verification/THIRD_PARTY.md" -Destination $bundle
Copy-Item -LiteralPath "$root/LICENSE" -Destination $bundle
Copy-Item -LiteralPath "$root/verification/使用说明.txt" -Destination $bundle
$zip="$bundle.zip"
Compress-Archive -LiteralPath $bundle -DestinationPath $zip
Get-FileHash $zip | Format-List
