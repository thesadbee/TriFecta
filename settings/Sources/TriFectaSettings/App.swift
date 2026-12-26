//
//  TriFecta 设置窗口入口与置顶/全屏唤起控制。
//
import SwiftUI
import AppKit
import TriFectaSettingsCore

/// 负责让设置窗口快速复现，并在全屏应用 Space 下也能第一时间浮现到最前方。
final class SettingsAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  static let showNotificationName = Notification.Name("TriFectaSettingsShowNotification")
  static let openOnboardingNotificationName = Notification.Name("TriFectaSettingsOpenOnboardingNotification")

  private weak var mainWindow: NSWindow?
  var onRequestedShow: (() -> Void)?
  var onRequestedOnboarding: ((Bool) -> Void)?

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    DistributedNotificationCenter.default().addObserver(
      self,
      selector: #selector(handleExternalShowRequest),
      name: Self.showNotificationName,
      object: nil,
      suspensionBehavior: .deliverImmediately
    )
    DistributedNotificationCenter.default().addObserver(
      self,
      selector: #selector(handleExternalOnboardingRequest(_:)),
      name: Self.openOnboardingNotificationName,
      object: nil,
      suspensionBehavior: .deliverImmediately
    )
    DispatchQueue.main.async { [weak self] in
      self?.presentMainWindow()
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    DistributedNotificationCenter.default().removeObserver(self)
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    presentMainWindow()
    onRequestedShow?()
    return true
  }

  func applicationDidResignActive(_ notification: Notification) {
    // 失焦时退回普通层级，避免用户切回其它应用后窗口一直盖在上面
    if let window = mainWindow, window.level != .normal {
      window.level = .normal
    }
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    // 仅隐藏而不销毁窗口：保持进程常驻温热，下次从菜单栏点「设置」毫秒级弹出
    sender.level = .normal
    sender.orderOut(nil)
    return false
  }

  @objc private func handleExternalShowRequest() {
    DispatchQueue.main.async { [weak self] in
      self?.presentMainWindow()
      self?.onRequestedShow?()
    }
  }

  @objc private func handleExternalOnboardingRequest(_ notification: Notification) {
    let firstInstall = (notification.userInfo?["firstInstall"] as? Bool) ?? false
    DispatchQueue.main.async { [weak self] in
      self?.presentMainWindow()
      self?.onRequestedOnboarding?(firstInstall)
    }
  }

  /// 绑定主设置窗口并配置 Space / 全屏浮现属性，立即置顶获取焦点。
  func presentMainWindow() {
    guard let window = locateMainWindow() else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
        self?.presentMainWindow()
      }
      return
    }
    configure(window)
    window.deminiaturize(nil)
    // 激活期间临时提升到 .floating + .fullScreenAuxiliary，确保在全屏应用之上立刻可见
    window.level = .floating
    NSApp.activate(ignoringOtherApps: true)
    NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    window.orderFrontRegardless()
    window.makeKeyAndOrderFront(nil)
  }

  private func configure(_ window: NSWindow) {
    if mainWindow !== window {
      mainWindow = window
      window.isReleasedWhenClosed = false
      window.delegate = self
    }
    var behavior = window.collectionBehavior
    // .canJoinAllSpaces 与 .moveToActiveSpace 互斥，先移除再加
    behavior.remove(.canJoinAllSpaces)
    behavior.insert(.moveToActiveSpace)
    behavior.insert(.fullScreenAuxiliary)
    window.collectionBehavior = behavior
  }

  private func locateMainWindow() -> NSWindow? {
    if let w = mainWindow { return w }
    return NSApp.windows.first { w in
      !(w is NSPanel) && w.sheetParent == nil && w.canBecomeMain && w.contentView != nil
    }
  }
}

@main
struct TriFectaSettingsApp: App {
  @NSApplicationDelegateAdaptor(SettingsAppDelegate.self) private var appDelegate
  @StateObject private var state = AppState()
  @StateObject private var themeManager = AppThemeManager()

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environmentObject(state)
        .environmentObject(themeManager)
        .environment(\.appTheme, themeManager.theme)
        .tint(themeManager.theme.accent)
        .frame(minWidth: WindowMetrics.minWidth, minHeight: WindowMetrics.minHeight)
        .onAppear {
          let appState = state
          appDelegate.onRequestedShow = { [weak appState] in
            if appState?.isDirty == false {
              appState?.reloadAsync()
            }
          }
          appDelegate.onRequestedOnboarding = { [weak appState] firstInstall in
            appState?.openOnboarding(firstInstall: firstInstall)
          }
          appDelegate.presentMainWindow()
          state.reloadAsync(force: true)
          let args = CommandLine.arguments
          if args.contains("--onboarding") {
            let isFirst = args.contains("--first-install")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
              state.openOnboarding(firstInstall: isFirst)
            }
          } else if OnboardingStore.shouldAutoPresentFirstInstall(paths: state.repo.paths) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
              state.openOnboarding(firstInstall: true)
            }
          }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
          if !state.isDirty {
            state.reloadAsync()
          }
        }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 920, height: 640)   // 大屏友好：默认窗口更大
    // 可自由缩放：仅受 minWidth/minHeight 约束
    .commands {
      CommandGroup(replacing: .saveItem) {
        Button("保存并应用") { state.save() }
          .keyboardShortcut("s", modifiers: .command)
          .disabled(!state.isDirty)
      }
    }
  }
}
