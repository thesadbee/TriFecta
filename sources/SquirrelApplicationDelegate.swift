//
//  SquirrelApplicationDelegate.swift
//  Squirrel
//
//  Created by Leo Liu on 5/6/24.
//

import UserNotifications
import Sparkle
import AppKit
import Carbon.HIToolbox
import InputMethodKit

final class SquirrelApplicationDelegate: NSObject, NSApplicationDelegate, SPUStandardUserDriverDelegate, UNUserNotificationCenterDelegate {
  static let rimeWikiURL = URL(string: "https://github.com/rime/home/wiki")!
  static let updateNotificationIdentifier = "SquirrelUpdateNotification"
  static let notificationIdentifier = "SquirrelNotification"

  let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
  var config: SquirrelConfig?
  var panel: SquirrelPanel?
  var enableNotifications = false
  var showStatusIcon: Bool = true
  var blockCapsLockABCSwitch: Bool = false
  var preserveLanguageAcrossApps: Bool = true
  private(set) var globalASCIIMode: Bool = false
  private(set) var isSyncingGlobalASCIIMode: Bool = false
  var statusItem: NSStatusItem?
  private var petEnabled: Bool = true
  private var petLinkEnabled: Bool = true
  private var lastPostedASCIIMode: Bool?
  private var lastSelectedInputSourceID: String?
  private var lastSquirrelSourceID: String?
  private var lastIntentionalSwitchModifierAt: Date = .distantPast
  private var lastMouseDownAt: Date = .distantPast
  private var lastAppActivatedAt: Date = .distantPast
  private var lastCapsLockBounceRestoreAt: Date = .distantPast
  private var globalGuardMonitor: Any?
  private var onboardingCheckedThisLaunch = false
  let updateController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
  var supportsGentleScheduledUpdateReminders: Bool {
    true
  }

