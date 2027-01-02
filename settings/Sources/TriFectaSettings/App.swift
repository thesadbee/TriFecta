//
//  TriFecta 设置窗口入口：使用 macOS 原生窗口标题栏（原生关闭/最小化/全屏按钮）、
//  原生统一工具栏与系统级 Space/全屏管理。
//
import SwiftUI
import AppKit
import TriFectaSettingsCore

final class SettingsAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  static let showNotificationName = Notification.Name("TriFectaSettingsShowNotification")
  static let openOnboardingNotificationName = Notification.Name("TriFectaSettingsOpenOnboardingNotification")

  private weak var mainWindow: NSWindow?
  var onRequestedShow: (() -> Void)?
  var onRequestedOnboarding: ((Bool) -> Void)?

  func applicationDidFinishLaunching(_ notification: Notification) {
    // 窗口展示期间切回 .regular 以启用完整的原生全屏/平铺按钮与菜单栏；
    // 关闭窗口隐藏后退回 .accessory 保持常驻温热、不占程序坞。
    NSApp.setActivationPolicy(.regular)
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

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    // 若正在全屏，先退出全屏再隐藏，避免留下空白全屏 Space
    if sender.styleMask.contains(.fullScreen) {
      sender.toggleFullScreen(nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        sender.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
      }
      return false
    }
    sender.orderOut(nil)
    NSApp.setActivationPolicy(.accessory)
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

  /// 绑定并唤起原生主设置窗口，完整保留系统原生红/黄/绿窗口按钮与全屏能力。
  func presentMainWindow() {
    if NSApp.activationPolicy() != .regular {
      NSApp.setActivationPolicy(.regular)
    }
    guard let window = locateMainWindow() else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
        self?.presentMainWindow()
      }
      return
    }
    configure(window)
    if window.isMiniaturized {
      window.deminiaturize(nil)
    }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  private func configure(_ window: NSWindow) {
    if mainWindow !== window {
      mainWindow = window
      window.isReleasedWhenClosed = false
      window.delegate = self
      window.minSize = NSSize(width: WindowMetrics.minWidth, height: WindowMetrics.minHeight)
      window.tabbingMode = .disallowed
      // 保留原生全屏主窗口能力（绿色全屏按钮及窗口平铺菜单均原生可用）
      var behavior = window.collectionBehavior
      behavior.remove(.fullScreenAuxiliary)
      behavior.remove(.canJoinAllSpaces)
      behavior.insert(.fullScreenPrimary)
      behavior.insert(.moveToActiveSpace)
      window.collectionBehavior = behavior
    }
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
    WindowGroup("TriFecta 设置") {
      ContentView()
        .environmentObject(state)
        .environmentObject(themeManager)
        .environment(\.appTheme, themeManager.theme)
        .preferredColorScheme(themeManager.preferredColorScheme)
        .tint(themeManager.tintColor)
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
    .windowStyle(.automatic)
    .windowToolbarStyle(.unified(showsTitle: true))
    .defaultSize(width: 920, height: 660)
    .commands {
      CommandGroup(replacing: .saveItem) {
        Button("保存并应用") { state.save() }
          .keyboardShortcut("s", modifiers: .command)
          .disabled(!state.isDirty || state.status == .deploying)
      }
      CommandGroup(after: .saveItem) {
        Button("放弃修改") { state.discardChanges() }
          .disabled(!state.isDirty)
      }
    }
  }
}
