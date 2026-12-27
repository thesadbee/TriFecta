//
//  桌宠三级低内存图像加载引擎（v1.2.0 升级模块化换肤支持）：
//    - Tier 1 核心常驻缓存：static/ 快捷图 + 中/英双状态 normal* / leftDown / rightDown / drag / switch_*
//    - Tier 2 小型 LRU 缓存（最多 4 组）：leftHold 与 5 组输入法短切片（pop_* / slider_*）
//    - Tier 3 流式滑动窗口解码器：16 组长待机动画（idle_*）严禁预载，播放时仅缓冲 3 帧
//      （当前帧 + 未来 2 帧 ≈ 0.75 MB），并在后台预取窗口内按当前毛色/瞳孔完成一次性着色，
//      播完/打断/锁屏立即释放 CGImageSource，播放阶段零额外 CPU/GPU 功耗。
//
import CoreGraphics
import Foundation
import ImageIO
import TriFectaSettingsCore

final class StreamingClipSession {
  let clip: PetClipDescriptor
  let appearance: CatAppearance
  let supportsModular: Bool
  private let decodeQueue: DispatchQueue
  private let lock = NSLock()
  private var imageSource: CGImageSource?
  private var maskSource: CGImageSource?
  private var buffer: [Int: CGImage] = [:]
  private var cancelled = false

  init(clip: PetClipDescriptor, appearance: CatAppearance, supportsModular: Bool, decodeQueue: DispatchQueue) {
    self.clip = clip
    self.appearance = appearance
    self.supportsModular = supportsModular
    self.decodeQueue = decodeQueue
    if case .animatedFile(let url, _) = clip.source {
      self.imageSource = CGImageSourceCreateWithURL(url as CFURL, nil)
    }
    if supportsModular && appearance != .defaultChinese,
       case .animatedFile(let maskURL, _) = clip.maskSource {
      self.maskSource = CGImageSourceCreateWithURL(maskURL as CFURL, nil)
    }
    prefetch(around: 0)
  }

  /// 读取第 index 帧（命中 3 帧窗口直接返回；未命中则同步解码当前帧并异步预解后续 2 帧）
  func frame(at index: Int) -> CGImage? {
    guard index >= 0 && index < clip.frameCount else { return nil }
    lock.lock()
    let cached = buffer[index]
    // 淘汰旧帧，只保留 [index, index + 2] 最多 3 帧
    buffer = buffer.filter { $0.key >= index && $0.key <= index + 2 }
    lock.unlock()

    prefetch(around: index)
    if let cached { return cached }

    // 同步兜底解码当前帧（避免首帧闪烁）
    let decoded = decodeFrameSync(index)
    if let decoded {
      lock.lock()
      if !cancelled { buffer[index] = decoded }
      lock.unlock()
    }
    return decoded
  }

  func stop() {
    lock.lock()
    cancelled = true
    buffer.removeAll(keepingCapacity: false)
    imageSource = nil
    maskSource = nil
    lock.unlock()
  }

  private func prefetch(around current: Int) {
    let targets = (current...(min(clip.frameCount - 1, current + 2)))
    decodeQueue.async { [weak self] in
      guard let self else { return }
      for idx in targets {
        self.lock.lock()
        let isDone = self.cancelled
        let already = self.buffer[idx] != nil
        self.lock.unlock()
        if isDone { return }
        if already { continue }
        if let cg = self.decodeFrameSync(idx) {
          self.lock.lock()
          if !self.cancelled { self.buffer[idx] = cg }
          self.lock.unlock()
        }
      }
    }
  }

  private func decodeFrameSync(_ index: Int) -> CGImage? {
    let rawImg: CGImage?
    switch clip.source {
    case .animatedFile(_, let cropHeight):
      lock.lock()
      let src = imageSource
      lock.unlock()
      guard let src, let raw = CGImageSourceCreateImageAtIndex(src, index, nil) else { return nil }
      rawImg = SpriteAssets.applyCropIfNeeded(raw, cropHeight: cropHeight)
    case .frameFiles(let urls):
      guard index < urls.count else { return nil }
      rawImg = SpriteAssets.decodeSingleImage(at: urls[index], cropHeight: nil)
    }
    guard let base = rawImg else { return nil }
    guard supportsModular && appearance != .defaultChinese else { return base }

    lock.lock()
    let mSrc = maskSource
    lock.unlock()
    guard let mSrc, let maskCG = CGImageSourceCreateImageAtIndex(mSrc, index, nil) else {
      return base
    }
    return PetModularRecolorer.recolor(base: base, mask: maskCG, appearance: appearance)
  }
}

final class SpriteAssets {
  private struct CacheKey: Hashable {
    let clipId: String
    let primary: CatAppearance
    let secondary: CatAppearance?
  }

