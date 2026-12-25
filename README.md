<div align="center">
  <img src="./icon.png" width="128" height="128" alt="TriFecta Logo" />
  <h1>TriFecta</h1>
  <p><strong>三色三选，一按即中——用颜色让你从容三选一的 macOS 中文输入法。</strong></p>

  <p>
    <a href="https://github.com/thesadbee/TriFecta/releases">
      <img src="https://img.shields.io/github/v/release/thesadbee/TriFecta?style=for-the-badge&logo=github" alt="Release" />
    </a>
    <a href="https://github.com/thesadbee/TriFecta/stargazers">
      <img src="https://img.shields.io/github/stars/thesadbee/TriFecta?style=for-the-badge&logo=github&color=ffb800" alt="Stars" />
    </a>
    <a href="https://github.com/thesadbee/TriFecta/releases">
      <img src="https://img.shields.io/github/downloads/thesadbee/TriFecta/total?style=for-the-badge&logo=github" alt="Downloads" />
    </a>
    <a href="LICENSE.txt">
      <img src="https://img.shields.io/badge/License-GPL_3.0-blue.svg?style=for-the-badge" alt="License" />
    </a>
  </p>

  <p>
    <a href="https://github.com/thesadbee/TriFecta/releases/latest">下载最新版</a> ｜
    <a href="https://github.com/thesadbee/TriFecta/issues">提交 Issue</a> ｜
    <a href="./README.en.md">English</a>
  </p>
</div>

---

## ✨ v1.1.9 更新：吐司猫桌面小宠物

全新内置 **吐司猫（Toast Cat）鼠标跟随桌面小宠物**，与 TriFecta 三色输入法深度联动：

- **三色与滑块联动**：按对应颜色选字立即弹出红 / 黄 / 绿吐司，滑块翻组触发前后切换动画，动作干脆不拖沓；
- **全 28 组动作**：包含鼠标交互（左键点按 / 长按 / 右键 / 拖拽）与 16 组趣味待机及 AI 联动彩蛋，靠近屏幕边缘自动规避；
- **双画风 & 自定义皮肤**：默认 **B 组像素风**，可在设置中一键切换 **A 组顺滑风**、调节大小与光标间距，或导入自定义 ZIP 动画包（C 组、D 组……）。

<div align="center">
  <img src="./docs/TriFecta_v1.1.9_Pet_All28_Actions.gif" width="680" alt="TriFecta v1.1.9 吐司猫桌面小宠物全 28 组动作展示" />
</div>

---

**TriFecta（三色输入法）** 是一款基于 **Rime（Squirrel）** 的 macOS 中文输入法。它解决了原生输入法“候选字编号靠后（7/8/9）要凑近看编号、还得伸手去够数字键”的痛点——用三色分组加 `～` 键精准选字，让你的手指始终不离 `～ 1 2 3` 四个键。