  func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
    NSApp.setActivationPolicy(.regular)
    if !state.userInitiated {
      NSApp.dockTile.badgeLabel = "1"
      let content = UNMutableNotificationContent()
      content.title = NSLocalizedString("A new update is available", comment: "Update")
      content.body = NSLocalizedString("Version [version] is now available", comment: "Update").replacingOccurrences(of: "[version]", with: update.displayVersionString)
      let request = UNNotificationRequest(identifier: Self.updateNotificationIdentifier, content: content, trigger: nil)
      UNUserNotificationCenter.current().add(request)
    }
  }

  func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
    NSApp.dockTile.badgeLabel = ""
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.updateNotificationIdentifier])
  }

  func standardUserDriverWillFinishUpdateSession() {
    NSApp.setActivationPolicy(.accessory)
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
    if response.notification.request.identifier == Self.updateNotificationIdentifier && response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      updateController.updater.checkForUpdates()
    }

    completionHandler()
  }

  func applicationWillFinishLaunching(_ notification: Notification) {
    panel = SquirrelPanel(position: .zero)
    let currentID = SquirrelInstaller.currentInputSourceID()
    lastSelectedInputSourceID = currentID
    if let currentID, currentID.hasPrefix("im.rime.inputmethod.Squirrel") {
      lastSquirrelSourceID = currentID
    }
    refreshStatusItem()
    addObservers()
    refreshPetConfigAndLifecycle()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
      self?.launchFirstInstallOnboardingIfPending()
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    // swiftlint:disable:next notification_center_detachment
    NotificationCenter.default.removeObserver(self)
    DistributedNotificationCenter.default().removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    if let mon = globalGuardMonitor {
      NSEvent.removeMonitor(mon)
      globalGuardMonitor = nil
    }
    panel?.hide()
    if let item = statusItem {
      NSStatusBar.system.removeStatusItem(item)
      statusItem = nil
    }
  }

  func updateStatusIcon(asciiMode: Bool, schemaLabel: String?) {
    DispatchQueue.main.async { [weak self] in
      self?.applyStatusIcon(asciiMode: asciiMode, schemaLabel: schemaLabel)
    }
  }

  func deploy() {
    print("Start maintenance...")
    self.shutdownRime()
    self.startRime(fullCheck: true)
    self.loadSettings()
  }

  func syncUserData() {
    print("Sync user data")
    _ = rimeAPI.sync_user_data()
  }

  func openLogFolder() {
    NSWorkspace.shared.open(SquirrelApp.logDir)
  }

  func openRimeFolder() {
    NSWorkspace.shared.open(SquirrelApp.userDir)
  }

  func checkForUpdates() {
    if updateController.updater.canCheckForUpdates {
      print("Checking for updates")
      updateController.updater.checkForUpdates()
    } else {
      print("Cannot check for updates")
    }
  }

  func openWiki() {
    NSWorkspace.shared.open(Self.rimeWikiURL)
  }

  static func showMessage(msgText: String?) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .provisional]) { _, error in
      if let error = error {
        print("User notification authorization error: \(error.localizedDescription)")
      }
    }
    center.getNotificationSettings { settings in
      if (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional) && settings.alertSetting == .enabled {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("Squirrel", comment: "")
        if let msgText = msgText {
          content.subtitle = msgText
        }
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: Self.notificationIdentifier, content: content, trigger: nil)
        center.add(request) { error in
          if let error = error {
            print("User notification request error: \(error.localizedDescription)")
          }
        }
      }
    }
  }

  func setupRime() {
    createDirIfNotExist(path: SquirrelApp.userDir)
    createDirIfNotExist(path: SquirrelApp.logDir)
    // Expose the log directory to librime plugins.
    setenv("RIME_LOG_DIR", SquirrelApp.logDir.path(), 1)
    // swiftlint:disable identifier_name
    let notification_handler: @convention(c) (UnsafeMutableRawPointer?, RimeSessionId, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void = notificationHandler
    let context_object = Unmanaged.passUnretained(self).toOpaque()
    // swiftlint:enable identifier_name
    rimeAPI.set_notification_handler(notification_handler, context_object)

    var squirrelTraits = RimeTraits.rimeStructInit()
    squirrelTraits.setCString(Bundle.main.sharedSupportPath!, to: \.shared_data_dir)
    squirrelTraits.setCString(SquirrelApp.userDir.path(), to: \.user_data_dir)
    squirrelTraits.setCString(SquirrelApp.logDir.path(), to: \.log_dir)
    squirrelTraits.setCString("Squirrel", to: \.distribution_code_name)
    squirrelTraits.setCString("鼠鬚管", to: \.distribution_name)
    squirrelTraits.setCString(Bundle.main.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as! String, to: \.distribution_version)
    squirrelTraits.setCString("rime.squirrel", to: \.app_name)
    rimeAPI.setup(&squirrelTraits)
  }

  func startRime(fullCheck: Bool) {
    print("Initializing la rime...")
    rimeAPI.initialize(nil)
    if rimeAPI.start_maintenance(fullCheck) {
      _ = rimeAPI.deploy_config_file("squirrel.yaml", "config_version")
    }
  }

  func loadSettings() {
    config = SquirrelConfig()
    if !config!.openBaseConfig() {
      return
    }

    enableNotifications = config!.getString("show_notifications_when") != "never"
    showStatusIcon = config!.getBool("status_icon/show") ?? true
    blockCapsLockABCSwitch = config!.getBool("group_colors/block_caps_lock_abc_switch") ?? false
    preserveLanguageAcrossApps = config!.getBool("group_colors/preserve_language_across_apps") ?? true
    refreshStatusItem()
    if let panel = panel, let config = self.config {
      panel.load(config: config, forDarkMode: false)
      panel.load(config: config, forDarkMode: true)
    }
  }

  func loadSettings(for schemaID: String) {
    if schemaID.count == 0 || schemaID.first == "." {
      return
    }
    let schema = SquirrelConfig()
    if let panel = panel, let config = self.config {
      if schema.open(schemaID: schemaID, baseConfig: config) && schema.has(section: "style") {
        panel.load(config: schema, forDarkMode: false)
        panel.load(config: schema, forDarkMode: true)
      } else {
        panel.load(config: config, forDarkMode: false)
        panel.load(config: config, forDarkMode: true)
      }
    }
    schema.close()
  }

  // Detect repeated launches that may indicate a bad configuration loop.
  func problematicLaunchDetected() -> Bool {
    var detected = false
    let logFile = FileManager.default.temporaryDirectory.appendingPathComponent("squirrel_launch.json", conformingTo: .json)
    do {
      let archive = try Data(contentsOf: logFile, options: [.uncached])
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .millisecondsSince1970
      let previousLaunch = try decoder.decode(Date.self, from: archive)
      if previousLaunch.timeIntervalSinceNow >= -2 {
        detected = true
      }
    } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {

    } catch {
      print("Error occurred during processing launch time archive: \(error.localizedDescription)")
      return detected
    }
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .millisecondsSince1970
      let record = try encoder.encode(Date.now)
      try record.write(to: logFile)
    } catch {
      print("Error occurred during saving launch time to archive: \(error.localizedDescription)")
    }
    return detected
  }

  func addObservers() {
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: nil, using: workspaceWillPowerOff)
    center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
      self?.lastAppActivatedAt = Date()
    }

    globalGuardMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .leftMouseDown, .rightMouseDown]) { [weak self] event in
      guard let self else { return }
      switch event.type {
      case .leftMouseDown, .rightMouseDown:
        self.lastMouseDownAt = Date()
      case .flagsChanged:
        let mods = event.modifierFlags
        if mods.contains(.control) || mods.contains(.command) || mods.contains(.option) || mods.contains(.function) {
          self.lastIntentionalSwitchModifierAt = Date()
        }
      default:
        break
      }
    }

    let notifCenter = DistributedNotificationCenter.default()
    notifCenter.addObserver(forName: .init("SquirrelReloadNotification"), object: nil, queue: nil, using: rimeNeedsReload)
    notifCenter.addObserver(forName: .init("SquirrelSyncNotification"), object: nil, queue: nil, using: rimeNeedsSync)
    notifCenter.addObserver(forName: .init("SquirrelToggleASCIIModeNotification"), object: nil, queue: nil, using: rimeToggleASCIIMode)
    notifCenter.addObserver(forName: .init("SquirrelGetASCIIModeNotification"), object: nil, queue: nil, using: rimeGetASCIIMode)
    // Suspension behavior matters: the default coalescing holds notifications
    // back while the process is inactive, which is exactly the state Squirrel
    // enters when the user switches away — the icon would fail to hide until
    // the next activation. Deliver immediately instead.
    notifCenter.addObserver(self, selector: #selector(inputSourceChanged(_:)),
                            name: .init(kTISNotifySelectedKeyboardInputSourceChanged as String),
                            object: nil, suspensionBehavior: .deliverImmediately)
    notifCenter.addObserver(self, selector: #selector(petConfigChanged(_:)),
                            name: .init("com.trifecta.pet.configChanged"),
                            object: nil, suspensionBehavior: .deliverImmediately)
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    print("Squirrel is quitting.")
    rimeAPI.cleanup_all_sessions()
    return .terminateNow
  }

}

