# Build Duplex from source

[English overview](../README.md) · [简体中文](../README.zh-CN.md) · [中文开发说明](../app/README.md)

The tested build host is Windows x64 with PowerShell 7, Git, Flutter **3.41.7** (Dart 3.11.5), Rust **1.93.1** via rustup, and the Visual Studio C++ desktop workload with the Windows SDK. Enable Windows Developer Mode or use a machine that permits plugin symlinks. Use a short checkout path. Start each block below in the repository root.

## Restore and test

Install the SDKs first. The environment script only selects local tools if present. The repository contains the generated Rust bridge, two static icon fonts and lockfiles. No sibling checkout is required.

```powershell
. ./tools/environment.ps1
Push-Location app
flutter pub get --enforce-lockfile
dart analyze
flutter test --no-pub
Pop-Location
Push-Location rust
cargo test --workspace --locked
Pop-Location
```

The standard tests use local samples, simulated engines and loopback sockets. The ignored native tests need a compiled Windows worker. For the optional bilingual screenshot gallery run `flutter test --no-pub tool/gallery.dart` in `app/`. It writes sample screens to `app/build/gallery/`. Install the Microsoft YaHei font for Chinese captures on Windows.

## Windows x64

Run `Duplex.exe` from the complete build directory. Windows uses `%APPDATA%\dev.iperfgui\Duplex` for new profiles. If the previous `iperf_gui` profile directory exists alongside it, Duplex continues using that directory for settings and history.

Install [Cygwin](https://cygwin.com/install.html) x86_64 with the matching **cygwin 3.6.12-1** and **gcc-core 14.4.0-1** packages, including the standard shell and build tools. The default root is `.tools/cygwin-build/root`. If using a separate installation pass its root as shown below.

```powershell
. ./tools/environment.ps1
./tools/windows/build.ps1 -CygwinRoot 'C:/cygwin64'
Push-Location app
flutter build windows --release --tree-shake-icons -t lib/main.dart
Pop-Location
./tools/package.ps1
```

The build script verifies the upstream iperf 3.21 archive, applies the Windows UDP and invitation patches, and compiles the worker. CMake checks the SHA-256 of the worker and Cygwin DLL. If they differ, check the tool versions and patches before changing any pins. The output directory is `app/build/windows/x64/runner/Release/`. Keep the entire directory together. The optional packaging step creates a local ZIP in `dist/` with its runtime files. See [distribution checks](RELEASE.md) before sharing.

For local TCP, UDP and worker lifecycle checks run `./tools/loopback.ps1 -Cycles 1` after building the engine. Leave ports 45292 and 45295–45297 free. Run the separate Flutter integration test with `flutter test integration_test/windows_test.dart -d windows` in `app/` with port 45293 free. Rebuild the normal entry point afterwards.

## Android ARM64

Use JDK 17 or a compatible Android Studio JDK, Android SDK 36, Build Tools 35.0.0, CMake 3.22.1 and NDK **27.0.12077973**. Install the NDK side by side in the SDK. Adjust the SDK path for your machine. The worker requires a Windows host for this build script.

```powershell
. ./tools/environment.ps1
Push-Location rust
rustup target add aarch64-linux-android
Pop-Location
./tools/android/build.ps1 -Ndk "$env:ANDROID_HOME/ndk/27.0.12077973"
Push-Location app
flutter build apk --release --target-platform android-arm64 -t lib/main.dart
Pop-Location
```

If using a standalone NDK, pass its directory instead and specify the same absolute path with forward slashes as `ndk.dir` in the ignored `app/android/local.properties`. Rebuild the two native libraries after changing the Rust bridge, worker or patches. Flutter creates the Gradle launcher and local configuration. Let Flutter refresh its plugin list on the production build.

The APK is at `app/build/app/outputs/flutter-apk/app-release.apk`. Without external signing configuration this is a **development-signed** build. Read the [signing guide](RELEASE.md) before distribution. No device or ADB connection is needed to compile.

## Maintaining generated files

- After editing the bridge API, use `flutter_rust_bridge_codegen` 2.11.1 and `cargo-expand` 1.0.118 to run `flutter_rust_bridge_codegen generate` from `app/`.
- After updating dependencies, run `cargo fetch --locked` in `rust/`, restore Flutter packages and run `python tools/rust-notices.py` with Python 3.11+ at the root. Review any new licenses manually.
- For icon changes, cache `material_symbols_icons` 4.2960.0 and run `./tools/icons.ps1` with uv installed. See the [developer notes](../app/README.md) for platform tests and the LAN protocol.