本项目基于 [rime/squirrel](https://github.com/rime/squirrel) 定制（GPL-3.0），可打包为已签名并公证的 `.pkg`，安装后自动完成输入源注册。

## 核心优势

- **三色分组，精准选字**：候选字均分成 3 组，红 / 黄 / 绿三色区分。按 `～` 开启三色，`1/2/3` 选组，再按 `1/2/3` 选字，其它组褪色聚焦，选完自动回蓝。
- **三种输入模式**：触发（`～` 开启三色选字）、常驻（无需触发键，自动打开三色一级菜单）、滑块（二级菜单常驻显示，触发键向后滑动一组，支持回退键）。通过设置面板滑条一键切换。
- **图形化设置面板**：微信输入法风格，左侧导航 + 右侧面板，鼠标点按调参，替代手改 `~/Library/Rime/*.yaml`，保存后立即重新部署。手改 YAML 的方式完全保留。
- **中英混输体验**：`Shift` + 字母直接输出大写，不进入拼音候选，不影响后续中文输入；单 / 双引号左右交替，不再永远只有左半边。
- **原生观感与动画**：横向胶囊候选框、玻璃透明底、状态切换带干净的 `easeInEaseOut` 过渡，不会每次打字都闪。

## 下载与安装

请前往 [GitHub Releases](https://github.com/thesadbee/TriFecta/releases/latest) 下载适合你的安装包。

| 安装方式 | 推荐场景 | 说明 |
| --- | --- | --- |
| **`.pkg`**（推荐） | 普通用户 | 已签名 + 公证，双击即装，自动完成输入源注册 / Rime 方案部署 / 启用选中 |
| **`.dmg`** | 备用 / 手动安装 | 终端一行命令完成安装，脚本自动剥离隔离属性并注册 |
| **源码构建** | 开发者 | `make release` / `make package`，见下文 |

**方式 A：`.pkg`（推荐）**

1. 下载并打开 `TriFecta.pkg`；
2. 按安装向导输入管理员密码；
3. 安装完成后，**系统设置 → 键盘 → 输入法 中 Squirrel（鼠鬚管）已自动出现**，用 `⌃Control + 空格` 切换到 Squirrel 即可打字。

> 若安装后系统输入法列表未刷新，注销重登一次即可（HIToolbox 缓存刷新）。

<details>
<summary><b>方式 B：`.dmg` 安装详细步骤</b></summary>
<br>

> 注意：不要双击 `安装.command` 或 Squirrel.app —— App 是 ad-hoc 签名，双击会被 macOS 拦截。

下载本 dmg，双击打开（挂载到 /Volumes/TriFecta），打开终端粘贴运行：

```bash
cd /Volumes/TriFecta
sudo bash 安装.command
```

脚本会自动：剥离隔离属性 → 复制到 `/Library/Input Methods` → 注册输入源 → 构建 Rime 方案数据 → 启用并选中。全程只需输一次登录密码，看到 `✔ 安装完成！` 即成功。（构建方案数据约 10~60 秒，窗口看似卡住是正常的，别关。）

若仍被拦（提示 `com.apple.quarantine`），先手动清一次再运行：

```bash
xattr -dr com.apple.quarantine /Volumes/TriFecta/安装.command 2>/dev/null
cd /Volumes/TriFecta && sudo bash 安装.command
```

安装后：系统设置 → 键盘 → 输入法 → 点 “+” → 搜索 “Squirrel”（或“鼠鬚管”）→ 添加，用 `⌃Control + 空格` 切到 Squirrel。

</details>

<details>
<summary><b>卸载</b></summary>
<br>

**方式一：设置页一键卸载（推荐）**

打开 **TriFecta 设置 → 关于 → 卸载 TriFecta…**，按提示输入管理员密码 / 触控 ID 即可彻底卸载（自动禁用输入源、移除 `/Library/Input Methods/Squirrel.app`、清理 LaunchServices 注册缓存并刷新系统输入法列表，可选是否同时删除 `~/Library/Rime` 词库与配置）。

> 升级新版本或同版本重装无需先卸载，直接双击新版 `TriFecta.pkg` 覆盖安装即可。

**方式二：终端手动彻底卸载（兜底）**

若无法打开设置窗口，可在仓库目录运行 `sudo bash scripts/uninstall.sh`（加 `--remove-user-data` 可同时清空 `~/Library/Rime`），或在终端执行：

```bash
"/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel" --disable-input-source 2>/dev/null || true
sudo bash -c '
pkill -x Squirrel 2>/dev/null || true
pkill -x TriFectaSettings 2>/dev/null || true
sleep 0.5
pkill -9 -x Squirrel 2>/dev/null || true
pkill -9 -x TriFectaSettings 2>/dev/null || true
rm -rf "/Library/Input Methods/Squirrel.app"
pkgutil --forget im.rime.inputmethod.Squirrel 2>/dev/null || true
'
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREG" -u "/Library/Input Methods/Squirrel.app" 2>/dev/null || true
"$LSREG" -u "/Library/Input Methods/Squirrel.app/Contents/MacOS/TriFectaSettings.app" 2>/dev/null || true
rm -f ~/Library/Preferences/im.rime.inputmethod.Squirrel*.plist
killall TextInputMenuAgent TextInputSwitcher SystemUIServer 2>/dev/null || true
```

卸载后如需彻底清空使用习惯/词库，可再执行 `rm -rf ~/Library/Rime`。

</details>

## 从源码构建

### 可选的本地构建（CLT）

使用带 Swift 6 的 Command Line Tools 和 Python 3 即可构建当前架构的应用，无需完整 Xcode。保留 Swift 5 语言模式和原有 SwiftPM 清单。在全新克隆的仓库根目录准备依赖（已有依赖时跳过），沿用仓库中的方案和 OpenCC 数据：

```bash
git clone --depth 1 --branch 1.17.0 https://github.com/rime/librime.git librime
mkdir -p bin lib Frameworks download
curl -fL https://github.com/rime/librime/releases/download/1.17.0/rime-33e7814-macOS-universal.tar.bz2 -o download/rime.tar.bz2
tar -xjf download/rime.tar.bz2 -C librime
make copy-rime-binaries
curl -fL https://github.com/sparkle-project/Sparkle/releases/download/2.6.2/Sparkle-2.6.2.tar.xz -o download/sparkle.tar.xz
tar -xJf download/sparkle.tar.xz -C Frameworks Sparkle.framework
curl -fL https://raw.githubusercontent.com/rime/plum/b1be1969f914cc005add4090631b855db00c2591/rime-install -o bin/rime-install
chmod +x bin/rime-install
```

```bash
make clt
python3 -m unittest discover -s tests
bash scripts/check-app.sh  # 校验签名，在临时目录部署方案并测试输入
```

产物 `dist/Squirrel.app` 包含设置应用，使用本地 ad-hoc 签名。构建和验证不会安装输入法或修改 `~/Library/Rime`。发布通用安装包仍走下方 Xcode 流程。

### Xcode 构建

TriFecta 基于 [rime/squirrel](https://github.com/rime/squirrel)（GPL-3.0）定制。

- 环境：**Xcode**（14+，macOS 26 beta 亦可）、**cmake**（`brew install cmake`，若手动编译 librime）、**Rime / Squirrel 源码与依赖**

```bash
# 1. 拉取仓库（含 librime / plum / Sparkle 子模块）
git clone --recursive https://github.com/thesadbee/TriFecta.git
cd TriFecta

# 2. 用预编译 librime + Sparkle 快速就绪（跳过编译 librime/Boost）
bash ./action-install.sh

# 3. 构建
export DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer   # 若用 beta Xcode
make release
```

> 若在受限网络下 `git clone`/子模块/`plum` 拉取失败，可用 `codeload`/`raw.githubusercontent` 逐个以 tarball 下载替换（工程在多种环境下均可构建）。

产物：`build/Build/Products/Release/Squirrel.app`（工程仍沿用输入法标识 `im.rime.inputmethod.Squirrel`）。

打包为已签名 + 公证的 `.pkg`（含自动注册 / 部署脚本 `scripts/postinstall`）：

```bash
# 用 Developer ID Application 签名 app + Developer ID Installer 签名 pkg + 公证
# 详见 package/ 相关脚本与 Makefile package 目标
make package
```

## 配置

方案与外观可通过 Rime/主题配置或设置面板调整（`~/Library/Rime` 与工程 `data/`）：

- **三色**：`sources/SquirrelView.swift` 中 `groupColors`（红/黄/绿 RGB + alpha）。
- **分组规则**：候选数 N 均分为 3 组（`groupSize = ceil(N/3)`）。
- **三模式 / 触发键 / 回退键**：设置面板「快捷键」页，或 `~/Library/Rime/squirrel.yaml` 的 `group_colors/*`。
- **胶囊外观**：`data/squirrel.yaml`（`candidate_list_layout: linear`、`font_point`、`line_spacing`、`translucency` 等）。

## 参与项目开发

TriFecta 的进步离不开社区的反馈与贡献。如果遇到 Bug 或有新的功能点子，欢迎提交 [Issue](https://github.com/thesadbee/TriFecta/issues) 或 Pull Request。本项目基于 [Rime](https://github.com/rime/librime) / [Squirrel](https://github.com/rime/squirrel) 定制，遵循 **GPL-3.0** 协议。

---

特别感谢：[rime/librime](https://github.com/rime/librime)（[佛振](https://github.com/lotem) 等）、[rime/squirrel](https://github.com/rime/squirrel)（[Leo Liu](https://github.com/Lekensteyn) 等）、[rime/plum](https://github.com/rime/plum)、[sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) 及 rime-prelude / rime-luna-pinyin / rime-essay / rime-bopomofo / rime-cangjie / rime-stroke / rime-terra-pinyin / rime-quick / rime-double-pinyin 等方案数据。

桌面小宠物（吐司猫）AI 联动像素待机动作（`idle_collabClawd`、`idle_collabGemini`、`idle_collabDragon`、`idle_collabWhale`、`idle_collabMinis`）引用了 **[Obsidian Prism（黑曜棱镜）](https://github.com/RMvdesi/obsidian-prism)**（Copyright © 2026 RMvdesi，GPL-3.0-only）的像素形象数据，并保留其上游 MIT 致谢：[0DNANCY/agy-claude-style](https://github.com/0DNANCY/agy-claude-style) 与 [wp3171216237/dsh-TUI](https://github.com/wp3171216237/dsh-TUI)。完整第三方声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

TriFecta 的三色分组 + `～` 精准选字 + 三模式 + 设置面板等功能由 **DeepSeek Harness**（AI 编程代理）协助设计与实现。

## 历史 Logo 致谢

诚挚感谢贡献者 **白果（[@baiguoawa](https://github.com/baiguoawa)）** 为本项目先后设计制作过以下两版经典 Logo，奠定了 TriFecta 三色分组的核心视觉基因：

<div align="center">
  <table>
    <tr>
      <td align="center">
        <img src="./docs/logo-v1-baiguo.png" width="88" height="88" alt="TriFecta 初代 Logo（白果）" /><br />
        <sub><b>初代版（v1）</b><br />平铺三色条 + <code>~</code></sub>
      </td>
      <td align="center">
        <img src="./docs/logo-v2-baiguo.png" width="88" height="88" alt="TriFecta 二代叠影版 Logo（白果）" /><br />
        <sub><b>二代叠影版（v2）</b><br />三层叠影三色条 + <code>~</code></sub>
      </td>
    </tr>
  </table>
</div>
