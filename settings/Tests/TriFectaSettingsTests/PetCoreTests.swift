import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import TriFectaSettingsCore

final class PetCoreTests: XCTestCase {
  // MARK: - Config & Defaults

  func testDefaultPetConfigIsEnabledWithPixelSkinB() {
    let cfg = PetConfig.defaults
    XCTAssertTrue(cfg.enabled)
    XCTAssertEqual(cfg.skinId, "b3b_pixel")
    XCTAssertEqual(cfg.scale, 1.0, accuracy: 0.001)
    XCTAssertEqual(cfg.cursorOffset, 18.0, accuracy: 0.001)
    XCTAssertTrue(cfg.imeLinkEnabled)
    XCTAssertTrue(cfg.idleEnabled)
    XCTAssertEqual(cfg.idleThresholdSec, 5.0, accuracy: 0.001)
    XCTAssertFalse(cfg.staticMode)
  }

  func testPetConfigSaveLoadAndScaleClamping() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PetCfgTest-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent(PetConfigStore.fileName)

    let cfg = PetConfig(
      enabled: false,
      skinId: "my_cat",
      scale: 9.9,
      cursorOffset: 120.0,
      imeLinkEnabled: false,
      idleEnabled: true,
      idleThresholdSec: 15,
      staticMode: true,
      customSkinOrder: ["my_cat", "my_dog"],
      zhAppearance: CatAppearance(coatId: "calico", eyeId: "amber_gold"),
      enAppearance: CatAppearance(coatId: "void_black", eyeId: "heterochromia")
    )
    try PetConfigStore.save(cfg, to: file)
    let loaded = PetConfigStore.load(from: file)
    XCTAssertFalse(loaded.enabled)
    XCTAssertEqual(loaded.skinId, "my_cat")
    XCTAssertEqual(loaded.scale, PetConfig.maxScale, accuracy: 0.001)
    XCTAssertEqual(loaded.cursorOffset, PetConfig.maxCursorOffset, accuracy: 0.001)
    XCTAssertFalse(loaded.imeLinkEnabled)
    XCTAssertEqual(loaded.idleThresholdSec, 15, accuracy: 0.001)
    XCTAssertTrue(loaded.staticMode)
    XCTAssertEqual(loaded.customSkinOrder, ["my_cat", "my_dog"])
    XCTAssertEqual(loaded.zhAppearance, CatAppearance(coatId: "calico", eyeId: "amber_gold"))
    XCTAssertEqual(loaded.enAppearance, CatAppearance(coatId: "void_black", eyeId: "heterochromia"))

