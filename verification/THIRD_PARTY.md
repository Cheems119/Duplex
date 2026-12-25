# Third-party notices · 第三方组件

The MIT license covers original contributions to Duplex (formerly iperf3 GUI). Third-party software, fonts, icons, generated bindings and upstream portions of patches retain their own terms. This project is independent of ESnet. The logo is the project author's iperf3-09 artwork.

Source files are under `app/assets/licenses/` and `app/assets/fonts/`. The Windows bundle carries these in `data/flutter_assets/assets/`, the Android APK in `assets/flutter_assets/assets/`. Flutter packages ship additional notices through the Flutter license registry. Open **Settings → About** to read them.

项目原创代码和文档采用 MIT 许可。第三方软件、字体、图标、生成的绑定和补丁中的上游代码保留原有许可。应用内可在「设置 → 关于」查看。以下为本机构建输入，发布前请按实际产物复核。

| 组件 | 来源与版本 | 校验或归档 |
| --- | --- | --- |
| iperf3.exe | [ESnet iperf 3.21](https://github.com/esnet/iperf/tree/3.21)，使用 Cygwin GCC 14.4.0-1 和本项目 Windows UDP、协同测速补丁编译 | SHA256 `34CDB650A54A9848521A5ED29CAC11FD3E90853C133AAEE3974FEA46C60B4C16`，licenses/iperf3.txt |
| cygwin1.dll | [Cygwin](https://cygwin.com/) 3.6.12-1 x86_64，来自安装 GCC 时的同一套运行时 | SHA256 `ED9D5379061E5DE79C3375CC62246C2142EA1C97D94F4D16BFBEA6FB1B7FC889`，licenses/cygwin.txt 与 licenses/gpl.txt |
| Google Sans | [Google Fonts](https://github.com/google/fonts/tree/main/ofl/googlesans) 可变字体，Copyright 2025 The Google Sans Project Authors | SHA256 `D0A87D835A944B8B40D0E82A5651BB59AB97B936A2AEED5946EB57E7B2A3A90A`，fonts/OFL.txt |
| Material Icons Rounded | Google Material Icons，来自 Flutter MaterialIcons-Regular.otf，采用 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | 用于返回当前测速等控件，见 Flutter NOTICES.Z |
| Material Symbols Rounded | [material_symbols_icons 4.2960.0](https://pub.dev/packages/material_symbols_icons/versions/4.2960.0)，项目通过 FontTools 提取静态圆角图标，常规 28 个、实心 9 个 | 原字体 SHA256 `0FF80FEDB8AFA8EBA26C58426A569F03DA4DA3597B9CB8806408A568A98DD031`，licenses/material-symbols.txt |
| Flutter 与 Dart | Flutter 3.41.7，Dart 3.11.5，flutter_riverpod 2.6.1，flutter_rust_bridge 2.11.1 | app/pubspec.lock 与 Flutter NOTICES.Z |
| Android worker | ESnet iperf 3.21，NDK 27.0.12077973，arm64-v8a，包含协同测速补丁 | libiperf_worker.so，licenses/iperf3.txt |
| Rust | 1.93.1，flutter_rust_bridge 2.11.1 | rust/Cargo.lock，licenses/rust.txt（含构建和平台相关依赖） |
| Visual C++ | Visual Studio 2026 Community，14.51.36231 x64 CRT，文件版本 14.51.36247.0 | msvcp140.dll、vcruntime140.dll、vcruntime140_1.dll，来自 VC/Redist/MSVC，见 [Microsoft 再分发清单](https://learn.microsoft.com/en-us/visualstudio/releases/2026/redistribution) |
| Android 运行库 | AndroidX、Kotlin、kotlinx.coroutines、JetBrains annotations、Guava listenablefuture、JSpecify、ReLinker | Apache License 2.0，全文见 licenses/material-symbols.txt。Flutter 嵌入层与引擎的许可见 Flutter NOTICES.Z。 |

## Distribution notes

- Keep the full [iperf 3.21 license](https://github.com/esnet/iperf/blob/3.21/LICENSE), including embedded component notices. Source archive SHA-256 is `656E4405EBD620121DE7CECA3EAF43A88F79EA1B857D041A6A0B1314801ACDD8`. The project applies `tools/cooperative-engine.ps1` on both platforms and a UDP patch under `tools/windows/` on Windows.
- The Windows Cygwin DLL is covered by [LGPL 3 or later with the Cygwin linking exception](https://cygwin.com/licensing.html). Supply the matching Cygwin source when distributing the DLL. Review the [Visual C++ redistribution rules](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files) for the selected runtime.
- Google Sans is distributed with its SIL OFL 1.1 text. Material Symbols Rounded was subset and converted to static fonts by `tools/subset_icons.py`. Its Apache 2.0 text is included. Flutter's Material Icons have separate notices.
- Rust dependency notices are collected from the locked crates. The Flutter Rust Bridge crates use the matching Dart package's project license. The dart-sys notice includes the Dart SDK license. Review notices again when updating dependencies.
