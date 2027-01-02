//
//  字体选择弹窗：原生 macOS List + 搜索框 + 实时预览。
//
import SwiftUI
import AppKit

struct FontPickerSheet: View {
  @Binding var fontFace: String
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  @State private var pendingSelection: String = ""

  static let favoriteFonts = [
    "PingFang SC", "Songti SC", "Heiti SC", "STHeiti", "Kaiti SC",
    "Avenir", "Helvetica Neue", "Times New Roman", "Menlo", "Monaco",
  ]

  private var allFamilies: [String] {
    NSFontManager.shared.availableFontFamilies.sorted {
      $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
    }
  }

  private var filtered: [String] {
    guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return allFamilies }
    return allFamilies.filter { $0.localizedCaseInsensitiveContains(query) }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("选择字体")
          .font(.headline)
        Spacer()
        TextField("搜索字体（如 PingFang）", text: $query)
          .textFieldStyle(.roundedBorder)
          .frame(width: 240)
      }
      .padding(16)

      Divider()

      List(selection: Binding(
        get: { Optional(pendingSelection) },
        set: { if let v = $0 { pendingSelection = v } }
      )) {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
          Section("常用字体") {
            ForEach(Self.favoriteFonts.filter { allFamilies.contains($0) }, id: \.self) { family in
              fontRow(family)
            }
          }
          Section("系统全部字体") {
            ForEach(allFamilies.filter { !Self.favoriteFonts.contains($0) }, id: \.self) { family in
              fontRow(family)
            }
          }
        } else if filtered.isEmpty {
          Text("没有匹配的字体")
            .foregroundStyle(.secondary)
        } else {
          ForEach(filtered, id: \.self) { family in
            fontRow(family)
          }
        }
      }
      .listStyle(.inset(alternatesRowBackgrounds: true))

      Divider()

      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text("今天天气真好，Hello 123")
            .font(.custom(pendingSelection.isEmpty ? fontFace : pendingSelection, size: 22))
            .lineLimit(1)
          Text(pendingSelection.isEmpty ? fontFace : pendingSelection)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button("取消") { dismiss() }
          .keyboardShortcut(.cancelAction)
        Button("完成") {
          if !pendingSelection.isEmpty {
            fontFace = pendingSelection
          }
          dismiss()
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
      }
      .padding(14)
    }
    .frame(width: 540, height: 480)
    .onAppear {
      pendingSelection = fontFace
    }
  }

  private func fontRow(_ family: String) -> some View {
    HStack {
      Text(family)
        .font(.custom(family, size: 14))
      Spacer()
      if pendingSelection == family {
        Image(systemName: "checkmark")
          .foregroundStyle(Color.accentColor)
      }
    }
    .tag(family)
  }
}
