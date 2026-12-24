#!/usr/bin/env swift
//
//  pack_pet_assets.swift
//  将 pet_assets_export/（580×430 散装 PNG，~51 MB）压缩打包为 TriFecta 生产资源 data/pet/：
//    - b3b_pixel（彩线像素，默认皮肤）：290×215 100% 无损 APNG（每切片 1 文件）+ static/ PNG
//    - a1b_smooth（流畅线条）：290×216 原生带 Alpha HEICS（quality 0.90，每切片 1 文件）+ static/ PNG
//    - 自动生成 data/pet/manifest.json（保留全部动作元数据与 GPL-3.0 第三方致谢）
//
//  用法：
//    swift pet-rig/pack_pet_assets.swift <source_export_dir> <output_data_pet_dir>
//

import CoreGraphics
import Foundation
import ImageIO

struct RawManifest: Decodable {
  let schemaVersion: String
  let project: String
  let generatedAt: String
  let sourceRig: String
  let exporter: String
  let canvas: [String: AnyCodable]
  let brandColors: [String: String]
  let idleScheduler: [String: AnyCodable]
  let skins: [String: RawSkin]
  let unimplementedOptionalSlots: [String: AnyCodable]?
  let thirdPartyAttributions: [AnyCodable]?
}

struct RawSkin: Decodable {
  let id: String
  let displayName: String
  let style: String
  let interpolation: String
  let note: String
  let staticShortcuts: [String: String]
  let clips: [String: RawClip]
}

struct RawClip: Decodable {
  let category: String
  let trigger: String
  let loop: Bool
  let fps: Double
  let durationSec: Double
  let frameCount: Int
  let fallback: String
  let staticFrame: String
  let frames: [String]
}

// Lightweight JSON wrapper for pass-through metadata
struct AnyCodable: Codable {
  let value: Any

  init(_ value: Any) { self.value = value }

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      value = NSNull()
    } else if let b = try? container.decode(Bool.self) {
      value = b
    } else if let i = try? container.decode(Int.self) {
      value = i
    } else if let d = try? container.decode(Double.self) {
      value = d
    } else if let s = try? container.decode(String.self) {
      value = s
    } else if let a = try? container.decode([AnyCodable].self) {
      value = a.map(\.value)
    } else if let o = try? container.decode([String: AnyCodable].self) {
      value = o.mapValues(\.value)
    } else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch value {
    case is NSNull:
      try container.encodeNil()
    case let b as Bool:
      try container.encode(b)
    case let i as Int:
      try container.encode(i)
    case let d as Double:
      try container.encode(d)
    case let s as String:
      try container.encode(s)
    case let a as [Any]:
      try container.encode(a.map(AnyCodable.init))
    case let o as [String: Any]:
      try container.encode(o.mapValues(AnyCodable.init))
    default:
      throw EncodingError.invalidValue(value, .init(codingPath: encoder.codingPath, debugDescription: "Unsupported value"))
    }
  }
}

func downscale(_ cgImage: CGImage, targetWidth: Int, targetHeight: Int, padBottomToEvenHeight: Bool, nearest: Bool) -> CGImage {
  let outHeight = padBottomToEvenHeight && (targetHeight % 2 != 0) ? targetHeight + 1 : targetHeight
  let colorSpace = CGColorSpaceCreateDeviceRGB()
  guard let ctx = CGContext(
    data: nil,
    width: targetWidth,
    height: outHeight,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
  ) else {
    fatalError("Failed to create CGContext")
  }
  ctx.clear(CGRect(x: 0, y: 0, width: targetWidth, height: outHeight))
  ctx.interpolationQuality = nearest ? .none : .high
  // CoreGraphics origin is bottom-left; keep top aligned when padding 1px transparent row at bottom
  let yOffset = outHeight - targetHeight
  ctx.draw(cgImage, in: CGRect(x: 0, y: yOffset, width: targetWidth, height: targetHeight))
  guard let result = ctx.makeImage() else {
    fatalError("Failed to make downscaled CGImage")
  }
  return result
}

func loadCGImage(at url: URL) -> CGImage {
  guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
        let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fatalError("Failed to decode image at \(url.path)")
  }
  return img
}

