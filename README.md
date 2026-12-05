# macsvn

在访达里对 Subversion 工作副本做更新、提交、比较和查看日志；关闭主窗口后自动在菜单栏常驻，支持拖拽文件夹直接登记工作副本。

需求见《需求文档》，编码顺序见《开发计划》。

## 环境要求

- macOS 13 或更新
- 本机的 `svn` 可执行文件（如 `brew install svn`）。图形程序看不到 Homebrew 的 `PATH`，默认按以下顺序自动探测，也可在「偏好设置」中手动指定：
  - `/opt/homebrew/bin/svn`
  - `/usr/local/bin/svn`
  - `/usr/bin/svn`

## 安装与交付

### 方式一：标准 DMG 安装包（推荐分发方式）

```bash
make dmg
```

产物输出在 `dist/` 目录：
- `dist/macsvn-<version>-<arch>.dmg`（内置 `macsvn.app`、`Applications` 快捷方式与 `首次安装点我.command` 一键安装脚本）
- `dist/macsvn-<version>-<arch>.dmg.sha256`

使用方式：
1. 双击打开 DMG：
   - **推荐（免敲命令）**：右键点击 **`首次安装点我.command` → 打开**，脚本会自动完成复制到 `/Applications`、解除系统隔离（`xattr -cr`）、登记访达扩展、检测/提示安装 `svn` 并启动应用。
   - **手动方式**：将 `macsvn.app` 拖入 **Applications** 后打开。
2. 启动 **macsvn**，如果访达扩展尚未勾选，主窗口顶部会自动显示引导条，点击按钮即可前往系统设置并重启访达。
3. 将任意 SVN 工作副本文件夹**直接拖入主窗口**（或点击「登记…」/「检出…」）即可开始使用。
4. 关闭主窗口后程序会在顶部菜单栏常驻；可在「偏好设置（`⌘,`）→ 通用」中开启**开机时在菜单栏后台启动**。

> 如需签名并公证后再对外分发，设置环境变量即可：
> ```bash
> export MACSVN_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
> export MACSVN_NOTARY_PROFILE="your-notarytool-profile"
> make dmg
> ```
> 本机自用不需要 Apple 开发者证书，未设置证书时会自动使用 ad-hoc 签名，访达扩展同样可以正常登记。

> **GitHub Actions 自动发版**：已配置 [`.github/workflows/release.yml`](.github/workflows/release.yml)，推送 `v*` 标签后会自动运行单测、构建 Apple Silicon (`arm64`) 与 Intel (`x86_64`) 双版本 DMG，并生成分类变更日志与 GitHub Release：
> ```bash
> git tag v0.3.0
> git push origin v0.3.0
> ```
> 如需在 CI 中启用 Developer ID 正式签名，可在仓库 Secrets 配置 `MACOS_CERTIFICATE_P12`、`MACOS_CERTIFICATE_PASSWORD` 与 `MACSVN_SIGN_IDENTITY`；未配置时自动使用 ad-hoc 签名。

### 方式二：源码一键安装到本机

```bash
make install
```

等同于执行 `./scripts/install.sh`：编译 Release 版本、安装到 `/Applications/macsvn.app`、签名并自动登记访达扩展。

### 卸载

```bash
make uninstall
# 如需同时清除配置、日志与钥匙串记录：
./scripts/uninstall.sh --purge
```

## 开发与构建

版本号统一在根目录 [`VERSION`](VERSION) 文件维护，构建与打包时会自动写入主程序和访达扩展的 `Info.plist`。

```bash
make           # Debug 构建 -> build/macsvn.app
make release   # Release 优化构建 -> build/macsvn.app
make dmg       # 构建标准 DMG 安装包 -> dist/
make test      # 运行核心单测
make verify    # 校验扩展类型、app-sandbox entitlement 与签名
make clean     # 清理 build/、dist/、.build/
```

> **访达扩展登记机制说明**：扩展二进制必须链接为 `MH_EXECUTE`（入口 `_NSExtensionMain`），且 `app-sandbox` entitlement 必须写入签名（若用 `-bundle` 编成 `MH_BUNDLE`，`codesign` 会静默丢弃 entitlements，导致 `pkd` 拒绝登记）。`make` 末尾的 `verify` 会自动校验。

## 启用访达右键菜单

1. 确保应用位于 `/Applications/macsvn.app`（如从其他位置打开，主窗口顶部提供一键「移至应用程序」）。
2. 在主窗口**登记至少一个工作副本**（或检出）。未登记时访达不会显示 macsvn 菜单。
3. 前往 **系统设置 → 隐私与安全性 → 扩展 → macsvn 扩展**，勾选 **访达 / Finder**（不要只开「文件提供程序」）。
4. 在主窗口顶部横幅、菜单栏或「偏好设置 → 扩展与诊断」中点击 **重启访达**。
5. 工具栏按钮：访达工具栏右键 →「自定义工具栏…」→ 拖入 `macsvn`。

iCloud 云盘及 Dropbox / OneDrive 等由 File Provider 接管的目录不会显示 Finder Sync 菜单，这类目录仍可在主窗口操作。

## 数据与日志

数据统一存放在 `~/Library/Application Support/macsvn/`：

| 文件 | 内容 |
|---|---|
| `settings.json` | svn 路径、菜单选项、外部比较工具、提交说明历史 |
| `working-copies.json` | 已登记的工作副本 |
| `status.json` | 角标与本地改动状态 |
| `macsvn.log` | 命令、退出码与扩展日志（不含密码） |

密码保存在系统钥匙串，服务名 `local.macsvn`。开机自启配置位于 `~/Library/LaunchAgents/local.macsvn.plist`。
