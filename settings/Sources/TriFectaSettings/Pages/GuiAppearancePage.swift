//
//  界面页：设置窗口自身的原生 macOS 外观与强调色偏好（与输入法候选框配色分离）。
//
import SwiftUI

struct GuiAppearancePage: View {
  @EnvironmentObject private var themeManager: AppThemeManager

  var body: some View {
    Form {
      Section {
        Picker("外观模式", selection: Binding(
          get: { themeManager.mode },
          set: { themeManager.setMode($0) }
        )) {
          ForEach(UiThemeMode.allCases) { mode in
            Text(mode.title).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 280)
      } header: {
        Text("窗口外观")
      } footer: {
        Text("默认跟随 macOS 系统浅色/深色模式，自动使用原生窗口材质、侧边栏磨砂与分组列表风格。")
      }

      Section {
        LabeledContent("强调色") {
          HStack(spacing: 8) {
            ForEach(SystemAccentChoice.allCases) { choice in
              accentDot(choice)
            }
          }
        }

        ColorPicker("自定义强调色", selection: Binding(
          get: { themeManager.tintColor ?? Color.accentColor },
          set: { themeManager.setAccentHex(String($0.argbHex, radix: 16)) }
        ))

        LabeledContent("恢复默认") {
          Button("恢复 macOS 系统默认外观") {
            themeManager.resetToSystemDefaults()
          }
          .disabled(themeManager.mode == .system && themeManager.currentAccentHex == nil && themeManager.palette.named == .native)
        }
      } header: {
        Text("强调色")
      } footer: {
        Text("仅作用于本设置窗口，不影响输入法候选框样式。")
      }
    }
    .formStyle(.grouped)
  }

  private func accentDot(_ choice: SystemAccentChoice) -> some View {
    let isSelected: Bool = {
      if choice == .system {
        return themeManager.currentAccentHex == nil && themeManager.palette.named == .native
      }
      return themeManager.currentAccentHex?.lowercased() == choice.hexValue
    }()

    return Button {
      themeManager.setAccentHex(choice.hexValue)
    } label: {
      ZStack {
        if choice == .system {
          Circle()
            .fill(
              AngularGradient(
                colors: [.blue, .purple, .pink, .red, .orange, .yellow, .green, .blue],
                center: .center
              )
            )
            .frame(width: 18, height: 18)
        } else {
          Circle()
            .fill(choice.swatchColor)
            .frame(width: 18, height: 18)
        }
        if isSelected {
          Circle()
            .strokeBorder(.white, lineWidth: 2)
            .frame(width: 12, height: 12)
        }
      }
      .frame(width: 22, height: 22)
      .overlay(
        Circle()
          .strokeBorder(isSelected ? Color.primary.opacity(0.45) : Color.primary.opacity(0.15), lineWidth: isSelected ? 1.5 : 0.75)
      )
    }
    .buttonStyle(.plain)
    .help(choice.title)
  }
}