  private struct StaticKey: Hashable {
    let key: String
    let appearance: CatAppearance
  }

  private static let residentClipIDs: Set<String> = [
    "normal", "normal_yellow", "normal_green", "leftDown", "rightDown", "drag",
    "switch_transform", "switch_pulse",
  ]
  private static let maxShortLRUSlots = 4

  private let decodeQueue = DispatchQueue(label: "com.trifecta.pet.decode", qos: .utility)

  private(set) var activeSkin: PetSkinDescriptor?
  private(set) var currentAppearance: CatAppearance = .defaultChinese
  private var loadGeneration: Int = 0
  private var staticCache: [StaticKey: CGImage] = [:]
  private var residentFrames: [CacheKey: [CGImage]] = [:]
  private var shortLRUFrames: [CacheKey: [CGImage]] = [:]
  private var shortLRUOrder: [CacheKey] = []
  private var activeStream: StreamingClipSession?

  var interpolation: PetInterpolation {
    activeSkin?.interpolation ?? .nearest
  }

  var idlePool: [String] {
    activeSkin?.idlePool ?? []
  }

  var supportsModularRecolor: Bool {
    activeSkin?.supportsModularRecolor ?? false
  }

  /// 更新当前语言对应的激活外貌（不清空双语言 Tier 1 预热缓存，实现 0ms 瞬切）
  func setCurrentAppearance(_ appearance: CatAppearance) {
    currentAppearance = appearance
  }

  /// 切换皮肤或毛色配置：立即清空旧缓存与流式解码会话，并异步预热中/英双状态 Tier 1 核心帧与变身动画。
  func loadSkin(
    id: String,
    builtInDir: URL,
    customSkinsDir: URL,
    customOrder: [String],
    zhAppearance: CatAppearance = .defaultChinese,
    enAppearance: CatAppearance = .defaultEnglish,
    currentAppearance: CatAppearance = .defaultChinese
  ) {
    clearAllCaches()
    loadGeneration &+= 1
    let gen = loadGeneration
    self.currentAppearance = currentAppearance

    let all = PetSkinCatalog.loadAll(
      builtInDir: builtInDir,
      customSkinsDir: customSkinsDir,
      customOrder: customOrder
    )
    let chosen = all.first(where: { $0.id == id })
      ?? all.first(where: { $0.id == PetConfig.defaultSkinId })
      ?? all.first
    activeSkin = chosen
    guard let skin = chosen else { return }

    let modular = skin.supportsModularRecolor
    let effectiveCurrent = modular ? currentAppearance : .defaultChinese

    // 同步先解 static/normal（或 normal 第 0 帧）保证首帧零延迟
    if let cg = Self.decodeStaticShortcut(skin: skin, key: "normal", appearance: effectiveCurrent) {
      staticCache[StaticKey(key: "normal", appearance: effectiveCurrent)] = cg
    }

    // 异步预热中/英双状态 static 快捷图、Tier 1 核心短切片与双向切换动画（绝不预载 16 组 idle_*）
    let skinCopy = skin
    let appearancesToWarm: [CatAppearance] = modular
      ? (zhAppearance == enAppearance ? [zhAppearance] : [zhAppearance, enAppearance])
      : [.defaultChinese]

    decodeQueue.async { [weak self] in
      var loadedStatics: [StaticKey: CGImage] = [:]
      var loadedCore: [CacheKey: [CGImage]] = [:]

      for app in appearancesToWarm {
        for key in skinCopy.staticShortcuts.keys {
          if let cg = Self.decodeStaticShortcut(skin: skinCopy, key: key, appearance: app) {
            loadedStatics[StaticKey(key: key, appearance: app)] = cg
          }
        }
        for clipId in ["normal", "normal_yellow", "normal_green", "leftDown", "rightDown", "drag", "switch_pulse"] {
          if let clip = skinCopy.clips[clipId] {
            let frames = Self.decodeAllFrames(of: clip, primary: app, secondary: nil, supportsModular: modular)
            if !frames.isEmpty {
              loadedCore[CacheKey(clipId: clipId, primary: app, secondary: nil)] = frames
            }
          }
        }
      }

      // 双向预热闪电变身动画（中→英 & 英→中），确保 Shift 切换 0ms 瞬发
      if modular, zhAppearance != enAppearance, let tfClip = skinCopy.clips["switch_transform"] {
        let zhToEn = Self.decodeAllFrames(of: tfClip, primary: zhAppearance, secondary: enAppearance, supportsModular: true)
        if !zhToEn.isEmpty {
          loadedCore[CacheKey(clipId: "switch_transform", primary: zhAppearance, secondary: enAppearance)] = zhToEn
        }
        let enToZh = Self.decodeAllFrames(of: tfClip, primary: enAppearance, secondary: zhAppearance, supportsModular: true)
        if !enToZh.isEmpty {
          loadedCore[CacheKey(clipId: "switch_transform", primary: enAppearance, secondary: zhAppearance)] = enToZh
        }
      }

      DispatchQueue.main.async {
        guard let self, self.loadGeneration == gen, self.activeSkin?.id == skinCopy.id else { return }
        self.staticCache.merge(loadedStatics) { _, new in new }
        self.residentFrames.merge(loadedCore) { _, new in new }
      }
    }
  }

