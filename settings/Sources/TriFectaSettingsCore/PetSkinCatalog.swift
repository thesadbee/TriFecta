//
//  桌宠皮肤目录管理、内置（B 组 / A 组）与自定义（C 组 / D 组……）皮肤解析、
//  ZIP 安全导入/校验，以及内置可复制制作提示词。
//
import Foundation
import ImageIO

public enum PetInterpolation: String, Codable, Equatable, Sendable {
  case nearest
  case linear
}

public enum PetClipSource: Equatable, Sendable {
  /// 单文件多帧容器（APNG / HEICS / WebP / GIF）或单张静态图
  case animatedFile(URL, cropHeight: Int?)
  /// 多张顺序帧文件列表（如 frame_000.png, frame_001.png ...）
  case frameFiles([URL])
}

public struct PetClipDescriptor: Equatable, Sendable {
  public let id: String
  public let category: String
  public let loop: Bool
  public let fps: Double
  public let frameCount: Int
  public let fallback: String
  public let source: PetClipSource
  /// 可选：与切片逐帧对齐的语义分色遮罩 APNG（供 B 组模块化毛色/瞳孔换肤）
  public let maskSource: PetClipSource?
  /// 可选：中英变身动画（switch_transform）在峰值闪电处的换色切换帧索引
  public let swapFrameIndex: Int?

  public init(
    id: String,
    category: String,
    loop: Bool,
    fps: Double,
    frameCount: Int,
    fallback: String = "normal",
    source: PetClipSource,
    maskSource: PetClipSource? = nil,
    swapFrameIndex: Int? = nil
  ) {
    self.id = id
    self.category = category
    self.loop = loop
    self.fps = fps
    self.frameCount = frameCount
    self.fallback = fallback
    self.source = source
    self.maskSource = maskSource
    self.swapFrameIndex = swapFrameIndex
  }
}

public struct PetSkinDescriptor: Identifiable, Equatable, Sendable {
  public let id: String
  /// 分组标签：内置为「B 组」（v1.2.0 起隐藏 A 组作后续彩蛋），自定义导入依次为「C 组」「D 组」「E 组」……
  public let groupLabel: String
  public let displayName: String
  public let note: String
  public let interpolation: PetInterpolation
  public let isBuiltIn: Bool
  public let supportsModularRecolor: Bool
  public let rootDir: URL
  public let previewImageURL: URL?
  public let staticShortcuts: [String: URL]
  public let staticMasks: [String: URL]
  public let clips: [String: PetClipDescriptor]
  public let idlePool: [String]

  public init(
    id: String,
    groupLabel: String,
    displayName: String,
    note: String,
    interpolation: PetInterpolation,
    isBuiltIn: Bool,
    supportsModularRecolor: Bool = false,
    rootDir: URL,
    previewImageURL: URL?,
    staticShortcuts: [String: URL],
    staticMasks: [String: URL] = [:],
    clips: [String: PetClipDescriptor],
    idlePool: [String]
  ) {
    self.id = id
    self.groupLabel = groupLabel
    self.displayName = displayName
    self.note = note
    self.interpolation = interpolation
    self.isBuiltIn = isBuiltIn
    self.supportsModularRecolor = supportsModularRecolor
    self.rootDir = rootDir
    self.previewImageURL = previewImageURL
    self.staticShortcuts = staticShortcuts
    self.staticMasks = staticMasks
    self.clips = clips
    self.idlePool = idlePool
  }
}

public enum PetSkinImportError: LocalizedError, Equatable {
  case invalidArchive(String)
  case unsafeArchivePath(String)
  case missingNormalClip
  case copyFailed(String)

  public var errorDescription: String? {
    switch self {
    case .invalidArchive(let detail): return "无法解压动画 ZIP：\(detail)"
    case .unsafeArchivePath(let path): return "压缩包包含不安全路径，已拒绝导入：\(path)"
    case .missingNormalClip:
      return "动画包缺少必选的 normal 动作（请提供 manifest.json 中定义的 normal，或根目录的 normal.png / normal/frame_000.png）"
    case .copyFailed(let detail): return "写入自定义皮肤目录失败：\(detail)"
    }
  }
}

