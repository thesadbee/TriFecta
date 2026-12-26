//
//  桌宠主控制器：全局鼠标事件状态机、0.35s 短按/长按与拖拽判别、
//  多屏边缘规避跟手、TriFecta 输入法三色/滑块联动、16 组随机待机调度与零功耗锁屏休眠。
//
import AppKit
import Foundation
import TriFectaSettingsCore

final class PetController {
  private enum State: Equatable {
    case normal
    case leftDown
    case leftHold
    case rightDown
    case drag
    case imeAction(String)
    case langSwitch(clipId: String, from: CatAppearance, to: CatAppearance)
    case idle(String)
  }

  private let paths: ConfigPaths
  private let assets = SpriteAssets()
  private var config: PetConfig
  private let window: PetWindow

  private var state: State = .normal
  /// 当前输入法语言状态：false = 中文，true = 英文（决定模块化猫猫毛色与瞳孔）
  private var isEnglishMode = false
  /// 当前预热的三色分组：0 = 红（normal）、1 = 黄（normal_yellow）、2 = 绿（normal_green）
  private var activeGroup: Int = 0
  private var currentEdgeDirection: PetEdgeDirection = .none
  private var flippedX = false
  private var flippedY = false

  private var activeAppearance: CatAppearance {
    isEnglishMode ? config.enAppearance : config.zhAppearance
  }

  private var currentClip: PetClipDescriptor?
  private var frameIndex = 0
  private var frameTimer: DispatchSourceTimer?
  private var idleCheckTimer: DispatchSourceTimer?
  private var leftHoldTimer: DispatchWorkItem?
  private var staticRestoreTimer: DispatchWorkItem?
  private var hourTimer: Timer?
  private var positionCoalesceScheduled = false

  private var leftButtonDown = false
  private var leftDownOrigin: CGPoint = .zero
  private var lastActivityTime = Date()
  private var lastCursorLocation = CGPoint.zero
  private var lastIdleClipId: String?
  private var isPaused = false

  private var globalMonitor: Any?

  init(paths: ConfigPaths = .autodetect()) {
    self.paths = paths
    self.config = PetConfigStore.load(paths: paths)
    self.window = PetWindow(size: PetGeometry.windowSize(scale: config.scale))
  }

  func start() {
    if !config.enabled {
      NSApp.terminate(nil)
      return
    }
    loadActiveSkin()
    reposition(for: NSEvent.mouseLocation, force: true)
    window.orderFrontRegardless()

    installEventMonitor()
    installObservers()
    scheduleNextHourRefresh()
    startIdleScheduler()
    enterState(.normal, forceRestart: true)
  }

  func stop() {
    stopFrameTimer()
    stopIdleScheduler()
    cancelLeftHoldTimer()
    staticRestoreTimer?.cancel()
    staticRestoreTimer = nil
    hourTimer?.invalidate()
    hourTimer = nil
    if let mon = globalMonitor {
      NSEvent.removeMonitor(mon)
      globalMonitor = nil
    }
    DistributedNotificationCenter.default().removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
    assets.clearAllCaches()
    window.orderOut(nil)
  }

  // MARK: - Skin & Config

  private func loadActiveSkin() {
    assets.loadSkin(
      id: config.skinId,
      builtInDir: paths.petBuiltInAssetsDir,
      customSkinsDir: paths.petCustomSkinsDir,
      customOrder: config.customSkinOrder,
      zhAppearance: config.zhAppearance,
      enAppearance: config.enAppearance,
      currentAppearance: activeAppearance
    )
    window.canvasView.applyInterpolation(assets.interpolation)
    window.updateSize(PetGeometry.windowSize(scale: config.scale))
  }