  func clearAllCaches() {
    activeStream?.stop()
    activeStream = nil
    staticCache.removeAll(keepingCapacity: false)
    residentFrames.removeAll(keepingCapacity: false)
    shortLRUFrames.removeAll(keepingCapacity: false)
    shortLRUOrder.removeAll(keepingCapacity: false)
  }

  /// 锁屏 / 休眠时释放流式缓冲与短期 LRU，降低常驻内存
  func purgeTransientMemory() {
    activeStream?.stop()
    activeStream = nil
    shortLRUFrames.removeAll(keepingCapacity: false)
    shortLRUOrder.removeAll(keepingCapacity: false)
  }

  /// 解析有效切片（按 clipId → fallback → normal 级联回退，永不崩溃）
  func resolveClip(_ requestedId: String) -> PetClipDescriptor? {
    guard let skin = activeSkin else { return nil }
    if let direct = skin.clips[requestedId] { return direct }
    if let normal = skin.clips["normal"] { return normal }
    return skin.clips.values.first
  }

  /// 仅当皮肤确实提供了该可选槽位时返回
  func hasOptionalClip(_ clipId: String) -> Bool {
    activeSkin?.clips[clipId] != nil
  }

  /// 获取静态快捷图（用于省电静态模式或首帧兜底）
  func staticImage(for key: String, appearance: CatAppearance? = nil) -> CGImage? {
    let effApp = supportsModularRecolor ? (appearance ?? currentAppearance) : .defaultChinese
    let sk = StaticKey(key: key, appearance: effApp)
    if let cached = staticCache[sk] { return cached }
    if let skin = activeSkin,
       let cg = Self.decodeStaticShortcut(skin: skin, key: key, appearance: effApp) {
      staticCache[sk] = cg
      return cg
    }
    return staticCache[StaticKey(key: "normal", appearance: effApp)]
      ?? staticCache.values.first
  }

  /// 开始播放指定切片，自动决定走 Tier 1/2 缓存还是 Tier 3 流式滑动窗口解码
  func beginClip(
    _ clip: PetClipDescriptor,
    appearance: CatAppearance? = nil,
    transitionTo: CatAppearance? = nil
  ) {
    let modular = supportsModularRecolor
    let primary = modular ? (appearance ?? currentAppearance) : .defaultChinese
    let secondary = (modular && transitionTo != nil) ? transitionTo : nil

    if activeStream?.clip.id != clip.id || activeStream?.appearance != primary {
      activeStream?.stop()
      activeStream = nil
    }

    if isStreamingClip(clip) {
      activeStream = StreamingClipSession(
        clip: clip,
        appearance: primary,
        supportsModular: modular,
        decodeQueue: decodeQueue
      )
      return
    }

    let key = CacheKey(clipId: clip.id, primary: primary, secondary: secondary)
    if Self.residentClipIDs.contains(clip.id) {
      if residentFrames[key] == nil {
        let frames = Self.decodeAllFrames(of: clip, primary: primary, secondary: secondary, supportsModular: modular)
        if !frames.isEmpty { residentFrames[key] = frames }
      }
    } else {
      if shortLRUFrames[key] == nil {
        let frames = Self.decodeAllFrames(of: clip, primary: primary, secondary: secondary, supportsModular: modular)
        if !frames.isEmpty {
          shortLRUFrames[key] = frames
          touchShortLRU(key)
        }
      } else {
        touchShortLRU(key)
      }
    }
  }

  func finishCurrentStream() {
    activeStream?.stop()
    activeStream = nil
  }

