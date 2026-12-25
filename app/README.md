# Duplex 开发与运行

当前支持 Windows x64 和 Android arm64-v8a。应用入口是 lib/main.dart，真实输出回放仅在 test/ 下。

[中文首页](../README.zh-CN.md) · [English build guide](../docs/BUILD.md) · [打包与签名](../docs/RELEASE.md) · [第三方许可](../verification/THIRD_PARTY.md)

首次构建请在 Windows x64 上准备 PowerShell 7、Git、Flutter 3.41.7、rustup 和 Visual Studio C++ 桌面工具。使用较短的项目路径，确保有创建插件符号链接的权限。先在 `app` 下执行 `flutter pub get --enforce-lockfile`。仓库已包含桥接代码和静态图标字体，无需其他项目的工作目录。

## 导航与页面过渡

手机底栏、平板和 Windows 侧栏共用 [SlidingNavigation](lib/design/sliding_navigation.dart)。Material 导航组件负责点击、键盘焦点和读屏语义。背景只绘制一个胶囊，沿实际图标中心移动。图标在原位淡入淡出，标签同步改变颜色和字重，经过的中间项不切换页面。

[NavigationMotion](lib/design/navigation_motion.dart) 集中管理尺寸和时长。底栏胶囊从 64 × 32 dp 拉伸至 80 × 30 dp，侧栏从 56 × 32 dp 变为 52.5 × 40 dp。跨一、二、三项分别用 240、270、300 ms。连点时按剩余间距重新计时，承接当前速度和形变，反向时先减速。图标与文字用 140 ms。

[DestinationTransition](lib/design/destination_transition.dart) 用 180 ms 过渡页面透明度。仅首次选中时挂载页面，离开时保留输入、滚动和子页面状态，停用后台页面的焦点、语义和动画。再次进入历史时刷新记录。开启减少动画后直接应用最终状态。

在 app 目录运行 `flutter test --no-pub test/navigation_motion_test.dart test/destination_transition_test.dart test/client_test.dart`。真机性能测试使用上一版本已提供的独立 Android 应用 ID。在 `app/android` 使用 Gradle 参数 `:app:assembleProfile -PplatformCheck=true -Ptarget-platform=android-arm64 -Ptarget=tool/navigation_check.dart`。该入口在测试窗口内模拟三组真实命中位置的点击。等待约 22 秒后，从测试包外部文件目录读取 `navigation-timing.txt`。报告中的刷新率来自 Flutter，需与活动显示模式和实际帧间隔交叉核对。录屏与性能采集分开进行。

## 构建 Android

使用 Rust 1.93.1、JDK 17 或兼容的 Android Studio JDK、Android SDK 36、Build Tools 35.0.0、CMake 3.22.1、NDK 27.0.12077973。以下示例假设已设置 ANDROID_HOME 并通过 SDK Manager 并排安装 NDK。integration_test 会提示推荐 NDK 28.2，当前原生构建固定使用 r27。

```powershell
. ./tools/environment.ps1
Push-Location rust
rustup target add aarch64-linux-android
Pop-Location
./tools/android/build.ps1 -Ndk "$env:ANDROID_HOME/ndk/27.0.12077973"
Set-Location app
flutter build apk --release --target-platform android-arm64
```

使用独立安装的 NDK 时，请同时调整 -Ndk 参数和本机 app/android/local.properties 中的 ndk.dir。脚本校验 ESnet 3.21 源码压缩包并生成两个 arm64 ELF 文件，供 Gradle 以 jniLibs 打包。修改 Rust 或 libiperf 后重新运行该脚本。Gradle 必须解压工作进程，且保留其可执行文件格式。生产包不要跳过 Flutter 的插件注册更新。

默认 Release 使用开发签名，仅供本地测试。公开分发前，设置环境变量 `IPERF_GUI_SIGNING_FILE` 指向仓库外的签名配置文件。配置文件和密钥库必须使用绝对路径。显式配置缺失或无效时构建失败。更换签名会影响旧版覆盖安装，详见[发布清单](../docs/RELEASE.md)。

真机测试需先使用 `flutter build apk --debug --target-platform android-arm64 -t integration_test/android_test.dart` 生成测试 APK，再从项目根目录运行 `./tools/android/check.ps1`。脚本依赖 Windows iperf3、ADB、单一授权设备和空闲的 45301、45302、45303 端口，测试会发送 Home 键再恢复应用，并在手机本地回环上验证 UDP 双向多流。测试入口会覆盖同包名的开发版，请使用专用测试设备。完成后重新安装正常入口构建的 APK。

