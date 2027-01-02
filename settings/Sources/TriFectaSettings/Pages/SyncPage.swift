//
//  同步页：原生 macOS Form(.grouped) —— Rime 内置同步与输入状态整包导出/导入。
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
    Form {
      Section {
        LabeledContent {
          if syncing {
            ProgressView()
              .controlSize(.small)
          } else {
            Button("立即同步") {
              syncing = true
              message = nil
              DispatchQueue.main.async {
                Deployer.syncUserData()
                setMessage("已投递同步请求（输入法进程后台执行）")
                syncing = false
              }
            }
          }
        } label: {
          SettingRowLabel(
            "同步用户数据",
            subtitle: "通过 Rime 内置同步机制备份词频与使用习惯"
          )
        }
      } header: {
        Text("Rime 同步")
      } footer: {
        Text("使用 Rime 内置同步前需在 installation.yaml 中配置 sync_dir（如 iCloud / Git 目录）。")
      }

      Section {
        LabeledContent {
          Button(busy ? "处理中…" : "导出…") { exportState() }
            .disabled(busy)
        } label: {
          SettingRowLabel(
            "导出输入状态",
            subtitle: "打包用户词典、自定义短语与 TriFecta 全部设置（三色模式、快捷键、外观、桌宠与窗口偏好）"
          )
        }

        LabeledContent {
          Button(busy ? "处理中…" : "导入…") { importState() }
            .disabled(busy)
        } label: {
          SettingRowLabel(
            "导入输入状态",
            subtitle: "从备份压缩包还原词库、自定义短语与 TriFecta 使用习惯（会覆盖当前配置）"
          )
        }

        if let message = message {
          Label(message, systemImage: messageIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.callout)
            .foregroundStyle(messageIsError ? Color.red : Color.secondary)
        }
      } header: {
        Text("整包备份与还原")
      } footer: {
        Text("适合换机或重装 macOS 后一键还原个人词频与全部设置。")
      }
    }
    .formStyle(.grouped)
  }

  private func setMessage(_ text: String, isError: Bool = false) {
    message = text
    messageIsError = isError
  }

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
      Deployer.stopIME()
      let outcome: Result<InputStateRestoreResult, Error>
      do {
        let restored = try InputStateBackup.restoreFull(from: src, paths: paths)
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