func writePNG(_ image: CGImage, to url: URL) {
  guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
    fatalError("Failed to create PNG destination: \(url.path)")
  }
  CGImageDestinationAddImage(dest, image, nil)
  guard CGImageDestinationFinalize(dest) else {
    fatalError("Failed to finalize PNG: \(url.path)")
  }
}

func writeAPNG(_ images: [CGImage], fps: Double, loop: Bool, to url: URL) {
  guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, images.count, nil) else {
    fatalError("Failed to create APNG destination: \(url.path)")
  }
  let containerProps: [CFString: Any] = [
    kCGImagePropertyPNGDictionary: [
      kCGImagePropertyAPNGLoopCount: loop ? 0 : 1
    ]
  ]
  CGImageDestinationSetProperties(dest, containerProps as CFDictionary)
  let delay = max(0.02, 1.0 / max(1.0, fps))
  let frameProps: [CFString: Any] = [
    kCGImagePropertyPNGDictionary: [
      kCGImagePropertyAPNGDelayTime: delay,
      kCGImagePropertyAPNGUnclampedDelayTime: delay
    ]
  ]
  for img in images {
    CGImageDestinationAddImage(dest, img, frameProps as CFDictionary)
  }
  guard CGImageDestinationFinalize(dest) else {
    fatalError("Failed to finalize APNG: \(url.path)")
  }
}

func writeHEICS(_ images: [CGImage], quality: Double, to url: URL) {
  guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.heics" as CFString, images.count, nil) else {
    fatalError("Failed to create HEICS destination: \(url.path)")
  }
  let frameProps: [CFString: Any] = [
    kCGImageDestinationLossyCompressionQuality: quality
  ]
  for img in images {
    CGImageDestinationAddImage(dest, img, frameProps as CFDictionary)
  }
  guard CGImageDestinationFinalize(dest) else {
    fatalError("Failed to finalize HEICS: \(url.path)")
  }
}

guard CommandLine.arguments.count == 3 else {
  fputs("Usage: swift pack_pet_assets.swift <source_export_dir> <output_data_pet_dir>\n", stderr)
  exit(2)
}

let srcRoot = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let dstRoot = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let fm = FileManager.default

let rawData = try Data(contentsOf: srcRoot.appendingPathComponent("manifest.json"))
let raw = try JSONDecoder().decode(RawManifest.self, from: rawData)

let targetW = 290
let targetH = 215

if fm.fileExists(atPath: dstRoot.path) {
  try fm.removeItem(at: dstRoot)
}
try fm.createDirectory(at: dstRoot, withIntermediateDirectories: true)

var packedSkins: [String: Any] = [:]
var totalFiles = 0
var totalBytes: Int64 = 0

