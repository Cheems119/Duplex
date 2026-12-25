param(
    [Parameter(Mandatory)][string]$WlanAddress,
    [string]$Adb = 'adb.exe',
    [string]$TestApk = 'app/build/app/outputs/flutter-apk/app-debug.apk',
    [Parameter(Mandatory)][string]$RestoreApk
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$serverLog = "$root/.tools/udp-wifi-server.log"
$serverErr = "$root/.tools/udp-wifi-server-err.log"
$clientLog = "$root/.tools/udp-wifi-client.log"
$package = 'dev.iperfgui.iperf_gui'
$testApkPath = (Resolve-Path $TestApk).Path
$restoreApkPath = (Resolve-Path $RestoreApk).Path
$testProcess = $null
$installed = $false

. "$root/tools/environment.ps1"
Push-Location "$root/rust"
try {
    $messages = cargo test --locked --offline -p iperf-core --test server --no-run --message-format=json
    if ($LASTEXITCODE) { throw 'Could not build the Windows server test.' }
    $testExe = $messages | ForEach-Object { ConvertFrom-Json -InputObject $_ } |
        Where-Object { $_.reason -eq 'compiler-artifact' -and $_.target.name -eq 'server' } |
        Select-Object -ExpandProperty executable -Last 1
    if (!$testExe) { throw 'Windows server test executable missing.' }
    Copy-Item "$root/.tools/iperf-windows/iperf3.exe", "$root/.tools/iperf-windows/cygwin1.dll" (Split-Path $testExe)
}
finally {
    Pop-Location
}

$env:IPERF_WIFI_HOST = $WlanAddress
try {
    $testCommand = @{
        FilePath = $testExe
        ArgumentList = '--ignored','--exact','wifi_server','--nocapture'
        RedirectStandardOutput = $serverLog
        RedirectStandardError = $serverErr
        WindowStyle = 'Hidden'
        PassThru = $true
    }
    $testProcess = Start-Process @testCommand
    $ready = $false
    for ($i = 0; $i -lt 40; $i++) {
        if ($testProcess.HasExited) { break }
        if (Select-String -Path $serverLog -Pattern '^WIFI_READY' -Quiet) {
            $ready = $true
            break
        }
        Start-Sleep -Milliseconds 250
    }
    if (!$ready) { throw 'Windows listener did not start.' }

    & $Adb install -r -t $testApkPath
    if ($LASTEXITCODE) { throw 'Could not install the Android Wi-Fi test APK.' }
    $installed = $true
    & $Adb shell run-as $package rm -f files/wifi-check.txt
    & $Adb shell am start -W -n "$package/.MainActivity" | Out-Null
    if ($LASTEXITCODE) { throw 'Could not start the Wi-Fi test APK.' }

    $deadline = (Get-Date).AddSeconds(105)
    $androidPassed = $false
    while ((Get-Date) -lt $deadline) {
        $log = & $Adb shell run-as $package cat files/wifi-check.txt 2>$null
        if ($LASTEXITCODE -eq 0) {
            Set-Content -LiteralPath $clientLog -Value $log -Encoding UTF8
            if ($log -match 'EXCEPTION CAUGHT|Some tests failed') {
                throw 'Android Wi-Fi case failed.'
            }
            if ($log -match '^WIFI_CLIENT_PASSED') {
                $androidPassed = $true
                break
            }
        }
        if ($testProcess.HasExited -and $testProcess.ExitCode -ne 0) {
            throw 'Windows server test exited before the phone completed.'
        }
        Start-Sleep -Milliseconds 350
    }
    if (!$androidPassed) { throw 'Android Wi-Fi test timed out.' }
    if (!$testProcess.WaitForExit(7000) -or $testProcess.ExitCode -ne 0 -or
        !(Select-String -Path $serverLog -Pattern '^WIFI_SERVER_PASSED' -Quiet)) {
        throw 'Windows server did not pass all three Wi-Fi sessions.'
    }
}
finally {
    if ($testProcess -and !$testProcess.HasExited) {
        $testProcess.Kill()
        $testProcess.WaitForExit()
    }
    foreach ($logFile in $serverLog, $serverErr, $clientLog) {
        if (Test-Path $logFile) { Get-Content $logFile -Tail 25 }
    }
    if ($installed) {
        & $Adb shell run-as $package rm -f files/wifi-check.txt
        & $Adb install -r $restoreApkPath
        if ($LASTEXITCODE) { throw 'Could not restore the normal Android APK.' }
        & $Adb shell am start -W -n "$package/.MainActivity" | Out-Null
    }
}