    // v1.2.0: 隐藏的旧 A 组配置在加载时应自动平滑回退到 B 组像素风
    let migrated = PetConfig(skinId: PetConfig.smoothSkinId)
    XCTAssertEqual(migrated.skinId, PetConfig.defaultSkinId)
  }

  // MARK: - Geometry & Edge Avoidance

  func testDefaultPlacementIsBottomRightOfCursor() {
    let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let size = PetGeometry.windowSize(scale: 1.0) // 145 x 107.5
    let cursor = CGPoint(x: 500, y: 600)
    let res = PetGeometry.placement(cursor: cursor, windowSize: size, screenFrames: [screen])

    XCTAssertFalse(res.flippedX)
    XCTAssertFalse(res.flippedY)
    XCTAssertEqual(res.origin.x, (500 + 18).rounded())
    XCTAssertEqual(res.origin.y, (600 - 18 - 107.5).rounded())
    XCTAssertEqual(res.edgeDirection, .none)
  }

  func testRightEdgeAvoidanceFlipsLeftAndStaysInsideScreen() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = PetGeometry.windowSize(scale: 1.0)
    // Cursor very close to right edge: 1410 + 18 + 145 = 1573 > 1440
    let res = PetGeometry.placement(cursor: CGPoint(x: 1410, y: 500), windowSize: size, screenFrames: [screen])
    XCTAssertTrue(res.flippedX)
    XCTAssertFalse(res.flippedY)
    XCTAssertLessThanOrEqual(res.origin.x + size.width, screen.maxX)
    XCTAssertGreaterThanOrEqual(res.origin.x, screen.minX)
    // Should be to the left of cursor so it doesn't cover cursor hotspot
    XCTAssertLessThan(res.origin.x + size.width, 1410)
  }

  func testBottomEdgeAvoidanceFlipsAboveAndStaysInsideScreen() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = PetGeometry.windowSize(scale: 1.0)
    // AppKit Y=20 is near bottom edge: 20 - 18 - 107.5 < 0
    let res = PetGeometry.placement(cursor: CGPoint(x: 500, y: 20), windowSize: size, screenFrames: [screen])
    XCTAssertFalse(res.flippedX)
    XCTAssertTrue(res.flippedY)
    XCTAssertGreaterThanOrEqual(res.origin.y, screen.minY)
    XCTAssertLessThanOrEqual(res.origin.y + size.height, screen.maxY)
    // Should be above cursor (origin.y > cursor.y)
    XCTAssertGreaterThan(res.origin.y, 20)
  }

  func testBottomRightCornerFlipsBothAxesAndNeverClips() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = PetGeometry.windowSize(scale: 2.0) // 290 x 215
    let res = PetGeometry.placement(cursor: CGPoint(x: 1435, y: 5), windowSize: size, screenFrames: [screen])
    XCTAssertTrue(res.flippedX)
    XCTAssertTrue(res.flippedY)
    XCTAssertEqual(res.edgeDirection, .rightBottom)
    XCTAssertGreaterThanOrEqual(res.origin.x, screen.minX)
    XCTAssertLessThanOrEqual(res.origin.x + size.width, screen.maxX)
    XCTAssertGreaterThanOrEqual(res.origin.y, screen.minY)
    XCTAssertLessThanOrEqual(res.origin.y + size.height, screen.maxY)
  }

  func testHysteresisPreventsBoundaryJitter() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = PetGeometry.windowSize(scale: 1.0) // width 145
    // Right edge threshold: 1440 - 4 - 18 - 145 = 1273
    // Already flipped; at x=1265 it's within 24pt hysteresis, so stay flipped
    let resStay = PetGeometry.placement(
      cursor: CGPoint(x: 1265, y: 500),
      windowSize: size,
      screenFrames: [screen],
      previousFlippedX: true
    )
    XCTAssertTrue(resStay.flippedX)

    // Move back well past hysteresis (x=1240): flips back to bottom-right
    let resBack = PetGeometry.placement(
      cursor: CGPoint(x: 1240, y: 500),
      windowSize: size,
      screenFrames: [screen],
      previousFlippedX: true
    )
    XCTAssertFalse(resBack.flippedX)
  }

  func testMultiMonitorNegativeCoordinates() {
    let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let leftSecondary = CGRect(x: -1920, y: -100, width: 1920, height: 1080)
    let size = PetGeometry.windowSize(scale: 1.0)

    // Near right edge of secondary display (x = -10, y = -80)
    let res = PetGeometry.placement(
      cursor: CGPoint(x: -10, y: -80),
      windowSize: size,
      screenFrames: [main, leftSecondary]
    )
    XCTAssertTrue(res.flippedX)
    XCTAssertTrue(res.flippedY)
    XCTAssertGreaterThanOrEqual(res.origin.x, leftSecondary.minX)
    XCTAssertLessThanOrEqual(res.origin.x + size.width, leftSecondary.maxX)
    XCTAssertGreaterThanOrEqual(res.origin.y, leftSecondary.minY)
    XCTAssertLessThanOrEqual(res.origin.y + size.height, leftSecondary.maxY)
  }

  func testTimeOfDayHourBoundaries() {
    XCTAssertNil(PetGeometry.timeOfDaySlot(hour: 0))
    XCTAssertNil(PetGeometry.timeOfDaySlot(hour: 5))
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 6), "time0601")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 8), "time0601")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 9), "time0901")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 11), "time0901")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 12), "time1201")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 13), "time1201")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 14), "time1401")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 18), "time1401")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 19), "time1901")
    XCTAssertEqual(PetGeometry.timeOfDaySlot(hour: 23), "time1901")
  }

  // MARK: - Skin Catalog & Custom ZIP Import

  func testBuiltInSkinsCatalogLoadsGroupBAndGroupA() {
    // Locate repo's data/pet from test file path
    let repoRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent() // TriFectaSettingsTests
      .deletingLastPathComponent() // Tests
      .deletingLastPathComponent() // settings
      .deletingLastPathComponent() // repo root
    let builtInDir = repoRoot.appendingPathComponent("data/pet", isDirectory: true)
    let skins = PetSkinCatalog.loadBuiltInSkins(at: builtInDir)
    // v1.2.0: 仅暴露 B 组像素风（a1b_smooth 保留在磁盘但标记 hidden 供后续彩蛋使用）
    XCTAssertEqual(skins.count, 1)
    XCTAssertEqual(skins[0].id, "b3b_pixel")
    XCTAssertEqual(skins[0].groupLabel, "B 组")
    XCTAssertEqual(skins[0].interpolation, .nearest)
    XCTAssertTrue(skins[0].supportsModularRecolor)
    XCTAssertNotNil(skins[0].staticMasks["normal"])
    XCTAssertEqual(skins[0].clips.count, 30)
    XCTAssertEqual(skins[0].idlePool.count, 16)
    XCTAssertEqual(skins[0].clips["pop_red"]?.fps, 24)
    XCTAssertEqual(skins[0].clips["pop_red"]?.frameCount, 10)
    XCTAssertEqual(skins[0].clips["slider_next"]?.fps, 24)
    XCTAssertEqual(skins[0].clips["slider_next"]?.frameCount, 8)
    XCTAssertEqual(skins[0].clips["switch_transform"]?.fps, 24)
    XCTAssertEqual(skins[0].clips["switch_transform"]?.frameCount, 10)
    XCTAssertEqual(skins[0].clips["switch_transform"]?.swapFrameIndex, 4)
    XCTAssertNotNil(skins[0].clips["switch_transform"]?.maskSource)
    XCTAssertEqual(skins[0].clips["switch_pulse"]?.fps, 24)
    XCTAssertEqual(skins[0].clips["switch_pulse"]?.frameCount, 8)
    // 确认 a1b_smooth 仍完整保留在磁盘未删除
    XCTAssertTrue(FileManager.default.fileExists(atPath: builtInDir.appendingPathComponent("skins/a1b_smooth/clips/normal.heics").path))
  }

  func testCustomGroupLabelsStartAtGroupC() {
    XCTAssertEqual(PetSkinCatalog.customGroupLabel(at: 0), "C 组")
    XCTAssertEqual(PetSkinCatalog.customGroupLabel(at: 1), "D 组")
    XCTAssertEqual(PetSkinCatalog.customGroupLabel(at: 2), "E 组")
  }

  func testImportCustomZipAssignsGroupCAndGroupDAndAllowsDeletion() throws {
    let fm = FileManager.default
    let work = fm.temporaryDirectory.appendingPathComponent("PetZipTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: work) }
    try fm.createDirectory(at: work, withIntermediateDirectories: true)

    let customSkinsDir = work.appendingPathComponent("pet_skins", isDirectory: true)
    var config = PetConfig.defaults

    // Create ZIP 1 with single top-level wrapper folder + manifest + PNG sequence
    let src1 = work.appendingPathComponent("src1/my_shiba", isDirectory: true)
    try fm.createDirectory(at: src1.appendingPathComponent("normal"), withIntermediateDirectories: true)
    try writeTinyPNG(to: src1.appendingPathComponent("normal/frame_000.png"))
    try writeTinyPNG(to: src1.appendingPathComponent("normal/frame_001.png"))
    try writeTinyPNG(to: src1.appendingPathComponent("leftDown.png"))
    let manifest1 = """
    {"id":"shiba_pack","displayName":"柴犬桌宠","interpolation":"nearest","note":"测试自定义皮肤"}
    """
    try manifest1.data(using: .utf8)!.write(to: src1.appendingPathComponent("manifest.json"))
    let zip1 = work.appendingPathComponent("shiba.zip")
    try zipDirectory(work.appendingPathComponent("src1"), to: zip1)

    let imported1 = try PetSkinCatalog.importZip(zipURL: zip1, into: customSkinsDir, config: &config)
    XCTAssertEqual(imported1.groupLabel, "C 组")
    XCTAssertEqual(imported1.displayName, "柴犬桌宠")
    XCTAssertEqual(imported1.interpolation, .nearest)
    XCTAssertEqual(imported1.clips["normal"]?.frameCount, 2)
    XCTAssertEqual(imported1.clips["leftDown"]?.frameCount, 1)

    // Create ZIP 2 with zero manifest (pure auto-discovery)
    let src2 = work.appendingPathComponent("src2", isDirectory: true)
    try fm.createDirectory(at: src2, withIntermediateDirectories: true)
    try writeTinyPNG(to: src2.appendingPathComponent("normal.png"))
    try writeTinyPNG(to: src2.appendingPathComponent("idle_sleep.png"))
    let zip2 = work.appendingPathComponent("neko_zero.zip")
    try zipDirectory(src2, to: zip2)

    let imported2 = try PetSkinCatalog.importZip(zipURL: zip2, into: customSkinsDir, config: &config)
    XCTAssertEqual(imported2.groupLabel, "D 组")
    XCTAssertEqual(imported2.idlePool, ["idle_sleep"])

    // Delete C 组: remaining D 组 becomes C 组 and active skin falls back to b3b_pixel
    config.skinId = imported1.id
    try PetSkinCatalog.deleteCustomSkin(id: imported1.id, in: customSkinsDir, config: &config)
    XCTAssertEqual(config.skinId, PetConfig.defaultSkinId)
    let remaining = PetSkinCatalog.loadCustomSkins(at: customSkinsDir, preferredOrder: config.customSkinOrder)
    XCTAssertEqual(remaining.count, 1)
    XCTAssertEqual(remaining[0].groupLabel, "C 组")
    XCTAssertEqual(remaining[0].id, imported2.id)
  }

  func testImportZipRejectsMissingNormalClip() throws {
    let fm = FileManager.default
    let work = fm.temporaryDirectory.appendingPathComponent("PetBadZip-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: work) }
    let src = work.appendingPathComponent("empty_skin", isDirectory: true)
    try fm.createDirectory(at: src, withIntermediateDirectories: true)
    try writeTinyPNG(to: src.appendingPathComponent("leftDown.png"))
    let zip = work.appendingPathComponent("bad.zip")
    try zipDirectory(src, to: zip)

    var cfg = PetConfig.defaults
    XCTAssertThrowsError(try PetSkinCatalog.importZip(zipURL: zip, into: work.appendingPathComponent("skins"), config: &cfg)) { err in
      XCTAssertEqual(err as? PetSkinImportError, .missingNormalClip)
    }
  }

  // MARK: - Helpers

  private func writeTinyPNG(to url: URL) throws {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
      data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setFillColor(red: 1, green: 0.5, blue: 0, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
    let img = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    XCTAssertTrue(CGImageDestinationFinalize(dest))
  }

  private func zipDirectory(_ dir: URL, to zipURL: URL) throws {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    proc.arguments = ["-c", "-k", "--norsrc", "--noextattr", dir.path, zipURL.path]
    try proc.run()
    proc.waitUntilExit()
    XCTAssertEqual(proc.terminationStatus, 0)
  }
}
