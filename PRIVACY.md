# Data and privacy · 数据与隐私

## English

**What stays on your device.** Preferences, saved targets, the current configuration and test records are stored as local files. Records can contain addresses, timestamps, samples and notes. History keeps up to 100 records within a 5 MiB budget. You can delete individual records or clear history. Saved targets and copies you exported are separate. There is no app account, analytics service or automatic report upload.

**Network traffic.** Nearby visibility is on by default in the foreground. Announcements contain a service identifier, display name, icon type, listening port and availability. Other participants can also see your network address. Turn off **Settings → Nearby devices → Visible to nearby devices** to stop advertising and taking invitations. You can still look for other devices. A manually started server has its own controls. Stop it when finished.

Use a trusted network. Discovery and test coordination are unencrypted. A display name does not verify identity. Check the address and parameters before accepting. An invitation expires after 30 seconds and covers one test. A standard iperf3 server accepts direct connections without an invitation. Tests generate traffic and may saturate a link or incur data charges.

**Sharing and backup.** Reports include measurement details. Target information and notes are opt-in. Check the preview, clipboard and destination before sharing. On Android, the app checks for shared report files older than 24 hours at startup and when sharing another file. Copies saved by you or a recipient are outside this cleanup. Android backup rules exclude the app's files directory from cloud backup. On Android 12 and later, device transfer uses the system defaults. Older Android versions apply the same exclusion to system transfers. Other system, vendor and desktop backup tools may behave differently.

## 简体中文

**本机数据**　偏好设置、已保存目标、当前配置和测速历史存放在本机文件中。历史可包含地址、时间、采样和备注，最多保留 100 条，总容量上限为 5 MiB。可逐条删除或清空历史。已保存的目标和导出的副本需单独管理。应用没有账号系统、统计分析服务或自动上传报告功能。

**网络通信**　应用在前台时默认允许附近设备发现本机，通告服务标识、显示名称、图标类型、监听端口和忙闲状态。其他设备也能看到网络地址。在「设置 → 附近设备」关闭可见性后，本机会停止通告和接收邀请，仍可查找其他设备。手动启动的服务端需单独停止。

请在可信网络使用。设备发现和测速协商未加密，设备名无法证明身份，接受前请核对地址和参数。邀请 30 秒后过期，每次只允许一轮测速。标准 iperf3 服务端直接接受连接，无需逐次确认。测速会产生实际流量，可能占满链路或产生流量费用。

**分享与备份**　报告包含测速数据，默认不含目标信息和备注。分享前请检查预览、剪贴板及接收方。Android 版在启动和分享文件时清理超过 24 小时的分享缓存，已保存或对方留存的副本不在清理范围内。Android 云备份规则排除了应用的内部文件目录。Android 12 及以上的设备间迁移沿用系统设置，较早版本的系统迁移同样受排除规则限制。厂商工具、系统和电脑备份的行为可能不同。