## 运行 Windows 版本

解压整个 Windows 构建目录，保留 data 和同目录动态库。运行 `Duplex.exe`。初次选择「添加目标」，填写可访问的 iperf3 服务地址和端口。保存后点击「开始测速」。测速默认使用 TCP 上传、10 秒、单流、每秒报告。下载会向同一对端发起反向测试。客户端不执行额外端口探测。

Windows 的应用支持目录由产品名决定。新版优先沿用 `%APPDATA%\dev.iperfgui\iperf_gui`，首次使用时若无旧目录则使用 `%APPDATA%\dev.iperfgui\Duplex`。Android 继续使用原应用 ID `dev.iperfgui.iperf_gui`。

- 目标选择器可切换、编辑和移除收藏。展开「高级参数」并选择「编辑高级参数」，可切换 TCP／UDP，配置并行流、预热、采样、目标速率、IP 版本、本地绑定、连接超时、块长度、缓冲区、MSS、TCP_NODELAY、DSCP、旧版服务端发包定时器、64 位 UDP 计数器和重复载荷。应用后可复制对应命令。
- 「双向」同时运行上传和下载。两方向使用相同流数和目标速率，结果页可分别查看。目标速率按每个方向的总量填写，程序先除以流数，再向下取整为每条流的 bit/s。UDP 需要明确填写目标速率。TCP 留空时使用引擎默认值。
- 单次正式测速 1–60 秒，预热 0–30 秒，每方向 1–8 流。Windows 服务端使用一个 UDP 套接字区分各条流，标准 iperf3 客户端可通过同一个端口号完成 UDP 多流上传、下载和双向测速。
- 收到样本后立即显示实测值。曲线从首个区间起点水平画到中点，再匀速连接相邻中点。完成后从最后一个中点水平延伸到实测终点。以 10 秒测速、每秒采样一次为例，首尾标记位于约 0.5 秒和 9.5 秒，曲线覆盖 0–10 秒。提前停止或缺样时，未测量的区域留空。开启减少动画时直接更新曲线。
- 悬停、触摸拖动或 Tab 聚焦后按左右键可选择真实区间。标记沿曲线滑动，竖线从标记向下延伸到横轴。图下文字和「查看区间数据」均显示原始区间时间。
- 切换页面不停止当前测试，点「返回当前测速」回到结果。未完成的记录会标记原因。历史详情可复用参数和删除单条记录。
- 在「历史记录」右上角打开「排序与筛选」，可按时间、平均速率或传输量升降序排列，也可按目标地址和端口、协议、方向筛选，或搜索名称、地址和备注。条件覆盖所有分页，切换页面时保留，重启后恢复默认。双向记录按两个方向的合计值排序，缺失指标排在末尾。
- 已保存的记录可在详情中添加或编辑最多 200 个字符的本机备注。清空文本后保存即可删除备注。编辑不会改变测速时间或采样值。达到历史容量上限时，备注可能无法保存，其他记录会保留。
- 长按或右键点击一条记录即可勾选，也可从右上角菜单进入「选择记录」。点整行切换勾选。「全选」覆盖所有匹配页，筛选时隐藏「清空历史」。Windows 支持 Ctrl+A 全选、Delete 打开确认框、Esc 取消。手机可用返回手势退出多选。
- 勾选两条后点「对比记录」。先选的 A 为基准，右上角可交换 A 和 B。平均速率优先取接收端，其次取发送端，未完成时取已测区间均值。峰值和最低值来自实际区间，曲线按相同时间和速率坐标绘制。缺值或基准为零时，变化百分比显示「—」。两项均为双向时可切换方向，只有一项双向时对比共同方向。
- 右上角菜单中的「清空历史」会列出待删除的记录数量。批量删除和清空均需确认，操作不可撤销。确认框打开后产生的记录会保留。删除失败的记录会保持勾选，便于重试。
- 本机监听默认关闭，只能绑定所选私网、链路本地或回环 IPv4 地址。使用前确认网络可信。没有自动放行防火墙的逻辑。127.0.0.1 仅用于本机验证。服务端可连续接收测试，本机主动测速与监听互斥。
- 偏好和历史存入 path_provider 返回的本机应用支持目录。运行标记在重启时检查。每条结果独立保存，达到 100 条或 5 MiB 时先淘汰最旧记录。写入失败时，请在退出前重试保存。