public enum PetSkinCatalog {
  /// 内置皮肤 ID：v1.2.0 仅展示 B 组像素风；A 组（PetConfig.smoothSkinId）素材暂留仓库中隐藏，后续可作彩蛋开启
  public static let builtInOrder = [PetConfig.defaultSkinId /* , PetConfig.smoothSkinId */]
  /// 保留的内置 ID（自定义皮肤导入时仍避开这些保留 ID）
  public static let reservedBuiltInIDs: Set<String> = [PetConfig.defaultSkinId, PetConfig.smoothSkinId]

  /// 全部可自动识别的标准切片 ID（无 manifest.json 时按目录/文件名自动匹配）
  public static let recognizedClipIDs: Set<String> = [
    "normal", "normal_yellow", "normal_green",
    "leftDown", "leftHold", "rightDown", "drag",
    "pop_red", "pop_yellow", "pop_green", "slider_next", "slider_prev",
    "switch_transform", "switch_pulse",
    "top", "bottom", "left", "right", "leftTop", "leftBottom", "rightTop", "rightBottom",
    "time0601", "time0901", "time1201", "time1401", "time1901",
  ]

  public static let supportedImageExtensions: Set<String> = ["png", "heics", "heic", "webp", "gif"]

  /// 计算第 index（0 起）套自定义皮肤的分组名：0 -> "C 组"，1 -> "D 组" ... 超过 Z 后为 "C27 组"
  public static func customGroupLabel(at index: Int) -> String {
    let letters = Array("CDEFGHIJKLMNOPQRSTUVWXYZ")
    if index >= 0 && index < letters.count {
      return "\(letters[index]) 组"
    }
    return "自定义 \(index + 1) 组"
  }

  /// 加载全部可用皮肤：内置 B 组、A 组 + 用户自定义 C 组、D 组……
  public static func loadAll(
    builtInDir: URL,
    customSkinsDir: URL,
    customOrder: [String] = []
  ) -> [PetSkinDescriptor] {
    var result: [PetSkinDescriptor] = []
    result.append(contentsOf: loadBuiltInSkins(at: builtInDir))
    result.append(contentsOf: loadCustomSkins(at: customSkinsDir, preferredOrder: customOrder))
    return result
  }

  /// 加载内置 B 组与 A 组皮肤
  public static func loadBuiltInSkins(at dir: URL) -> [PetSkinDescriptor] {
    let manifestURL = dir.appendingPathComponent("manifest.json")
    guard let data = try? Data(contentsOf: manifestURL),
          let manifest = try? JSONDecoder().decode(PackedRootManifest.self, from: data) else {
      return []
    }
    let orderedIds = manifest.skinOrder ?? builtInOrder
    let defaultIdlePool = manifest.idleScheduler?.pool ?? []
    var skins: [PetSkinDescriptor] = []

    for skinId in orderedIds {
      guard let rawSkin = manifest.skins[skinId] else { continue }
      // v1.2.0: 隐藏标记为 hidden 的内置皮肤（例如暂存作彩蛋的 a1b_smooth）
      if rawSkin.hidden == true || skinId == PetConfig.smoothSkinId { continue }
      let groupLabel = rawSkin.groupBadge ?? (skinId == PetConfig.defaultSkinId ? "B 组" : "A 组")
      let interp = PetInterpolation(rawValue: rawSkin.interpolation ?? "linear") ?? .linear

      var statics: [String: URL] = [:]
      for (k, rel) in (rawSkin.staticShortcuts ?? [:]) {
        let u = dir.appendingPathComponent(rel)
        if FileManager.default.fileExists(atPath: u.path) {
          statics[k] = u
        }
      }

      var staticMasks: [String: URL] = [:]
      for (k, rel) in (rawSkin.staticMasks ?? [:]) {
        let u = dir.appendingPathComponent(rel)
        if FileManager.default.fileExists(atPath: u.path) {
          staticMasks[k] = u
        }
      }

      var clips: [String: PetClipDescriptor] = [:]
      for (clipId, rawClip) in rawSkin.clips {
        if let desc = buildClipDescriptor(clipId: clipId, raw: rawClip, baseDir: dir) {
          clips[clipId] = desc
        }
      }

      let idlePool = defaultIdlePool.filter { clips[$0] != nil }
      let preview = statics["normal"] ?? firstPreviewURL(in: clips)
      let modular = (rawSkin.modularMask == true) || !staticMasks.isEmpty
      skins.append(PetSkinDescriptor(
        id: skinId,
        groupLabel: groupLabel,
        displayName: rawSkin.displayName ?? skinId,
        note: rawSkin.note ?? "",
        interpolation: interp,
        isBuiltIn: true,
        supportsModularRecolor: modular,
        rootDir: dir,
        previewImageURL: preview,
        staticShortcuts: statics,
        staticMasks: staticMasks,
        clips: clips,
        idlePool: idlePool
      ))
    }
    return skins
  }

