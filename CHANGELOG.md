# Changelog

## v5.2.0 (2026-12-30)

### 首个正式发布版本
- **IPv4 + IPv6 TProxy 透明代理**：支持 `mangle` TProxy（`:7893`）+ `nat` DNS 劫持（`:7874`），通过 `root:net_admin` 属主防回环并禁用 `routing-mark`，兼容 Android 14–17 `netd`。
- **多用户分应用直连名单**：自动展开主用户（`0`）与小米双开 / 应用分身（`999` 等）UID；控制台支持显示中文应用名称，并实时标注「已安装 / 双开 / 未安装」。
- **独立 WebDAV 云端同步**：兼容 FlClash `backup.zip` 与纯 YAML，内置 `mihomo -t` 校验、原子替换热重载与 `x-android-tproxy` 名单同步；凭据独立存放于 `webdav.conf`（`chmod 600`）。
- **离线 Material Design 3 KSUWebUI 控制台**：内置离线 MDUI 2，默认暗色主题并支持暗色 / 亮色 / 跟随系统切换；顶部双段导航与 Zashboard 手机底栏零冲突，支持沉浸折叠与 0 阻塞秒切。
- **先查后更的内核与面板更新器**：按需并行检查 Mihomo 与 Zashboard 最新 Release（直读 302 `Location`，规避 API 限流），支持强制重装与内核回滚（`mihomo.bak`）。
- **脱敏诊断日志导出 ZIP**：纯 POSIX Shell + `gzip` 零依赖打包导出运行与网络规则诊断 `.zip` 到 `/sdcard/Download/`，自动对敏感凭据脱敏。
- **原生模块在线更新**：接入 KernelSU / Magisk / APatch `updateJson` 更新通道，后续升级保留本机既有配置与内核。