## 系统集成

[PlatformTasks](lib/data/platform_tasks.dart) 复用测速与服务端订阅。通知、托盘和任务栏只接收任务标识、文案、开关及进度，不传递目标名称、地址和原始采样。每次队列或监听有独立标识，过期的停止请求无效。进度取最后一个实测区间的结束时间，连接阶段没有样本时显示不定进度，轮间等待与终态清空任务栏进度。

- Android 按需设置亮屏标记。仅在「允许后台运行」开启、任务通知可用且 [TaskService](android/app/src/main/kotlin/dev/iperfgui/iperf_gui/TaskService.kt) 确认启动后才保留切到后台的任务。该服务不自启，也不在应用退出后重建队列。厂商省电策略和系统回收可能中断运行。独立真机测试可在 `app/android` 用 Gradle 运行 `:app:assembleDebug -PplatformCheck=true -Ptarget-platform=android-arm64 -Ptarget=lib/main.dart`，安装包使用 `.platformcheck` 后缀和独立存储。常规构建省略该属性。
- Windows 由 [TaskControls](windows/runner/task_controls.cpp) 管理任务栏和托盘。仅在系统接受图标后隐藏窗口，托盘不可用时保留普通窗口。项目根目录加载环境后运行 `./tools/check-windows-platform.ps1`，在 Explorer 会话中验证任务栏 API、最小化和托盘恢复消息。之后在 `app` 中执行 `flutter build windows --debug --no-pub -t lib/main.dart` 恢复正常调试入口。
- 在 `app` 下运行 `flutter test --no-pub test/platform_tasks_test.dart`，覆盖权限拒绝、旧偏好、进度、过期操作、服务中断、轮间等待和中英文设置。

## 局域网发现和多设备队列

两端都打开应用后，先在「测速」设置方向与时长，点击「附近设备」中的设备，核对参数后发起一次邀请。对端可在任意页面接受或拒绝，30 秒后失效。双方都能停止。双向测速的速率按每方向计算，邀请同时传递协议、并行流数、预热时间、采样间隔和目标速率。其他高级选项使用默认值。双方分别用本机采样和本机方向写入历史。再次测速需要重新确认。

「设置 → 附近设备」可自定义名称和图标。默认允许发现，前台可见时通告名称、图标、邀请端口和忙闲状态。关闭可见性后仍能浏览和主动发起，隐藏或切到后台会停止发现并撤销待确认的请求。邀请弹窗只在应用内显示。已开始的测试沿用原有任务设置。只在可信的局域网使用，名称可自定义，发现协议不认证设备身份。需要允许同一局域网内的设备互访，程序不更改防火墙。

[nearby.dart](lib/data/nearby.dart) 在 UDP 45282 端口使用独立的 `iperf3-gui/invite/1` 通告，发往组播地址 `239.255.73.33` 和本地受限广播地址 `255.255.255.255`。按来源地址去重，7 秒未更新则移除。每个可用的内网 IPv4 地址单独绑定邀请端口。[invitation.dart](lib/data/invitation.dart) 按连接来源确定对端，限制报文、时长、频率与并发。确认后才启动一次性 iperf 工作进程。[共用引擎补丁](../tools/cooperative-engine.ps1) 检查来源、一次性会话标识及约定的传输参数。标识不写入历史或命令行。临时端口不加入常用目标和多设备队列。

可运行 `flutter test --no-pub test/invitation_test.dart` 验证控制协议、过期、拒绝、停止和历史。Windows 真机互通验证可用 `flutter test --no-pub integration_test/nearby_test.dart -d windows --dart-define=IPERF_NEARBY_HOST=对端IPv4 --dart-define=IPERF_NEARBY_NAME=对端名称`，需对端在应用内接受。此用例使用临时存储和限速 2 Mbps 的 4 秒 UDP 下载，另有 1 秒预热。

如果要测试 Windows 接收邀请，在命令中加上 `--dart-define=IPERF_NEARBY_RECEIVE=true`。此测试入口只接受指定名称和地址的设备发起的 4 秒、5 Mbps、无预热、单流 TCP 上传。正式应用始终要求人工确认。

