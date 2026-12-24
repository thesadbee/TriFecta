//
//  TriFectaPet.app 入口：无 Dock 图标的轻量常驻桌面小宠物进程。
//
import AppKit
import Foundation
import TriFectaSettingsCore

final class PetAppDelegate: NSObject, NSApplicationDelegate {
  private var controller: PetController?

  func applicationDidFinishLaunching(_ notification: Notification) {
    // 单实例保护：已有其他 TriFectaPet 运行时直接退出
    let myPID = ProcessInfo.processInfo.processIdentifier
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: PetIPC.petBundleID)
      .filter { $0.processIdentifier != myPID }
    if !others.isEmpty {
      NSApp.terminate(nil)
      return
    }

    NSApp.setActivationPolicy(.accessory)
    let ctrl = PetController()
    controller = ctrl
    ctrl.start()
  }

  func applicationWillTerminate(_ notification: Notification) {
    controller?.stop()
    controller = nil
  }
}

let app = NSApplication.shared
let delegate = PetAppDelegate()
app.delegate = delegate
app.run()
