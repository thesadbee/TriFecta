//
//  桌宠模块化换肤核心（v1.2.0 · 仅作用于 B 组像素风模板）：
//  通过「单套动画骨架 + 语义分色遮罩（ID 1..10）+ 轻量化配色预设」，
//  无需为每种毛色复制 30 组动画，即可自由混搭「毛色皮肤 × 瞳孔颜色」并分别绑定中/英文状态。
//  着色仅在切片首次解码入缓存时执行一次（< 0.5 ms/帧），播放阶段零额外 CPU/GPU 功耗。
//
import CoreGraphics
import Foundation
import ImageIO

public struct RGBColor: Equatable, Hashable, Codable, Sendable {
  public let r: UInt8
  public let g: UInt8
  public let b: UInt8

  public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
    self.r = r
    self.g = g
    self.b = b
  }

  public init(hex: UInt32) {
    self.r = UInt8((hex >> 16) & 0xFF)
    self.g = UInt8((hex >> 8) & 0xFF)
    self.b = UInt8(hex & 0xFF)
  }

  public var hexUInt32: UInt32 {
    (UInt32(r) << 16) | (UInt32(g) << 8) | UInt32(b)
  }
}

/// 模块化猫猫毛色部件预设
public struct CatCoatPreset: Identifiable, Equatable, Hashable, Sendable {
  public let id: String
  public let name: String
  public let subtitle: String
  /// Mask ID 1: 猫身轮廓线
  public let outline: RGBColor
  /// Mask ID 2: 主毛色
  public let furPrimary: RGBColor
  /// Mask ID 3: 虎斑 / 条纹 / 暗纹
  public let furStripe: RGBColor
  /// Mask ID 4: 肚皮 / 下巴 / 白手套
  public let furBelly: RGBColor
  /// Mask ID 5: 鼻尖
  public let nose: RGBColor
  /// Mask ID 6: 左耳 / 尾尖 / 重点色区域
  public let point: RGBColor
  /// Mask ID 7: 右耳 / 额顶斑块 / 第二色块
  public let patch: RGBColor
  /// Mask ID 10: 爪垫肉垫色
  public let pawPad: RGBColor

  /// UI 色卡预览主色（主毛 / 斑纹 / 重点色）
  public var swatchColors: [RGBColor] {
    [furPrimary, point, furBelly]
  }
}

/// 模块化猫猫瞳孔（虹膜）部件预设（左右眼独立支持异瞳）
public struct CatEyePreset: Identifiable, Equatable, Hashable, Sendable {
  public let id: String
  public let name: String
  public let subtitle: String
  /// Mask ID 8: 左眼虹膜色
  public let leftIris: RGBColor
  /// Mask ID 9: 右眼虹膜色
  public let rightIris: RGBColor
}

/// 单个语言状态对应的猫猫外貌组合（毛色 + 瞳孔）
public struct CatAppearance: Equatable, Hashable, Codable, Sendable {
  public var coatId: String
  public var eyeId: String

  public init(coatId: String, eyeId: String) {
    self.coatId = coatId
    self.eyeId = eyeId
  }

  /// 默认中文猫：经典橘猫 + 黄绿瞳（与 v1.1.9 原版逐像素一致）
  public static let defaultChinese = CatAppearance(coatId: "orange_tabby", eyeId: "yellow_green")
  /// 默认英文猫：英短蓝猫（灰毛）+ 黄绿瞳
  public static let defaultEnglish = CatAppearance(coatId: "british_blue", eyeId: "yellow_green")
}