extension RimeStringSlice {
  /// Bridge the slice's pointer + length to a Swift String, honoring `.length`.
  /// librime clips `.length` to the first Unicode character for abbreviated labels
  /// when no explicit `abbrev:` field is defined, so reading past `.length` (e.g. with
  /// `String(cString:)`) would incorrectly return the full `states:` value.
  var asString: String? {
    guard let ptr = str else { return nil }
    let data = Data(bytes: UnsafeRawPointer(ptr), count: Int(length))
    return String(data: data, encoding: .utf8)
  }
}

// swiftlint:disable:next cyclomatic_complexity
private func notificationHandler(contextObject: UnsafeMutableRawPointer?, sessionId: RimeSessionId, messageTypeC: UnsafePointer<CChar>?, messageValueC: UnsafePointer<CChar>?) {
  let delegate: SquirrelApplicationDelegate = Unmanaged<SquirrelApplicationDelegate>.fromOpaque(contextObject!).takeUnretainedValue()

  let messageType = messageTypeC.map { String(cString: $0) }
  let messageValue = messageValueC.map { String(cString: $0) }

  if messageType == "deploy" {
    switch messageValue {
    case "start":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_start", comment: ""))
    case "success":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_success", comment: ""))
    case "failure":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_failure", comment: ""))
    default:
      break
    }
    return
  } else if messageType == "option" {
    let state = messageValue?.first != "!"
    let optionName: String?
    if state {
      optionName = messageValue
    } else if let value = messageValue {
      optionName = String(value[value.index(after: value.startIndex)...])
    } else {
      optionName = nil
    }
    if let optionName = optionName {
      optionName.withCString { name in
        func shortLabel() -> String? {
          let stateLabelShort = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, true)
          return stateLabelShort.asString
        }
        func longLabel() -> String? {
          let stateLabelLong = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, false)
          return stateLabelLong.asString
        }
        if optionName == "ascii_mode" {
          if delegate.isSyncingGlobalASCIIMode {
            return
          }
          delegate.recordGlobalASCIIMode(state)
          delegate.updateStatusIcon(asciiMode: state, schemaLabel: shortLabel())
          delegate.postPetLanguageChange(asciiMode: state, animate: true)
        }
        if delegate.enableNotifications {
          delegate.showStatusMessage(msgTextLong: longLabel(), msgTextShort: shortLabel())
        }
      }
    }
    return
  } else if messageType == "property", let messageValue = messageValue,
            let eqIndex = messageValue.firstIndex(of: "="), messageValue.first == "_" {
    let key = String(messageValue[..<eqIndex])
    let value = String(messageValue[messageValue.index(after: eqIndex)...])
    Task.detached { @MainActor in
      do {
        try delegate.panel?.inputController?.handleReservedProperty(key: key, value: value, for: sessionId)
      } catch {
        print("Error processing handleReservedProperty: \(error)")
      }
    }
    return
  }

  if delegate.enableNotifications {
    if messageType == "schema", let messageValue = messageValue, let schemaName = try? /^[^\/]*\/(.*)$/.firstMatch(in: messageValue)?.output.1 {
      delegate.showStatusMessage(msgTextLong: String(schemaName), msgTextShort: String(schemaName))
      return
    }
  }
}

