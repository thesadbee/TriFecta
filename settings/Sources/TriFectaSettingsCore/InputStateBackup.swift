//
//  输入状态与 TriFecta 配置整包备份 / 还原。
//  打包内容涵盖两大部分：
//    A. 用户打字习惯数据：
//       1) 用户自定义短语（custom_phrase.txt）
//       2) 词典内固有词的词频/权重 + 词典外学习到的词（*.userdb 目录）
//    B. TriFecta 使用习惯与配置：
//       1) TriFecta-配置备份.json：结构化记录当前三色模式、各模式快捷键、候选框外观、
//          方案列表、简繁/全角开关、以及设置窗口自身界面外观（浅/深模式、预设主题、自定义色）
//       2) config/：用户目录中的 YAML 配置文件原样备份（squirrel.yaml、squirrel.custom.yaml、
//          default.custom.yaml、*.custom.yaml），完整保留手改注释与细节
//  同时保持对早期仅含 *.userdb + custom_phrase.txt 旧备份包的向下兼容。
//

import Foundation

public struct GuiThemePaletteSnapshot: Codable, Equatable {
  public var named: String
  public var accentHex: String?
  public var canvasHex: String?
  public var labelHex: String?

  public init(named: String, accentHex: String? = nil, canvasHex: String? = nil, labelHex: String? = nil) {
    self.named = named
    self.accentHex = accentHex
    self.canvasHex = canvasHex
    self.labelHex = labelHex
  }
}

public struct GuiAppearanceSnapshot: Codable, Equatable {
  public var mode: String?
  public var light: GuiThemePaletteSnapshot?
  public var dark: GuiThemePaletteSnapshot?

  public init(mode: String? = nil, light: GuiThemePaletteSnapshot? = nil, dark: GuiThemePaletteSnapshot? = nil) {
    self.mode = mode
    self.light = light
    self.dark = dark
  }
}

public struct TriFectaProfileSnapshot: Codable, Equatable {
  public var formatVersion: Int
  public var exportedAt: String
  public var style: StyleValues?
  public var groupColors: GroupColorsValues?
  public var schemaList: [String]?
  public var schemaListCustomized: Bool?
  /// schemaID -> ("switchIndex" -> resetValue)
  public var switchResets: [String: [String: Int]]?
  public var guiAppearance: GuiAppearanceSnapshot?
  public var pet: PetConfig?
  public var includedConfigFiles: [String]

  public init(
    formatVersion: Int = 1,
    exportedAt: String = ISO8601DateFormatter().string(from: Date()),
    style: StyleValues? = nil,
    groupColors: GroupColorsValues? = nil,
    schemaList: [String]? = nil,
    schemaListCustomized: Bool? = nil,
    switchResets: [String: [String: Int]]? = nil,
    guiAppearance: GuiAppearanceSnapshot? = nil,
    pet: PetConfig? = nil,
    includedConfigFiles: [String] = []
  ) {
    self.formatVersion = formatVersion
    self.exportedAt = exportedAt
    self.style = style
    self.groupColors = groupColors
    self.schemaList = schemaList
    self.schemaListCustomized = schemaListCustomized
    self.switchResets = switchResets
    self.guiAppearance = guiAppearance
    self.pet = pet
    self.includedConfigFiles = includedConfigFiles
  }
}

public struct InputStateRestoreResult: Equatable {
  public let restoredItems: [String]
  public let restoredConfigFiles: [String]
  public let profile: TriFectaProfileSnapshot?

  public init(
    restoredItems: [String],
    restoredConfigFiles: [String] = [],
    profile: TriFectaProfileSnapshot? = nil
  ) {
    self.restoredItems = restoredItems
    self.restoredConfigFiles = restoredConfigFiles
    self.profile = profile
  }
}

public enum InputStateBackup {
  public static let manifestName = "TriFecta-输入状态备份.txt"
  public static let profileFileName = "TriFecta-配置备份.json"
  public static let configDirName = "config"
  public static let userDictSuffix = ".userdb"

  public enum BackupError: LocalizedError, Equatable {
    case nothingToExport
    case archiveFailed
    case extractFailed
    case nothingToRestore

    public var errorDescription: String? {
      switch self {
      case .nothingToExport: return "没有可导出的输入状态或配置"
      case .archiveFailed: return "打包失败"
      case .extractFailed: return "解包失败"
      case .nothingToRestore: return "备份包中没有可还原的输入状态或配置"
      }
    }
  }