/// 内置模块化毛色库与瞳孔库
public enum PetModularCatalog {
  public static let coats: [CatCoatPreset] = [
    CatCoatPreset(
      id: "orange_tabby",
      name: "经典橘猫",
      subtitle: "暖橘虎斑 · 奶油爪",
      outline: RGBColor(hex: 0x5A3219),
      furPrimary: RGBColor(hex: 0xEE9040),
      furStripe: RGBColor(hex: 0xB85A1E),
      furBelly: RGBColor(hex: 0xFFF3E4),
      nose: RGBColor(hex: 0xB85A1E),
      point: RGBColor(hex: 0xEE9040),
      patch: RGBColor(hex: 0xEE9040),
      pawPad: RGBColor(hex: 0xF4A096)
    ),
    CatCoatPreset(
      id: "british_blue",
      name: "英短蓝猫",
      subtitle: "丝绒蓝灰毛 · 银灰下巴",
      outline: RGBColor(hex: 0x343F4D),
      furPrimary: RGBColor(hex: 0x8694A6),
      furStripe: RGBColor(hex: 0x6D7B8E),
      furBelly: RGBColor(hex: 0xC2CBD6),
      nose: RGBColor(hex: 0x465261),
      point: RGBColor(hex: 0x7A889B),
      patch: RGBColor(hex: 0x8694A6),
      pawPad: RGBColor(hex: 0xC998A4)
    ),
    CatCoatPreset(
      id: "tuxedo",
      name: "奶牛猫",
      subtitle: "黑背白肚 · 燕尾服白手套",
      outline: RGBColor(hex: 0x1A1D24),
      furPrimary: RGBColor(hex: 0x323742),
      furStripe: RGBColor(hex: 0x22262F),
      furBelly: RGBColor(hex: 0xF8FAFC),
      nose: RGBColor(hex: 0xEB95A0),
      point: RGBColor(hex: 0x232730),
      patch: RGBColor(hex: 0xF8FAFC),
      pawPad: RGBColor(hex: 0xF5A3AE)
    ),
    CatCoatPreset(
      id: "calico",
      name: "三花猫",
      subtitle: "白底暖橘 + 炭黑双拼花色",
      outline: RGBColor(hex: 0x453229),
      furPrimary: RGBColor(hex: 0xFFF8F0),
      furStripe: RGBColor(hex: 0xEE8D3C),
      furBelly: RGBColor(hex: 0xFFFFFF),
      nose: RGBColor(hex: 0xF097A0),
      point: RGBColor(hex: 0xEE8D3C),
      patch: RGBColor(hex: 0x35323B),
      pawPad: RGBColor(hex: 0xF7A3AC)
    ),
    CatCoatPreset(
      id: "siamese",
      name: "暹罗猫",
      subtitle: "奶霜米白 · 巧克力重点色",
      outline: RGBColor(hex: 0x4A3327),
      furPrimary: RGBColor(hex: 0xF2E5CF),
      furStripe: RGBColor(hex: 0x6F4C3A),
      furBelly: RGBColor(hex: 0xFAF2E4),
      nose: RGBColor(hex: 0x523628),
      point: RGBColor(hex: 0x5A3A2B),
      patch: RGBColor(hex: 0x694534),
      pawPad: RGBColor(hex: 0x8C6658)
    ),
    CatCoatPreset(
      id: "dragon_li",
      name: "中华狸花",
      subtitle: "棕灰底色 · 凌厉深褐虎斑",
      outline: RGBColor(hex: 0x383026),
      furPrimary: RGBColor(hex: 0xA9967F),
      furStripe: RGBColor(hex: 0x4C3D2E),
      furBelly: RGBColor(hex: 0xEFE6D8),
      nose: RGBColor(hex: 0x8A5944),
      point: RGBColor(hex: 0x897762),
      patch: RGBColor(hex: 0x99856E),
      pawPad: RGBColor(hex: 0xA87C74)
    ),
    CatCoatPreset(
      id: "silver_shaded",
      name: "银渐层",
      subtitle: "亮银白毛 · 轻雾灰背影",
      outline: RGBColor(hex: 0x4F5A68),
      furPrimary: RGBColor(hex: 0xDDE4ED),
      furStripe: RGBColor(hex: 0x99A6B8),
      furBelly: RGBColor(hex: 0xF9FBFD),
      nose: RGBColor(hex: 0xE297A4),
      point: RGBColor(hex: 0xB4C0CF),
      patch: RGBColor(hex: 0xC6D0DC),
      pawPad: RGBColor(hex: 0xEFA4B0)
    ),
    CatCoatPreset(
      id: "void_black",
      name: "玄猫（纯黑）",
      subtitle: "深曜炭黑 · 酷感夜行猫",
      outline: RGBColor(hex: 0x101318),
      furPrimary: RGBColor(hex: 0x2B303B),
      furStripe: RGBColor(hex: 0x1D2029),
      furBelly: RGBColor(hex: 0x434A59),
      nose: RGBColor(hex: 0x161920),
      point: RGBColor(hex: 0x222630),
      patch: RGBColor(hex: 0x2B303B),
      pawPad: RGBColor(hex: 0x5A5666)
    ),
    CatCoatPreset(
      id: "snow_white",
      name: "雪球白猫",
      subtitle: "纯净乳白 · 柔粉鼻尖",
      outline: RGBColor(hex: 0x768292),
      furPrimary: RGBColor(hex: 0xF9FBFD),
      furStripe: RGBColor(hex: 0xDFE7F0),
      furBelly: RGBColor(hex: 0xFFFFFF),
      nose: RGBColor(hex: 0xF2A0AE),
      point: RGBColor(hex: 0xEFF4FA),
      patch: RGBColor(hex: 0xF9FBFD),
      pawPad: RGBColor(hex: 0xF9B4C0)
    ),
  ]

