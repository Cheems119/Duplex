# Dot-source from the current checkout before running Flutter or Cargo.
$iperfTools = & "$PSScriptRoot/tool-root.ps1"
if (Test-Path "$iperfTools/cargo/bin/cargo.exe") {
  $env:CARGO_HOME="$iperfTools/cargo"
  $env:RUSTUP_HOME="$iperfTools/rustup"
  $env:Path="$env:CARGO_HOME/bin;$iperfTools;$env:Path"
}
$env:CI='true'
if(Test-Path "$iperfTools/sdk/platforms/android-36/android.jar"){
  $env:ANDROID_HOME="$iperfTools/sdk"
  $env:ANDROID_SDK_ROOT=$env:ANDROID_HOME
  $env:GRADLE_USER_HOME="$iperfTools/gradle"
  $env:Path="$env:ANDROID_HOME/platform-tools;$env:Path"
  $env:ADB_LIBUSB='1'
}