  /// 扫描用户目录，列出需要备份的输入数据条目（*.userdb 目录 + custom_phrase.txt）
  public static func collectItems(in userDir: URL) -> [String] {
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(
      at: userDir, includingPropertiesForKeys: [.isDirectoryKey]
    ) else { return [] }

    var names: [String] = []
    for url in entries {
      let name = url.lastPathComponent
      if name.hasSuffix(userDictSuffix) {
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
          names.append(name)
        }
      } else if name == CustomPhraseStore.fileName {
        names.append(name)
      }
    }
    return names.sorted()
  }

  /// 扫描用户目录中属于 TriFecta / Rime 的用户配置文件（不含 installation.yaml / user.yaml 等机器态文件）
  public static func collectConfigFiles(in userDir: URL) -> [String] {
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(
      at: userDir, includingPropertiesForKeys: [.isRegularFileKey]
    ) else { return [] }

    var names: [String] = []
    for url in entries {
      let name = url.lastPathComponent
      var isDir: ObjCBool = false
      guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }
      if isManagedConfigFile(name) {
        names.append(name)
      }
    }
    return names.sorted()
  }

  public static func isManagedConfigFile(_ fileName: String) -> Bool {
    if fileName == "squirrel.yaml"
        || fileName == "squirrel.custom.yaml"
        || fileName == "default.custom.yaml"
        || fileName == PetConfigStore.fileName {
      return true
    }
    return fileName.hasSuffix(".custom.yaml") && !fileName.hasPrefix(".")
  }

  /// 兼容旧接口：仅基于 userDir 导出（若存在配置文件也会一并打包）
  public static func export(to zipURL: URL, userDir: URL) throws -> [String] {
    try exportFull(to: zipURL, paths: nil, userDir: userDir, guiAppearance: nil)
  }

  /// 完整导出：用户词典 + 自定义短语 + TriFecta 配置文件 + TriFecta-配置备份.json（含模式、快捷键、外观与界面配色）
  public static func exportFull(
    to zipURL: URL,
    paths: ConfigPaths?,
    userDir: URL? = nil,
    guiAppearance: GuiAppearanceSnapshot? = nil
  ) throws -> [String] {
    let fm = FileManager.default
    let effectiveUserDir = userDir ?? paths?.userDir ?? ConfigPaths.autodetect().userDir
    let items = collectItems(in: effectiveUserDir)
    let configFiles = collectConfigFiles(in: effectiveUserDir)

    let model: EffectiveModel? = {
      guard let paths = paths else { return nil }
      return try? RimeModel.effectiveModel(paths: paths)
    }()

    let shouldWriteProfile = (model != nil) || (guiAppearance != nil) || !configFiles.isEmpty
    guard !items.isEmpty || shouldWriteProfile else { throw BackupError.nothingToExport }

    let temp = fm.temporaryDirectory.appendingPathComponent("TriFectaStateExport-\(UUID().uuidString)")
    try fm.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: temp) }

    // 1. 拷贝 *.userdb 与 custom_phrase.txt
    for name in items {
      let src = effectiveUserDir.appendingPathComponent(name)
      let dst = temp.appendingPathComponent(name)
      if fm.fileExists(atPath: dst.path) { try? fm.removeItem(at: dst) }
      try fm.copyItem(at: src, to: dst)
    }

    // 2. 拷贝用户 YAML 配置文件到 config/
    if !configFiles.isEmpty {
      let configDstDir = temp.appendingPathComponent(configDirName, isDirectory: true)
      try fm.createDirectory(at: configDstDir, withIntermediateDirectories: true)
      for name in configFiles {
        let src = effectiveUserDir.appendingPathComponent(name)
        let dst = configDstDir.appendingPathComponent(name)
        if fm.fileExists(atPath: dst.path) { try? fm.removeItem(at: dst) }
        try fm.copyItem(at: src, to: dst)
      }
    }

    // 3. 写入结构化 TriFecta-配置备份.json
    var summaryItems = items
    if shouldWriteProfile {
      let encodedResets: [String: [String: Int]]? = model.map { m in
        var out: [String: [String: Int]] = [:]
        for (schemaID, map) in m.switchResets {
          if let patchKeys = m.userResetPatchKeys[schemaID], !patchKeys.isEmpty {
            var sub: [String: Int] = [:]
            for idx in patchKeys {
              if let val = map[idx] { sub[String(idx)] = val }
            }
            if !sub.isEmpty { out[schemaID] = sub }
          }
        }
        return out
      }

      let petSnapshot: PetConfig? = {
        let petURL = effectiveUserDir.appendingPathComponent(PetConfigStore.fileName)
        guard fm.fileExists(atPath: petURL.path) else { return nil }
        return PetConfigStore.load(from: petURL)
      }()

      let profile = TriFectaProfileSnapshot(
        style: model?.style,
        groupColors: model?.groupColors,
        schemaList: model?.schemaList,
        schemaListCustomized: model?.schemaListCustomized,
        switchResets: encodedResets,
        guiAppearance: guiAppearance,
        pet: petSnapshot,
        includedConfigFiles: configFiles
      )
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      let profileData = try encoder.encode(profile)
      try profileData.write(to: temp.appendingPathComponent(profileFileName))
      summaryItems.append(profileFileName)
    }

    let manifest = """
    TriFecta 输入状态与配置备份
    ===========================
    导出时间: \(ISO8601DateFormatter().string(from: Date()))
    词典/短语条目 (\(items.count)):
    \(items.isEmpty ? "  (无)" : items.map { "  - \($0)" }.joined(separator: "\n"))
    配置文件 (\(configFiles.count)):
    \(configFiles.isEmpty ? "  (无)" : configFiles.map { "  - config/\($0)" }.joined(separator: "\n"))
    配置快照: \(shouldWriteProfile ? profileFileName : "(无)")

    说明:
    - *.userdb 为用户词典（含词典内词频、以及词典外上屏历史学习到的词）
    - custom_phrase.txt 为用户自定义短语
    - TriFecta-配置备份.json 与 config/ 记录了 TriFecta 三色模式、各模式快捷键、候选框外观、方案与界面设置
    在新设备/重装后，于「设置 → 同步 → 导入输入状态」选择本备份包即可一键还原。
    """
    if let data = manifest.data(using: .utf8) {
      try? data.write(to: temp.appendingPathComponent(manifestName))
    }

    try? fm.removeItem(at: zipURL)
    guard runZip(["-c", "-k", "--norsrc", "--noextattr", temp.path, zipURL.path]) else {
      throw BackupError.archiveFailed
    }
    return summaryItems
  }

  /// 兼容旧接口：仅返回已还原的条目名
  public static func restore(from zipURL: URL, userDir: URL) throws -> [String] {
    try restoreFull(from: zipURL, paths: nil, userDir: userDir).restoredItems
  }

  /// 完整还原：用户词典 + 自定义短语 + YAML 配置文件 + 解析 TriFecta-配置备份.json（供上层同步界面外观与重新加载）
  public static func restoreFull(
    from zipURL: URL,
    paths: ConfigPaths?,
    userDir: URL? = nil
  ) throws -> InputStateRestoreResult {
    let fm = FileManager.default
    let effectiveUserDir = userDir ?? paths?.userDir ?? ConfigPaths.autodetect().userDir
    try fm.createDirectory(at: effectiveUserDir, withIntermediateDirectories: true)

    let temp = fm.temporaryDirectory.appendingPathComponent("TriFectaStateRestore-\(UUID().uuidString)")
    try fm.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: temp) }

    guard runZip(["-x", "-k", zipURL.path, temp.path]) else {
      throw BackupError.extractFailed
    }

    guard let entries = try? fm.contentsOfDirectory(
      at: temp, includingPropertiesForKeys: [.isDirectoryKey]
    ) else { throw BackupError.nothingToRestore }

    var restored: [String] = []
    var restoredConfigs: [String] = []
    var restoredProfile: TriFectaProfileSnapshot?
    var hasCustomPhraseUserDB = false
    var restoredCustomPhraseTxt = false

    // 1. 还原 *.userdb 与 custom_phrase.txt
    for url in entries {
      let name = url.lastPathComponent
      let isUserDict = name.hasSuffix(userDictSuffix)
      let isPhraseFile = name == CustomPhraseStore.fileName
      guard isUserDict || isPhraseFile else { continue }

      let dest = effectiveUserDir.appendingPathComponent(name)
      if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
      try fm.copyItem(at: url, to: dest)
      restored.append(name)
      if name == "custom_phrase.userdb" { hasCustomPhraseUserDB = true }
      if isPhraseFile { restoredCustomPhraseTxt = true }
    }

    // 若还原了 custom_phrase.txt 但备份里没有 custom_phrase.userdb，清掉旧缓存词典以便 Rime 重建
    if restoredCustomPhraseTxt && !hasCustomPhraseUserDB {
      CustomPhraseStore.resetUserDict(in: effectiveUserDir)
    }

    // 2. 还原 config/ 目录中的 YAML 配置文件
    let now = Date()
    let configSrcDir = temp.appendingPathComponent(configDirName, isDirectory: true)
    if let configEntries = try? fm.contentsOfDirectory(at: configSrcDir, includingPropertiesForKeys: nil) {
      for url in configEntries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        let name = url.lastPathComponent
        guard isManagedConfigFile(name) else { continue }
        let dest = effectiveUserDir.appendingPathComponent(name)
        if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
        try fm.copyItem(at: url, to: dest)
        // ditto 解包会保留备份时的旧 mtime；必须刷新为当前时间，否则 Rime 会认为比 build/ 旧而跳过编译
        try? fm.setAttributes([.modificationDate: now], ofItemAtPath: dest.path)
        restoredConfigs.append(name)
      }
    }

    // 清除受影响的 build/ 编译产物，强制 Rime 按还原后的配置文件重新生成 build/squirrel.yaml 等
    if !restoredConfigs.isEmpty {
      invalidateStaleBuildFiles(in: effectiveUserDir, restoredConfigs: restoredConfigs)
    }

    // 3. 解析 TriFecta-配置备份.json
    let profileURL = temp.appendingPathComponent(profileFileName)
    if fm.fileExists(atPath: profileURL.path),
       let data = try? Data(contentsOf: profileURL),
       let profile = try? JSONDecoder().decode(TriFectaProfileSnapshot.self, from: data) {
      restoredProfile = profile

      // 若备份包里不含 config/ 原始文件（例如精简快照），按 JSON 字段通过 SettingsRepository 回放写入
      if restoredConfigs.isEmpty, let paths = paths {
        let decodedResets: [String: [Int: Int]]? = profile.switchResets.map { raw in
          var out: [String: [Int: Int]] = [:]
          for (schemaID, map) in raw {
            var inner: [Int: Int] = [:]
            for (k, v) in map {
              if let idx = Int(k) { inner[idx] = v }
            }
            if !inner.isEmpty { out[schemaID] = inner }
          }
          return out
        }
        let changes = ChangeSet(
          style: profile.style,
          groupColors: profile.groupColors,
          schemaList: (profile.schemaListCustomized == true) ? profile.schemaList : nil,
          switchResets: (decodedResets?.isEmpty == false) ? decodedResets : nil
        )
        if changes != ChangeSet() {
          let repo = SettingsRepository(paths: paths)
          let outcome = try repo.apply(changes, deploy: false)
          restoredConfigs.append(contentsOf: outcome.filesWritten.map { $0.lastPathComponent })
        }
      }
      restored.append(profileFileName)
    }

    let allRestored = (restored + restoredConfigs).sorted()
    guard !allRestored.isEmpty || restoredProfile != nil else {
      throw BackupError.nothingToRestore
    }
    return InputStateRestoreResult(
      restoredItems: allRestored,
      restoredConfigFiles: restoredConfigs.sorted(),
      profile: restoredProfile
    )
  }

  /// 删除与已还原 YAML 对应的 build/ 缓存，避免 librime 沿用导入前的旧 build/squirrel.yaml。
  private static func invalidateStaleBuildFiles(in userDir: URL, restoredConfigs: [String]) {
    let fm = FileManager.default
    let buildDir = userDir.appendingPathComponent("build", isDirectory: true)
    guard fm.fileExists(atPath: buildDir.path) else { return }

    for name in restoredConfigs {
      if name == "squirrel.yaml" || name == "squirrel.custom.yaml" {
        try? fm.removeItem(at: buildDir.appendingPathComponent("squirrel.yaml"))
      } else if name == "default.custom.yaml" {
        try? fm.removeItem(at: buildDir.appendingPathComponent("default.yaml"))
      } else if name.hasSuffix(".custom.yaml") {
        let schemaID = String(name.dropLast(".custom.yaml".count))
        try? fm.removeItem(at: buildDir.appendingPathComponent("\(schemaID).schema.yaml"))
      }
    }
  }

  @discardableResult
  private static func runZip(_ args: [String]) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    process.arguments = args
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
      process.waitUntilExit()
      return process.terminationStatus == 0
    } catch {
      return false
    }
  }
}
