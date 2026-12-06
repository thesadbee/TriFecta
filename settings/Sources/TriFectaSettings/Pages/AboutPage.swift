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
  @StateObject private var updater = AboutUpdateModel()
  @State private var showingUninstallSheet = false
  @State private var removeUserData = false
  @State private var uninstalling = false
  @State private var uninstallError: String?

  private enum Links {
    static let repo = "https://github.com/thesadbee/TriFecta"
    static let releases = "https://github.com/thesadbee/TriFecta/releases"
    static let squirrelReleases = "https://github.com/rime/squirrel/releases"
    static let squirrelFeed = "https://rime.github.io/release/squirrel/appcast.xml"
  }

  private var imeVersion: String {
    let plist = NSDictionary(contentsOf: state.repo.paths.imeInfoPlist) as? [String: Any]
    let short = plist?["CFBundleShortVersionString"] as? String
    let build = plist?["CFBundleVersion"] as? String ?? "—"
    if let s = short, !s.isEmpty { return "\(s) (\(build))" }
    return build
  }

  /// TriFecta 当前版本（对应发布 tag 的 v 前缀形式）
  private var trifectaCurrent: String { "v" + imeVersion }

  private var settingsVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
  }

  private func open(_ url: String) {
    if let u = URL(string: url) {
      NSWorkspace.shared.open(u)
    }
  }

  // 上游 Squirrel 版本行：当前 → 最新
  private var squirrelLine: String {
    let latest = updater.squirrelLatest ?? "获取中…"
    return "当前 \(imeVersion) → 上游最新 \(latest)"
  }

  // TriFecta 版本行：当前 → 最新（含“有新版本”提示）
  private var trifectaLine: String {
    if let lt = updater.trifectaLatest {
      let hasNew = AboutUpdateModel.isNewer(current: trifectaCurrent, latest: lt)
      return "当前 \(trifectaCurrent) → 最新 \(lt)\(hasNew ? "（有新版本）" : "")"
    }
    return "当前 \(trifectaCurrent) → 最新 获取中…"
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
            Text(squirrelLine)
              .font(.system(size: 11))
              .foregroundColor(.secondary)
            Button("打开上游 Releases") { open(Links.squirrelReleases) }
          }
        }
      }

      SettingCard {
        // —— TriFecta 项目自身更新 ——
        SettingRow("TriFecta 更新",
                   subtitle: "来自 thesadbee/TriFecta 仓库的项目版本",
                   icon: "arrow.triangle.2.circlepath",
                   divider: false) {
          VStack(alignment: .trailing, spacing: 4) {
            Text(trifectaLine)
              .font(.system(size: 11))
              .foregroundColor(.secondary)
            Button(updater.loading ? "检查中…" : "检查 TriFecta 更新") { updater.refresh() }
          }
        }
      }

      SettingCard {
        SettingRow("GitHub 仓库", icon: "arrow.up.right.square") {
          Button("打开") { open(Links.repo) }
        }
        SettingRow("Rime Wiki（上游文档）", icon: "book", divider: false) {
          Button("打开") { open("https://github.com/rime/home/wiki") }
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
    .task { updater.refresh() }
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

/// 拉取两个仓库的最新 release 版本号（tag_name）。
@MainActor
final class AboutUpdateModel: ObservableObject {
  @Published var squirrelLatest: String?
  @Published var trifectaLatest: String?
  @Published var loading = false
  @Published var error: String?

  func refresh() {
    loading = true
    let group = DispatchGroup()

    var s: String?, t: String?, e: String?

    group.enter()
    fetchLatest("https://api.github.com/repos/rime/squirrel/releases/latest") { tag, err in
      s = tag; if err != nil { e = e ?? err }; group.leave()
    }

    group.enter()
    fetchLatest("https://api.github.com/repos/thesadbee/TriFecta/releases/latest") { tag, err in
      t = tag; if err != nil { e = e ?? err }; group.leave()
    }

    group.notify(queue: .main) {
      self.squirrelLatest = s
      self.trifectaLatest = t
      self.error = e
      self.loading = false
    }
  }

  private func fetchLatest(_ urlString: String, _ completion: @escaping (String?, String?) -> Void) {
    guard let url = URL(string: urlString) else { completion(nil, "invalid url"); return }
    var req = URLRequest(url: url)
    req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    URLSession.shared.dataTask(with: req) { data, resp, err in
      if let err = err { completion(nil, err.localizedDescription); return }
      guard let data = data,
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tag = obj["tag_name"] as? String else {
        completion(nil, "no tag_name"); return
      }
      completion(tag, nil)
    }.resume()
  }

  /// 轻量版本比较（"v1.1.1" 式）：latest 是否比 current 更新
  static func isNewer(current: String, latest: String) -> Bool {
    let c = current.lowercased().replacingOccurrences(of: "v", with: "")
    let l = latest.lowercased().replacingOccurrences(of: "v", with: "")
    let cp = c.split(separator: ".").compactMap { Int($0) }
    let lp = l.split(separator: ".").compactMap { Int($0) }
    let n = max(cp.count, lp.count)
    for i in 0..<n {
      let a = i < cp.count ? cp[i] : 0
      let b = i < lp.count ? lp[i] : 0
      if b != a { return b > a }
    }
    return false
  }
}
