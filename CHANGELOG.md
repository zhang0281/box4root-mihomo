# Changelog

## v5.2.2 (2026-12-30)

### 透明代理网络延迟与 IPv6 DNS 修复
- **修复 IPv6 DNS 劫持 2.5 秒超时问题**：在 `box.tproxy` 中移除与 Android `netd` 链路本地地址（`fe80::1%wlan0`）不兼容的 `ip6tables -t nat REDIRECT`，改用 `BOX_DNS6_BLOCK` 立即返回 `icmp6-port-unreachable` / `tcp-reset`（放行 Mihomo 与黑名单应用），让系统 20ms 内回退至 IPv4 `:7874` 并继续返回完整 IPv4+IPv6 双栈解析结果。
- **修复 `DIVERT` 规则波及普通直连/黑名单 TCP 回包的问题**：将 `PREROUTING` 中的 `DIVERT` 严格限定在 `-i lo` 与热点 AP 接口，不再对 `wlan0` / `rmnet` 普通入站 TCP 流量错误打标。

## v5.2.1 (2026-12-30)

### 升级保护与控制台增强
- **修复 KSU/Magisk 在线更新丢失 Zashboard 面板问题**：`customize.sh` 升级时自动迁移旧模块中的 `webroot/zashboard/`（或从 `/data/adb/box/mihomo/ui/` 恢复并剔除 PWA SW），在线更新重启后开箱即用。
- **新增「网络连通性检测」**：在控制台「界面与诊断」中一键并行实测 Mihomo API、国内直连、海外代理（`gstatic generate_204`）与 IPv6 连通性及毫秒级延迟。
- **新增「IPv6 透明代理开关」**：支持在控制台「配置同步与策略」中实时开关 IPv6 TProxy 并立即刷新规则，便于在异常 IPv6 Wi-Fi 环境下快速切换。
- **启动日志自动汇总 `error_mihomo.log`**：日志弹窗「启动」页自动附带非空错误 stderr 日志，排查启动失败更直观。
- **控制台底部展示当前模块版本号**：方便在线更新重启后一眼核对模块版本。

## v5.2.0 (2026-12-30)

### 首个正式发布版本
- **IPv4 + IPv6 TProxy 透明代理**：支持 `mangle` TProxy（`:7893`）+ `nat` DNS 劫持（`:7874`），通过 `root:net_admin` 属主防回环并禁用 `routing-mark`，兼容 Android 14–17 `netd`。
- **多用户分应用直连名单**：自动展开主用户（`0`）与小米双开 / 应用分身（`999` 等）UID；控制台支持显示中文应用名称，并实时标注「已安装 / 双开 / 未安装」。
- **独立 WebDAV 云端同步**：兼容 FlClash `backup.zip` 与纯 YAML，内置 `mihomo -t` 校验、原子替换热重载与 `x-android-tproxy` 名单同步；凭据独立存放于 `webdav.conf`（`chmod 600`）。
- **离线 Material Design 3 KSUWebUI 控制台**：内置离线 MDUI 2，默认暗色主题并支持暗色 / 亮色 / 跟随系统切换；顶部双段导航与 Zashboard 手机底栏零冲突，支持沉浸折叠与 0 阻塞秒切。
- **先查后更的内核与面板更新器**：按需并行检查 Mihomo 与 Zashboard 最新 Release（直读 302 `Location`，规避 API 限流），支持强制重装与内核回滚（`mihomo.bak`）。
- **脱敏诊断日志导出 ZIP**：纯 POSIX Shell + `gzip` 零依赖打包导出运行与网络规则诊断 `.zip` 到 `/sdcard/Download/`，自动对敏感凭据脱敏。
- **原生模块在线更新**：接入 KernelSU / Magisk / APatch `updateJson` 更新通道，后续升级保留本机既有配置与内核。
