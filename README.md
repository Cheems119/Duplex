<p align="center">
  <img src="app/assets/branding/iperf3-09-icon.png" width="80" height="80" alt="">
</p>
<h1 align="center">Duplex</h1>
<p align="center">iPerf3 Network Speed Test</p>
<p align="center"><b>Windows x64 · Android ARM64</b></p>
<p align="center"><a href="https://github.com/Cheems119/Duplex/releases/latest"><strong>Download the latest release</strong></a> · <a href="CHANGELOG.md">Release notes</a> · <a href="PRIVACY.md">Privacy</a> · <a href="SECURITY.md">Security</a></p>
<p align="center"><a href="https://github.com/Cheems119/Duplex/actions/workflows/checks.yml"><img alt="Checks" src="https://github.com/Cheems119/Duplex/actions/workflows/checks.yml/badge.svg"></a></p>
<p align="center">English · <a href="README.zh-CN.md">简体中文</a></p>

Open Duplex on two devices on the same local network. Select a nearby device and accept the invitation on the other one. Both screens show live throughput. You can also connect directly to a standard [iperf3](https://github.com/esnet/iperf) server on a router, NAS or computer.

*Duplex was formerly called iperf3 GUI. The [v1.0.0 downloads](https://github.com/Cheems119/Duplex/releases/tag/v1.0.0) still use that name.*

<p align="center">
  <img width="31%" src="docs/media/en/nearby.png" alt="Select a nearby device">
  <img width="31%" src="docs/media/en/invite.png" alt="Review an incoming test request">
  <img width="31%" src="docs/media/en/phone.png" alt="Follow the live download rate">
</p>

[Build from source](docs/BUILD.md) · [Throughput demo](docs/media/throughput.mp4) · [Status demo](docs/media/status.mp4) · [Contribute](CONTRIBUTING.md)

## Run your first test

1. Connect both devices to the same trusted LAN. Keep the app in the foreground on both.
2. In **Test**, choose the direction and duration, then select a device under **Nearby devices**. Check the parameters and choose **Request test**.
3. On the other device, verify the name and address and choose **Accept and test** within 30 seconds. Either side can stop. Each device saves its own result.

**Using an existing server?** Start `iperf3 -s` on the other machine, add its LAN address and port (default `5201`) as a target, then start the test. Download means the remote machine sends data to this device. Results describe the path between those endpoints.

![Windows test with the configuration, download rate and interval chart](docs/media/en/windows.png)

## What you can measure

| Task | Controls |
| --- | --- |
| Check one link | TCP or UDP, upload, download or simultaneous bidirectional traffic |
| Repeat a test | Set a run count or repeat until stopped. Compare individual rounds or export a summary. |
| Test several peers | Announce a **Server** on the LAN, then queue reachable servers in the order you select them. |
| Tune a run | Parallel streams, warm-up time, sampling interval, rate limits and other advanced options |
| Compare results | Sort, filter and annotate local history. Select two records for a shared-axis comparison. |
| Share a result | Copy a summary, save a PNG or export CSV and JSON. Device details and notes are opt-in. |

![Tablet showing history and a selected result in dark mode](docs/media/en/tablet.png)

*The screenshots and motion clips use sample data. The clips illustrate the animations in an earlier build.*

## Network and privacy

Nearby discovery is on by default while the app is visible. It announces a device name, icon, port and availability on the LAN. Turn off **Settings → Nearby devices → Visible to nearby devices** to stop advertising. Device names are self-reported. Use a trusted network and check the address before accepting.

Invitations apply to one test. A manually started **Server** accepts standard iperf3 connections without asking for each one. Stop listening when finished. If peers are missing, check Wi-Fi client isolation, multicast filtering and firewall rules. You can enter a server address manually.

## Build and license

The UI uses Flutter and Material 3. Rust manages tests and local history through Flutter Rust Bridge. The build applies the project's worker patches to a pinned iperf3 release.

This is an independent project. Original contributions are available under the [MIT License](LICENSE). See [third-party notices](verification/THIRD_PARTY.md) for iperf3, the platform runtimes, fonts and dependencies. See [release preparation](docs/RELEASE.md) before distributing binaries.

## Acknowledgements

Developed by Cheems119 in collaboration with OpenAI Codex.