  public static let eyes: [CatEyePreset] = [
    CatEyePreset(
      id: "yellow_green",
      name: "黄绿瞳",
      subtitle: "经典猫眼 · 蓝猫绝配",
      leftIris: RGBColor(hex: 0xC8E287),
      rightIris: RGBColor(hex: 0xC8E287)
    ),
    CatEyePreset(
      id: "amber_gold",
      name: "琥珀金",
      subtitle: "暖金蜂蜜光感",
      leftIris: RGBColor(hex: 0xF6C142),
      rightIris: RGBColor(hex: 0xF6C142)
    ),
    CatEyePreset(
      id: "ice_blue",
      name: "冰蓝瞳",
      subtitle: "清透海蓝宝石",
      leftIris: RGBColor(hex: 0x72D2FA),
      rightIris: RGBColor(hex: 0x72D2FA)
    ),
    CatEyePreset(
      id: "emerald",
      name: "翡翠绿",
      subtitle: "明澈祖母绿",
      leftIris: RGBColor(hex: 0x52DE8E),
      rightIris: RGBColor(hex: 0x52DE8E)
    ),
    CatEyePreset(
      id: "sakura_violet",
      name: "紫罗兰",
      subtitle: "梦幻淡樱紫",
      leftIris: RGBColor(hex: 0xD39CF7),
      rightIris: RGBColor(hex: 0xD39CF7)
    ),
    CatEyePreset(
      id: "heterochromia",
      name: "鸳鸯异瞳",
      subtitle: "左冰蓝 · 右琥珀金",
      leftIris: RGBColor(hex: 0x72D2FA),
      rightIris: RGBColor(hex: 0xF6C142)
    ),
  ]

  public static func coat(for id: String) -> CatCoatPreset {
    coats.first(where: { $0.id == id }) ?? coats[0]
  }

  public static func eye(for id: String) -> CatEyePreset {
    eyes.first(where: { $0.id == id }) ?? eyes[0]
  }
}

