//
//  桌宠三级低内存图像加载引擎：
//    - Tier 1 核心常驻缓存：static/ 快捷图 + normal* / leftDown / rightDown / drag
//    - Tier 2 小型 LRU 缓存（最多 3 组）：leftHold 与 5 组输入法短切片（pop_* / slider_*）
//    - Tier 3 流式滑动窗口解码器：16 组长待机动画（idle_*）严禁预载，播放时仅缓冲 3 帧
//      （当前帧 + 未来 2 帧 ≈ 0.75 MB），播完/打断/锁屏立即释放 CGImageSource。
//
import CoreGraphics
import Foundation
import ImageIO
import TriFectaSettingsCore

final class StreamingClipSession {
  let clip: PetClipDescriptor
  private let decodeQueue: DispatchQueue
  private let lock = NSLock()
  private var imageSource: CGImageSource?
  private var buffer: [Int: CGImage] = [:]
  private var cancelled = false

  init(clip: PetClipDescriptor, decodeQueue: DispatchQueue) {
    self.clip = clip
    self.decodeQueue = decodeQueue
    if case .animatedFile(let url, _) = clip.source {
      self.imageSource = CGImageSourceCreateWithURL(url as CFURL, nil)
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
    switch clip.source {
    case .animatedFile(_, let cropHeight):
      lock.lock()
      let src = imageSource
      lock.unlock()
      guard let src, let raw = CGImageSourceCreateImageAtIndex(src, index, nil) else { return nil }
      return SpriteAssets.applyCropIfNeeded(raw, cropHeight: cropHeight)
    case .frameFiles(let urls):
      guard index < urls.count else { return nil }
      return SpriteAssets.decodeSingleImage(at: urls[index], cropHeight: nil)
    }
  }
}

final class SpriteAssets {
  private static let residentClipIDs: Set<String> = [
    "normal", "normal_yellow", "normal_green", "leftDown", "rightDown", "drag",
  ]
  private static let maxShortLRUSlots = 3

  private let decodeQueue = DispatchQueue(label: "com.trifecta.pet.decode", qos: .utility)

  private(set) var activeSkin: PetSkinDescriptor?
  private var staticCache: [String: CGImage] = [:]
  private var residentFrames: [String: [CGImage]] = [:]
  private var shortLRUFrames: [String: [CGImage]] = [:]
  private var shortLRUOrder: [String] = []
  private var activeStream: StreamingClipSession?

  var interpolation: PetInterpolation {
    activeSkin?.interpolation ?? .nearest
  }

  var idlePool: [String] {
    activeSkin?.idlePool ?? []
  }

