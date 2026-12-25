# Requires the Android integration test APK and a single selected, authorized device.
param([string]$Adb="adb.exe",[string]$Apk="app/build/app/outputs/flutter-apk/app-debug.apk")
$ErrorActionPreference='Stop'
$pkg='dev.iperfgui.iperf_gui'
function Start-TestActivity { & $Adb shell am start -W -n "$pkg/.MainActivity" |Out-Null }
& $Adb install -r -t $Apk
if($LASTEXITCODE){throw 'Install failed'}
$peer=Start-Process -FilePath (Get-Command iperf3.exe).Source -ArgumentList '-s','-B','127.0.0.1','-p','45301' -WindowStyle Hidden -PassThru
$mapped=$false
$forwarded=$false
$worker="/data/local/tmp/iperf-gui-check-$PID"
$workerLog="$worker.log"
try{
 Start-Sleep -Milliseconds 450
 if($peer.HasExited){throw 'Peer port busy'}
 & $Adb reverse --no-rebind tcp:45301 tcp:45301
 if($LASTEXITCODE){throw 'Reverse mapping failed'}
 $mapped=$true
 & $Adb forward --no-rebind tcp:45302 tcp:45302
 if($LASTEXITCODE){throw 'Forward mapping failed'}
 $forwarded=$true
 & $Adb push 'app/android/app/src/main/jniLibs/arm64-v8a/libiperf_worker.so' $worker
 if($LASTEXITCODE){throw 'Cannot stage the Android UDP peer'}
 & $Adb shell chmod 700 $worker
 if($LASTEXITCODE){throw 'Cannot prepare the Android UDP peer'}
 & $Adb shell "$worker -s -B 127.0.0.1 -p 45303 > $workerLog 2>&1 </dev/null &"
 $workerReady=$false
 for($i=0;$i -lt 20;$i++){
   & $Adb shell grep -q '^LISTENING' $workerLog 2>$null
   if(!$LASTEXITCODE){$workerReady=$true;break}
   Start-Sleep -Milliseconds 150
 }
 if(!$workerReady){throw 'Android UDP peer failed to listen on 45303'}
 Start-TestActivity
 $appId=(& $Adb shell pidof $pkg).Trim()
 $end=(Get-Date).AddSeconds(240)
 $tested=$false
 $paused=$false
 $count=0
 while((Get-Date) -lt $end){
   $log=& $Adb shell run-as $pkg cat files/device-check.txt 2>$null
   $events=@($log|Select-String 'DEVICE_CHECK|EXCEPTION CAUGHT|Unhandled Exception|Some tests failed|All tests passed')
   $events|Select-Object -Skip $count|ForEach-Object Line
   $count=$events.Count
   if($events -match 'EXCEPTION CAUGHT|Unhandled Exception|Some tests failed'){ $log|Select-Object -Last 55; throw 'Test failed' }
   if(!$tested -and ($events -match 'DEVICE_CHECK LISTENING')){
     $tested=$true
     & iperf3.exe -c 127.0.0.1 -p 45302 -R -t 3 --json-stream --forceflush|ForEach-Object { $v=$_|ConvertFrom-Json; if($v.event -eq 'end'){"server received bps $($v.data.sum_received.bits_per_second)"} }
   }
   if(!$paused -and ($events -match 'DEVICE_CHECK BACKGROUND')){
     $paused=$true
     & $Adb shell input keyevent KEYCODE_HOME
     Start-Sleep -Seconds 2
     Start-TestActivity
   }
   if($events -match 'DEVICE_CHECK PASSED'){return}
   Start-Sleep -Milliseconds 350
 }
 $log|Select-String 'flutter|AndroidRuntime' |Select-Object -Last 20|ForEach-Object Line
 throw 'Timed out'
}finally{
 & $Adb shell "pkill -f '^$worker -s'; rm -f $worker $workerLog"
 if($mapped){& $Adb reverse --remove tcp:45301}
 if($forwarded){& $Adb forward --remove tcp:45302}
 if(!$peer.HasExited){$peer.Kill();$peer.WaitForExit()}
}
