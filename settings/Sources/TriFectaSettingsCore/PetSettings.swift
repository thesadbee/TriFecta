//
//  桌面小宠物配置模型、持久化与跨进程通信（Squirrel / TriFectaSettings / TriFectaPet 共享）。
//
import AppKit
import Foundation

public struct PetConfig: Codable, Equatable, Sendable {
  public static let defaultSkinId = "b3b_pixel"
  public static let smoothSkinId = "a1b_smooth"
  public static let minScale: Double = 0.6
  public static let maxScale: Double = 2.0
  public static let minCursorOffset: Double = 4.0
  public static let maxCursorOffset: Double = 80.0
  public static let defaultCursorOffset: Double = 18.0

  /// 是否启用桌面小宠物（默认开启）
  public var enabled: Bool
  /// 当前皮肤 ID（默认 B 组彩线像素吐司猫）
  public var skinId: String
  /// 窗口缩放倍数（0.6 ~ 2.0，默认 1.0 对应 145 × 107.5 pt）
  public var scale: Double
  /// 桌宠相对鼠标光标的间距（4 ~ 80 pt，默认 18 pt）
  public var cursorOffset: Double
  /// 是否联动输入法红/黄/绿三色选字与滑块前进/回退动作
  public var imeLinkEnabled: Bool
  /// 是否启用闲置随机待机动作池
  public var idleEnabled: Bool
  /// 触发待机动画的闲置秒数（默认 5 秒）
  public var idleThresholdSec: Double
  /// 省电静态模式（仅使用 static/ 单帧按事件换图，空闲 CPU ≈ 0%）
  public var staticMode: Bool
  /// 用户导入的自定义皮肤顺序（用于稳定分配 C 组、D 组、E 组……）
  public var customSkinOrder: [String]
  /// 中文输入状态下的模块化猫猫外貌（默认：经典橘猫 + 黄绿瞳）
  public var zhAppearance: CatAppearance
  /// 英文输入状态下的模块化猫猫外貌（默认：英短蓝猫灰毛 + 黄绿瞳）
  public var enAppearance: CatAppearance

  public init(
    enabled: Bool = true,
    skinId: String = PetConfig.defaultSkinId,
    scale: Double = 1.0,
    cursorOffset: Double = PetConfig.defaultCursorOffset,
    imeLinkEnabled: Bool = true,
    idleEnabled: Bool = true,
    idleThresholdSec: Double = 5.0,
    staticMode: Bool = false,
    customSkinOrder: [String] = [],
    zhAppearance: CatAppearance = .defaultChinese,
    enAppearance: CatAppearance = .defaultEnglish
  ) {
    self.enabled = enabled
    // v1.2.0: 隐藏旧 A 组顺滑风，若老配置指向 a1b_smooth 则平滑回退到默认 B 组像素风
    if skinId.isEmpty || skinId == PetConfig.smoothSkinId {
      self.skinId = PetConfig.defaultSkinId
    } else {
      self.skinId = skinId
    }
    self.scale = Self.clampScale(scale)
    self.cursorOffset = Self.clampCursorOffset(cursorOffset)
    self.imeLinkEnabled = imeLinkEnabled
    self.idleEnabled = idleEnabled
    self.idleThresholdSec = max(2.0, idleThresholdSec)
    self.staticMode = staticMode
    self.customSkinOrder = customSkinOrder
    self.zhAppearance = zhAppearance
    self.enAppearance = enAppearance
  }

  public static let defaults = PetConfig()

  public static func clampScale(_ value: Double) -> Double {
    min(maxScale, max(minScale, value))
  }

