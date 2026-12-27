//
//  关于：版本信息、GitHub 链接、更新检查。
//  更新分为两块，避免混淆：
//   - Squirrel 更新：来自上游 rime/Squirrel 仓库（引擎本体），与 TriFecta 版本无关；
//   - TriFecta 更新：来自 thesadbee/TriFecta 仓库（项目自身的发布版本）。
//
import SwiftUI
import AppKit
import TriFectaSettingsCore

struct AboutPage: View {
  @EnvironmentObject private var state: AppState
  @Environment(\.appTheme) private var theme
  @ObservedObject var updater: AboutUpdateModel
  @Binding var autoCheck: Bool
  @State private var showingUninstallSheet = false
  @State private var showingAcknowledgmentsSheet = false
  @State private var removeUserData = false
  @State private var uninstalling = false
  @State private var uninstallError: String?

  private enum Links {
    static let repo = "https://github.com/thesadbee/TriFecta"
    static let releases = "https://github.com/thesadbee/TriFecta/releases"
    static let squirrelReleases = "https://github.com/rime/squirrel/releases"
  }

  private var imeVersion: String { updater.current ?? "未知" }

  private var settingsVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
  }

  private func open(_ url: String) {
    if let u = URL(string: url) {
      NSWorkspace.shared.open(u)
    }
  }

  private var trifectaLine: String {
    if updater.loading { return "正在检查…" }
    if let error = updater.error { return "检查失败：\(error)" }
    guard let latest = updater.latest else { return "当前 \(imeVersion)" }
    return "当前 \(imeVersion) → 最新 \(latest)" + (updater.hasUpdate ? "（有新版本）" : "")
  }

  var body: some View {
    PageScroll(title: "关于", footer: "TriFecta：基于 Rime/Squirrel 的 macOS 中文输入法（GPL-3.0）") {
      SettingCard {
        VStack(spacing: 10) {
          Group {
            if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
               let appIcon = NSImage(contentsOf: iconURL) {
              Image(nsImage: appIcon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 64, height: 64)
            } else {
              Image(systemName: "character.book.closed.fill")
                .font(.system(size: 44))
                .foregroundColor(theme.accent)
            }
          }
          Text("TriFecta")
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(theme.accent)
          Text("输入法 \(imeVersion) · 设置 \(settingsVersion)")
            .font(.system(size: 12))
            .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
      }

      SettingCard {
        // —— 上游 Squirrel 引擎更新（与 TriFecta 版本无关）——
        SettingRow("Squirrel 更新（上游）",
                   subtitle: "上游 rime / 鼠鬚管 引擎版本，非 TriFecta 版本更新",
                   icon: "arrow.triangle.2.circlepath",
                   divider: false) {
          VStack(alignment: .trailing, spacing: 4) {
            Text(updater.squirrelLine)
              .font(.system(size: 11))
              .foregroundColor(.secondary)
            Button("打开上游 Releases") { open(Links.squirrelReleases) }
          }
        }
      }

      SettingCard {
        // —— TriFecta 项目自身更新 ——
        SettingRow("TriFecta 更新",
                   subtitle: "从 GitHub 检查 macOS 发布版本",
                   icon: "arrow.triangle.2.circlepath",
                   divider: false) {
          VStack(alignment: .trailing, spacing: 4) {
            Text(trifectaLine)
              .font(.system(size: 11))
              .foregroundColor(.secondary)
            Toggle("打开设置时及每 24 小时自动检查", isOn: $autoCheck)
              .font(.caption)
            HStack {
              if updater.hasUpdate, let tag = updater.latest {
                Button("下载安装包") { open(Links.releases + "/download/" + tag + "/TriFecta.pkg") }
              }
              Button("发布页") { open(Links.releases) }
              Button("检查更新") { Task { await updater.refresh() } }
                .disabled(updater.loading)
            }
          }
        }
      }

      SettingCard {
        SettingRow(
          "交互与设置引导",
          subtitle: "随时重新体验触发 / 常驻 / 滑块三模式、实时预览三色/透明与吐司猫桌宠（点退出可无痕还原当前设置）",
          icon: "sparkles",
          divider: false
        ) {
          Button("打开引导") {
            state.openOnboarding(firstInstall: false)
          }
        }
      }

      SettingCard {
        SettingRow("GitHub 仓库", icon: "arrow.up.right.square") {
          Button("打开") { open(Links.repo) }
        }
        SettingRow("Rime Wiki（上游文档）", icon: "book") {
          Button("打开") { open("https://github.com/rime/home/wiki") }
        }
        SettingRow(
          "开源协议与第三方致谢",
          subtitle: "含 Rime / Squirrel / Sparkle 与桌宠联动素材 Obsidian Prism（黑曜棱镜 · GPL-3.0）及上游 MIT 致谢",
          icon: "heart.text.square",
          divider: false
        ) {
          Button("查看致谢") { showingAcknowledgmentsSheet = true }
        }
      }

      SettingCard {
        SettingRow("卸载 TriFecta",
                   subtitle: "移除输入法本体、注销系统输入源并清理缓存，彻底避免系统设置残留幽灵项",
                   icon: "trash",
                   divider: false) {
          if uninstalling {
            HStack(spacing: 6) {
              ProgressView().controlSize(.small)
              Text("等待授权…")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
          } else {
            Button("卸载…", role: .destructive) {
              uninstallError = nil
              removeUserData = false
              showingUninstallSheet = true
            }
            .foregroundColor(.red)
          }
        }
        if let err = uninstallError {
          Text("卸载未启动：\(err)")
            .font(.system(size: 11))
            .foregroundColor(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
      }
    }
    .task { await updater.checkSquirrel() }
    .sheet(isPresented: $showingAcknowledgmentsSheet) {
      AcknowledgmentsSheet(
        onOpenURL: { open($0) },
        onClose: { showingAcknowledgmentsSheet = false }
      )
    }
    .sheet(isPresented: $showingUninstallSheet) {
      UninstallConfirmSheet(
        removeUserData: $removeUserData,
        onCancel: { showingUninstallSheet = false },
        onConfirm: {
          showingUninstallSheet = false
          startUninstall()
        }
      )
    }
  }

  private func startUninstall() {
    guard !uninstalling else { return }
    uninstalling = true
    uninstallError = nil
    let options = UninstallOptions.current(
      paths: state.repo.paths,
      removeUserData: removeUserData,
      showCompletionDialog: true
    )
    DispatchQueue.global(qos: .userInitiated).async {
      let result: Result<UninstallLaunchOutcome, Error>
      do {
        result = .success(try Uninstaller.launchUninstall(options: options))
      } catch {
        result = .failure(error)
      }
      DispatchQueue.main.async {
        switch result {
        case .success(.started):
          // 管理员授权通过且独立卸载脚本已脱离运行：立即退出自身释放 bundle 句柄
          NSApp.terminate(nil)
        case .success(.cancelled):
          uninstalling = false
        case .failure(let error):
          uninstalling = false
          uninstallError = error.localizedDescription
        }
      }
    }
  }
}

private struct AcknowledgmentsSheet: View {
  let onOpenURL: (String) -> Void
  let onClose: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("开源协议与第三方致谢")
          .font(.system(size: 15, weight: .semibold))
        Spacer()
        Button("关闭") { onClose() }
      }

      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          sectionBox(
            title: "桌面小宠物（吐司猫）AI 联动像素形象 — Obsidian Prism",
            badge: "GPL-3.0-only",
            body: """
            Copyright © 2026 RMvdesi（github.com/RMvdesi/obsidian-prism）
            以下 5 组桌宠 AI 联动待机动作引用了 Obsidian Prism（黑曜棱镜，dual-mascot-rig.js）的像素造型数据，与 TriFecta（GPL-3.0）协议完全兼容：
            • CLAWD_PARTS（Claude 蟹 Clawd）→ idle_collabClawd
            • CAT_PARTS（Gemini 紫猫）→ idle_collabGemini
            • DRAGON_PARTS & dragonFlame1（GPT 白龙）→ idle_collabDragon
            • WHALE_PARTS & whale_spout（DeepSeek 蓝鲸 Deepy）→ idle_collabWhale
            • MINI_SPRITES（牛仔 / 墨镜 / 法师三小只）→ idle_collabMinis
            """,
            linkLabel: "打开 Obsidian Prism 仓库",
            linkURL: "https://github.com/RMvdesi/obsidian-prism"
          )

          sectionBox(
            title: "Obsidian Prism 上游致谢保留",
            badge: "MIT License",
            body: """
            • 0DNANCY/agy-claude-style（MIT）：像素桌宠骨架与动画架构基础。
            • wp3171216237/dsh-TUI（MIT）：DeepSeek 蓝鲸 Deepy 剪影与喷水造型参考。
            """,
            linkLabel: "打开 agy-claude-style",
            linkURL: "https://github.com/0DNANCY/agy-claude-style"
          )

          sectionBox(
            title: "核心输入法引擎与框架",
            badge: "GPL-3.0 / BSD / MIT",
            body: """
            • Rime / librime（BSD-3-Clause）与 Squirrel 鼠鬚管（GPL-3.0）
            • Plum（東風破）及各开源拼音/字形方案词库
            • Sparkle（MIT）、Yams（MIT）
            """,
            linkLabel: "打开 rime/squirrel",
            linkURL: "https://github.com/rime/squirrel"
          )
        }
      }
    }
    .padding(18)
    .frame(width: 580, height: 460)
  }

  private func sectionBox(
    title: String,
    badge: String,
    body: String,
    linkLabel: String,
    linkURL: String
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(title)
          .font(.system(size: 13, weight: .semibold))
        Spacer()
        Text(badge)
          .font(.system(size: 10, weight: .medium, design: .monospaced))
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Capsule().fill(Color.primary.opacity(0.08)))
      }
      Text(body)
        .font(.system(size: 11.5))
        .foregroundColor(.secondary)
        .textSelection(.enabled)
      Button(linkLabel) { onOpenURL(linkURL) }
        .font(.system(size: 11.5))
    }
    .padding(12)
    .background(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(Color.primary.opacity(0.04))
    )
  }
}