private extension SquirrelApplicationDelegate {
  func showStatusMessage(msgTextLong: String?, msgTextShort: String?) {
    if !(msgTextLong ?? "").isEmpty || !(msgTextShort ?? "").isEmpty {
      panel?.updateStatus(long: msgTextLong ?? "", short: msgTextShort ?? "")
    }
  }

  func refreshStatusItem() {
    if showStatusIcon {
      if statusItem == nil {
        setupStatusItem()
      }
    } else if let item = statusItem {
      NSStatusBar.system.removeStatusItem(item)
      statusItem = nil
    }
  }

  func setupStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let button = item.button {
      button.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
      button.toolTip = NSLocalizedString("Squirrel", comment: "")
    }
    statusItem = item
    applyStatusIcon(asciiMode: false, schemaLabel: nil)
    updateStatusItemVisibility()
  }

  @objc func inputSourceChanged(_: Notification) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      let currentID = SquirrelInstaller.currentInputSourceID() ?? ""
      let previousID = self.lastSelectedInputSourceID
      self.lastSelectedInputSourceID = currentID

      if currentID.hasPrefix("im.rime.inputmethod.Squirrel") {
        self.lastSquirrelSourceID = currentID
        self.updateStatusItemVisibility()
        return
      }

      if self.shouldBlockCapsLockABCSwitch(from: previousID, to: currentID) {
        self.lastCapsLockBounceRestoreAt = Date()
        let targetMode = SquirrelInstaller.InputMode(rawValue: self.lastSquirrelSourceID ?? "") ?? .primary
        self.lastSelectedInputSourceID = targetMode.rawValue
        SquirrelInstaller().select(mode: targetMode)
        return
      }

      self.updateStatusItemVisibility()
      self.finalizeStrandedComposition()
    }
  }

  /// 判定此次从 TriFecta 切到系统 ABC 是否源自「盲按短按 Caps Lock」，同时严格放行
  /// 长按 Caps Lock 锁定大写、⌃Space / ⌘Space / 🌐 快捷键、菜单栏点击与切换应用自动切源。
  func shouldBlockCapsLockABCSwitch(from previousID: String?, to currentID: String) -> Bool {
    guard blockCapsLockABCSwitch else { return false }
    guard let prev = previousID, prev.hasPrefix("im.rime.inputmethod.Squirrel") else { return false }
    guard currentID.hasPrefix("com.apple.keylayout.") else { return false }
    let now = Date()
    guard now.timeIntervalSince(lastCapsLockBounceRestoreAt) > 0.35 else { return false }

    let hidFlags = CGEventSource.flagsState(.hidSystemState)
    // 长按 Caps Lock 锁定大写时会点亮 maskAlphaShift，必须完全放行
    if hidFlags.contains(.maskAlphaShift) { return false }
    // 放行组合快捷键（⌃Space / ⌘Space / ⌥⌘Space / Globe 地球键）
    if hidFlags.contains(.maskControl)
      || hidFlags.contains(.maskCommand)
      || hidFlags.contains(.maskAlternate)
      || hidFlags.contains(.maskSecondaryFn) {
      return false
    }
    if CGEventSource.keyState(.hidSystemState, key: CGKeyCode(kVK_Space)) { return false }
    if now.timeIntervalSince(lastIntentionalSwitchModifierAt) < 0.65 { return false }
    // 放行鼠标点击（含菜单栏切换输入法）与切换前台应用时的系统自动切源
    if now.timeIntervalSince(lastMouseDownAt) < 1.0 { return false }
    if isCursorInMenuBar() { return false }
    if now.timeIntervalSince(lastAppActivatedAt) < 0.6 { return false }

    return true
  }

  func isCursorInMenuBar() -> Bool {
    let mouseLocation = NSEvent.mouseLocation
    for screen in NSScreen.screens where screen.frame.contains(mouseLocation) {
      return mouseLocation.y >= screen.frame.maxY - 40
    }
    return false
  }

  func updateStatusItemVisibility() {
    guard let statusItem = statusItem else { return }
    let currentInputSourceID = SquirrelInstaller.currentInputSourceID() ?? ""
    statusItem.isVisible = currentInputSourceID.hasPrefix("im.rime.inputmethod.Squirrel")
  }

  // macOS 26 does not call deactivateServer when the input source is switched
  // away by another process via TISSelectInputSource() (e.g. macism, Input
  // Source Pro): the pending composition is stranded and the candidate panel
  // is left orphaned on screen (#1140). The input-source-changed notification
  // is still delivered, so finalize the composition here as a fallback.
  // Switching via the menu bar calls deactivateServer first, making this a
  // no-op.
  func finalizeStrandedComposition() {
    let currentInputSourceID = SquirrelInstaller.currentInputSourceID() ?? ""
    guard !currentInputSourceID.hasPrefix("im.rime.inputmethod.Squirrel") else { return }
    if let inputController = panel?.inputController {
      inputController.deactivateServer(inputController.client())
    }
  }

  func applyStatusIcon(asciiMode: Bool, schemaLabel: String?) {
    guard let button = statusItem?.button else { return }
    if let schemaLabel = schemaLabel, !schemaLabel.isEmpty {
      button.title = schemaLabel
    } else {
      button.title = asciiMode ? "Ａ" : "中"
    }
  }

  func shutdownRime() {
    config?.close()
    rimeAPI.finalize()
  }

  func workspaceWillPowerOff(_: Notification) {
    print("Finalizing before logging out.")
    self.shutdownRime()
  }

  func rimeNeedsReload(_: Notification) {
    print("Reloading rime on demand.")
    self.deploy()
  }

  func rimeNeedsSync(_: Notification) {
    print("Sync rime on demand.")
    self.syncUserData()
  }

  func rimeToggleASCIIMode(_ notification: Notification) {
    guard let mode = notification.object as? String else { return }
    let enableASCII = mode == "ascii"

    if enableASCII {
      NotificationCenter.default.post(name: .init("SquirrelSetASCIIModeNotification"), object: true)
    } else {
      NotificationCenter.default.post(name: .init("SquirrelSetASCIIModeNotification"), object: false)
    }
  }

  func rimeGetASCIIMode(_: Notification) {
    NotificationCenter.default.post(name: .init("SquirrelReportASCIIModeNotification"), object: nil)
  }

  func createDirIfNotExist(path: URL) {
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: path.path()) {
      do {
        try fileManager.createDirectory(at: path, withIntermediateDirectories: true)
      } catch {
        print("Error creating user data directory: \(path.path())")
      }
    }
  }

  @objc func petConfigChanged(_: Notification) {
    DispatchQueue.main.async { [weak self] in
      self?.refreshPetConfigAndLifecycle()
    }
  }

  func refreshPetConfigAndLifecycle() {
    let configURL = SquirrelApp.userDir.appendingPathComponent("trifecta_pet.json")
    var enabled = true
    var linkEnabled = true
    if let data = try? Data(contentsOf: configURL),
       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
      if let val = obj["enabled"] as? Bool { enabled = val }
      if let link = obj["imeLinkEnabled"] as? Bool { linkEnabled = link }
    }
    petEnabled = enabled
    petLinkEnabled = linkEnabled
    guard enabled else { return }

    let petBundleID = "im.rime.inputmethod.Squirrel.pet"
    if !NSRunningApplication.runningApplications(withBundleIdentifier: petBundleID).isEmpty {
      return
    }
    let petAppURL = Bundle.main.bundleURL
      .appendingPathComponent("Contents/MacOS/TriFectaPet.app", isDirectory: true)
    guard FileManager.default.fileExists(atPath: petAppURL.path) else { return }
    let openConfig = NSWorkspace.OpenConfiguration()
    openConfig.activates = false
    openConfig.addsToRecentItems = false
    NSWorkspace.shared.openApplication(at: petAppURL, configuration: openConfig, completionHandler: nil)
  }
}