  /// 扫描用户自定义皮肤目录（~/Library/Rime/pet_skins/<skinId>/），自动分配 C 组、D 组……
  public static func loadCustomSkins(
    at customSkinsDir: URL,
    preferredOrder: [String] = []
  ) -> [PetSkinDescriptor] {
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(
      at: customSkinsDir,
      includingPropertiesForKeys: [.isDirectoryKey],
      options: [.skipsHiddenFiles]
    ) else { return [] }

    var dirsById: [String: URL] = [:]
    for url in entries {
      var isDir: ObjCBool = false
      guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
      let id = url.lastPathComponent
      guard !reservedBuiltInIDs.contains(id) else { continue }
      dirsById[id] = url
    }

    // 先按用户导入顺序排列，再补齐用户手动拖入目录的新皮肤（按名称排序）
    var orderedIds: [String] = preferredOrder.filter { dirsById[$0] != nil }
    let remaining = dirsById.keys.filter { !orderedIds.contains($0) }.sorted()
    orderedIds.append(contentsOf: remaining)

    var result: [PetSkinDescriptor] = []
    for id in orderedIds {
      guard let dir = dirsById[id],
            let skin = parseSingleCustomSkin(id: id, dir: dir, groupLabel: customGroupLabel(at: result.count)) else {
        continue
      }
      result.append(skin)
    }
    return result
  }

  /// 确保 ~/Library/Rime/pet_skins/ 存在并附带中文说明文档，供「打开本地动画目录」按钮使用
  @discardableResult
  public static func ensureCustomSkinsDirectory(at customSkinsDir: URL) throws -> URL {
    let fm = FileManager.default
    if !fm.fileExists(atPath: customSkinsDir.path) {
      try fm.createDirectory(at: customSkinsDir, withIntermediateDirectories: true)
    }
    let readme = customSkinsDir.appendingPathComponent("使用说明.txt")
    if !fm.fileExists(atPath: readme.path) {
      let text = """
      TriFecta 自定义桌宠皮肤目录
      ===========================
      你可以将自定义皮肤文件夹直接放在本目录下，或在「TriFecta 设置 → 桌宠」里点击「导入动画 ZIP」自动安装。
      每个子文件夹代表一套皮肤，将在设置页依次显示为「C 组」「D 组」「E 组」……

      每个皮肤文件夹至少需要包含 normal 动作（单张 PNG/APNG/HEICS/WebP，或 normal/ 序列帧目录），
      其余未提供的动作会自动回退到 normal，不会报错。
      完整规范与 AI 生成提示词请在「TriFecta 设置 → 桌宠」中一键复制。
      """
      try? text.data(using: .utf8)?.write(to: readme)
    }
    return customSkinsDir
  }

