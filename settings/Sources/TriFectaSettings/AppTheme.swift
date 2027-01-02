//
//  设置窗口原生外观偏好：遵循 macOS 系统外观（跟随系统 / 浅色 / 深色）与系统强调色，
//  同时保持与历史备份快照（GuiAppearanceSnapshot）的完全兼容。
//
import SwiftUI
import AppKit
import TriFectaSettingsCore

// MARK: - 语义主题值（供引导页等轻量组件读取）

struct AppTheme: Equatable {
  var accent: Color
  var canvas: Color
  var card: Color
  var label: Color
  var secondaryLabel: Color
  var isDark: Bool
}

// MARK: - 兼容旧版备份快照的预设枚举

enum NamedTheme: String, Codable, CaseIterable, Identifiable {
  case native, paper, enterpriseGreen
  var id: String { rawValue }
  var title: String {
    switch self {
    case .native: return "macOS 原生"
    case .paper: return "暖琥珀"
    case .enterpriseGreen: return "翡翠绿"
    }
  }
}

/// 原生 macOS 风格强调色快捷预设
enum SystemAccentChoice: String, CaseIterable, Identifiable {
  case system = "system"
  case blue = "ff007aff"
  case purple = "ffaf52de"
  case pink = "ffff2d55"
  case red = "ffff3b30"
  case orange = "ffff9500"
  case yellow = "ffffcc00"
  case green = "ff34c759"
  case graphite = "ff8e8e93"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .system: return "系统默认"
    case .blue: return "蓝色"
    case .purple: return "紫色"
    case .pink: return "粉色"
    case .red: return "红色"
    case .orange: return "橙色"
    case .yellow: return "黄色"
    case .green: return "绿色"
    case .graphite: return "石墨色"
    }
  }

  var swatchColor: Color {
    switch self {
    case .system: return .accentColor
    case .blue: return .blue
    case .purple: return .purple
    case .pink: return .pink
    case .red: return .red
    case .orange: return .orange
    case .yellow: return .yellow
    case .green: return .green
    case .graphite: return .gray
    }
  }

  var hexValue: String? {
    self == .system ? nil : rawValue
  }
}

extension AppTheme {
  static func systemNative(accent: Color? = nil, dark: Bool) -> AppTheme {
    AppTheme(
      accent: accent ?? Color.accentColor,
      canvas: Color(nsColor: .windowBackgroundColor),
      card: Color(nsColor: .controlBackgroundColor),
      label: Color.primary,
      secondaryLabel: Color.secondary,
      isDark: dark
    )
  }

  static func namedAccent(_ theme: NamedTheme) -> Color? {
    switch theme {
    case .native: return nil
    case .paper: return Color.rgba(0xFFB56B3B)
    case .enterpriseGreen: return Color.rgba(0xFF34C759)
    }
  }
}

// MARK: - Color 0xAARRGGBB 互转

extension Color {
  static func rgba(_ value: UInt32) -> Color {
    let a = CGFloat((value >> 24) & 0xFF) / 255
    let r = CGFloat((value >> 16) & 0xFF) / 255
    let g = CGFloat((value >> 8) & 0xFF) / 255
    let b = CGFloat(value & 0xFF) / 255
    return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
  }

  var argbHex: UInt32 {
    let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(self)
    let a = UInt32((ns.alphaComponent * 255).rounded()) & 0xFF
    let r = UInt32((ns.redComponent * 255).rounded()) & 0xFF
    let g = UInt32((ns.greenComponent * 255).rounded()) & 0xFF
    let b = UInt32((ns.blueComponent * 255).rounded()) & 0xFF
    return (a << 24) | (r << 16) | (g << 8) | b
  }

  static func rgba(_ hex: String?) -> Color? {
    guard let hex = hex, let value = UInt32(hex, radix: 16) else { return nil }
    return Color.rgba(value)
  }
}

// MARK: - 环境注入

private struct AppThemeKey: EnvironmentKey {
  static let defaultValue = AppTheme.systemNative(dark: false)
}

extension EnvironmentValues {
  var appTheme: AppTheme {
    get { self[AppThemeKey.self] }
    set { self[AppThemeKey.self] = newValue }
  }
}

// MARK: - 明暗模式

enum UiThemeMode: String, Codable, CaseIterable, Identifiable {
  case system, light, dark
  var id: String { rawValue }
  var title: String {
    switch self {
    case .system: return "跟随系统"
    case .light: return "浅色"
    case .dark: return "深色"
    }
  }
}