// Keep deterministic skin order: B (default pixel) and A (smooth)
let skinOrder = ["b3b_pixel", "a1b_smooth"]
for skinId in skinOrder {
  guard let skin = raw.skins[skinId] else {
    fatalError("Missing expected skin \(skinId) in source manifest")
  }
  let isPixel = (skin.interpolation == "nearest")
  let useHEICS = !isPixel
  let skinDir = dstRoot.appendingPathComponent("skins/\(skinId)", isDirectory: true)
  let staticDir = skinDir.appendingPathComponent("static", isDirectory: true)
  let clipsDir = skinDir.appendingPathComponent("clips", isDirectory: true)
  try fm.createDirectory(at: staticDir, withIntermediateDirectories: true)
  try fm.createDirectory(at: clipsDir, withIntermediateDirectories: true)

  var skinBytes: Int64 = 0
  var skinFiles = 0

  // 1. Static shortcut PNGs (290x215 lossless PNG for both skins — crisp thumbnails & static mode)
  var outStatics: [String: String] = [:]
  for (key, relPath) in skin.staticShortcuts.sorted(by: { $0.key < $1.key }) {
    let img = loadCGImage(at: srcRoot.appendingPathComponent(relPath))
    let scaled = downscale(img, targetWidth: targetW, targetHeight: targetH, padBottomToEvenHeight: false, nearest: isPixel)
    let outRel = "skins/\(skinId)/static/\(key).png"
    let outURL = dstRoot.appendingPathComponent(outRel)
    writePNG(scaled, to: outURL)
    let sz = (try? fm.attributesOfItem(atPath: outURL.path)[.size] as? Int64) ?? 0
    skinBytes += sz
    skinFiles += 1
    outStatics[key] = outRel
  }

  // 2. Pack each clip into a single APNG (pixel) or HEICS (smooth)
  var outClips: [String: Any] = [:]
  for clipId in skin.clips.keys.sorted() {
    let clip = skin.clips[clipId]!
    var scaledFrames: [CGImage] = []
    scaledFrames.reserveCapacity(clip.frames.count)
    for relFrame in clip.frames {
      let cg = loadCGImage(at: srcRoot.appendingPathComponent(relFrame))
      let scaled = downscale(
        cg,
        targetWidth: targetW,
        targetHeight: targetH,
        padBottomToEvenHeight: useHEICS,
        nearest: isPixel
      )
      scaledFrames.append(scaled)
    }

    let ext = useHEICS ? "heics" : "png"
    let outRel = "skins/\(skinId)/clips/\(clipId).\(ext)"
    let outURL = dstRoot.appendingPathComponent(outRel)
    if useHEICS {
      writeHEICS(scaledFrames, quality: 0.90, to: outURL)
    } else {
      writeAPNG(scaledFrames, fps: clip.fps, loop: clip.loop, to: outURL)
    }

    // Verify frame count round-trip
    guard let verifySrc = CGImageSourceCreateWithURL(outURL as CFURL, nil),
          CGImageSourceGetCount(verifySrc) == scaledFrames.count else {
      fatalError("Verification failed for \(outRel)")
    }

    let sz = (try? fm.attributesOfItem(atPath: outURL.path)[.size] as? Int64) ?? 0
    skinBytes += sz
    skinFiles += 1

    outClips[clipId] = [
      "category": clip.category,
      "trigger": clip.trigger,
      "loop": clip.loop,
      "fps": clip.fps,
      "durationSec": clip.durationSec,
      "frameCount": clip.frameCount,
      "fallback": clip.fallback,
      "animatedFile": outRel,
      "format": useHEICS ? "heics" : "apng",
      "sourcePixelHeight": useHEICS ? (targetH + (targetH % 2)) : targetH
    ] as [String: Any]
  }

  let groupBadge = (skinId == "b3b_pixel") ? "B 组" : "A 组"
  packedSkins[skinId] = [
    "id": skin.id,
    "groupBadge": groupBadge,
    "displayName": skin.displayName,
    "style": skin.style,
    "interpolation": skin.interpolation,
    "note": skin.note,
    "staticShortcuts": outStatics,
    "clips": outClips
  ] as [String: Any]

  totalFiles += skinFiles
  totalBytes += skinBytes
  let mb = String(format: "%.2f", Double(skinBytes) / (1024 * 1024))
  print("Packed \(skinId) (\(useHEICS ? "HEICS 0.90" : "Lossless APNG")): \(skinFiles) files, \(mb) MB")
}

// Build final packed manifest.json
var packedCanvas = raw.canvas.mapValues(\.value)
packedCanvas["exportScale"] = 1
packedCanvas["pixelWidth"] = targetW
packedCanvas["pixelHeight"] = targetH

let outManifest: [String: Any] = [
  "schemaVersion": "1.1.0",
  "project": raw.project,
  "generatedAt": ISO8601DateFormatter().string(from: Date()),
  "sourceRig": "pet-rig/trifecta_pet_final_preview.html",
  "exporter": "pet-rig/export_pet_assets.mjs -> pet-rig/pack_pet_assets.swift",
  "defaultSkinId": "b3b_pixel",
  "skinOrder": skinOrder,
  "canvas": packedCanvas,
  "brandColors": raw.brandColors,
  "idleScheduler": raw.idleScheduler.mapValues(\.value),
  "skins": packedSkins,
  "unimplementedOptionalSlots": raw.unimplementedOptionalSlots?.mapValues(\.value) ?? [:],
  "thirdPartyAttributions": raw.thirdPartyAttributions?.map(\.value) ?? []
]

let manifestData = try JSONSerialization.data(withJSONObject: outManifest, options: [.prettyPrinted, .sortedKeys])
let manifestURL = dstRoot.appendingPathComponent("manifest.json")
try manifestData.write(to: manifestURL)
totalFiles += 1
totalBytes += Int64(manifestData.count)

let totalMB = String(format: "%.2f", Double(totalBytes) / (1024 * 1024))
print("DONE: \(dstRoot.path) -> \(totalFiles) files, \(totalMB) MB total")