  public static func clampCursorOffset(_ value: Double) -> Double {
    min(maxCursorOffset, max(minCursorOffset, value))
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    let skinId = try c.decodeIfPresent(String.self, forKey: .skinId) ?? Self.defaultSkinId
    let scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? 1.0
    let cursorOffset = try c.decodeIfPresent(Double.self, forKey: .cursorOffset) ?? Self.defaultCursorOffset
    let imeLinkEnabled = try c.decodeIfPresent(Bool.self, forKey: .imeLinkEnabled) ?? true
    let idleEnabled = try c.decodeIfPresent(Bool.self, forKey: .idleEnabled) ?? true
    let idleThresholdSec = try c.decodeIfPresent(Double.self, forKey: .idleThresholdSec) ?? 5.0
    let staticMode = try c.decodeIfPresent(Bool.self, forKey: .staticMode) ?? false
    let customSkinOrder = try c.decodeIfPresent([String].self, forKey: .customSkinOrder) ?? []
    let zhAppearance = try c.decodeIfPresent(CatAppearance.self, forKey: .zhAppearance) ?? .defaultChinese
    let enAppearance = try c.decodeIfPresent(CatAppearance.self, forKey: .enAppearance) ?? .defaultEnglish
    self.init(
      enabled: enabled,
      skinId: skinId,
      scale: scale,
      cursorOffset: cursorOffset,
      imeLinkEnabled: imeLinkEnabled,
      idleEnabled: idleEnabled,
      idleThresholdSec: idleThresholdSec,
      staticMode: staticMode,
      customSkinOrder: customSkinOrder,
      zhAppearance: zhAppearance,
      enAppearance: enAppearance
    )
  }
}

public enum PetIPC {
  public static let petBundleID = "im.rime.inputmethod.Squirrel.pet"
  public static let imeEventNotification = Notification.Name("com.trifecta.pet.imeEvent")
  public static let configChangedNotification = Notification.Name("com.trifecta.pet.configChanged")
  public static let commandNotification = Notification.Name("com.trifecta.pet.command")

  public static func postConfigChanged() {
    DistributedNotificationCenter.default().postNotificationName(
      configChangedNotification,
      object: nil,
      userInfo: nil,
      deliverImmediately: true
    )
  }

  public static func postCommand(_ command: String, clipId: String? = nil) {
    var info: [AnyHashable: Any] = ["command": command]
    if let clipId { info["clip"] = clipId }
    DistributedNotificationCenter.default().postNotificationName(
      commandNotification,
      object: nil,
      userInfo: info,
      deliverImmediately: true
    )
  }
}

public enum PetConfigStore {
  public static let fileName = "trifecta_pet.json"

  public static func load(from url: URL) -> PetConfig {
    guard let data = try? Data(contentsOf: url),
          let decoded = try? JSONDecoder().decode(PetConfig.self, from: data) else {
      return .defaults
    }
    return decoded
  }

  public static func load(paths: ConfigPaths = .autodetect()) -> PetConfig {
    load(from: paths.petConfigFile)
  }

  public static func save(_ config: PetConfig, to url: URL) throws {
    let fm = FileManager.default
    let dir = url.deletingLastPathComponent()
    if !fm.fileExists(atPath: dir.path) {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    var normalized = config
    normalized.scale = PetConfig.clampScale(config.scale)
    normalized.cursorOffset = PetConfig.clampCursorOffset(config.cursorOffset)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(normalized)
    try data.write(to: url, options: .atomic)
  }

  public static func save(_ config: PetConfig, paths: ConfigPaths = .autodetect(), notify: Bool = true) throws {
    try save(config, to: paths.petConfigFile)
    if notify {
      PetIPC.postConfigChanged()
    }
  }

  /// 是否已有 TriFectaPet 实例在运行
  public static func isPetRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: PetIPC.petBundleID).isEmpty
  }

  /// 若已开启且未运行，则拉起 TriFectaPet.app
  @discardableResult
  public static func launchPetIfNeeded(paths: ConfigPaths = .autodetect()) -> Bool {
    if isPetRunning() { return true }
    let appURL = resolvePetAppURL(paths: paths)
    guard FileManager.default.fileExists(atPath: appURL.path) else { return false }
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = false
    cfg.addsToRecentItems = false
    NSWorkspace.shared.openApplication(at: appURL, configuration: cfg, completionHandler: nil)
    return true
  }

  /// 优雅关闭正在运行的 TriFectaPet 进程
  public static func terminatePetIfRunning() {
    PetIPC.postCommand("quit")
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: PetIPC.petBundleID)
    for app in apps {
      app.terminate()
    }
  }

  /// 解析 TriFectaPet.app 路径（优先输入法包内，兼容同目录开发态）
  public static func resolvePetAppURL(paths: ConfigPaths = .autodetect()) -> URL {
    let fm = FileManager.default
    let sibling = Bundle.main.bundleURL.deletingLastPathComponent()
      .appendingPathComponent("TriFectaPet.app", isDirectory: true)
    for url in [paths.petAppURL, sibling] {
      if fm.fileExists(atPath: url.path) {
        return url
      }
    }
    return paths.petAppURL
  }
}
