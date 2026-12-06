//
//  InputStateBackupTests.swift
//  TriFectaSettingsTests
//

import XCTest
@testable import TriFectaSettingsCore

final class InputStateBackupTests: XCTestCase {
  private func makeUserDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("TriFectaBackupTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  /// 造一个假的用户词典目录 + 自定义短语文件
  private func seedState(in dir: URL) throws {
    let db = dir.appendingPathComponent("luna_pinyin.userdb")
    try FileManager.default.createDirectory(at: db, withIntermediateDirectories: true)
    try Data("dummy".utf8).write(to: db.appendingPathComponent("000001.ldb"))
    try Data("CURRENT".utf8).write(to: db.appendingPathComponent("CURRENT"))

    let phrases = [CustomPhrase(word: "张三丰", code: "zhang san feng", weight: 2)]
    try CustomPhraseStore.save(phrases, to: dir)
  }

  func testCollectItemsFindsUserdbAndPhraseFile() throws {
    let dir = try makeUserDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    try seedState(in: dir)

    let items = InputStateBackup.collectItems(in: dir)
    XCTAssertTrue(items.contains("luna_pinyin.userdb"))
    XCTAssertTrue(items.contains("custom_phrase.txt"))
  }

  func testExportThenRestoreRoundTrip() throws {
    let sourceDir = try makeUserDir()
    let targetDir = try makeUserDir()
    let zipURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("TriFectaBackup-\(UUID().uuidString).zip")
    defer {
      try? FileManager.default.removeItem(at: sourceDir)
      try? FileManager.default.removeItem(at: targetDir)
      try? FileManager.default.removeItem(at: zipURL)
    }
    try seedState(in: sourceDir)

    let exported = try InputStateBackup.export(to: zipURL, userDir: sourceDir)
    XCTAssertTrue(FileManager.default.fileExists(atPath: zipURL.path), "应生成 zip")
    XCTAssertTrue(exported.contains("luna_pinyin.userdb"))
    XCTAssertTrue(exported.contains("custom_phrase.txt"))

    // 还原到空目录
    let restored = try InputStateBackup.restore(from: zipURL, userDir: targetDir)
    XCTAssertTrue(restored.contains("luna_pinyin.userdb"))
    XCTAssertTrue(restored.contains("custom_phrase.txt"))

    let restoredDB = targetDir.appendingPathComponent("luna_pinyin.userdb/000001.ldb")
    XCTAssertTrue(FileManager.default.fileExists(atPath: restoredDB.path), "用户词典文件应被还原")

    let phrases = CustomPhraseStore.load(from: targetDir)
    XCTAssertEqual(phrases.count, 1)
    XCTAssertEqual(phrases[0].word, "张三丰")
  }

  func testExportWithNothingThrows() throws {
    let dir = try makeUserDir()
    let zipURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("TriFectaBackupEmpty-\(UUID().uuidString).zip")
    defer {
      try? FileManager.default.removeItem(at: dir)
      try? FileManager.default.removeItem(at: zipURL)
    }
    XCTAssertThrowsError(try InputStateBackup.export(to: zipURL, userDir: dir)) { error in
      XCTAssertEqual((error as? InputStateBackup.BackupError), .nothingToExport)
    }
  }

  func testRestoreOverwritesExistingUserDict() throws {
    let sourceDir = try makeUserDir()
    let targetDir = try makeUserDir()
    let zipURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("TriFectaBackupOverwrite-\(UUID().uuidString).zip")
    defer {
      try? FileManager.default.removeItem(at: sourceDir)
      try? FileManager.default.removeItem(at: targetDir)
      try? FileManager.default.removeItem(at: zipURL)
    }
    try seedState(in: sourceDir)
    _ = try InputStateBackup.export(to: zipURL, userDir: sourceDir)

    // 目标目录里放一个“旧的”用户词典
    let oldDB = targetDir.appendingPathComponent("luna_pinyin.userdb")
    try FileManager.default.createDirectory(at: oldDB, withIntermediateDirectories: true)
    try Data("stale".utf8).write(to: oldDB.appendingPathComponent("stale.ldb"))

    _ = try InputStateBackup.restore(from: zipURL, userDir: targetDir)

    let stale = targetDir.appendingPathComponent("luna_pinyin.userdb/stale.ldb")
    XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path), "旧文件应被替换")
    let fresh = targetDir.appendingPathComponent("luna_pinyin.userdb/000001.ldb")
    XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path), "新文件应就位")
  }

  func testExportFullAndRestoreFullPreservesTriFectaProfileAndConfigs() throws {
    let base = try makeUserDir()
    let imeApp = base.appendingPathComponent("Squirrel.app", isDirectory: true)
    let ss = imeApp.appendingPathComponent("Contents/SharedSupport", isDirectory: true)
    try FileManager.default.createDirectory(at: ss, withIntermediateDirectories: true)
    try Fixtures.squirrelYaml.write(to: ss.appendingPathComponent("squirrel.yaml"), atomically: true, encoding: .utf8)
    try Fixtures.defaultYaml.write(to: ss.appendingPathComponent("default.yaml"), atomically: true, encoding: .utf8)
    try Fixtures.lunaPinyinSchema.write(to: ss.appendingPathComponent("luna_pinyin.schema.yaml"), atomically: true, encoding: .utf8)

    let sourceDir = base.appendingPathComponent("RimeSource", isDirectory: true)
    let targetDir = base.appendingPathComponent("RimeTarget", isDirectory: true)
    let zipURL = base.appendingPathComponent("full-backup.zip")
    defer { try? FileManager.default.removeItem(at: base) }

    try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
    try seedState(in: sourceDir)

    let sourcePaths = ConfigPaths(userDir: sourceDir, imeAppURL: imeApp)
    let repo = SettingsRepository(paths: sourcePaths)
    var style = StyleValues.defaults
    style.colorScheme = "azure"
    style.fontPoint = 20
    style.glassOpacity = 0.35
    var gc = GroupColorsValues.defaults
    gc.mode = .slider
    gc.sliderTriggerKey = 49
    gc.sliderBackKey = 51
    gc.dwellSecondKey = 122
    gc.dwellThirdKey = 120
    gc.dwellUseDefaultKeysInGroup = true
    _ = try repo.apply(ChangeSet(
      style: style,
      groupColors: gc,
      schemaList: ["luna_pinyin"],
      switchResets: ["luna_pinyin": [2: 0]]
    ), deploy: false)

    let gui = GuiAppearanceSnapshot(
      mode: "dark",
      light: GuiThemePaletteSnapshot(named: "paper", accentHex: "ffb56b3b"),
      dark: GuiThemePaletteSnapshot(named: "enterpriseGreen", accentHex: "ff2bc38a", canvasHex: "ff101714")
    )

    let exported = try InputStateBackup.exportFull(to: zipURL, paths: sourcePaths, guiAppearance: gui)
    XCTAssertTrue(exported.contains(InputStateBackup.profileFileName))
    XCTAssertTrue(exported.contains("luna_pinyin.userdb"))
    XCTAssertTrue(exported.contains("custom_phrase.txt"))

    let targetPaths = ConfigPaths(userDir: targetDir, imeAppURL: imeApp)
    let result = try InputStateBackup.restoreFull(from: zipURL, paths: targetPaths)

    XCTAssertEqual(result.profile?.guiAppearance, gui)
    XCTAssertEqual(result.profile?.groupColors?.mode, .slider)
    XCTAssertEqual(result.profile?.groupColors?.sliderTriggerKey, 49)
    XCTAssertEqual(result.profile?.groupColors?.sliderBackKey, 51)
    XCTAssertEqual(result.profile?.groupColors?.dwellUseDefaultKeysInGroup, true)
    XCTAssertEqual(result.profile?.style?.colorScheme, "azure")
    XCTAssertEqual(result.profile?.style?.fontPoint, 20)
    XCTAssertTrue(result.restoredConfigFiles.contains("squirrel.yaml"))
    XCTAssertTrue(result.restoredConfigFiles.contains("default.custom.yaml"))
    XCTAssertTrue(result.restoredConfigFiles.contains("luna_pinyin.custom.yaml"))

    let restoredModel = try RimeModel.effectiveModel(paths: targetPaths)
    XCTAssertEqual(restoredModel.groupColors.mode, .slider)
    XCTAssertEqual(restoredModel.groupColors.sliderTriggerKey, 49)
    XCTAssertEqual(restoredModel.groupColors.sliderBackKey, 51)
    XCTAssertEqual(restoredModel.style.colorScheme, "azure")
    XCTAssertEqual(restoredModel.style.fontPoint, 20)
    XCTAssertEqual(restoredModel.switchResets["luna_pinyin"]?[2], 0)
    XCTAssertEqual(CustomPhraseStore.load(from: targetDir).first?.word, "张三丰")
  }

  func testRestoreInvalidatesStaleBuildConfigsAndTouchesModDate() throws {
    let base = try makeUserDir()
    let imeApp = base.appendingPathComponent("Squirrel.app", isDirectory: true)
    let ss = imeApp.appendingPathComponent("Contents/SharedSupport", isDirectory: true)
    try FileManager.default.createDirectory(at: ss, withIntermediateDirectories: true)
    try Fixtures.squirrelYaml.write(to: ss.appendingPathComponent("squirrel.yaml"), atomically: true, encoding: .utf8)
    try Fixtures.defaultYaml.write(to: ss.appendingPathComponent("default.yaml"), atomically: true, encoding: .utf8)
    try Fixtures.lunaPinyinSchema.write(to: ss.appendingPathComponent("luna_pinyin.schema.yaml"), atomically: true, encoding: .utf8)

    let sourceDir = base.appendingPathComponent("RimeSource", isDirectory: true)
    let targetDir = base.appendingPathComponent("RimeTarget", isDirectory: true)
    let targetBuild = targetDir.appendingPathComponent("build", isDirectory: true)
    let zipURL = base.appendingPathComponent("stale-build-backup.zip")
    defer { try? FileManager.default.removeItem(at: base) }

    try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: targetBuild, withIntermediateDirectories: true)

    let sourcePaths = ConfigPaths(userDir: sourceDir, imeAppURL: imeApp)
    var gc = GroupColorsValues.defaults
    gc.mode = .slider
    _ = try SettingsRepository(paths: sourcePaths).apply(ChangeSet(groupColors: gc), deploy: false)

    // 把源 squirrel.yaml 的 mtime 改到很久以前，模拟旧备份包
    let oldDate = Date(timeIntervalSinceNow: -86_400)
    try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: sourcePaths.userSquirrelYaml.path)
    _ = try InputStateBackup.exportFull(to: zipURL, paths: sourcePaths)

    // 在目标目录放置过期的 build/squirrel.yaml
    let staleBuildSquirrel = targetBuild.appendingPathComponent("squirrel.yaml")
    try "group_colors:\n  mode: trigger\n".write(to: staleBuildSquirrel, atomically: true, encoding: .utf8)
    XCTAssertTrue(FileManager.default.fileExists(atPath: staleBuildSquirrel.path))

    let targetPaths = ConfigPaths(userDir: targetDir, imeAppURL: imeApp)
    _ = try InputStateBackup.restoreFull(from: zipURL, paths: targetPaths)

    XCTAssertFalse(FileManager.default.fileExists(atPath: staleBuildSquirrel.path),
                   "还原 squirrel.yaml 时应清除旧 build/squirrel.yaml，强制重新部署")
    let restoredAttrs = try FileManager.default.attributesOfItem(atPath: targetPaths.userSquirrelYaml.path)
    let restoredMtime = try XCTUnwrap(restoredAttrs[.modificationDate] as? Date)
    XCTAssertGreaterThan(restoredMtime.timeIntervalSince(oldDate), 3600,
                         "还原后的配置文件 mtime 应刷新为当前时间")
  }
}
