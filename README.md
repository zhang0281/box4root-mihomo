# Box4Root (Mihomo + Zashboard)

面向 **KernelSU / Magisk / APatch** 的 Android Root 透明代理（TProxy）模块，内置离线 **Material Design 3（MDUI 2）KSUWebUI 控制台**、**Zashboard** 面板宿主、**WebDAV 云端配置同步**（兼容 FlClash `backup.zip` 与纯 YAML）以及**先查后更**的一键内核/面板更新器。

## 核心特性

- **原生 IPv4 + IPv6 TProxy 透明代理**：
  - 使用 `iptables` / `ip6tables` `mangle` TProxy（`:7893`）与 `nat` DNS 劫持（`:7874`）。
  - 以 `root:net_admin` 进程属主防回环，**不注入 `routing-mark`**，彻底避免 Android 14–17 `netd` `fwmark/netId` 冲突导致的 `network is unreachable`。
  - 支持多用户分应用黑/白名单，自动展开覆盖主用户（`0`）与**小米双开 / 应用分身**（`999` 等全部 `/data/user/*` UID）。
  - 内置 `2001:4860:4864::/46` IPv6 快速失败规则（`pref 100 unreachable`），兼容 Mihomo 内置 Tailscale（不旁路 `100.64.0.0/10` 与 `fd7a:115c:a1e0::/48`）。
  - `net.inotify` 实时监听网络变化刷新本机直连子网，`box.inotify` 响应模块启停开关。
- **独立 WebDAV 云端同步（无需安装客户端 App）**：
  - 直接通过 `curl` + `busybox unzip` 拉取坚果云或任意 WebDAV 上的 FlClash `backup.zip`（自动识别 `currentProfileId` 或指定文件名）或纯 `.yaml` 配置。
  - 同步前先执行 `mihomo -t` 校验，通过后原子替换并热重载（`PUT /configs?force=true`）；解析 YAML 中可选的 `x-android-tproxy` 段落自动同步直连应用名单。
  - 凭据独立存放于 `/data/adb/box/scripts/webdav.conf`（`chmod 600`，`root:root`），`curl` 通过临时 `600` 配置文件传参，绝不暴露在进程命令行中。
- **离线 Material Design 3 KSUWebUI 控制台**：
  - 离线打包 [MDUI 2](https://www.mdui.org/)，无任何外链 CDN，断网或停用代理仍可正常打开。
  - 默认暗色主题，支持在控制台一键切换 **暗色 / 亮色 / 跟随系统**；顶部 54px 双段导航与 Zashboard 手机底部 Dock 零冲突，并支持一键折叠沉浸全屏。
  - **先查后更**：按需并行检查 GitHub 最新 Release（`curl --max-redirs 0` 直读 `Location` 头，不触发 API 限流，检查结果本地缓存 24h，切换控制台 0 阻塞），发现新版才高亮显示「更新到 vX.Y.Z」，支持强制重装与内核备份回滚（`mihomo.bak`）。
  - **分应用直连名单视图**：实时调用 `pm list packages`（含用户 `999` 双开）检测安装状态，展示中文应用名称并明确标注「未安装」与「双开」，支持按应用名/包名/状态搜索。
  - **运行日志查看与 ZIP 导出**：支持切换查看 Mihomo、启动、同步校验日志，并可通过纯 POSIX Shell + `gzip` 零依赖打包导出脱敏诊断 `.zip` 到 `/sdcard/Download/`。

## 目录结构

```text
box4root-mihomo/
├── pack.sh                       # 构建可刷入 ZIP / --push 直推 ADB 设备
├── module/                       # KernelSU / Magisk 模块本体
│   ├── module.prop
│   ├── customize.sh              # 刷入安装脚本（保留用户既有配置）
│   ├── service.sh                # 开机自启与 inotify 守护
│   ├── uninstall.sh              # 卸载清理
│   └── webroot/
│       ├── index.html            # MDUI 2 控制台 + Zashboard 宿主
│       └── vendor/mdui/          # 离线 MDUI 2 静态资源
└── box/                          # 运行时 /data/adb/box 骨架
    ├── scripts/
    │   ├── box.config            # TProxy 与分应用默认配置模板
    │   ├── box.ctl               # 统一控制 CLI（含 info/check_updates/packages/export_logs）
    │   ├── box.service           # Mihomo 进程生命周期管理
    │   ├── box.tproxy            # IPv4/IPv6 TProxy & DNS 规则管理
    │   ├── box.inotify           # 模块启停监听
    │   ├── net.inotify           # 网络切换动态刷新本机子网
    │   ├── start.sh              # 开机解锁后离线拉起（不阻塞网络）
    │   ├── sync_webdav.sh        # WebDAV 拉取、校验、热重载与名单同步
    │   ├── update_core.sh        # Mihomo 内核检查/更新/回滚
    │   ├── update_ui.sh          # Zashboard 面板检查/双路径原子更新
    │   └── webdav.conf.example   # WebDAV 配置示例
    └── mihomo/
        └── config.example.yaml   # Mihomo 最小配置参考
```

## 构建与安装

### 1. 构建可刷入模块包

```bash
chmod +x pack.sh
./pack.sh
```

构建产物位于 `dist/Box4Root-Mihomo-v5.2.0.zip`，在 KernelSU / Magisk / APatch 管理器中直接刷入并重启。

### 2. 开发调试直推手机（ADB）

```bash
./pack.sh --push                  # 自动使用默认设备
./pack.sh --push 192.168.1.10:5555
```

`--push` 仅更新脚本与 `webroot` 界面，**不会覆盖**手机上已有的 `box.config`、`webdav.conf`、`config.yaml` 与 `zashboard/`。

### 3. 在线更新（KernelSU / Magisk / APatch）

模块已在 `module.prop` 中配置原生 `updateJson`，后续发布新版本 Release 时，KernelSU / Magisk / APatch 管理器会自动检测并显示「更新」按钮，刷入更新时会自动保留手机上已有的 `box.config`、`webdav.conf`、`config.yaml`、Mihomo 内核与 Zashboard 面板。

### 4. 首次启用步骤

1. 打开 **KSUWebUI**，点击 `Box4Root (Mihomo + Zashboard)`，切换到顶部 **控制台**。
2. 在「内核与面板更新」卡片分别下载最新 **Mihomo 内核** 与 **Zashboard 面板**。
3. 点击「WebDAV 账号与路径」填入 WebDAV 地址、账号与应用密码，点击「保存并同步」（或将配置文件放至 `/data/adb/box/mihomo/profile_source.yaml` 后执行 `box.ctl sync_local`）。
4. 打开顶部「透明代理总开关」即可启用并自动载入 Zashboard 面板。

## 安全与隐私说明

- 仓库默认 `.gitignore` 已排除 `webdav.conf`、`config.yaml`、`profile_source.yaml`、运行时日志与二进制文件。
- 控制台导出的诊断日志 `.zip` 会自动对 `secret`、`WEBDAV_PASS`、`WEBDAV_USER` 执行 `<REDACTED>` 脱敏处理。

## License

[MIT](./LICENSE)
