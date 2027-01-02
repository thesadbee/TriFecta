//
//  快捷键页：原生 macOS Form(.grouped) —— 三色分组模式切换（原生 Segmented Picker）、
//  各模式快捷键录制与 Caps Lock 误触保护。
//
import SwiftUI
import AppKit
import TriFectaSettingsCore

/// 把 mac keyCode 转成用于展示的键名（默认触发键 50 = ` 键，UI 显示为 ~）。
func keycapDisplay(forKeyCode code: Int) -> String {
  switch code {
  case 50: return "~"
  case 48: return "⇥ Tab"
  case 36: return "↩ Return"
  case 49: return "␣ Space"
  case 51: return "⌫ Delete"
  case 53: return "⎋ Esc"
  case 122: return "F1"
  case 120: return "F2"
  case 99: return "F3"
  case 118: return "F4"
  case 96: return "F5"
  case 97: return "F6"
  case 98: return "F7"
  case 100: return "F8"
  case 101: return "F9"
  case 109: return "F10"
  case 103: return "F11"
  case 111: return "F12"
  case 123: return "←"
  case 124: return "→"
  case 125: return "↓"
  case 126: return "↑"
  case 116: return "Page Up"
  case 121: return "Page Down"
  default:
    return "Key \(code)"
  }
}

/// 原生风格快捷键录制按钮：显示当前键帽，点击后监听下一次按键并替换。
struct TriggerKeyField: View {
  @Binding var keyCode: Int
  @State private var isListening = false
  @State private var monitor: Any?

  var body: some View {
    HStack(spacing: 8) {
      KeycapView(text: keycapDisplay(forKeyCode: keyCode))
      Button(isListening ? "请按下按键…" : "修改") {
        beginListening()
      }
      .buttonStyle(.bordered)
      .controlSize(.small)
    }
    .onDisappear { stopListening() }
  }

  private func beginListening() {
    if isListening { stopListening(); return }
    isListening = true
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      let code = Int(event.keyCode)
      stopListening()
      keyCode = code
      return nil
    }
  }

  private func stopListening() {
    if let monitor = monitor {
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }
    isListening = false
  }
}

extension TriColorMode {
  var label: String {
    switch self {
    case .trigger: return "触发模式"
    case .dwell: return "常驻模式"
    case .slider: return "滑块模式"
    }
  }

  var summary: String {
    switch self {
    case .trigger:
      return "候选展开时按下触发键（默认数字 1 左侧的 ` / ~ 键）进入三色一级菜单，按 1/2/3 选择红/黄/绿组后再按 1/2/3 选词。"
    case .dwell:
      return "候选展开时自动处于三色一级菜单，第 1 组可直接用设定的组内键快选，或按 2/3 进入第 2/3 组二级菜单。"
    case .slider:
      return "敲入拼音后常驻显示某组二级菜单，按触发键向后滑动一组、按回退键返回上一组；滑到哪组按 1/2/3 即选该组对应候选。"
    }
  }
}

struct ShortcutsPage: View {
  @EnvironmentObject private var state: AppState

  var body: some View {
    Form {
      Section {
        Picker("工作模式", selection: $state.groupColors.mode) {
          ForEach(TriColorMode.allCases, id: \.self) { mode in
            Text(mode.label).tag(mode)
          }
        }
        .pickerStyle(.segmented)
      } header: {
        Text("三色分组选字模式")
      } footer: {
        Text(state.groupColors.mode.summary)
      }

      Section("当前模式快捷键") {
        switch state.groupColors.mode {
        case .trigger:
          Toggle("启用三色分组选字", isOn: $state.groupColors.enabled)

          LabeledContent("触发键") {
            TriggerKeyField(keyCode: $state.groupColors.triggerKey)
          }
          .disabled(!state.groupColors.enabled)

        case .dwell:
          LabeledContent {
            TriggerKeyField(keyCode: $state.groupColors.dwellSecondKey)
          } label: {
            SettingRowLabel("第 1 组第 2 个候选键", subtitle: "默认为数字 1 左侧的 `（~）键")
          }

          LabeledContent {
            TriggerKeyField(keyCode: $state.groupColors.dwellThirdKey)
          } label: {
            SettingRowLabel("第 1 组第 3 个候选键", subtitle: "默认为 Tab 键")
          }

          Toggle(isOn: $state.groupColors.dwellUseDefaultKeysInGroup) {
            SettingRowLabel(
              "进入第 2 / 3 组后仍使用上述组内键选词",
              subtitle: "关闭时，进入第 2 / 3 组二级菜单后使用数字键 1 / 2 / 3 选词"
            )
          }

        case .slider:
          LabeledContent {
            TriggerKeyField(keyCode: $state.groupColors.sliderTriggerKey)
          } label: {
            SettingRowLabel("滑块前进键", subtitle: "默认为 `（~）键，向后切换至下一组")
          }

          LabeledContent {
            TriggerKeyField(keyCode: $state.groupColors.sliderBackKey)
          } label: {
            SettingRowLabel("滑块回退键", subtitle: "默认为 Tab 键，返回上一组")
          }
        }
      }

      Section("系统切换与防误触") {
        Toggle(isOn: $state.groupColors.blockCapsLockABCSwitch) {
          SettingRowLabel(
            "屏蔽短按 Caps Lock（中/英键）误切系统英文",
            subtitle: "在 TriFecta 内盲按到 Caps Lock 时自动拦截并保持在 TriFecta（继续使用 Shift 一键切换中/英）；长按 Caps Lock 锁定持续大写、⌃Control + 空格与菜单栏手动切换均正常保留"
          )
        }
      }
    }
    .formStyle(.grouped)
  }
}