Android 和 Windows 互测时，Windows 主动建立 iperf 连接，Android 在双方确认后临时监听。用户选择的上传或下载方向保持不变。两台同平台设备互测时，由接收邀请的设备临时监听。若网络隔离设备或阻止应用接收入站连接，发现、邀请或测速可能失败。

### 手动监听和队列

[lan.dart](lib/data/lan.dart) 在用户允许发现且服务端监听私有或链路本地 IPv4 地址时，从该地址每 2 秒向 `239.255.73.33:45281` 发送一条 UDP 组播通告，TTL 为 1。通告含协议标识 `iperf3-gui/1`、别名、监听端口和状态。接收端以数据包源地址和端口去重，忽略本机，最多保留 64 个端点。停服后发送离线通告，遗漏时由接收端在约 7 秒后移除。Android 的两种发现方式共享 Wi-Fi 组播锁。程序不会更改防火墙、扫描网段或响应远程测速命令。

[device_queue.dart](lib/data/device_queue.dart) 复用现有测速引擎和状态订阅，依次等待每次测试终态。队列保留本次的完整结果，历史仍由原引擎写入。个别目标连接失败会继续，用户停止、Android 无法继续后台运行或状态流异常会结束队列。

在 `app` 下运行 `flutter test --no-pub test/lan_test.dart test/lan_devices_test.dart` 验证发现、选取、取消、汇总和导出。加上 `--dart-define=CAPTURE_LAN=true` 可将模拟数据截图写入 `dist/lan-check`。Windows 回环验证使用独立测试入口，在 Windows 构建环境运行以下命令。测试只使用回环网卡和两台本机进程，结果写入运行目录的 `lan-loopback.log`。测试后重新构建正常调试入口。

```powershell
flutter build windows --debug --no-pub --target tool/lan_loopback.dart
Start-Process -FilePath .\build\windows\x64\runner\Debug\Duplex.exe -WindowStyle Hidden -Wait
flutter build windows --debug --no-pub --target lib/main.dart
```

跨设备验收时，在可信的同一 Wi-Fi 上交替使用 Windows 和 Android 作为客户端。检查允许发现、切换别名、忙碌、停止监听和断网过期，再用两个可达目标验证顺序与历史记录。回环测试无法验证路由器组播转发和 Android 厂商的网络策略。

## 连续测速

[连续测速设置](lib/features/continuous.dart)沿用当前草稿的目标和配置，轮数和轮间间隔只在本次应用会话中记忆。每轮均由 [DeviceQueue](lib/data/device_queue.dart) 启动独立的原生测试，使用各自的任务 ID 和采样时间。终态之前不启动下一轮，最后一轮结束后不等待。轮间倒计时与实测时间分开，缺失值不补零。失败轮保留状态，至少等 5 秒再试。引擎无法启动、保存失败、状态流异常或取消时停止后续轮次。

手动停止模式只在内存保留最近 100 轮供对比和导出。历史存储容量和淘汰规则不变。运行 `flutter test --no-pub test/continuous_test.dart` 检查轮间停止、失败重试、数据保留和中英文布局。上一节的 Windows 回环程序还会对同一服务端连续测 3 轮，验证零间隔下每轮有独立的记录和样本。

## 分享与导出

- 测速结束后点「分享」，也可从历史详情和两条记录的对比页打开分享面板。摘要可复制或另存为 TXT，图片可以预览并保存为 1080 像素宽的 PNG。Windows 还能复制图片，Android 通过系统分享面板自行选择接收应用。为避免切换应用触发后台停止，Android 测速或监听期间仅开放摘要复制。
- 对比曲线均为实线，A 使用青蓝色和起点圆点，B 使用琥珀色和终点菱形。对比摘要和图片沿用当前 A、B 顺序及所选方向。提前结束或采样缺失时保留空白。
- 历史页右上角菜单可导出全部或所有匹配记录，多选工具栏可导出勾选项。导出按列表顺序读取完整记录，读取失败请重新选择或重试。CSV 和 JSON 始终包含所选测试的所有方向，双向测试不合并成一条数据流。
- CSV 为带 BOM 的 UTF-8，每个传输方向一行。JSON 使用 `iperf3-gui-v1` 格式，包含参数、统计和原始采样区间。文件中的 `time_utc` 为 UTC 时间，`duration_requested_s` 为设置的时长。区间起止时间以秒计，速率以 bit/s 计，传输量以字节计。缺失值在 CSV 中留空，在 JSON 中为 `null`。状态保留完成、取消、中断和失败的区别。
- 设备名、目标地址和端口、绑定地址及备注默认不包含在分享内容里。设备信息和备注可分别勾选。Android 文件分享只向接收应用授予单个缓存文件的临时读取权限，启动应用或再次分享文件时清理超过 24 小时的分享缓存。另存为的文件由用户管理。