  private func reloadConfig() {
    let old = config
    let latest = PetConfigStore.load(paths: paths)
    config = latest

    if !latest.enabled {
      stop()
      NSApp.terminate(nil)
      return
    }

    let appearanceChanged = (old.zhAppearance != latest.zhAppearance) || (old.enAppearance != latest.enAppearance)
    let skinChanged = (old.skinId != latest.skinId) || (old.customSkinOrder != latest.customSkinOrder) || appearanceChanged
    if skinChanged {
      loadActiveSkin()
    }
    if abs(old.scale - latest.scale) > 0.001 || abs(old.cursorOffset - latest.cursorOffset) > 0.01 {
      window.updateSize(PetGeometry.windowSize(scale: latest.scale))
      reposition(for: NSEvent.mouseLocation, force: true)
    }
    if old.staticMode != latest.staticMode || skinChanged {
      enterState(.normal, forceRestart: true)
    }
    // 配置变更时若权限刚授予，顺手重挂全局监听（幂等）
    reinstallEventMonitor()
  }

  // MARK: - Global Event Monitor (Read-only, never consumes user clicks)

  private func installEventMonitor() {
    let mask: NSEvent.EventTypeMask = [
      .mouseMoved,
      .leftMouseDown,
      .leftMouseUp,
      .rightMouseDown,
      .rightMouseUp,
      .leftMouseDragged,
    ]
    globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
      DispatchQueue.main.async {
        self?.handleGlobalMouseEvent(event)
      }
    }
  }

  private func reinstallEventMonitor() {
    if let mon = globalMonitor {
      NSEvent.removeMonitor(mon)
      globalMonitor = nil
    }
    installEventMonitor()
  }

  private func handleGlobalMouseEvent(_ event: NSEvent) {
    guard !isPaused else { return }
    let loc = NSEvent.mouseLocation

    switch event.type {
    case .mouseMoved:
      schedulePositionUpdate()
      // 容错恢复：若 mouseUp 曾被安全输入域吞掉，检测到按键已松开则自动回正常态
      let buttons = NSEvent.pressedMouseButtons
      if leftButtonDown && (buttons & 1) == 0 {
        leftButtonDown = false
        cancelLeftHoldTimer()
        if state == .leftDown || state == .leftHold || state == .drag {
          enterState(.normal, forceRestart: true)
        }
      }
      if state == .rightDown && (buttons & 2) == 0 {
        enterState(.normal)
      }
      let dist = hypot(loc.x - lastCursorLocation.x, loc.y - lastCursorLocation.y)
      if dist > 4.0 {
        lastActivityTime = Date()
        lastCursorLocation = loc
      }

    case .leftMouseDown:
      lastActivityTime = Date()
      leftButtonDown = true
      leftDownOrigin = loc
      schedulePositionUpdate()
      enterState(.leftDown, forceRestart: true)
      scheduleLeftHoldTimer()

    case .leftMouseDragged:
      lastActivityTime = Date()
      schedulePositionUpdate()
      let moved = hypot(loc.x - leftDownOrigin.x, loc.y - leftDownOrigin.y)
      if moved > 4.0 {
        cancelLeftHoldTimer()
        if state != .drag {
          enterState(.drag, forceRestart: true)
        }
      }

    case .leftMouseUp:
      lastActivityTime = Date()
      leftButtonDown = false
      cancelLeftHoldTimer()
      // 与右键严格一致：松开左键立刻归位默认态，不延迟拖尾
      if state == .leftDown || state == .leftHold || state == .drag {
        enterState(.normal, forceRestart: true)
      }

    case .rightMouseDown:
      lastActivityTime = Date()
      schedulePositionUpdate()
      enterState(.rightDown, forceRestart: true)

    case .rightMouseUp:
      lastActivityTime = Date()
      if state == .rightDown {
        enterState(.normal)
      }

    default:
      break
    }
  }

  private func scheduleLeftHoldTimer() {
    cancelLeftHoldTimer()
    let work = DispatchWorkItem { [weak self] in
      guard let self, !self.isPaused, self.leftButtonDown else { return }
      // 再次核验物理左键仍处于按下态且未进入拖拽
      guard (NSEvent.pressedMouseButtons & 1) != 0, self.state == .leftDown else { return }
      self.enterState(.leftHold, forceRestart: true)
    }
    leftHoldTimer = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
  }

  private func cancelLeftHoldTimer() {
    leftHoldTimer?.cancel()
    leftHoldTimer = nil
  }

  // MARK: - Cursor Follow & Edge Avoidance

  private func schedulePositionUpdate() {
    guard !positionCoalesceScheduled else { return }
    positionCoalesceScheduled = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [weak self] in
      guard let self else { return }
      self.positionCoalesceScheduled = false
      self.reposition(for: NSEvent.mouseLocation, force: false)
    }
  }

  private func reposition(for cursor: CGPoint, force: Bool) {
    let screens = NSScreen.screens.map(\.frame)
    let size = PetGeometry.windowSize(scale: config.scale)
    let offset = CGSize(width: config.cursorOffset, height: config.cursorOffset)
    let result = PetGeometry.placement(
      cursor: cursor,
      windowSize: size,
      screenFrames: screens,
      offset: offset,
      previousFlippedX: flippedX,
      previousFlippedY: flippedY
    )
    flippedX = result.flippedX
    flippedY = result.flippedY
    window.updateOrigin(result.origin)

    if currentEdgeDirection != result.edgeDirection {
      currentEdgeDirection = result.edgeDirection
      // 若自定义皮肤提供了 8 个边缘方向静态图，且当前处于普通待机态，自动切换
      if state == .normal,
         let slot = result.edgeDirection.slotName,
         assets.hasOptionalClip(slot) {
        enterState(.normal, forceRestart: true)
      } else if state == .normal && result.edgeDirection == .none && force == false {
        // 离开边缘后若之前在显示边缘图则恢复常规
        if let cid = currentClip?.id,
           ["top", "bottom", "left", "right", "leftTop", "leftBottom", "rightTop", "rightBottom"].contains(cid) {
          enterState(.normal, forceRestart: true)
        }
      }
    }
  }

  // MARK: - State Machine & Animation Playback

  private func defaultNormalClipId() -> String {
    // 1. 若皮肤提供了当前屏幕边缘方向槽位，优先展示
    if let edgeSlot = currentEdgeDirection.slotName, assets.hasOptionalClip(edgeSlot) {
      return edgeSlot
    }
    // 2. 若皮肤提供了当前小时时间段槽位，且处于默认红组，优先展示
    let hour = Calendar.current.component(.hour, from: Date())
    if activeGroup == 0, let timeSlot = PetGeometry.timeOfDaySlot(hour: hour), assets.hasOptionalClip(timeSlot) {
      return timeSlot
    }
    // 3. 否则按 TriFecta 三色预热组号展示对应吐司预热态
    switch activeGroup {
    case 1: return assets.hasOptionalClip("normal_yellow") ? "normal_yellow" : "normal"
    case 2: return assets.hasOptionalClip("normal_green") ? "normal_green" : "normal"
    default: return "normal"
    }
  }

  private func clipId(for targetState: State) -> String {
    switch targetState {
    case .normal: return defaultNormalClipId()
    case .leftDown: return "leftDown"
    case .leftHold: return "leftHold"
    case .rightDown: return "rightDown"
    case .drag: return "drag"
    case .imeAction(let id): return id
    case .langSwitch(let clipId, _, _): return clipId
    case .idle(let id): return id
    }
  }

  private func appearancePair(for targetState: State) -> (primary: CatAppearance, secondary: CatAppearance?) {
    switch targetState {
    case .langSwitch(let clipId, let from, let to):
      if clipId == "switch_transform" && from != to {
        return (from, to)
      }
      return (to, nil)
    default:
      return (activeAppearance, nil)
    }
  }

  private func enterState(_ newState: State, forceRestart: Bool = false) {
    let targetClipId = clipId(for: newState)
    if !forceRestart && state == newState && currentClip?.id == targetClipId {
      return
    }
    state = newState
    staticRestoreTimer?.cancel()
    staticRestoreTimer = nil

    if case .idle = newState {
      // keep streaming session managed by assets
    } else {
      assets.finishCurrentStream()
    }

    let (primaryApp, secondaryApp) = appearancePair(for: newState)

    // 省电静态模式：完全事件驱动，零常驻定时器
    if config.staticMode {
      stopFrameTimer()
      currentClip = assets.resolveClip(targetClipId)
      window.showImage(assets.staticImage(for: targetClipId, appearance: secondaryApp ?? primaryApp))
      switch newState {
      case .imeAction, .langSwitch:
        let restore = DispatchWorkItem { [weak self] in
          self?.enterState(.normal, forceRestart: true)
        }
        staticRestoreTimer = restore
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: restore)
      default:
        break
      }
      return
    }

    guard let clip = assets.resolveClip(targetClipId) else {
      stopFrameTimer()
      window.showImage(assets.staticImage(for: "normal", appearance: activeAppearance))
      return
    }

    currentClip = clip
    frameIndex = 0
    assets.beginClip(clip, appearance: primaryApp, transitionTo: secondaryApp)
    window.showImage(assets.frame(for: clip, index: 0, appearance: primaryApp, transitionTo: secondaryApp))

    if clip.frameCount <= 1 {
      stopFrameTimer()
      if !clip.loop {
        let restore = DispatchWorkItem { [weak self] in
          self?.enterState(.normal, forceRestart: true)
        }
        staticRestoreTimer = restore
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: restore)
      }
      return
    }

    startFrameTimer(fps: clip.fps)
  }

  private func startFrameTimer(fps: Double) {
    stopFrameTimer()
    guard !isPaused else { return }
    let intervalNs = UInt64((1.0 / max(1.0, fps)) * 1_000_000_000.0)
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(
      deadline: .now() + .nanoseconds(Int(intervalNs)),
      repeating: .nanoseconds(Int(intervalNs)),
      leeway: .milliseconds(15)
    )
    timer.setEventHandler { [weak self] in
      self?.advanceFrame()
    }
    frameTimer = timer
    timer.resume()
  }

  private func stopFrameTimer() {
    frameTimer?.cancel()
    frameTimer = nil
  }

  private func advanceFrame() {
    guard !isPaused, let clip = currentClip else { return }
    frameIndex += 1
    if frameIndex >= clip.frameCount {
      if clip.loop {
        frameIndex = 0
      } else {
        // 一次性动画（leftDown / pop_* / slider_* / idle_*）播完自动回到默认预热态
        assets.finishCurrentStream()
        if case .idle = state {
          lastActivityTime = Date()
        }
        enterState(.normal, forceRestart: true)
        return
      }
    }
    let (primaryApp, secondaryApp) = appearancePair(for: state)
    window.showImage(assets.frame(for: clip, index: frameIndex, appearance: primaryApp, transitionTo: secondaryApp))
  }

  // MARK: - Idle Scheduler (16 random clips, no immediate repeat)

  private func startIdleScheduler() {
    stopIdleScheduler()
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1), leeway: .milliseconds(250))
    timer.setEventHandler { [weak self] in
      self?.checkIdleTrigger()
    }
    idleCheckTimer = timer
    timer.resume()
  }

  private func stopIdleScheduler() {
    idleCheckTimer?.cancel()
    idleCheckTimer = nil
  }

  private func checkIdleTrigger() {
    guard !isPaused, config.idleEnabled, !config.staticMode, state == .normal else { return }
    let pool = assets.idlePool
    guard !pool.isEmpty else { return }
    let elapsed = Date().timeIntervalSince(lastActivityTime)
    guard elapsed >= config.idleThresholdSec else { return }
    triggerRandomIdle()
  }

  private func triggerRandomIdle() {
    let pool = assets.idlePool
    guard !pool.isEmpty else { return }
    let candidates = pool.count > 1 ? pool.filter { $0 != lastIdleClipId } : pool
    guard let chosen = candidates.randomElement() else { return }
    lastIdleClipId = chosen
    enterState(.idle(chosen), forceRestart: true)
  }

  // MARK: - IPC & System Power/Screen Observers

  private func installObservers() {
    let dist = DistributedNotificationCenter.default()
    dist.addObserver(
      self,
      selector: #selector(handleIMEEvent(_:)),
      name: PetIPC.imeEventNotification,
      object: nil,
      suspensionBehavior: .deliverImmediately
    )
    dist.addObserver(
      self,
      selector: #selector(handleConfigChanged(_:)),
      name: PetIPC.configChangedNotification,
      object: nil,
      suspensionBehavior: .deliverImmediately
    )
    dist.addObserver(
      self,
      selector: #selector(handleCommand(_:)),
      name: PetIPC.commandNotification,
      object: nil,
      suspensionBehavior: .deliverImmediately
    )
    dist.addObserver(
      self,
      selector: #selector(handleScreenLocked(_:)),
      name: Notification.Name("com.apple.screenIsLocked"),
      object: nil,
      suspensionBehavior: .deliverImmediately
    )
    dist.addObserver(
      self,
      selector: #selector(handleScreenUnlocked(_:)),
      name: Notification.Name("com.apple.screenIsUnlocked"),
      object: nil,
      suspensionBehavior: .deliverImmediately
    )

    let ws = NSWorkspace.shared.notificationCenter
    ws.addObserver(self, selector: #selector(handleSleep(_:)), name: NSWorkspace.willSleepNotification, object: nil)
    ws.addObserver(self, selector: #selector(handleSleep(_:)), name: NSWorkspace.screensDidSleepNotification, object: nil)
    ws.addObserver(self, selector: #selector(handleWake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
    ws.addObserver(self, selector: #selector(handleWake(_:)), name: NSWorkspace.screensDidWakeNotification, object: nil)

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleScreenParamsChanged(_:)),
      name: NSApplication.didChangeScreenParametersNotification,
      object: nil
    )
  }

  @objc private func handleIMEEvent(_ notification: Notification) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      let info = notification.userInfo
      if let group = info?["group"] as? Int {
        self.activeGroup = min(2, max(0, group))
      } else if let groupNum = info?["group"] as? NSNumber {
        self.activeGroup = min(2, max(0, groupNum.intValue))
      }

      guard !self.isPaused, self.config.imeLinkEnabled else { return }
      self.lastActivityTime = Date()
      let eventName = info?["event"] as? String ?? ""

      // 鼠标正在拖拽 / 长按炸毛 / 右键时，仅更新 activeGroup，不粗暴打断鼠标交互
      if self.state == .drag || self.state == .leftHold || self.state == .rightDown {
        return
      }

      switch eventName {
      case "lang_switch":
        let newASCII: Bool
        if let b = info?["asciiMode"] as? Bool {
          newASCII = b
        } else if let n = info?["asciiMode"] as? NSNumber {
          newASCII = n.boolValue
        } else {
          return
        }
        let shouldAnimate: Bool
        if let a = info?["animate"] as? Bool {
          shouldAnimate = a
        } else if let n = info?["animate"] as? NSNumber {
          shouldAnimate = n.boolValue
        } else {
          shouldAnimate = false
        }
        self.applyLanguageSwitch(toEnglish: newASCII, animate: shouldAnimate)
      case "pop_red", "pop_yellow", "pop_green", "slider_next", "slider_prev":
        self.enterState(.imeAction(eventName), forceRestart: true)
      case "preheat":
        if case .imeAction = self.state {
          // 正在播弹吐司/滑块动画时，等它播完自动落入新的 activeGroup 预热态
        } else if case .langSwitch = self.state {
          // 正在播中英变身/切换提示时，等它播完自动落入新状态
        } else {
          self.enterState(.normal, forceRestart: true)
        }
      default:
        break
      }
    }
  }

  /// 处理中/英文状态切换：
  /// - 绝不排队：若用户在极短时间内连续按 Shift 切换多次，立刻打断前一次动画，直接从当前视觉色切向最新目标色；
  /// - 不同配色：播放 0.42s 轴向压缩旋转 + 白黄绿尖梭闪电变身（switch_transform）；
  /// - 相同配色：播放 0.33s 竖耳弹跳 + 星芒眼 + 青金光环快切提示（switch_pulse）。
  private func applyLanguageSwitch(toEnglish: Bool, animate: Bool) {
    let oldAppearance = activeAppearance
    let changed = (isEnglishMode != toEnglish)
    isEnglishMode = toEnglish
    let newAppearance = activeAppearance
    assets.setCurrentAppearance(newAppearance)

    if !animate {
      if changed, state == .normal {
        enterState(.normal, forceRestart: true)
      }
      return
    }

    if assets.supportsModularRecolor, oldAppearance != newAppearance, assets.hasOptionalClip("switch_transform") {
      enterState(.langSwitch(clipId: "switch_transform", from: oldAppearance, to: newAppearance), forceRestart: true)
    } else if assets.hasOptionalClip("switch_pulse") {
      enterState(.langSwitch(clipId: "switch_pulse", from: newAppearance, to: newAppearance), forceRestart: true)
    } else {
      enterState(.normal, forceRestart: true)
    }
  }

  @objc private func handleConfigChanged(_: Notification) {
    DispatchQueue.main.async { [weak self] in
      self?.reloadConfig()
    }
  }

  @objc private func handleCommand(_ notification: Notification) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      let cmd = notification.userInfo?["command"] as? String ?? ""
      switch cmd {
      case "quit":
        self.stop()
        NSApp.terminate(nil)
      case "playClip":
        guard !self.isPaused else { return }
        self.lastActivityTime = Date()
        let clip = notification.userInfo?["clip"] as? String ?? "randomIdle"
        if clip == "randomIdle" {
          self.triggerRandomIdle()
        } else if clip == "previewLangSwitch" {
          self.applyLanguageSwitch(toEnglish: !self.isEnglishMode, animate: true)
        } else if clip == "setLangZH" {
          self.applyLanguageSwitch(toEnglish: false, animate: false)
        } else if clip == "setLangEN" {
          self.applyLanguageSwitch(toEnglish: true, animate: false)
        } else if clip.hasPrefix("idle_") {
          self.enterState(.idle(clip), forceRestart: true)
        } else {
          self.enterState(.imeAction(clip), forceRestart: true)
        }
      default:
        break
      }
    }
  }

  @objc private func handleScreenLocked(_: Notification) {
    DispatchQueue.main.async { [weak self] in self?.pauseForPowerSaving() }
  }

  @objc private func handleScreenUnlocked(_: Notification) {
    DispatchQueue.main.async { [weak self] in self?.resumeFromPowerSaving() }
  }

  @objc private func handleSleep(_: Notification) {
    DispatchQueue.main.async { [weak self] in self?.pauseForPowerSaving() }
  }

  @objc private func handleWake(_: Notification) {
    DispatchQueue.main.async { [weak self] in self?.resumeFromPowerSaving() }
  }

  @objc private func handleScreenParamsChanged(_: Notification) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.reposition(for: NSEvent.mouseLocation, force: true)
    }
  }

  private func pauseForPowerSaving() {
    guard !isPaused else { return }
    isPaused = true
    cancelLeftHoldTimer()
    stopFrameTimer()
    stopIdleScheduler()
    assets.purgeTransientMemory()
  }

  private func resumeFromPowerSaving() {
    guard isPaused else { return }
    isPaused = false
    leftButtonDown = false
    lastActivityTime = Date()
    reposition(for: NSEvent.mouseLocation, force: true)
    window.orderFrontRegardless()
    startIdleScheduler()
    enterState(.normal, forceRestart: true)
  }

  private func scheduleNextHourRefresh() {
    hourTimer?.invalidate()
    let cal = Calendar.current
    guard let nextHour = cal.nextDate(
      after: Date(),
      matching: DateComponents(minute: 0, second: 1),
      matchingPolicy: .nextTime
    ) else { return }
    let timer = Timer(fire: nextHour, interval: 0, repeats: false) { [weak self] _ in
      guard let self else { return }
      if self.state == .normal {
        self.enterState(.normal, forceRestart: true)
      }
      self.scheduleNextHourRefresh()
    }
    RunLoop.main.add(timer, forMode: .common)
    hourTimer = timer
  }
}