// MARK: - 状态（值类型 Palette，与旧版持久化键兼容）

struct ThemePalette: Equatable, Codable {
  var named: NamedTheme = .native
  var accentHex: String?
  var canvasHex: String?
  var labelHex: String?

  mutating func adoptPreset(_ theme: NamedTheme) {
    named = theme
    accentHex = nil
    canvasHex = nil
    labelHex = nil
  }
}

final class AppThemeManager: ObservableObject {
  @Published private(set) var mode: UiThemeMode
  @Published private(set) var light: ThemePalette
  @Published private(set) var dark: ThemePalette

  private let defaults = UserDefaults.standard

  init() {
    mode = UiThemeMode(rawValue: defaults.string(forKey: "ui.mode") ?? "") ?? .system
    light = Self.load("ui.light") ?? ThemePalette(named: .native)
    dark = Self.load("ui.dark") ?? ThemePalette(named: .native)
  }

  var preferredColorScheme: ColorScheme? {
    switch mode {
    case .system: return nil
    case .light: return .light
    case .dark: return .dark
    }
  }

  var effectiveDark: Bool {
    switch mode {
    case .light: return false
    case .dark: return true
    case .system:
      return NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
  }

  var palette: ThemePalette {
    effectiveDark ? dark : light
  }

  /// nil 表示完全遵循系统设置里的 macOS 全局强调色
  var tintColor: Color? {
    let p = palette
    if let custom = Color.rgba(p.accentHex) {
      return custom
    }
    return AppTheme.namedAccent(p.named)
  }

  var theme: AppTheme {
    AppTheme.systemNative(accent: tintColor, dark: effectiveDark)
  }

  var currentAccentHex: String? {
    palette.accentHex
  }

  func setAccentHex(_ hex: String?) {
    // 同时更新浅色与深色槽位的强调色，体验与 macOS 系统设置一致
    var nextLight = light
    nextLight.named = .native
    nextLight.accentHex = hex
    nextLight.canvasHex = nil
    nextLight.labelHex = nil
    light = nextLight
    Self.save(nextLight, "ui.light")

    var nextDark = dark
    nextDark.named = .native
    nextDark.accentHex = hex
    nextDark.canvasHex = nil
    nextDark.labelHex = nil
    dark = nextDark
    Self.save(nextDark, "ui.dark")
    objectWillChange.send()
  }

  func setMode(_ newMode: UiThemeMode) {
    mode = newMode
    defaults.set(newMode.rawValue, forKey: "ui.mode")
    objectWillChange.send()
  }

  func resetToSystemDefaults() {
    setMode(.system)
    setAccentHex(nil)
  }

  // MARK: 备份与还原快照

  func exportSnapshot() -> GuiAppearanceSnapshot {
    GuiAppearanceSnapshot(
      mode: mode.rawValue,
      light: GuiThemePaletteSnapshot(
        named: light.named.rawValue,
        accentHex: light.accentHex,
        canvasHex: light.canvasHex,
        labelHex: light.labelHex
      ),
      dark: GuiThemePaletteSnapshot(
        named: dark.named.rawValue,
        accentHex: dark.accentHex,
        canvasHex: dark.canvasHex,
        labelHex: dark.labelHex
      )
    )
  }

  func applySnapshot(_ snapshot: GuiAppearanceSnapshot) {
    if let rawMode = snapshot.mode, let parsedMode = UiThemeMode(rawValue: rawMode) {
      mode = parsedMode
      defaults.set(parsedMode.rawValue, forKey: "ui.mode")
    }
    if let l = snapshot.light {
      let p = ThemePalette(
        named: NamedTheme(rawValue: l.named) ?? .native,
        accentHex: l.accentHex,
        canvasHex: nil,
        labelHex: nil
      )
      light = p
      Self.save(p, "ui.light")
    }
    if let d = snapshot.dark {
      let p = ThemePalette(
        named: NamedTheme(rawValue: d.named) ?? .native,
        accentHex: d.accentHex,
        canvasHex: nil,
        labelHex: nil
      )
      dark = p
      Self.save(p, "ui.dark")
    }
    objectWillChange.send()
  }

  private static func save(_ palette: ThemePalette, _ key: String) {
    let data = try? JSONEncoder().encode(palette)
    UserDefaults.standard.set(data, forKey: key)
  }

  private static func load(_ key: String) -> ThemePalette? {
    guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(ThemePalette.self, from: data)
  }
}