/// 语义分色遮罩着色引擎：单次线性扫描 RGBA 像素，将 Mask ID 1..10 替换为目标毛色与瞳孔色，
/// 保持吐司炉、红黄绿吐司、闪电、联动彩蛋与背景 100% 原样不动。
public enum PetModularRecolorer {
  /// 将 `base` 按 `mask`（R = id * 24, A >= 128）重新着色为 `appearance`。
  /// 若 `appearance` 与原版经典橘猫+黄绿瞳一致，直接零开销返回 `base`。
  public static func recolor(
    base: CGImage,
    mask: CGImage?,
    appearance: CatAppearance
  ) -> CGImage {
    if appearance == .defaultChinese {
      return base
    }
    guard let mask, mask.width == base.width, mask.height == base.height else {
      return base
    }

    let width = base.width
    let height = base.height
    let byteCount = width * height * 4
    let bytesPerRow = width * 4
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    var baseBytes = [UInt8](repeating: 0, count: byteCount)
    var maskBytes = [UInt8](repeating: 0, count: byteCount)

    let drewBase = baseBytes.withUnsafeMutableBytes { rawBuf -> Bool in
      guard let ptr = rawBuf.baseAddress,
            let ctx = CGContext(
              data: ptr,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: colorSpace,
              bitmapInfo: bitmapInfo
            ) else { return false }
      ctx.interpolationQuality = .none
      ctx.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drewBase else { return base }

    let drewMask = maskBytes.withUnsafeMutableBytes { rawBuf -> Bool in
      guard let ptr = rawBuf.baseAddress,
            let ctx = CGContext(
              data: ptr,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: colorSpace,
              bitmapInfo: bitmapInfo
            ) else { return false }
      ctx.interpolationQuality = .none
      ctx.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drewMask else { return base }

    let coat = PetModularCatalog.coat(for: appearance.coatId)
    let eye = PetModularCatalog.eye(for: appearance.eyeId)
    // Index 1..10 lookup table (index 0 unused)
    let lut: [RGBColor] = [
      RGBColor(0, 0, 0),
      coat.outline,     // 1
      coat.furPrimary,  // 2
      coat.furStripe,   // 3
      coat.furBelly,    // 4
      coat.nose,        // 5
      coat.point,       // 6
      coat.patch,       // 7
      eye.leftIris,     // 8
      eye.rightIris,    // 9
      coat.pawPad,      // 10
    ]

    var i = 0
    while i < byteCount {
      let baseA = baseBytes[i + 3]
      let maskA = maskBytes[i + 3]
      if baseA > 0 && maskA >= 128 {
        let maskR = Int(maskBytes[i])
        let id = (maskR + 12) / 24
        if id >= 1 && id <= 10 {
          let target = lut[id]
          if baseA == 255 {
            baseBytes[i] = target.r
            baseBytes[i + 1] = target.g
            baseBytes[i + 2] = target.b
          } else {
            let a = Int(baseA)
            baseBytes[i] = UInt8((Int(target.r) * a + 127) / 255)
            baseBytes[i + 1] = UInt8((Int(target.g) * a + 127) / 255)
            baseBytes[i + 2] = UInt8((Int(target.b) * a + 127) / 255)
          }
        }
      }
      i += 4
    }

    let outData = Data(baseBytes) as CFData
    guard let provider = CGDataProvider(data: outData),
          let result = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
          ) else {
      return base
    }
    return result
  }

  /// 生成指定皮肤与外貌组合的静态预览图（供设置页与首次引导卡片实时渲染）
  public static func renderPreview(
    skin: PetSkinDescriptor,
    appearance: CatAppearance,
    key: String = "normal"
  ) -> CGImage? {
    guard let baseURL = skin.staticShortcuts[key] ?? skin.previewImageURL,
          let baseSrc = CGImageSourceCreateWithURL(baseURL as CFURL, nil),
          let baseImg = CGImageSourceCreateImageAtIndex(baseSrc, 0, nil) else {
      return nil
    }
    guard skin.supportsModularRecolor else {
      return baseImg
    }
    let maskImg: CGImage?
    if let maskURL = skin.staticMasks[key] ?? skin.staticMasks["normal"],
       let maskSrc = CGImageSourceCreateWithURL(maskURL as CFURL, nil) {
      maskImg = CGImageSourceCreateImageAtIndex(maskSrc, 0, nil)
    } else {
      maskImg = nil
    }
    return recolor(base: baseImg, mask: maskImg, appearance: appearance)
  }
}
