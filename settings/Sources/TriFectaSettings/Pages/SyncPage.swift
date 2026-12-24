//
//  同步：Rime 内置同步 + 输入状态整包备份/还原。
//  备份内容：用户词典（*.userdb，含词典内词频与词典外学习词）+ 自定义短语（custom_phrase.txt）。
//
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import TriFectaSettingsCore

struct SyncPage: View {
  @EnvironmentObject private var state: AppState
  @EnvironmentObject private var themeManager: AppThemeManager
  @State private var syncing = false
  @State private var busy = false
  @State private var message: String?
  @State private var messageIsError = false

  var body: some View {
    PageScroll(title: "同步",
               footer: "「同步用户数据」需先在 Rime 配置中启用 Git 仓库；「导出/导入输入状态」包含用户词典、自定义短语与 TriFecta 全部设置（三色模式、快捷键、外观、界面配色），换机或重装后可一键还原。") {
      SettingCard {
        SettingRow("同步用户数据",
                   subtitle: "备份词频与使用习惯（Rime 内置 Git 同步）", divider: true) {
          if syncing {
            ProgressView().controlSize(.small)
          } else {
            Button("同步用户数据") {
              syncing = true
              message = nil
              DispatchQueue.main.async {
                Deployer.syncUserData()
                setMessage("已投递同步请求（输入法进程后台执行）")
                syncing = false
              }
            }
          }
        }

        SettingRow("导出输入状态",
                   subtitle: "打包用户词典、自定义短语与 TriFecta 模式/快捷键/外观配置，便于换机或重装还原") {
          Button(busy ? "处理中…" : "导出…") { exportState() }
            .disabled(busy)
        }

        SettingRow("导入输入状态",
                   subtitle: "从备份包还原词库、自定义短语与 TriFecta 使用习惯（会覆盖当前配置）", divider: false) {
          Button(busy ? "处理中…" : "导入…") { importState() }
            .disabled(busy)
        }

        if let message = message {
          Text(message)
            .font(.system(size: 11))
            .foregroundColor(messageIsError ? .red : .secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
      }
    }
  }

  private func setMessage(_ text: String, isError: Bool = false) {
    message = text
    messageIsError = isError
  }

  // MARK: - 导出

  private func exportState() {
    guard !busy else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.zip]
    panel.canCreateDirectories = true
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyyMMdd"
    panel.nameFieldStringValue = "TriFecta-输入状态-\(formatter.string(from: Date())).zip"
    guard panel.runModal() == .OK, let dest = panel.url else { return }

    let paths = state.repo.paths
    let guiSnapshot = themeManager.exportSnapshot()
    busy = true
    message = nil
    messageIsError = false
    DispatchQueue.global(qos: .userInitiated).async {
      // 导出前结束输入法进程，避免复制到写入中的用户词典
      Deployer.stopIME()
      let outcome: Result<[String], Error>
      do {
        outcome = .success(try InputStateBackup.exportFull(
          to: dest,
          paths: paths,
          guiAppearance: guiSnapshot
        ))
      } catch {
        outcome = .failure(error)
      }
      DispatchQueue.main.async {
        busy = false
        switch outcome {
        case .success(let items):
          setMessage("已导出 \(items.count) 项（含词库与 TriFecta 配置）→ \(dest.lastPathComponent)")
        case .failure(let error):
          setMessage("导出失败：\(error.localizedDescription)", isError: true)
        }
        Deployer.reload(paths: paths)
      }
    }
  }

  // MARK: - 导入

  private func importState() {
    guard !busy else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.zip]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    guard panel.runModal() == .OK, let src = panel.url else { return }

    let paths = state.repo.paths
    busy = true
    message = nil
    messageIsError = false
    DispatchQueue.global(qos: .userInitiated).async {
      // 还原会替换用户词典与配置文件，必须先结束输入法进程
      Deployer.stopIME()
      let outcome: Result<InputStateRestoreResult, Error>
      do {
        let restored = try InputStateBackup.restoreFull(from: src, paths: paths)
        // 在输入法停机状态下同步编译 build/squirrel.yaml 与方案数据，确保切回打字立即生效
        Deployer.buildSync(paths: paths)
        outcome = .success(restored)
      } catch {
        outcome = .failure(error)
      }
      DispatchQueue.main.async {
        busy = false
        switch outcome {
        case .success(let result):
          if let gui = result.profile?.guiAppearance {
            themeManager.applySnapshot(gui)
          }
          if let pet = result.profile?.pet {
            try? PetConfigStore.save(pet, paths: paths, notify: true)
            if pet.enabled {
              _ = PetConfigStore.launchPetIfNeeded(paths: paths)
            } else {
              PetConfigStore.terminatePetIfRunning()
            }
          } else {
            PetIPC.postConfigChanged()
          }
          state.reload()
          // 若系统在此期间已自动拉起 Squirrel，通知其立刻重新加载内存里的 squirrel 配置
          Deployer.notifyReloadIfRunning()
          let summary = result.restoredItems.count
          setMessage("已还原 \(summary) 项（含词库与 TriFecta 设置），已重新部署生效")
        case .failure(let error):
          setMessage("导入失败：\(error.localizedDescription)", isError: true)
          Deployer.reload(paths: paths)
        }
      }
    }
  }
}