  /// 从单套皮肤目录解析（支持 manifest.json 与零配置自动扫描两种模式）
  public static func parseSingleCustomSkin(
    id: String,
    dir: URL,
    groupLabel: String
  ) -> PetSkinDescriptor? {
    let fm = FileManager.default
    var displayName = id
    var note = "用户自定义动画皮肤"
    var interp: PetInterpolation = .linear
    var statics: [String: URL] = [:]
    var clips: [String: PetClipDescriptor] = [:]
    var explicitIdlePool: [String]?

    let manifestURL = dir.appendingPathComponent("manifest.json")
    if let data = try? Data(contentsOf: manifestURL) {
      if let single = try? JSONDecoder().decode(CustomSingleSkinManifest.self, from: data) {
        if let n = single.displayName, !n.isEmpty { displayName = n }
        if let nt = single.note, !nt.isEmpty { note = nt }
        if let rawInterp = single.interpolation, let parsed = PetInterpolation(rawValue: rawInterp) {
          interp = parsed
        }
        if let pool = single.idlePool { explicitIdlePool = pool }
        for (k, rel) in (single.staticShortcuts ?? [:]) {
          if let u = safeResolve(relative: rel, under: dir), fm.fileExists(atPath: u.path) {
            statics[k] = u
          }
        }
        for (clipId, rawClip) in (single.clips ?? [:]) {
          if let desc = buildClipDescriptor(clipId: clipId, raw: rawClip, baseDir: dir) {
            clips[clipId] = desc
          }
        }
      } else if let multi = try? JSONDecoder().decode(PackedRootManifest.self, from: data),
                let firstSkin = multi.skins.values.first {
        if let n = firstSkin.displayName, !n.isEmpty { displayName = n }
        if let nt = firstSkin.note, !nt.isEmpty { note = nt }
        if let rawInterp = firstSkin.interpolation, let parsed = PetInterpolation(rawValue: rawInterp) {
          interp = parsed
        }
        explicitIdlePool = multi.idleScheduler?.pool
        for (k, rel) in (firstSkin.staticShortcuts ?? [:]) {
          if let u = safeResolve(relative: rel, under: dir), fm.fileExists(atPath: u.path) {
            statics[k] = u
          }
        }
        for (clipId, rawClip) in firstSkin.clips {
          if let desc = buildClipDescriptor(clipId: clipId, raw: rawClip, baseDir: dir) {
            clips[clipId] = desc
          }
        }
      }
    }

    // 扫描 static/ 快捷图（作为补充）
    let staticDir = dir.appendingPathComponent("static", isDirectory: true)
    if let staticEntries = try? fm.contentsOfDirectory(at: staticDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
      for file in staticEntries where supportedImageExtensions.contains(file.pathExtension.lowercased()) {
        let key = file.deletingPathExtension().lastPathComponent
        if statics[key] == nil {
          statics[key] = file
        }
      }
    }

    // 自动扫描 clips/ 与根目录下的标准切片文件或序列帧文件夹（不覆盖 manifest 已声明的项）
    let scanRoots = [dir.appendingPathComponent("clips", isDirectory: true), dir]
    for root in scanRoots {
      guard let entries = try? fm.contentsOfDirectory(
        at: root,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles]
      ) else { continue }
      for entry in entries {
        let name = entry.lastPathComponent
        if name == "static" || name == "clips" || name == "manifest.json" { continue }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: entry.path, isDirectory: &isDir) else { continue }
        if isDir.boolValue {
          let clipId = name
          guard clips[clipId] == nil, (recognizedClipIDs.contains(clipId) || clipId.hasPrefix("idle_")) else { continue }
          let frames = sortedImageFiles(in: entry)
          guard !frames.isEmpty else { continue }
          clips[clipId] = PetClipDescriptor(
            id: clipId,
            category: defaultCategory(for: clipId),
            loop: defaultLoop(for: clipId),
            fps: defaultFPS(for: clipId),
            frameCount: frames.count,
            source: .frameFiles(frames)
          )
        } else {
          let ext = entry.pathExtension.lowercased()
          guard supportedImageExtensions.contains(ext) else { continue }
          let clipId = entry.deletingPathExtension().lastPathComponent
          guard clips[clipId] == nil, (recognizedClipIDs.contains(clipId) || clipId.hasPrefix("idle_")) else { continue }
          let frameCount = probeFrameCount(at: entry)
          guard frameCount > 0 else { continue }
          clips[clipId] = PetClipDescriptor(
            id: clipId,
            category: defaultCategory(for: clipId),
            loop: defaultLoop(for: clipId),
            fps: defaultFPS(for: clipId),
            frameCount: frameCount,
            source: .animatedFile(entry, cropHeight: nil)
          )
        }
      }
    }

    // 若 static/normal 存在但 clips["normal"] 缺失，允许直接作为静态 normal 兜底
    if clips["normal"] == nil, let staticNormal = statics["normal"], probeFrameCount(at: staticNormal) > 0 {
      clips["normal"] = PetClipDescriptor(
        id: "normal",
        category: "core",
        loop: true,
        fps: 12,
        frameCount: 1,
        source: .animatedFile(staticNormal, cropHeight: nil)
      )
    }

    guard clips["normal"] != nil else { return nil }

    let idlePool: [String]
    if let explicit = explicitIdlePool {
      idlePool = explicit.filter { clips[$0] != nil }
    } else {
      idlePool = clips.keys.filter { $0.hasPrefix("idle_") }.sorted()
    }
    let preview = statics["normal"] ?? firstPreviewURL(in: clips)

    return PetSkinDescriptor(
      id: id,
      groupLabel: groupLabel,
      displayName: displayName,
      note: note,
      interpolation: interp,
      isBuiltIn: false,
      rootDir: dir,
      previewImageURL: preview,
      staticShortcuts: statics,
      clips: clips,
      idlePool: idlePool
    )
  }

  /// 安全导入自定义动画 ZIP：防 Zip Slip、自动剥离单层包装文件夹、校验 normal 动作，返回新皮肤（C 组 / D 组…）
  public static func importZip(
    zipURL: URL,
    into customSkinsDir: URL,
    config: inout PetConfig
  ) throws -> PetSkinDescriptor {
    let fm = FileManager.default
    try ensureCustomSkinsDirectory(at: customSkinsDir)

    // 1. 检查压缩包条目路径，防止 Zip Slip（../ 或绝对路径）
    let listed = try listZipEntries(zipURL: zipURL)
    for entry in listed {
      let normalized = entry.replacingOccurrences(of: "\\", with: "/")
      if normalized.hasPrefix("/") || normalized.split(separator: "/").contains("..") {
        throw PetSkinImportError.unsafeArchivePath(entry)
      }
    }

    // 2. 解压到临时目录
    let temp = fm.temporaryDirectory.appendingPathComponent("TriFectaPetImport-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: temp) }

    guard runProcess("/usr/bin/ditto", ["-x", "-k", zipURL.path, temp.path]) else {
      throw PetSkinImportError.invalidArchive("ditto 解压返回失败，请确认文件为标准 ZIP 格式")
    }

    // 3. 自动定位皮肤根目录（剥离 __MACOSX 和单层外包目录）
    let skinSourceRoot = unwrapSingleFolder(in: temp)

    // 4. 推导皮肤 ID（优先 manifest.json 内 id，其次压缩包文件名）
    let suggestedName = inferSkinId(from: skinSourceRoot, fallbackZipName: zipURL.deletingPathExtension().lastPathComponent)
    let skinId = makeUniqueSkinId(base: suggestedName, in: customSkinsDir)

    // 5. 校验至少包含可解码的 normal 动作
    let existingCount = loadCustomSkins(at: customSkinsDir, preferredOrder: config.customSkinOrder).count
    let groupLabel = customGroupLabel(at: existingCount)
    guard parseSingleCustomSkin(id: skinId, dir: skinSourceRoot, groupLabel: groupLabel) != nil else {
      throw PetSkinImportError.missingNormalClip
    }

    // 6. 拷贝进 ~/Library/Rime/pet_skins/<skinId>/
    let destDir = customSkinsDir.appendingPathComponent(skinId, isDirectory: true)
    do {
      if fm.fileExists(atPath: destDir.path) {
        try fm.removeItem(at: destDir)
      }
      try fm.copyItem(at: skinSourceRoot, to: destDir)
    } catch {
      throw PetSkinImportError.copyFailed(error.localizedDescription)
    }

    if !config.customSkinOrder.contains(skinId) {
      config.customSkinOrder.append(skinId)
    }

    guard let installed = parseSingleCustomSkin(id: skinId, dir: destDir, groupLabel: groupLabel) else {
      try? fm.removeItem(at: destDir)
      throw PetSkinImportError.missingNormalClip
    }
    return installed
  }

  /// 删除指定自定义皮肤（禁止删除内置皮肤）
  public static func deleteCustomSkin(
    id: String,
    in customSkinsDir: URL,
    config: inout PetConfig
  ) throws {
    guard !builtInOrder.contains(id) else { return }
    let target = customSkinsDir.appendingPathComponent(id, isDirectory: true)
    // 安全校验：确保目标确实位于 customSkinsDir 之下
    let stdRoot = customSkinsDir.standardizedFileURL.path
    let stdTarget = target.standardizedFileURL.path
    guard stdTarget.hasPrefix(stdRoot + "/") else { return }
    if FileManager.default.fileExists(atPath: target.path) {
      try FileManager.default.removeItem(at: target)
    }
    config.customSkinOrder.removeAll { $0 == id }
    if config.skinId == id {
      config.skinId = PetConfig.defaultSkinId
    }
  }

  // MARK: Internal helpers

  private static func buildClipDescriptor(
    clipId: String,
    raw: RawPackedClip,
    baseDir: URL
  ) -> PetClipDescriptor? {
    let fm = FileManager.default
    let category = raw.category ?? defaultCategory(for: clipId)
    let loop = raw.loop ?? defaultLoop(for: clipId)
    let fps = raw.fps ?? defaultFPS(for: clipId)
    let fallback = raw.fallback ?? "normal"

    var maskSrc: PetClipSource? = nil
    if let maskRel = raw.maskFile,
       let maskURL = safeResolve(relative: maskRel, under: baseDir),
       fm.fileExists(atPath: maskURL.path) {
      maskSrc = .animatedFile(maskURL, cropHeight: nil)
    }

    if let animRel = raw.animatedFile,
       let url = safeResolve(relative: animRel, under: baseDir),
       fm.fileExists(atPath: url.path) {
      let count = raw.frameCount ?? probeFrameCount(at: url)
      guard count > 0 else { return nil }
      // HEICS 因宏块对齐高度可能为 216，按逻辑画布裁回 215
      let cropH: Int? = (raw.format == "heics" && (raw.sourcePixelHeight ?? 215) > 215) ? 215 : nil
      return PetClipDescriptor(
        id: clipId,
        category: category,
        loop: loop,
        fps: fps,
        frameCount: count,
        fallback: fallback,
        source: .animatedFile(url, cropHeight: cropH),
        maskSource: maskSrc,
        swapFrameIndex: raw.swapFrameIndex
      )
    }

    if let relFrames = raw.frames, !relFrames.isEmpty {
      let urls = relFrames.compactMap { rel -> URL? in
        guard let u = safeResolve(relative: rel, under: baseDir), fm.fileExists(atPath: u.path) else { return nil }
        return u
      }
      guard !urls.isEmpty else { return nil }
      return PetClipDescriptor(
        id: clipId,
        category: category,
        loop: loop,
        fps: fps,
        frameCount: urls.count,
        fallback: fallback,
        source: .frameFiles(urls)
      )
    }

    return nil
  }

  private static func safeResolve(relative: String, under root: URL) -> URL? {
    let cleaned = relative.replacingOccurrences(of: "\\", with: "/")
    guard !cleaned.hasPrefix("/"), !cleaned.split(separator: "/").contains("..") else { return nil }
    let resolved = root.appendingPathComponent(cleaned).standardizedFileURL
    let stdRoot = root.standardizedFileURL.path
    guard resolved.path.hasPrefix(stdRoot + "/") else { return nil }
    return resolved
  }

  private static func sortedImageFiles(in dir: URL) -> [URL] {
    let fm = FileManager.default
    guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
      return []
    }
    return items
      .filter { supportedImageExtensions.contains($0.pathExtension.lowercased()) }
      .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
  }

  private static func probeFrameCount(at url: URL) -> Int {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return 0 }
    return CGImageSourceGetCount(src)
  }

  private static func firstPreviewURL(in clips: [String: PetClipDescriptor]) -> URL? {
    guard let normal = clips["normal"] else { return nil }
    switch normal.source {
    case .animatedFile(let url, _): return url
    case .frameFiles(let urls): return urls.first
    }
  }

  private static func defaultCategory(for clipId: String) -> String {
    if clipId.hasPrefix("idle_") { return "idle" }
    if clipId.hasPrefix("pop_") || clipId.hasPrefix("slider_") || clipId.hasPrefix("switch_") { return "ime" }
    if clipId.hasPrefix("time") { return "time" }
    if ["top", "bottom", "left", "right", "leftTop", "leftBottom", "rightTop", "rightBottom"].contains(clipId) {
      return "edge"
    }
    return "core"
  }

  private static func defaultLoop(for clipId: String) -> Bool {
    if clipId == "leftDown" || clipId.hasPrefix("pop_") || clipId.hasPrefix("slider_") || clipId.hasPrefix("switch_") || clipId.hasPrefix("idle_") {
      return false
    }
    return true
  }

  private static func defaultFPS(for clipId: String) -> Double {
    if clipId.hasPrefix("switch_") || clipId.hasPrefix("pop_") || clipId.hasPrefix("slider_") {
      return 24
    }
    if clipId == "leftDown" {
      return 15
    }
    return 12
  }

  private static func unwrapSingleFolder(in dir: URL) -> URL {
    let fm = FileManager.default
    var current = dir
    for _ in 0..<3 {
      guard let entries = try? fm.contentsOfDirectory(
        at: current,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles]
      ) else { break }
      let meaningful = entries.filter { $0.lastPathComponent != "__MACOSX" }
      if meaningful.count == 1 {
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: meaningful[0].path, isDirectory: &isDir), isDir.boolValue {
          // 如果外层本身已有 manifest.json 或 normal，就不再下钻
          let innerName = meaningful[0].lastPathComponent
          if recognizedClipIDs.contains(innerName) || innerName == "clips" || innerName == "static" {
            break
          }
          current = meaningful[0]
          continue
        }
      }
      break
    }
    return current
  }

  private static func inferSkinId(from dir: URL, fallbackZipName: String) -> String {
    let manifestURL = dir.appendingPathComponent("manifest.json")
    if let data = try? Data(contentsOf: manifestURL),
       let single = try? JSONDecoder().decode(CustomSingleSkinManifest.self, from: data),
       let id = single.id, !id.isEmpty {
      return sanitizeId(id)
    }
    return sanitizeId(fallbackZipName)
  }

  private static func sanitizeId(_ raw: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
    let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
    let collapsed = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "_-"))
    return collapsed.isEmpty ? "custom_skin" : String(collapsed.prefix(40))
  }

  private static func makeUniqueSkinId(base: String, in dir: URL) -> String {
    let fm = FileManager.default
    var candidate = reservedBuiltInIDs.contains(base) ? "\(base)_custom" : base
    var suffix = 2
    while fm.fileExists(atPath: dir.appendingPathComponent(candidate).path) || reservedBuiltInIDs.contains(candidate) {
      candidate = "\(base)_\(suffix)"
      suffix += 1
    }
    return candidate
  }

  private static func listZipEntries(zipURL: URL) throws -> [String] {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    proc.arguments = ["-Z1", zipURL.path]
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = errPipe
    try proc.run()
    let data = outPipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
      let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
      throw PetSkinImportError.invalidArchive(err.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    let text = String(data: data, encoding: .utf8) ?? ""
    return text.split(whereSeparator: \.isNewline).map(String.init)
  }

  private static func runProcess(_ path: String, _ args: [String]) -> Bool {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: path)
    proc.arguments = args
    proc.standardOutput = Pipe()
    proc.standardError = Pipe()
    do {
      try proc.run()
      proc.waitUntilExit()
      return proc.terminationStatus == 0
    } catch {
      return false
    }
  }
}

