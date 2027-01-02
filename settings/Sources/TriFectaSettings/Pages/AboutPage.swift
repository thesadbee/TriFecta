//
//  关于页：原生 macOS Form(.grouped) —— 版本信息、GitHub 更新检查、引导入口、开源致谢与卸载。
//
import SwiftUI
import AppKit
import TriFectaSettingsCore

struct AboutPage: View {
  @EnvironmentObject private var state: AppState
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
    return "当前 \(imeVersion) → 最新 \(latest)" + (updater.hasUpdate ? "（有新版本）" : "（已是最新）")
  }

  var body: some View {
    Form {
      // MARK: - 顶部图标与版本信息
      Section {
        VStack(spacing: 8) {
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
                .foregroundStyle(Color.accentColor)
            }
          }
          Text("TriFecta")
            .font(.title2.weight(.semibold))
          Text("输入法 \(imeVersion) · 设置 \(settingsVersion)")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
      }

      // MARK: - 版本更新
      Section("版本更新") {
        LabeledContent {
          HStack(spacing: 8) {
            if updater.hasUpdate, let tag = updater.latest {
              Button("下载安装包") { open(Links.releases + "/download/" + tag + "/TriFecta.pkg") }
                .buttonStyle(.borderedProminent)
            }
            Button("发布页") { open(Links.releases) }
            Button("检查更新") { Task { await updater.refresh() } }
              .disabled(updater.loading)
          }
        } label: {
          SettingRowLabel("TriFecta 更新", subtitle: trifectaLine)
        }

        Toggle("打开设置时及每 24 小时自动检查更新", isOn: $autoCheck)

        LabeledContent {
          Button("打开上游 Releases") { open(Links.squirrelReleases) }
        } label: {
          SettingRowLabel(
            "上游 Squirrel 引擎",
            subtitle: "\(updater.squirrelLine)（上游 rime/Squirrel 引擎版本，非 TriFecta 更新）"
          )
        }
      }

      // MARK: - 引导、文档与致谢
      Section("引导与开源致谢") {
        LabeledContent {
          Button("打开引导") {
            state.openOnboarding(firstInstall: false)
          }
        } label: {
          SettingRowLabel(
            "交互与设置引导",
            subtitle: "随时重新体验触发 / 常驻 / 滑块三模式、实时预览三色/透明与吐司猫桌宠（退出可无痕还原）"
          )
        }

        LabeledContent("GitHub 仓库") {
          Button("打开") { open(Links.repo) }
        }

        LabeledContent("Rime Wiki（上游文档）") {
          Button("打开") { open("https://github.com/rime/home/wiki") }
        }

        LabeledContent {
          Button("查看致谢") { showingAcknowledgmentsSheet = true }
        } label: {
          SettingRowLabel(
            "开源协议与第三方致谢",
            subtitle: "含 Rime / Squirrel / Sparkle 与桌宠联动素材 Obsidian Prism（GPL-3.0）"
          )
        }
      }

      // MARK: - 卸载
      Section {
        LabeledContent {
          if uninstalling {
            HStack(spacing: 6) {
              ProgressView().controlSize(.small)
              Text("等待授权…")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          } else {
            Button("卸载…", role: .destructive) {
              uninstallError = nil
              removeUserData = false
              showingUninstallSheet = true
            }
          }
        } label: {
          SettingRowLabel(
            "卸载 TriFecta",
            subtitle: "移除输入法本体、注销系统输入源并清理缓存，彻底避免系统设置残留幽灵项"
          )
        }

        if let err = uninstallError {
          Label("卸载未启动：\(err)", systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.red)
        }
      } header: {
        Text("移除")
      } footer: {
        Text("TriFecta：基于 Rime/Squirrel 的 macOS 中文输入法（GPL-3.0）")
      }
    }
    .formStyle(.grouped)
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
    VStack(spacing: 0) {
      HStack {
        Text("开源协议与第三方致谢")
          .font(.headline)
        Spacer()
        Button("完成") { onClose() }
          .keyboardShortcut(.cancelAction)
      }
      .padding(16)

      Divider()

      Form {
        Section {
          VStack(alignment: .leading, spacing: 6) {
            Text("""
            Copyright © 2026 RMvdesi（github.com/RMvdesi/obsidian-prism）
            以下 5 组桌宠 AI 联动待机动作引用了 Obsidian Prism（黑曜棱镜，dual-mascot-rig.js）的像素造型数据，与 TriFecta（GPL-3.0）协议完全兼容：
            • CLAWD_PARTS（Claude 蟹 Clawd）→ idle_collabClawd
            • CAT_PARTS（Gemini 紫猫）→ idle_collabGemini
            • DRAGON_PARTS & dragonFlame1（GPT 白龙）→ idle_collabDragon
            • WHALE_PARTS & whale_spout（DeepSeek 蓝鲸 Deepy）→ idle_collabWhale
            • MINI_SPRITES（牛仔 / 墨镜 / 法师三小只）→ idle_collabMinis
            """)
            .font(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            Button("打开 Obsidian Prism 仓库") { onOpenURL("https://github.com/RMvdesi/obsidian-prism") }
              .buttonStyle(.link)
          }
        } header: {
          Text("桌面小宠物 AI 联动像素形象 — Obsidian Prism (GPL-3.0-only)")
        }

        Section("Obsidian Prism 上游致谢保留 (MIT)") {
          VStack(alignment: .leading, spacing: 6) {
            Text("""
            • 0DNANCY/agy-claude-style（MIT）：像素桌宠骨架与动画架构基础。
            • wp3171216237/dsh-TUI（MIT）：DeepSeek 蓝鲸 Deepy 剪影与喷水造型参考。
            """)
            .font(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            Button("打开 agy-claude-style") { onOpenURL("https://github.com/0DNANCY/agy-claude-style") }
              .buttonStyle(.link)
          }
        }

        Section("核心输入法引擎与框架 (GPL-3.0 / BSD / MIT)") {
          VStack(alignment: .leading, spacing: 6) {
            Text("""
            • Rime / librime（BSD-3-Clause）与 Squirrel 鼠鬚管（GPL-3.0）
            • Plum（東風破）及各开源拼音/字形方案词库
            • Sparkle（MIT）、Yams（MIT）
            """)
            .font(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            Button("打开 rime/squirrel") { onOpenURL("https://github.com/rime/squirrel") }
              .buttonStyle(.link)
          }
        }
      }
      .formStyle(.grouped)
    }
    .frame(width: 580, height: 480)
  }
}

private struct UninstallConfirmSheet: View {
  @Binding var removeUserData: Bool
  let onCancel: () -> Void
  let onConfirm: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 12) {
        Image(systemName: "exclamationmark.triangle.fill")
          .font(.title)
          .foregroundStyle(.red)
        VStack(alignment: .leading, spacing: 2) {
          Text("确认卸载 TriFecta？")
            .font(.headline)
          Text("将执行彻底清理，卸载完成后输入法将从系统输入源列表中消失。")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
      }

      GroupBox("本次卸载将执行以下操作") {
        VStack(alignment: .leading, spacing: 4) {
          Text("• 禁用并移除「TriFecta / Squirrel」输入源与系统偏好缓存")
          Text("• 删除 /Library/Input Methods/Squirrel.app 及安装包记录")
          Text("• 清理 LaunchServices 注册记录并刷新输入法菜单服务")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
      }

      VStack(alignment: .leading, spacing: 4) {
        Toggle("同时删除个人词库、自定义短语与配置（~/Library/Rime）", isOn: $removeUserData)
          .toggleStyle(.checkbox)
        Text(removeUserData
             ? "警告：勾选后个人词频、自定义短语与 YAML 配置将被永久删除，建议先在「同步」页导出备份。"
             : "默认保留 ~/Library/Rime，日后重新安装 TriFecta 仍可继承原有词库与配置。")
          .font(.caption)
          .foregroundStyle(removeUserData ? Color.red : Color.secondary)
          .padding(.leading, 20)
      }

      Text("点击「确认卸载」后会弹出系统管理员密码 / 触控 ID 授权框；若取消授权，系统不会发生任何改动。")
        .font(.caption)
        .foregroundStyle(.secondary)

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
    .frame(width: 470)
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
