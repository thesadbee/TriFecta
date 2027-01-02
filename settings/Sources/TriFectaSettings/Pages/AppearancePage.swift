//
//  外观页：原生 macOS Form(.grouped) —— 主题方案、布局、字体与字号、候选格式、液态玻璃、三色配色。
//
import SwiftUI
import TriFectaSettingsCore

struct AppearancePage: View {
  @EnvironmentObject private var state: AppState
  @State private var showFontPicker = false

  private static let formatTemplates: [(template: String, label: String)] = [
    ("[label]. [candidate] [comment]", "编号 + 候选词 + 拼音"),
    ("[label]. [candidate]", "编号 + 候选词"),
    ("[candidate] [comment]", "候选词 + 拼音"),
    ("[candidate]", "仅候选词"),
  ]

  var body: some View {
    Form {
      // MARK: - 候选框样式
      Section("候选框样式") {
        Picker("配色方案", selection: $state.style.colorScheme) {
          ForEach(state.colorSchemes, id: \.id) { scheme in
            Text(scheme.name).tag(scheme.id)
          }
          if !state.colorSchemes.contains(where: { $0.id == state.style.colorScheme }) {
            Text(state.style.colorScheme).tag(state.style.colorScheme)
          }
        }

        Picker("候选布局", selection: $state.style.candidateListLayout) {
          Text("横排").tag("linear")
          Text("竖排").tag("vertical")
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 260)

        Picker("文字方向", selection: $state.style.textOrientation) {
          Text("水平").tag("horizontal")
          Text("垂直").tag("vertical")
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 260)

        LabeledContent("字体") {
          Button(state.style.fontFace) {
            showFontPicker = true
          }
        }

        LabeledContent("字号") {
          HStack(spacing: 10) {
            Slider(value: $state.style.fontPoint, in: 8...32, step: 1)
              .frame(width: 160)
            Text("\(Int(state.style.fontPoint.rounded())) pt")
              .font(.callout.monospacedDigit())
              .foregroundStyle(.secondary)
              .frame(width: 44, alignment: .trailing)
            Stepper("", value: $state.style.fontPoint, in: 8...32, step: 1)
              .labelsHidden()
          }
        }

        Picker("候选格式", selection: $state.style.candidateFormat) {
          ForEach(Self.formatTemplates, id: \.template) { item in
            Text(item.label).tag(item.template)
          }
          if !Self.formatTemplates.contains(where: { $0.template == state.style.candidateFormat }) {
            Text(state.style.candidateFormat).tag(state.style.candidateFormat)
          }
        }

        LabeledContent("格式预览") {
          Text(formatPreview)
            .font(.custom(state.style.fontFace, size: min(max(state.style.fontPoint, 12), 20)))
            .foregroundStyle(.secondary)
        }
      }

      // MARK: - 液态玻璃透明度
      Section {
        LabeledContent {
          HStack(spacing: 10) {
            Image(systemName: "circle.lefthalf.filled")
              .foregroundStyle(.secondary)
            Slider(value: $state.style.glassOpacity, in: 0...1)
              .frame(width: 180)
            Image(systemName: "circle.fill")
              .foregroundStyle(.secondary)
            Text("\(Int((state.style.glassOpacity * 100).rounded()))%")
              .font(.callout.monospacedDigit())
              .foregroundStyle(.secondary)
              .frame(width: 42, alignment: .trailing)
          }
        } label: {
          SettingRowLabel(
            "背景不透明度",
            subtitle: "最左为通透液态玻璃，最右为纯色不透明底"
          )
        }
      } header: {
        Text("候选框液态玻璃")
      }

      // MARK: - 三色分组配色
      Section {
        Toggle(isOn: $state.groupColors.enabled) {
          SettingRowLabel(
            "启用三色分组高亮",
            subtitle: "候选词按 1~3 / 4~6 / 7~9 分为红、黄、绿三组，便于快速定位选字"
          )
        }

        RimeColorPickerRow(title: "第一组（红）", value: $state.groupColors.red)
        RimeColorPickerRow(title: "第二组（黄）", value: $state.groupColors.yellow)
        RimeColorPickerRow(title: "第三组（绿）", value: $state.groupColors.green)

        LabeledContent("重置颜色") {
          Button("恢复默认红 / 黄 / 绿配色") {
            state.groupColors.red = GroupColorsValues.defaults.red
            state.groupColors.yellow = GroupColorsValues.defaults.yellow
            state.groupColors.green = GroupColorsValues.defaults.green
          }
          .disabled(isDefaultGroupColors)
        }
      } header: {
        Text("三色分组配色")
      }
    }
    .formStyle(.grouped)
    .sheet(isPresented: $showFontPicker) {
      FontPickerSheet(fontFace: $state.style.fontFace)
    }
  }

  private var isDefaultGroupColors: Bool {
    state.groupColors.red == GroupColorsValues.defaults.red
      && state.groupColors.yellow == GroupColorsValues.defaults.yellow
      && state.groupColors.green == GroupColorsValues.defaults.green
  }

  private var formatPreview: String {
    var s = state.style.candidateFormat
    s = s.replacingOccurrences(of: "[label]", with: "1")
    s = s.replacingOccurrences(of: "[candidate]", with: "拼音")
    s = s.replacingOccurrences(of: "[comment]", with: "pīn yīn")
    s = s.replacingOccurrences(of: "%c", with: "1")
    s = s.replacingOccurrences(of: "%@", with: "拼音 pīn yīn")
    return s
  }
}
