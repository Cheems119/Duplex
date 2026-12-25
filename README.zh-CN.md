<p align="center">
  <img src="app/assets/branding/iperf3-09-icon.png" width="80" height="80" alt="">
</p>
<h1 align="center">Duplex</h1>
<p align="center">基于 iPerf3 的局域网测速工具</p>
<p align="center"><b>Windows x64 · Android ARM64</b></p>
<p align="center"><a href="https://github.com/Cheems119/Duplex/releases/latest"><strong>下载最新版</strong></a> · <a href="CHANGELOG.md">更新日志</a> · <a href="PRIVACY.md">隐私说明</a> · <a href="SECURITY.md">安全反馈</a></p>
<p align="center"><a href="https://github.com/Cheems119/Duplex/actions/workflows/checks.yml"><img alt="自动测试" src="https://github.com/Cheems119/Duplex/actions/workflows/checks.yml/badge.svg"></a></p>
<p align="center"><a href="README.md">English</a> · 简体中文</p>

在同一局域网的两台设备上打开 Duplex，选择附近设备，对方确认后就能在两端看到实时测速曲线。路由器、NAS 或电脑已运行标准 [iperf3](https://github.com/esnet/iperf) 服务时，也可以直接填写地址测速。

*Duplex 原名 iperf3 GUI。[v1.0.0 安装包](https://github.com/Cheems119/Duplex/releases/tag/v1.0.0) 仍使用旧名称。*

<p align="center">
  <img width="31%" src="docs/media/zh/nearby.png" alt="选择附近设备">
  <img width="31%" src="docs/media/zh/invite.png" alt="核对收到的测速请求">
  <img width="31%" src="docs/media/zh/phone.png" alt="查看下载速率和实时曲线">
</p>

[从源码构建](app/README.md) · [测速曲线演示](docs/media/throughput.mp4) · [状态指示灯演示](docs/media/status.mp4) · [参与贡献](CONTRIBUTING.md)

## 第一次测速

1. 让两台设备接入同一个可信局域网，在两端保持应用处于前台。
2. 在「测速」页设置方向和时长，点「附近设备」中的设备名，核对参数后点「发起测速」。
3. 对方核对设备名称和地址，在 30 秒内点「接受并测速」。双方都能随时停止，结果分别保存在两端。

**已有服务端？** 在对端运行 `iperf3 -s`，在应用中添加对方的局域网地址和端口（默认 `5201`），即可开始测速。上传和下载均以本机为准，结果反映这两台设备之间的链路表现。

![Windows 测速界面，左侧配置参数，右侧查看下载速率和区间曲线](docs/media/zh/windows.png)

## 常用功能

| 想做什么 | 操作 |
| --- | --- |
| 测一条链路 | 支持 TCP、UDP、上传、下载和同时双向测速。 |
| 观察多轮结果 | 设置连续测速轮数，或持续到手动停止。可对比单轮数据、导出汇总。 |
| 依次测试多台设备 | 在对端开启并公布服务端，按勾选顺序逐台测速。 |
| 调整测试条件 | 设置并行流数、预热时间、采样间隔和每方向限速等参数。 |
| 回看并比较 | 对本地历史排序、筛选、添加备注，选择两条记录在同一坐标系下对比。 |
| 分享与导出 | 复制摘要、保存 PNG，或导出 CSV 和 JSON。设备信息与备注默认不分享。 |

![平板深色模式下的历史列表和详情](docs/media/zh/tablet.png)

*截图和演示视频均使用示例数据。视频来自早期版本，展示曲线和指示灯的动效。*

## 网络与隐私

默认允许附近设备在应用前台运行时发现本机。应用会在局域网内通告设备名、图标、端口和忙闲状态，可在「设置 → 附近设备」关闭可见性。设备名称由用户填写，无法证明身份。请只在可信网络使用，并在接受邀请前核对地址。

每次邀请仅允许一轮测速。手动开启的「服务端」会直接接受标准 iperf3 连接，无需逐次确认，用完请停止监听。发现不了对方时，可检查无线网络的设备隔离、组播过滤和防火墙设置，或手动添加服务端地址。

## 开发与许可

界面采用 Flutter 和 Material 3，Rust 通过 Flutter Rust Bridge 管理测速任务和本地历史。构建时会在指定版本的 iperf3 源码上应用项目补丁。详见[中文开发说明](app/README.md)和[英文构建指南](docs/BUILD.md)。

本项目独立开发，原创部分采用 [MIT 许可证](LICENSE)。iperf3、运行库、字体及其他依赖保留各自的许可，详见[第三方说明](verification/THIRD_PARTY.md)。分发安装包前请核对[发布清单](docs/RELEASE.md)。

## 致谢

本项目由 Cheems119 与 OpenAI Codex 协作开发。