## 从源码构建

使用 Flutter 3.41.7（cc0734ac71，Dart 3.11.5）、Visual Studio 的 C++ 桌面工具、Windows SDK、Rust 1.93.1 MSVC x64。使用 [Cygwin 安装程序](https://cygwin.com/install.html) 准备 Cygwin 3.6.12-1 x64 与 gcc-core 14.4.0-1。默认安装位置为项目内的 `.tools/cygwin-build/root`。使用其他位置时，可给 `tools/windows/build.ps1` 传入 `-CygwinRoot`。脚本从已校验的 iperf 3.21 源码生成 Windows 引擎，CMake 随后验证引擎和 Cygwin DLL。

从项目根目录在 PowerShell 执行。environment.ps1 只修改当前会话，存在本地 .tools 时使用其中的 Rust 工具链。

```powershell
. ./tools/environment.ps1
./tools/windows/build.ps1
Set-Location app
flutter pub get
flutter build windows --release --tree-shake-icons
```

构建产物位于 app/build/windows/x64/runner/Release。生成的桥接文件已随源代码保存。修改桥接 API 后，在 app 下使用 flutter_rust_bridge_codegen 2.11.1 和 cargo-expand 1.0.118 运行 flutter_rust_bridge_codegen generate。保留 pubspec.lock 和 rust/Cargo.lock。

回到根目录执行 `./tools/package.ps1` 可生成带本地运行库和说明的 Windows ZIP。已有同名目录时先另存之前的构建。

常规构建使用已提交的两套静态圆角图标。新增图标时，在应用代码中引用 `Symbols.*_rounded`（常规）或 `FilledSymbols.*_rounded`（实心）。执行 `dart pub cache add material_symbols_icons --version 4.2960.0` 和 `./tools/icons.ps1`，再运行 `dart format app/lib/design/symbols.dart`。生成脚本用 uv 调用 FontTools 4.60.1，从校验过的原始字体生成两套固定字形，避免在 Android 上重复裁剪可变字体后丢失图标。只有重新生成图标时需要 uv。

应用图标采用 `assets/branding/iperf3-09` 系列设计稿。Windows 直接使用原版多尺寸 `windows/runner/resources/app_icon.ico`。Android 8 及以上使用白底和 `drawable/ic_launcher_foreground.xml`，矢量路径来自 `iperf3-09-mark.svg`，主题图标复用前景轮廓。Android 7 使用五档 PNG，在 `app` 目录运行 `flutter test tool/launcher.dart` 可从 `iperf3-09-icon.png` 重新生成。更换设计时需同步更新矢量前景和 ICO。

## 验证

每组命令从项目根目录执行。网络测试只使用本机回环端口 45292、45293、45295 至 45297。请勿并发执行使用同一端口的测试。测试中的监听和数据目录与日常运行分离。

```powershell
. ./tools/environment.ps1
Push-Location rust
cargo test --workspace --locked
Pop-Location
& ./tools/loopback.ps1 -Cycles 100
```

```powershell
. ./tools/environment.ps1
Set-Location app
dart analyze
flutter test
flutter test integration_test/windows_test.dart -d windows
flutter drive -d windows --profile --driver=test_driver/integration_test.dart --target=integration_test/profile_test.dart
```

显式运行 `flutter test --dart-define=CAPTURE=true test/client_test.dart` 刷新 verification/screenshots 下的候选图。默认测试不会覆写截图。使用 Windows 字体 msyh.ttc 和固定的 Google Sans、Material Symbols Rounded。候选图需要人工审阅后方可定为基准。

性能测试生成 app/build/integration_response_data.json。运行 `flutter test --no-pub tool/gallery.dart` 可在 app/build/gallery 中生成中英文首页截图。该入口使用内存中的示例记录和虚拟设备，不会读写真实测速历史。
