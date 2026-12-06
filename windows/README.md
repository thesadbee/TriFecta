# TriFecta for Windows

基于 **Rime (`librime` 1.17.0 + `librime-lua`)** 与定制版 **Weasel TSF (`v0.17.4`)** 构建的 Windows 原生中文输入法，完整移植 macOS 版 [TriFecta](https://github.com/thesadbee/TriFecta) 的核心特性，同时保持极简、轻量、不阻塞资源管理器（`explorer.exe`）。

## 核心特性

- **红/黄/绿三色分组选字**：候选 6~9 个时支持三种交互模式（**触发模式 `trigger`** / **常驻模式 `dwell`** / **滑块模式 `slider`**），1/2/3 选组、再按 1/2/3 精准选字，选完自动回蓝色；二级选字自动淡出未选组胶囊，仅在分组状态真实变化时触发轻柔淡入过渡。
- **Shift 体验对齐 macOS**：空闲态按住 `Shift + 字母` 直接上屏大写并抑制 1 秒内的 Shift 切换，轻按 `Shift` 切换中英文。
- **与 macOS 共享词库与 Lua 增强**：直接同步仓库 `data/plum/` 下的全套 Rime 方案、词库、OpenCC 表与 Lua 脚本（`emoji_filter`、`english_translator`、`symbol_translator`、`quote`、`rare_char_filter`、`hyphen_priority`）。
- **独立轻量设置面板（`TriFectaSettings.exe`）**：原生 Win32 C++ + 系统内置 Edge WebView2（静态链接、单文件仅 ~567 KB，永不注入宿主进程），支持 7 个完整设置页（输入 / 外观 / 界面 / 快捷键 / 自定义短语 / 同步与备份 / 关于），逐行无损编辑 YAML 并即时重新部署。
- **独立隔离与防资源管理器卡死加固**：
  - 独立 TSF GUID、独立注册表 `Software\TriFecta`、独立命名管道 `TriFectaNamedPipe` 与用户目录 `%AppData%\TriFecta`，可与原版小狼毫和平共存。
  - 客户端命名管道全量改为 `FILE_FLAG_OVERLAPPED` + **250ms 硬超时 + `CancelIoEx`**，连接重试上限 `2 × 60ms`，服务端异常时 TSF 立即放行按键，绝不卡死 `explorer.exe`。
  - 移除 `WH_KEYBOARD_LL` 全局钩子、移除 `WinSparkle` 第三方更新器、移除 `cmd.exe`/`start_service.bat` 弹窗拉起、修复上游 `WeaselTSF::Deactivate()` 重复反注册与悬空 `this` 线程风险。

## 本地构建步骤

环境要求：Windows 10/11、Visual Studio 2022/2026（含 C++ 桌面开发 + ATL/MFC）、NSIS 3.x。

```powershell
# 1. 下载预编译 librime (含 Lua)、Boost 1.88.0 源码、WebView2 SDK
.\windows\scripts\fetch-deps.ps1

# 2. 编译 Boost 静态库（x64 + Win32，/MT）
.\windows\scripts\build-boost.ps1

# 3. 同步共享 Rime/Lua 数据并编译 Weasel TSF + Server + Deployer + Setup（x64 + Win32）
.\windows\scripts\build-weasel.ps1 -Version 1.1.7

# 4. 编译原生 WebView2 设置程序（TriFectaSettings.exe）
.\windows\scripts\build-settings.ps1

# 5. 验证 Rime 方案与 Lua 部署
.\windows\scripts\verify-rime-data.ps1

# 6. 打包 NSIS 安装程序（输出至 windows\build\TriFecta-v1.1.7-Windows-Setup.exe）
.\windows\scripts\build-installer.ps1 -Version 1.1.7
```

## 分支与共用 Release 规范

- **`main` 分支**：macOS 主分支，**严格只读**（仅拉取/同步，Windows 开发绝不向 `main` 提交或推送）。
- **`win-main` 分支**：Windows 主分支。所有 Windows 功能开发从 `win-main` 切出特性分支（如 `feat/...`），验证通过后合并回 `win-main`。
- **与 macOS 共用 GitHub Release 页面**：
  - **方式 A（推荐，GitHub Actions）**：在 GitHub Actions 中手动触发 `Windows Build & Shared Release`，填写 `release_tag`（例如 `v1.1.7`），CI 会自动编译并将 `TriFecta-v1.1.7-Windows-Setup.exe` 与 SHA256 校验文件**追加**到现有的 `v1.1.7` Release 页面（保留 macOS 的 `.pkg` 资产不变）。
  - **方式 B（推送 Windows 标签）**：在 `win-main` 上打 `win-v1.1.7` 标签并推送，CI 自动剥离 `win-` 前缀并追加到 `v1.1.7` 共用 Release。
  - **方式 C（本地脚本）**：运行 `.\windows\scripts\publish-shared-release.ps1 -Tag v1.1.7`。