// MARK: - Manifest JSON 解码模型

private struct PackedRootManifest: Decodable {
  let skinOrder: [String]?
  let idleScheduler: RawIdleScheduler?
  let skins: [String: RawPackedSkin]
}

private struct RawIdleScheduler: Decodable {
  let pool: [String]?
}

private struct RawPackedSkin: Decodable {
  let id: String?
  let groupBadge: String?
  let displayName: String?
  let interpolation: String?
  let note: String?
  let hidden: Bool?
  let modularMask: Bool?
  let staticShortcuts: [String: String]?
  let staticMasks: [String: String]?
  let clips: [String: RawPackedClip]
}

private struct CustomSingleSkinManifest: Decodable {
  let id: String?
  let displayName: String?
  let interpolation: String?
  let note: String?
  let staticShortcuts: [String: String]?
  let clips: [String: RawPackedClip]?
  let idlePool: [String]?
}

private struct RawPackedClip: Decodable {
  let category: String?
  let loop: Bool?
  let fps: Double?
  let frameCount: Int?
  let fallback: String?
  let animatedFile: String?
  let maskFile: String?
  let swapFrameIndex: Int?
  let format: String?
  let sourcePixelHeight: Int?
  let frames: [String]?
}

// MARK: - 可复制的自定义皮肤制作提示词