  /// 切换皮肤：立即清空旧皮肤所有缓存与流式解码会话，并异步预热 Tier 1 核心帧。
  func loadSkin(id: String, builtInDir: URL, customSkinsDir: URL, customOrder: [String]) {
    clearAllCaches()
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

    // 同步先解 static/normal（或 normal 第 0 帧）保证首帧零延迟
    if let staticNormalURL = skin.staticShortcuts["normal"],
       let cg = Self.decodeSingleImage(at: staticNormalURL, cropHeight: nil) {
      staticCache["normal"] = cg
    } else if let normalClip = skin.clips["normal"],
              let cg = Self.decodeFirstFrame(of: normalClip) {
      staticCache["normal"] = cg
    }

    // 异步预热剩余 static 快捷图与 Tier 1 核心短切片（绝不预载 16 组 idle_*）
    let skinCopy = skin
    decodeQueue.async { [weak self] in
      var loadedStatics: [String: CGImage] = [:]
      for (key, url) in skinCopy.staticShortcuts {
        if let cg = Self.decodeSingleImage(at: url, cropHeight: nil) {
          loadedStatics[key] = cg
        }
      }
      var loadedCore: [String: [CGImage]] = [:]
      for clipId in Self.residentClipIDs {
        if let clip = skinCopy.clips[clipId] {
          let frames = Self.decodeAllFrames(of: clip)
          if !frames.isEmpty { loadedCore[clipId] = frames }
        }
      }
      DispatchQueue.main.async {
        guard let self, self.activeSkin?.id == skinCopy.id else { return }
        self.staticCache.merge(loadedStatics) { _, new in new }
        self.residentFrames = loadedCore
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

  /// 仅当皮肤确实提供了该可选槽位（边缘方向 / 时段）时返回
  func hasOptionalClip(_ clipId: String) -> Bool {
    activeSkin?.clips[clipId] != nil
  }

  /// 获取静态快捷图（用于省电静态模式或首帧兜底）
  func staticImage(for key: String) -> CGImage? {
    if let cached = staticCache[key] { return cached }
    if let url = activeSkin?.staticShortcuts[key],
       let cg = Self.decodeSingleImage(at: url, cropHeight: nil) {
      staticCache[key] = cg
      return cg
    }
    if let clip = activeSkin?.clips[key],
       let cg = Self.decodeFirstFrame(of: clip) {
      return cg
    }
    return staticCache["normal"]
  }

  /// 开始播放指定切片，自动决定走 Tier 1/2 缓存还是 Tier 3 流式滑动窗口解码
  func beginClip(_ clip: PetClipDescriptor) {
    if activeStream?.clip.id != clip.id {
      activeStream?.stop()
      activeStream = nil
    }
    if isStreamingClip(clip) {
      activeStream = StreamingClipSession(clip: clip, decodeQueue: decodeQueue)
    } else if Self.residentClipIDs.contains(clip.id) {
      if residentFrames[clip.id] == nil {
        let frames = Self.decodeAllFrames(of: clip)
        if !frames.isEmpty { residentFrames[clip.id] = frames }
      }
    } else {
      // Tier 2: 短切片（leftHold / pop_* / slider_*）走小型 LRU
      if shortLRUFrames[clip.id] == nil {
        let frames = Self.decodeAllFrames(of: clip)
        if !frames.isEmpty {
          shortLRUFrames[clip.id] = frames
          touchShortLRU(clip.id)
        }
      } else {
        touchShortLRU(clip.id)
      }
    }
  }

  func finishCurrentStream() {
    activeStream?.stop()
    activeStream = nil
  }

  func frame(for clip: PetClipDescriptor, index: Int) -> CGImage? {
    if isStreamingClip(clip) {
      if activeStream?.clip.id != clip.id {
        activeStream?.stop()
        activeStream = StreamingClipSession(clip: clip, decodeQueue: decodeQueue)
      }
      return activeStream?.frame(at: index) ?? staticCache["normal"]
    }
    if let frames = residentFrames[clip.id], !frames.isEmpty {
      return frames[index % frames.count]
    }
    if let frames = shortLRUFrames[clip.id], !frames.isEmpty {
      return frames[index % frames.count]
    }
    // 同步兜底加载一次
    beginClip(clip)
    if let frames = residentFrames[clip.id] ?? shortLRUFrames[clip.id], !frames.isEmpty {
      return frames[index % frames.count]
    }
    return staticCache["normal"]
  }

  // MARK: - Internal decoding

  private func isStreamingClip(_ clip: PetClipDescriptor) -> Bool {
    clip.id.hasPrefix("idle_") || clip.frameCount > 24
  }

  private func touchShortLRU(_ id: String) {
    shortLRUOrder.removeAll { $0 == id }
    shortLRUOrder.append(id)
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

  static func decodeFirstFrame(of clip: PetClipDescriptor) -> CGImage? {
    switch clip.source {
    case .animatedFile(let url, let cropHeight):
      return decodeSingleImage(at: url, cropHeight: cropHeight)
    case .frameFiles(let urls):
      guard let first = urls.first else { return nil }
      return decodeSingleImage(at: first, cropHeight: nil)
    }
  }

  static func decodeAllFrames(of clip: PetClipDescriptor) -> [CGImage] {
    switch clip.source {
    case .animatedFile(let url, let cropHeight):
      guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [] }
      let count = CGImageSourceGetCount(src)
      var out: [CGImage] = []
      out.reserveCapacity(count)
      for i in 0..<count {
        if let raw = CGImageSourceCreateImageAtIndex(src, i, nil) {
          out.append(applyCropIfNeeded(raw, cropHeight: cropHeight))
        }
      }
      return out
    case .frameFiles(let urls):
      return urls.compactMap { decodeSingleImage(at: $0, cropHeight: nil) }
    }
  }
}
