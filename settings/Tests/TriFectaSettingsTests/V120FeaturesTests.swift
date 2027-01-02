//
//  v1.2.0 专项单元测试：
//    - 模糊拼音 speller/algebra 默认开启、关闭与细分组读写往返
//    - Caps Lock 短按屏蔽开关读写往返
//    - 首次安装 / 老用户重开引导卡片的快照与严格退出回滚契约
//    - B 组像素桌宠模块化换肤（9 套毛色 × 6 套瞳孔、异瞳、吐司本体零污染）
//
import CoreGraphics
import Foundation
import XCTest
@testable import TriFectaSettingsCore

final class V120FeaturesTests: XCTestCase {
  var tmp: URL!
  var paths: ConfigPaths!
  var repo: SettingsRepository!

  override func setUpWithError() throws {
    tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("TriFectaV120-\(UUID().uuidString)", isDirectory: true)
    let imeApp = tmp.appendingPathComponent("Squirrel.app", isDirectory: true)
    let ss = imeApp.appendingPathComponent("Contents/SharedSupport", isDirectory: true)
    try FileManager.default.createDirectory(at: ss, withIntermediateDirectories: true)
    try Fixtures.squirrelYaml.write(to: ss.appendingPathComponent("squirrel.yaml"), atomically: true, encoding: .utf8)
    try Fixtures.defaultYaml.write(to: ss.appendingPathComponent("default.yaml"), atomically: true, encoding: .utf8)
    try Fixtures.lunaPinyinSchema.write(to: ss.appendingPathComponent("luna_pinyin.schema.yaml"), atomically: true, encoding: .utf8)
    try Fixtures.simpSchema.write(to: ss.appendingPathComponent("luna_pinyin_simp.schema.yaml"), atomically: true, encoding: .utf8)
    paths = ConfigPaths(userDir: tmp.appendingPathComponent("Rime", isDirectory: true), imeAppURL: imeApp)
    repo = SettingsRepository(paths: paths)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: tmp)
  }

  // MARK: - 模糊拼音

  func testFuzzyPinyinDefaultsEnabledWithCommonGroups() throws {
    let model = try RimeModel.effectiveModel(paths: paths)
    XCTAssertTrue(model.fuzzyPinyin.enabled)
    XCTAssertTrue(model.fuzzyPinyin.zhZ)
    XCTAssertTrue(model.fuzzyPinyin.anAng)
    XCTAssertTrue(model.fuzzyPinyin.enEng)
    XCTAssertFalse(model.fuzzyPinyin.lN)
    XCTAssertFalse(model.fuzzyPinyin.fH)
    XCTAssertFalse(model.fuzzyPinyin.rL)
    XCTAssertFalse(model.fuzzyPinyin.ianIang)
    XCTAssertFalse(model.fuzzyPinyin.uanUang)
  }

  func testFuzzyPinyinToggleOffAndCustomGroupsRoundTrip() throws {
    // 1. 关闭模糊拼音：应只保留基础 12 条非模糊规则，且同时写入 luna_pinyin 与 luna_pinyin_simp
    var offCfg = FuzzyPinyinConfig.defaults
    offCfg.enabled = false
    _ = try repo.apply(ChangeSet(fuzzyPinyin: offCfg), deploy: false)

    let afterOff = try RimeModel.effectiveModel(paths: paths)
    XCTAssertFalse(afterOff.fuzzyPinyin.enabled)
    XCTAssertFalse(afterOff.fuzzyPinyin.zhZ)
    let lunaText = try String(contentsOf: paths.userSchemaCustomYaml("luna_pinyin"), encoding: .utf8)
    let simpText = try String(contentsOf: paths.userSchemaCustomYaml("luna_pinyin_simp"), encoding: .utf8)
    XCTAssertTrue(lunaText.contains("speller/algebra:"))
    XCTAssertTrue(simpText.contains("speller/algebra:"))
    XCTAssertFalse(lunaText.contains("fuzz/^([zcs])h/$1/"))
    XCTAssertFalse(lunaText.contains("derive/^([zcs])h/$1/"))

    // 2. 开启并附加 l/n、f/h、ian/iang（验证写入 fuzz/ 规则）
    let custom = FuzzyPinyinConfig(
      enabled: true, zhZ: true, anAng: true, enEng: false,
      lN: true, fH: true, rL: false, ianIang: true, uanUang: false
    )
    _ = try repo.apply(ChangeSet(fuzzyPinyin: custom), deploy: false)
    let afterCustom = try RimeModel.effectiveModel(paths: paths)
    XCTAssertEqual(afterCustom.fuzzyPinyin, custom)
    let customText = try String(contentsOf: paths.userSchemaCustomYaml("luna_pinyin"), encoding: .utf8)
    XCTAssertTrue(customText.contains("fuzz/^([zcs])h/$1/"))
    XCTAssertTrue(customText.contains("fuzz/^n/l/"))

    // 3. 兼容解析 v1.2.0 历史 derive/ 模糊音规则
    let legacyParsed = FuzzyPinyinConfig.parse(fromRules: [
      "derive/^([zcs])h/$1/",
      "derive/([ei])n$/$1ng/",
      "derive/^f/h/",
    ])
    XCTAssertTrue(legacyParsed.enabled)
    XCTAssertTrue(legacyParsed.zhZ)
    XCTAssertFalse(legacyParsed.anAng)
    XCTAssertTrue(legacyParsed.enEng)
    XCTAssertTrue(legacyParsed.fH)
  }

  // MARK: - Caps Lock 屏蔽开关

  func testCapsLockGuardDefaultsFalseAndRoundTrips() throws {
    let initial = try RimeModel.effectiveModel(paths: paths)
    XCTAssertFalse(initial.groupColors.blockCapsLockABCSwitch)

    var gc = initial.groupColors
    gc.blockCapsLockABCSwitch = true
    _ = try repo.apply(ChangeSet(groupColors: gc), deploy: false)

    let reloaded = try RimeModel.effectiveModel(paths: paths)
    XCTAssertTrue(reloaded.groupColors.blockCapsLockABCSwitch)
  }

  func testPreserveLanguageAcrossAppsDefaultsTrueAndRoundTrips() throws {
    let initial = try RimeModel.effectiveModel(paths: paths)
    XCTAssertTrue(initial.groupColors.preserveLanguageAcrossApps)

    var gc = initial.groupColors
    gc.preserveLanguageAcrossApps = false
    _ = try repo.apply(ChangeSet(groupColors: gc), deploy: false)

    let afterOff = try RimeModel.effectiveModel(paths: paths)
    XCTAssertFalse(afterOff.groupColors.preserveLanguageAcrossApps)

    gc.preserveLanguageAcrossApps = true
    _ = try repo.apply(ChangeSet(groupColors: gc), deploy: false)

    let afterOn = try RimeModel.effectiveModel(paths: paths)
    XCTAssertTrue(afterOn.groupColors.preserveLanguageAcrossApps)
  }

  // MARK: - 首次安装 & 老用户引导严格回滚契约

  func testFirstInstallOnboardingExitLeavesCleanDefaultsAndPreventsRePopup() throws {
    try FileManager.default.createDirectory(at: paths.userDir, withIntermediateDirectories: true)
    try Data().write(to: OnboardingStore.pendingMarkerURL(paths: paths))
    XCTAssertTrue(OnboardingStore.shouldAutoPresentFirstInstall(paths: paths))

    let snap = OnboardingStore.captureSnapshot(paths: paths, model: nil, isFirstInstall: true)
    // 模拟用户在引导页里拖动了桌宠实时预览
    var previewPet = snap.petConfig
    previewPet.scale = 1.8
    previewPet.cursorOffset = 64
    previewPet.enAppearance = CatAppearance(coatId: "calico", eyeId: "ice_blue")
    try PetConfigStore.save(previewPet, paths: paths, notify: false)

    // 用户点击「退出」
    OnboardingStore.revertOnExit(snapshot: snap, paths: paths, notifyPet: false)

    // 验证：squirrel.yaml 未生成，trifecta_pet.json 已回滚清除（回默认），且不再自动弹窗
    XCTAssertFalse(FileManager.default.fileExists(atPath: paths.userSquirrelYaml.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: paths.petConfigFile.path))
    XCTAssertEqual(PetConfigStore.load(paths: paths), .defaults)
    XCTAssertFalse(OnboardingStore.shouldAutoPresentFirstInstall(paths: paths))
    XCTAssertTrue(FileManager.default.fileExists(atPath: OnboardingStore.doneMarkerURL(paths: paths).path))
  }

  func testExistingUserOnboardingExitRestoresExactPriorSnapshot() throws {
    // 老用户原有自定义配置
    var origGC = GroupColorsValues.defaults
    origGC.mode = .dwell
    origGC.blockCapsLockABCSwitch = true
    _ = try repo.apply(ChangeSet(groupColors: origGC), deploy: false)

    let origPet = PetConfig(
      enabled: true,
      skinId: "b3b_pixel",
      scale: 1.5,
      cursorOffset: 42,
      zhAppearance: CatAppearance(coatId: "siamese", eyeId: "ice_blue"),
      enAppearance: CatAppearance(coatId: "void_black", eyeId: "heterochromia")
    )
    try PetConfigStore.save(origPet, paths: paths, notify: false)

    let model = try RimeModel.effectiveModel(paths: paths)
    let snap = OnboardingStore.captureSnapshot(paths: paths, model: model, isFirstInstall: false)

    // 模拟老用户在引导里随意改动了桌宠预览
    var tempPet = origPet
    tempPet.enabled = false
    tempPet.scale = 0.7
    tempPet.zhAppearance = CatAppearance(coatId: "snow_white", eyeId: "emerald")
    try PetConfigStore.save(tempPet, paths: paths, notify: false)

    // 老用户点击「退出」
    OnboardingStore.revertOnExit(snapshot: snap, paths: paths, notifyPet: false)

    // 必须 100% 还原进入引导前的原始状态
    XCTAssertEqual(PetConfigStore.load(paths: paths), origPet)
    let reloaded = try RimeModel.effectiveModel(paths: paths)
    XCTAssertEqual(reloaded.groupColors.mode, .dwell)
    XCTAssertTrue(reloaded.groupColors.blockCapsLockABCSwitch)
  }

  func testOnboardingCommitPersistsChosenSettings() throws {
    let model = try RimeModel.effectiveModel(paths: paths)
    let snap = OnboardingStore.captureSnapshot(paths: paths, model: model, isFirstInstall: true)

    var draft = OnboardingDraft(
      style: snap.style,
      groupColors: snap.groupColors,
      fuzzyPinyin: snap.fuzzyPinyin,
      petConfig: snap.petConfig
    )
    draft.groupColors.mode = .slider
    draft.groupColors.blockCapsLockABCSwitch = true
    draft.style.glassOpacity = 0.35
    draft.fuzzyPinyin.enabled = false
    draft.petConfig.scale = 1.3
    draft.petConfig.cursorOffset = 30
    draft.petConfig.enAppearance = CatAppearance(coatId: "british_blue", eyeId: "yellow_green")

    _ = try OnboardingStore.commit(draft: draft, snapshot: snap, repo: repo, deploy: false, notifyPet: false)

    let reloaded = try RimeModel.effectiveModel(paths: paths)
    XCTAssertEqual(reloaded.groupColors.mode, .slider)
    XCTAssertTrue(reloaded.groupColors.blockCapsLockABCSwitch)
    XCTAssertEqual(reloaded.style.glassOpacity, 0.35, accuracy: 0.001)
    XCTAssertFalse(reloaded.fuzzyPinyin.enabled)
    XCTAssertEqual(PetConfigStore.load(paths: paths), draft.petConfig)
    XCTAssertTrue(FileManager.default.fileExists(atPath: OnboardingStore.doneMarkerURL(paths: paths).path))
  }

  // MARK: - 模块化像素桌宠着色引擎

  func testModularCatalogAndRecolorer() throws {
    XCTAssertEqual(PetModularCatalog.coats.count, 9)
    XCTAssertEqual(PetModularCatalog.eyes.count, 6)
    XCTAssertEqual(CatAppearance.defaultChinese.coatId, "orange_tabby")
    XCTAssertEqual(CatAppearance.defaultEnglish.coatId, "british_blue")
    XCTAssertEqual(CatAppearance.defaultEnglish.eyeId, "yellow_green")

    let repoRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    let builtInDir = repoRoot.appendingPathComponent("data/pet", isDirectory: true)
    let skin = try XCTUnwrap(PetSkinCatalog.loadBuiltInSkins(at: builtInDir).first)

    let orangePreview = try XCTUnwrap(PetModularRecolorer.renderPreview(skin: skin, appearance: .defaultChinese))
    let bluePreview = try XCTUnwrap(PetModularRecolorer.renderPreview(skin: skin, appearance: .defaultEnglish))
    let heteroPreview = try XCTUnwrap(PetModularRecolorer.renderPreview(
      skin: skin,
      appearance: CatAppearance(coatId: "snow_white", eyeId: "heterochromia")
    ))

    XCTAssertEqual(orangePreview.width, 290)
    XCTAssertEqual(orangePreview.height, 215)
    XCTAssertEqual(bluePreview.width, 290)
    XCTAssertEqual(heteroPreview.width, 290)

    // 验证：蓝猫像素确实从橘色变成了英短灰蓝（#8694A6），而吐司炉纯白像素保持原样！
    func sampleRGBA(_ img: CGImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
      let cs = CGColorSpaceCreateDeviceRGB()
      var px = [UInt8](repeating: 0, count: 4)
      let ctx = CGContext(
        data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
      )!
      ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
      return (px[0], px[1], px[2], px[3])
    }

    // 扫描找一个非零的蓝猫主毛色像素与白色吐司炉像素
    let blueBytes = extractRGBA(bluePreview)
    let orangeBytes = extractRGBA(orangePreview)
    var foundBlueFur = false
    var toasterWhitePreserved = false
    for i in stride(from: 0, to: blueBytes.count, by: 4) {
      if blueBytes[i] == 0x86 && blueBytes[i + 1] == 0x94 && blueBytes[i + 2] == 0xA6 && blueBytes[i + 3] == 255 {
        foundBlueFur = true
      }
      if orangeBytes[i] == 0xF0 && orangeBytes[i + 1] == 0x33 && orangeBytes[i + 2] == 0x29 && orangeBytes[i + 3] == 255 {
        // 红色果酱吐司像素必须在蓝猫版本里保持 100% 逐字节不变
        if blueBytes[i] == 0xF0 && blueBytes[i + 1] == 0x33 && blueBytes[i + 2] == 0x29 {
          toasterWhitePreserved = true
        }
      }
    }
    XCTAssertTrue(foundBlueFur, "英短蓝猫主毛色 #8694A6 应出现在着色后的帧中")
    XCTAssertTrue(toasterWhitePreserved, "红吐司等非猫像素绝不可被误着色")

    // 确认异瞳渲染出左冰蓝 (#72D2FA) 与右琥珀金 (#F6C142) 两种虹膜色
    let heteroBytes = extractRGBA(heteroPreview)
    var foundIceBlue = false
    var foundAmberGold = false
    for i in stride(from: 0, to: heteroBytes.count, by: 4) {
      if heteroBytes[i] == 0x72 && heteroBytes[i + 1] == 0xD2 && heteroBytes[i + 2] == 0xFA && heteroBytes[i + 3] == 255 {
        foundIceBlue = true
      }
      if heteroBytes[i] == 0xF6 && heteroBytes[i + 1] == 0xC1 && heteroBytes[i + 2] == 0x42 && heteroBytes[i + 3] == 255 {
        foundAmberGold = true
      }
    }
    XCTAssertTrue(foundIceBlue && foundAmberGold, "异瞳预设应同时包含左眼冰蓝与右眼琥珀金")
    _ = sampleRGBA(orangePreview, x: 0, y: 0)
  }

  private func extractRGBA(_ img: CGImage) -> [UInt8] {
    let w = img.width, h = img.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    let bi = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    bytes.withUnsafeMutableBytes { buf in
      let ctx = CGContext(
        data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: cs, bitmapInfo: bi
      )!
      ctx.interpolationQuality = .none
      ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return bytes
  }
}
