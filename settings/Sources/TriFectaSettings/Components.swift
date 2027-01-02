//
//  macOS 原生设置通用小组件：Rime 颜色转换、分组行标题/说明、原生颜色选择器行、键帽标签。
//
import SwiftUI
import AppKit
import TriFectaSettingsCore

// MARK: - 颜色转换（0xAABBGGRR ↔ SwiftUI Color）

extension Color {
  init(rimeHex value: UInt32) {
    let alpha = CGFloat((value >> 24) & 0xFF) / 255
    let blue = CGFloat((value >> 16) & 0xFF) / 255
    let green = CGFloat((value >> 8) & 0xFF) / 255
    let red = CGFloat(value & 0xFF) / 255
    self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
  }

  var rimeHex: UInt32 {
    let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(self)
    let a = UInt32((ns.alphaComponent * 255).rounded()) & 0xFF
    let b = UInt32((ns.blueComponent * 255).rounded()) & 0xFF
    let g = UInt32((ns.greenComponent * 255).rounded()) & 0xFF
    let r = UInt32((ns.redComponent * 255).rounded()) & 0xFF
    return (a << 24) | (b << 16) | (g << 8) | r
  }
}

// MARK: - 原生 Form(.grouped) 行辅助组件

/// macOS 系统设置风格的双行标题 + 次要说明文字
struct SettingRowLabel: View {
  let title: String
  var subtitle: String?

  init(_ title: String, subtitle: String? = nil) {
    self.title = title
    self.subtitle = subtitle
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
      if let subtitle = subtitle, !subtitle.isEmpty {
        Text(subtitle)
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// 原生 macOS ColorPicker 行（直接绑定 Rime 0xAABBGGRR 十六进制色值）
struct RimeColorPickerRow: View {
  let title: String
  @Binding var value: UInt32

  var body: some View {
    ColorPicker(title, selection: Binding(
      get: { Color(rimeHex: value) },
      set: { value = $0.rimeHex }
    ))
  }
}

/// 原生风格快捷键键帽
struct KeycapView: View {
  let text: String
  var systemImage: String?

  var body: some View {
    HStack(spacing: 4) {
      if let systemImage = systemImage {
        Image(systemName: systemImage)
          .font(.caption2.weight(.semibold))
      }
      Text(text)
        .font(.callout.weight(.medium).monospaced())
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 3)
    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 5, style: .continuous)
        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75)
    )
  }
}