public enum PetSkinPrompt {
  public static let template: String = """
  请帮我为 macOS 输入法 TriFecta 制作一套自定义桌面小宠物动画皮肤，并按以下规范导出可一键导入的 ZIP 压缩包：

  【1. 画布与视觉规范】
  - 画布尺寸：290 × 215 px（对应 145 × 107.5 pt 窗口的 Retina @2x；若制作高分辨率也可输出 580 × 430 px，但全套动作必须保持同一画布比例）
  - 背景：必须为真透明 Alpha 通道（PNG / APNG / WebP / HEICS），禁止白底或灰底
  - 统一地面锚点：逻辑坐标 (106, 192)（约宽 36.6%、高 89.3%），所有动作共用同一地面线，避免切换时抖动
  - 插值模式：像素风填 `"interpolation": "nearest"`；矢量/手绘/平滑画风填 `"interpolation": "linear"`

  【2. ZIP 打包目录结构（两种格式任选其一，导入时支持单层外包目录）】
  my_pet_skin.zip
  ├── manifest.json                 # 皮肤元数据（可选；缺失时按文件名自动识别）
  ├── static/                       # 静态缩略图与省电模式图（推荐至少提供 normal.png）
  │   ├── normal.png
  │   ├── leftDown.png
  │   ├── leftHold.png
  │   ├── rightDown.png
  │   └── drag.png
  └── clips/                        # 动画切片（支持单文件 APNG/HEICS/WebP，或用同名目录放序列帧 PNG）
      ├── normal.png                # ← 方式 A：单文件 APNG（或多帧 .heics / .webp，或单张静态 .png）
      ├── leftDown/                 # ← 方式 B：序列帧目录（按文件名自然序播放）
      │   ├── frame_000.png
      │   ├── frame_001.png
      │   └── ...
      └── ...

  【3. manifest.json 示例】
  ```json
  {
    "id": "my_custom_pet",
    "displayName": "我的自定义桌宠",
    "interpolation": "nearest",
    "note": "简短风格说明",
    "staticShortcuts": {
      "normal": "static/normal.png",
      "leftDown": "static/leftDown.png",
      "leftHold": "static/leftHold.png",
      "rightDown": "static/rightDown.png",
      "drag": "static/drag.png"
    },
    "idlePool": ["idle_yawn", "idle_dance"],
    "clips": {
      "normal":     { "loop": true,  "fps": 12, "animatedFile": "clips/normal.png" },
      "leftDown":   { "loop": false, "fps": 15, "frames": ["clips/leftDown/frame_000.png", "clips/leftDown/frame_001.png"] },
      "leftHold":   { "loop": true,  "fps": 12, "animatedFile": "clips/leftHold.png" },
      "rightDown":  { "loop": true,  "fps": 12, "animatedFile": "clips/rightDown.png" },
      "drag":       { "loop": true,  "fps": 12, "animatedFile": "clips/drag.png" },
      "pop_red":    { "loop": false, "fps": 15, "animatedFile": "clips/pop_red.png" },
      "pop_yellow": { "loop": false, "fps": 15, "animatedFile": "clips/pop_yellow.png" },
      "pop_green":  { "loop": false, "fps": 15, "animatedFile": "clips/pop_green.png" },
      "slider_next":{ "loop": false, "fps": 15, "animatedFile": "clips/slider_next.png" },
      "slider_prev":{ "loop": false, "fps": 15, "animatedFile": "clips/slider_prev.png" },
      "idle_yawn":  { "loop": false, "fps": 12, "animatedFile": "clips/idle_yawn.png" }
    }
  }
  ```

  【4. 切片 ID 规范（缺失的动作会自动无感回退到 normal）】
  - 必选最小集：
    - `normal`（默认呼吸/静态待机，必选）
  - 推荐基础交互：
    - `normal_yellow` / `normal_green`（黄/绿组预热态）
    - `leftDown`（左键点击）、`leftHold`（左键长按 ≥0.35s）、`rightDown`（右键按下）、`drag`（左键拖拽）
  - TriFecta 输入法联动：
    - `pop_red`（红组选字）、`pop_yellow`（黄组选字）、`pop_green`（绿组选字）
    - `slider_next`（滑块前进键，默认 `~`）、`slider_prev`（滑块回退键，默认 `Tab`）
  - 随机待机彩蛋（任意以 `idle_` 开头的 ID 均会自动进入随机待机池）：
    - 如 `idle_yawn`、`idle_groom`、`idle_nap` 等（建议 12fps，2~5 秒）
  - 可选扩展静态槽位：
    - 8 个边缘方向：`top`、`bottom`、`left`、`right`、`leftTop`、`leftBottom`、`rightTop`、`rightBottom`
    - 5 个时段默认图：`time0601`（6–8点）、`time0901`（9–11点）、`time1201`（12–13点）、`time1401`（14–18点）、`time1901`（≥19点）

  【5. 导入步骤】
  将整个文件夹压缩为 `.zip` 后，打开「TriFecta 设置 → 桌宠 → 导入动画 ZIP」选择该文件即可，导入后会自动以 C 组、D 组……出现在皮肤候选列表并支持即时切换。
  """
}
