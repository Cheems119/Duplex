# Distribution checklist

This repository builds the app locally. The checks workflow has read-only permissions and never uploads a build. A public release is a separate maintainer decision.

## Source

- Start from a reviewed source snapshot. Exclude private Git history, device captures, signing files, support logs and machine-specific configuration. Check authorship, contact information and rights to the name and artwork before publishing.
- Keep [LICENSE](../LICENSE), [third-party notices](../verification/THIRD_PARTY.md), bundled licenses, patches, lockfiles and build instructions. Confirm the in-app MIT text matches the root license.
- Run the [clean build and tests](BUILD.md). Check both languages, nearby invitations and local history. Use two real devices for LAN acceptance. Loopback alone does not demonstrate Wi-Fi performance.
- When cutting a version, update the version and build number in `app/pubspec.yaml`, the Settings version, user instructions, and release notes together. Record the exact source commit and SHA-256 for each artifact.

## Android signing

The default release build uses the debug key for local testing. Do not distribute that APK. A public signing key must be owned and backed up by the maintainer. Follow the [Android signing guide](https://developer.android.com/studio/publish/app-signing) and the [Flutter guide](https://docs.flutter.dev/deployment/android). Keep both the keystore and the UTF-8 properties file outside the repository. Restrict access to the owner. Never paste credentials into issues, CI logs, command arguments or source control.

The properties file needs `storeFile` (absolute path, use forward slashes on Windows), `storePassword`, `keyAlias` and `keyPassword`, one property per line in Java properties syntax. In a private PowerShell session set the path, then run the Android build in the [build guide](BUILD.md).

```powershell
$env:IPERF_GUI_SIGNING_FILE = (Resolve-Path "$HOME/.iperf3-gui/signing.properties").Path
```

An explicitly configured missing or incomplete file fails the build. Clear the environment variable when done. Verify the APK with the SDK's `apksigner verify --verbose --print-certs`, compare the **SHA-256 of the signing certificate** with the maintainer's recorded fingerprint and reject any unexpected signer. Check the package name, increasing version code and ARM64 libraries (`libapp.so`, `libflutter.so`, `libiperf_worker.so`, `libiperf_bridge.so`). Test installation and upgrade on a dedicated device.

Switching from a development key to an unrelated signing key prevents an in-place update with the same package name. Plan a separate application ID or a migration before switching. Export any data you need before uninstalling a development build. CSV and JSON exports do not provide an in-app restore path.

## Windows and third-party files

- Verify the worker and Cygwin DLL against [the inventory](../verification/THIRD_PARTY.md). Keep the iperf license, bundled component notices and the modified source build scripts with the release.
- If distributing `cygwin1.dll`, provide the corresponding Cygwin source with equivalent access alongside the ZIP, including the build and packaging inputs for that version. The pinned x86_64 package is **3.6.12-1**. Its installer index lists `src/release/cygwin/cygwin-3.6.12-1-src.tar.xz` (9,318,356 bytes) with SHA-512 `9d70312a931f06d1158e7e913a23fb4aec4bb5fce6c5b55caf274a6d63905248625beaf1391f2d4518fbf5099523fdab2aa26834651856f4693fbf8862027889`. Verify the file against the signed package index. Review [Cygwin licensing](https://cygwin.com/licensing.html) and the bundled [LGPL](../app/assets/licenses/cygwin.txt) and [GPL](../app/assets/licenses/gpl.txt) texts.
- Review the Visual Studio license and the redistribution list for the exact build environment before including the three Microsoft runtime DLLs. See [Microsoft's redistribution guidance](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files). The local packaging script copies these files automatically.
- If code signing is available, sign before creating the ZIP. Document the signing status, test extraction on a clean machine, verify checksums and keep user data out of all published artifacts.