extension SquirrelApplicationDelegate {
  func withSilentASCIISync(_ work: () -> Void) {
    let previous = isSyncingGlobalASCIIMode
    isSyncingGlobalASCIIMode = true
    defer { isSyncingGlobalASCIIMode = previous }
    work()
  }

  func recordGlobalASCIIMode(_ asciiMode: Bool) {
    globalASCIIMode = asciiMode
  }

  func noteIntentionalSwitchModifier() {
    lastIntentionalSwitchModifierAt = Date()
  }

  func postPetIMEEvent(_ eventName: String, group: Int) {
    guard petEnabled && petLinkEnabled else { return }
    DistributedNotificationCenter.default().postNotificationName(
      .init("com.trifecta.pet.imeEvent"),
      object: nil,
      userInfo: ["event": eventName, "group": group],
      deliverImmediately: true
    )
  }

  /// 通知桌宠中/英文状态变更：首次启动静默同步颜色，用户手动切换（如 Shift）时播放干脆切换动画。
  func postPetLanguageChange(asciiMode: Bool, animate: Bool) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      let previous = self.lastPostedASCIIMode
      self.lastPostedASCIIMode = asciiMode
      guard self.petEnabled && self.petLinkEnabled else { return }
      let shouldAnimate = animate && previous != nil && previous != asciiMode
      DistributedNotificationCenter.default().postNotificationName(
        .init("com.trifecta.pet.imeEvent"),
        object: nil,
        userInfo: [
          "event": "lang_switch",
          "asciiMode": asciiMode,
          "animate": shouldAnimate,
        ],
        deliverImmediately: true
      )
    }
  }

  /// 仅在全新首次安装（preinstall 写入 .trifecta_onboarding_pending 且未完成引导）时自动拉起交互引导卡片；
  /// 老用户覆盖升级绝不自动弹窗（仍可在设置页随时重新打开）。
  func launchFirstInstallOnboardingIfPending() {
    guard !onboardingCheckedThisLaunch else { return }
    onboardingCheckedThisLaunch = true
    let fileManager = FileManager.default
    let pendingURL = SquirrelApp.userDir.appendingPathComponent(".trifecta_onboarding_pending")
    let doneURL = SquirrelApp.userDir.appendingPathComponent(".trifecta_onboarding_done")
    guard fileManager.fileExists(atPath: pendingURL.path), !fileManager.fileExists(atPath: doneURL.path) else {
      return
    }
    try? fileManager.removeItem(at: pendingURL)
    let settingsURL = Bundle.main.bundleURL
      .appendingPathComponent("Contents/MacOS/TriFectaSettings.app", isDirectory: true)
    guard fileManager.fileExists(atPath: settingsURL.path) else { return }
    let openConfig = NSWorkspace.OpenConfiguration()
    openConfig.activates = true
    openConfig.addsToRecentItems = false
    openConfig.arguments = ["--onboarding", "--first-install"]
    NSWorkspace.shared.openApplication(at: settingsURL, configuration: openConfig, completionHandler: nil)
  }
}

extension NSApplication {
  var squirrelAppDelegate: SquirrelApplicationDelegate {
    self.delegate as! SquirrelApplicationDelegate
  }
}
