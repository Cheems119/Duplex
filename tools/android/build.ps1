param([string]$Ndk,[switch]$WorkerOnly)
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot/../..").Path
if(!$Ndk){$Ndk=Join-Path (& "$PSScriptRoot/../tool-root.ps1") 'android-ndk-r27'}
if((Get-Content "$Ndk/source.properties" -Raw) -notmatch '27\.0\.12077973'){throw 'Expected Android NDK r27'}
$clang="$Ndk/toolchains/llvm/prebuilt/windows-x86_64/bin/clang.exe"
$out="$root/app/android/app/src/main/jniLibs/arm64-v8a"
$src="$root/.tools/iperf-3.21/src"
$tar="$root/.tools/iperf.tar.gz"
New-Item -ItemType Directory -Force "$root/.tools",$out|Out-Null
if(!(Test-Path $tar)){curl.exe -fsSL --retry 3 https://downloads.es.net/pub/iperf/iperf-3.21.tar.gz -o $tar}
if((Get-FileHash $tar).Hash -ne "656E4405EBD620121DE7CECA3EAF43A88F79EA1B857D041A6A0B1314801ACDD8"){throw 'Unexpected libiperf source'}
tar.exe -xf $tar -C "$root/.tools"
Copy-Item "$PSScriptRoot/iperf_config.h" $src -Force
Set-Content "$src/version.h" '#define IPERF_VERSION "3.21"' -Encoding ascii
# Report listen success from the engine itself. Android restricts /proc/net.
& "$PSScriptRoot/../cooperative-engine.ps1" -Source $src -Android
$units='main cjson iperf_api iperf_error iperf_auth iperf_client_api iperf_locale iperf_server_api iperf_tcp iperf_udp iperf_sctp iperf_util iperf_time iperf_pthread dscp net tcp_info timer units'.Split(' ') | ForEach-Object {"$src/$_.c"}
& $clang '--target=aarch64-linux-android24' -O2 -fPIE -pie '-Wl,-z,max-page-size=16384' '-Wl,-z,relro,-z,now' -D_GNU_SOURCE -I $src @units -lm -o "$out/libiperf_worker.so"
if($LASTEXITCODE){throw 'libiperf build failed'}
if($WorkerOnly){return}
Push-Location "$root/rust"
try{
 $env:CC_aarch64_linux_android=$clang
 $env:AR_aarch64_linux_android="$Ndk/toolchains/llvm/prebuilt/windows-x86_64/bin/llvm-ar.exe"
 $env:CFLAGS_aarch64_linux_android="--target=aarch64-linux-android24"
 $env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=$clang
 $env:CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS='-C link-arg=--target=aarch64-linux-android24 -C link-arg=-Wl,-z,max-page-size=16384'
 cargo build --locked -p iperf_bridge --release --target aarch64-linux-android
 if($LASTEXITCODE){throw 'Rust build failed'}
 Copy-Item target/aarch64-linux-android/release/libiperf_bridge.so $out
}finally{Pop-Location}
