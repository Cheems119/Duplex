param([ValidateRange(1,100)][int]$Cycles = 1)
$ErrorActionPreference='Stop'
Set-Location "$PSScriptRoot/../rust"
$env:IPERF_CYCLES=$Cycles
cargo test -p iperf-core --test loopback --no-run
if ($LASTEXITCODE) {throw 'Compilation failed'}
$dir = Resolve-Path "$PSScriptRoot/../.tools/iperf-windows"
Copy-Item "$dir/iperf3.exe","$dir/cygwin1.dll" target/debug/deps
cargo test -p iperf-core --test server -- --ignored --exact server --nocapture
if ($LASTEXITCODE) {throw 'Local server validation failed'}
cargo test -p iperf-core --test host_exit -- --ignored --exact kill_on_host_exit
if ($LASTEXITCODE) {throw 'Job Object validation failed'}
cargo test -p iperf-core --test loopback -- --ignored --nocapture
exit $LASTEXITCODE