private struct UninstallConfirmSheet: View {
  @Binding var removeUserData: Bool
  let onCancel: () -> Void
  let onConfirm: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        Image(systemName: "exclamationmark.triangle.fill")
          .font(.system(size: 24))
          .foregroundColor(.red)
        VStack(alignment: .leading, spacing: 2) {
          Text("确认卸载 TriFecta？")
            .font(.system(size: 15, weight: .semibold))
          Text("将执行彻底清理，卸载完成后输入法将从系统输入源列表中消失。")
            .font(.system(size: 12))
            .foregroundColor(.secondary)
        }
      }

      VStack(alignment: .leading, spacing: 5) {
        Text("本次卸载将执行以下操作：")
          .font(.system(size: 12, weight: .medium))
        Text("• 禁用并移除「鼠鬚管 / Squirrel」输入源与系统偏好缓存")
        Text("• 删除 /Library/Input Methods/Squirrel.app 及安装包记录")
        Text("• 清理 LaunchServices 注册记录并刷新输入法菜单服务")
      }
      .font(.system(size: 12))
      .foregroundColor(.secondary)
      .padding(10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(Color.primary.opacity(0.04))
      )

      VStack(alignment: .leading, spacing: 4) {
        Toggle("同时删除个人词库、自定义短语与配置（~/Library/Rime）", isOn: $removeUserData)
          .toggleStyle(.checkbox)
          .font(.system(size: 12, weight: .medium))
        Text(removeUserData
             ? "警告：勾选后个人词频、自定义短语与 YAML 配置将被永久删除，建议先在「同步」页导出备份。"
             : "默认保留 ~/Library/Rime，日后重新安装 TriFecta 仍可继承原有词库与配置。")
          .font(.system(size: 11))
          .foregroundColor(removeUserData ? .red : .secondary)
          .padding(.leading, 20)
      }

      Text("点击「确认卸载」后会弹出系统管理员密码 / 触控 ID 授权框；若取消授权，系统不会发生任何改动。")
        .font(.system(size: 11))
        .foregroundColor(.secondary)

      HStack {
        Spacer()
        Button("取消", action: onCancel)
          .keyboardShortcut(.cancelAction)
        Button("确认卸载", role: .destructive, action: onConfirm)
          .buttonStyle(.borderedProminent)
          .tint(.red)
      }
      .padding(.top, 4)
    }
    .padding(20)
    .frame(width: 460)
  }
}

@MainActor
final class AboutUpdateModel: ObservableObject {
  let current = ReleaseCheck.installedVersion(at: ConfigPaths.autodetect().imeInfoPlist)
  @Published var squirrelLine = "获取中…"
  @Published var latest: String?
  @Published var loading = false
  @Published var error: String?

  var hasUpdate: Bool {
    guard let current, let latest else { return false }
    return ReleaseCheck.isNewer(current: current, latest: latest)
  }

  func refresh() async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    do {
      latest = try await ReleaseCheck.latest(repo: "thesadbee/TriFecta")
      error = nil
    } catch {
      guard !Task.isCancelled else { return }
      self.error = error.localizedDescription
      latest = nil
    }
  }

  func checkSquirrel() async {
    do {
      let tag = try await ReleaseCheck.latest(repo: "rime/squirrel")
      squirrelLine = "上游最新 " + tag
    } catch {
      squirrelLine = "检查失败：" + error.localizedDescription
    }
  }
}