  func frame(
    for clip: PetClipDescriptor,
    index: Int,
    appearance: CatAppearance? = nil,
    transitionTo: CatAppearance? = nil
  ) -> CGImage? {
    let modular = supportsModularRecolor
    let primary = modular ? (appearance ?? currentAppearance) : .defaultChinese
    let secondary = (modular && transitionTo != nil) ? transitionTo : nil

    if isStreamingClip(clip) {
      if activeStream?.clip.id != clip.id || activeStream?.appearance != primary {
        activeStream?.stop()
        activeStream = StreamingClipSession(
          clip: clip,
          appearance: primary,
          supportsModular: modular,
          decodeQueue: decodeQueue
        )
      }
      return activeStream?.frame(at: index) ?? staticImage(for: "normal", appearance: primary)
    }

    let key = CacheKey(clipId: clip.id, primary: primary, secondary: secondary)
    if let frames = residentFrames[key], !frames.isEmpty {
      return frames[index % frames.count]
    }
    if let frames = shortLRUFrames[key], !frames.isEmpty {
      return frames[index % frames.count]
    }
    // 同步兜底加载一次
    beginClip(clip, appearance: primary, transitionTo: secondary)
    if let frames = residentFrames[key] ?? shortLRUFrames[key], !frames.isEmpty {
      return frames[index % frames.count]
    }
    return staticImage(for: "normal", appearance: primary)
  }

  // MARK: - Internal decoding

  private func isStreamingClip(_ clip: PetClipDescriptor) -> Bool {
    clip.id.hasPrefix("idle_") || clip.frameCount > 24
  }

  private func touchShortLRU(_ key: CacheKey) {
    shortLRUOrder.removeAll { $0 == key }
    shortLRUOrder.append(key)
    while shortLRUOrder.count > Self.maxShortLRUSlots {
      let oldest = shortLRUOrder.removeFirst()
      shortLRUFrames.removeValue(forKey: oldest)
    }
  }

  static func applyCropIfNeeded(_ image: CGImage, cropHeight: Int?) -> CGImage {
    guard let targetH = cropHeight, image.height > targetH else { return image }
    return image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: targetH)) ?? image
  }

  static func decodeSingleImage(at url: URL, cropHeight: Int?) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    return applyCropIfNeeded(cg, cropHeight: cropHeight)
  }

  static func decodeStaticShortcut(
    skin: PetSkinDescriptor,
    key: String,
    appearance: CatAppearance
  ) -> CGImage? {
    let base: CGImage?
    if let url = skin.staticShortcuts[key] {
      base = decodeSingleImage(at: url, cropHeight: nil)
    } else if let clip = skin.clips[key] {
      base = decodeFirstFrame(of: clip)
    } else {
      base = nil
    }
    guard let base else { return nil }
    guard skin.supportsModularRecolor && appearance != .defaultChinese else { return base }
    let mask: CGImage?
    if let maskURL = skin.staticMasks[key] {
      mask = decodeSingleImage(at: maskURL, cropHeight: nil)
    } else if let clip = skin.clips[key], case .animatedFile(let mURL, _) = clip.maskSource {
      mask = decodeSingleImage(at: mURL, cropHeight: nil)
    } else {
      mask = nil
    }
    return PetModularRecolorer.recolor(base: base, mask: mask, appearance: appearance)
  }

  static func decodeFirstFrame(of clip: PetClipDescriptor) -> CGImage? {
    switch clip.source {
    case .animatedFile(let url, let cropHeight):
      return decodeSingleImage(at: url, cropHeight: cropHeight)
    case .frameFiles(let urls):
      guard let first = urls.first else { return nil }
      return decodeSingleImage(at: first, cropHeight: nil)
    }
  }

  static func decodeAllFrames(
    of clip: PetClipDescriptor,
    primary: CatAppearance,
    secondary: CatAppearance?,
    supportsModular: Bool
  ) -> [CGImage] {
    let maskSrc: CGImageSource?
    if supportsModular && (primary != .defaultChinese || (secondary != nil && secondary != .defaultChinese)),
       case .animatedFile(let maskURL, _) = clip.maskSource {
      maskSrc = CGImageSourceCreateWithURL(maskURL as CFURL, nil)
    } else {
      maskSrc = nil
    }
    let swapIdx = clip.swapFrameIndex ?? (clip.frameCount / 2)

    switch clip.source {
    case .animatedFile(let url, let cropHeight):
      guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [] }
      let count = CGImageSourceGetCount(src)
      var out: [CGImage] = []
      out.reserveCapacity(count)
      for i in 0..<count {
        if let raw = CGImageSourceCreateImageAtIndex(src, i, nil) {
          let cropped = applyCropIfNeeded(raw, cropHeight: cropHeight)
          let frameApp = (secondary != nil && i >= swapIdx) ? secondary! : primary
          if supportsModular && frameApp != .defaultChinese,
             let mSrc = maskSrc,
             let maskCG = CGImageSourceCreateImageAtIndex(mSrc, i, nil) {
            out.append(PetModularRecolorer.recolor(base: cropped, mask: maskCG, appearance: frameApp))
          } else {
            out.append(cropped)
          }
        }
      }
      return out
    case .frameFiles(let urls):
      return urls.compactMap { decodeSingleImage(at: $0, cropHeight: nil) }
    }
  }
}
