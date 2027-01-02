//
//  自定义短语（custom_phrase.txt）编辑页：原生 macOS Form(.grouped)。
//
import SwiftUI
import AppKit
import TriFectaSettingsCore

struct CustomPhrasePage: View {
  @EnvironmentObject private var state: AppState

  var body: some View {
    Form {
      Section {
        if state.customPhrases.isEmpty {
          VStack(spacing: 6) {
            Image(systemName: "text.badge.plus")
              .font(.title2)
              .foregroundStyle(.secondary)
            Text("还没有自定义短语")
              .font(.headline)
            Text("点击下方「添加词条」，填入词条、拼音与权重后点右上角「保存并应用」即可生效。适合添加人名、专业术语等常用固定词条。")
              .font(.caption)
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.center)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 16)
        } else {
          HStack(spacing: 8) {
            Text("词条").frame(width: 150, alignment: .leading)
            Text("拼音（多音节以空格分隔）").frame(maxWidth: .infinity, alignment: .leading)
            Text("权重").frame(width: 64, alignment: .leading)
            Spacer().frame(width: 28)
          }
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)

          ForEach($state.customPhrases) { $phrase in
            HStack(spacing: 8) {
              TextField("词条", text: $phrase.word)
                .textFieldStyle(.roundedBorder)
                .frame(width: 150)
              TextField("如 zhang san feng", text: $phrase.code)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: .infinity)
              TextField("权重", value: $phrase.weight, format: .number)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 64)
              Button(role: .destructive) {
                remove(phrase.id)
              } label: {
                Image(systemName: "trash")
              }
              .buttonStyle(.borderless)
              .help("删除该词条")
              .frame(width: 28)
            }
          }
        }

        HStack {
          Button {
            state.customPhrases.append(CustomPhrase(word: "", code: "", weight: 1))
          } label: {
            Label("添加词条", systemImage: "plus")
          }
          Spacer()
          if !state.customPhrases.isEmpty {
            Text("共 \(state.customPhrases.count) 条，其中 \(validCount) 条有效")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      } header: {
        Text("短语词条（custom_phrase.txt）")
      } footer: {
        Text("格式为「词条 ⇥ 拼音 ⇥ 权重」（Tab 分隔）。保存并应用后会重写 ~/Library/Rime/custom_phrase.txt 并自动重建短语词典。")
      }

      Section("本地文件") {
        LabeledContent {
          Button("在 Finder 中打开") {
            NSWorkspace.shared.open(state.repo.paths.userDir)
          }
        } label: {
          SettingRowLabel(
            "导入 / 直接编辑",
            subtitle: "进阶用法：直接编辑 ~/Library/Rime/custom_phrase.txt 后重新保存即可同步"
          )
        }
      }
    }
    .formStyle(.grouped)
  }

  private var validCount: Int {
    state.customPhrases.filter { $0.isValid }.count
  }

  private func remove(_ id: UUID) {
    state.customPhrases.removeAll { $0.id == id }
  }
}
