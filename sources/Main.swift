//
//  Main.swift
//  Squirrel
//
//  Created by Leo Liu on 5/10/24.
//

import Foundation
import InputMethodKit

@main
struct SquirrelApp {
  static let userDir = if let pwuid = getpwuid(getuid()) {
    URL(fileURLWithFileSystemRepresentation: pwuid.pointee.pw_dir, isDirectory: true, relativeTo: nil).appending(components: "Library", "Rime")
  } else {
    try! FileManager.default.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: false).appendingPathComponent("Rime", isDirectory: true)
  }
  static let appDir = "/Library/Input Methods/Squirrel.app".withCString { dir in
    URL(fileURLWithFileSystemRepresentation: dir, isDirectory: false, relativeTo: nil)
  }
  static let logDir = FileManager.default.temporaryDirectory.appending(component: "rime.squirrel", directoryHint: .isDirectory)

  // swiftlint:disable:next cyclomatic_complexity
  static func main() {
    let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee

    let handled = autoreleasepool {
      let installer = SquirrelInstaller()
      let args = CommandLine.arguments
      if args.count > 1 {
        switch args[1] {
        case "--quit", "--quit-for-update":
          let bundleId = Bundle.main.bundleIdentifier!
          let bundleIds = args[1] == "--quit-for-update"
            ? [bundleId, bundleId + ".settings", bundleId + ".pet"] : [bundleId]
          for id in bundleIds {
            NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
          }
          return true
        case "--reload":
          // Squirrel is a background app, and AppKit suspends distributed-notification delivery to inactive apps;
          // deliverImmediately is required for these notifications to reach Squirrel while it stays in the background
          DistributedNotificationCenter.default().postNotificationName(.init("SquirrelReloadNotification"), object: nil, userInfo: nil, deliverImmediately: true)
          return true
        case "--register-input-source", "--install":
          if installer.register() != noErr { exit(EXIT_FAILURE) }
          return true
        case "--check-registration":
          if !installer.isRegistered() { exit(EXIT_FAILURE) }
          return true
        case "--enable-input-source", "--disable-input-source":
          let values = args.dropFirst(2)
          let modes = values.compactMap { SquirrelInstaller.InputMode(rawValue: $0) }
          guard modes.count == values.count else {
            fputs("Invalid input mode ID\n", stderr)
            exit(EXIT_FAILURE)
          }
          let status = args[1] == "--enable-input-source"
            ? installer.enable(modes: modes) : installer.disable(modes: modes)
          if status != noErr { exit(EXIT_FAILURE) }
          return true
        case "--select-input-source":
          let mode = args.count == 3 ? SquirrelInstaller.InputMode(rawValue: args[2]) : nil
          guard args.count == 2 || (args.count == 3 && mode != nil) else {
            fputs("Expected at most one valid input mode ID\n", stderr)
            exit(EXIT_FAILURE)
          }
          if installer.select(mode: mode) != noErr { exit(EXIT_FAILURE) }
          return true
        case "--build":
          SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_update", comment: ""))
          // 与运行时 setupRime() 保持一致，否则部署会把数据写到当前工作目录
          //（如 SharedSupport/build），而运行时读的是 ~/Library/Rime，导致切到输入法无法打字。
          do {
            try FileManager.default.createDirectory(at: SquirrelApp.userDir, withIntermediateDirectories: true)
          } catch {
            print("Error creating user data directory: \(SquirrelApp.userDir.path())")
          }
          var builderTraits = RimeTraits.rimeStructInit()
          builderTraits.setCString(Bundle.main.sharedSupportPath!, to: \.shared_data_dir)
          builderTraits.setCString(SquirrelApp.userDir.path(), to: \.user_data_dir)
          builderTraits.setCString("Squirrel", to: \.distribution_code_name)
          builderTraits.setCString("rime.squirrel", to: \.app_name)
          rimeAPI.setup(&builderTraits)
          rimeAPI.deployer_initialize(nil)
          _ = rimeAPI.deploy()
          // 同步部署 squirrel.yaml → build/squirrel.yaml，确保导入备份或离线重建后三色模式/外观立即生效
          _ = rimeAPI.deploy_config_file("squirrel.yaml", "config_version")
          return true
        case "--sync":
          DistributedNotificationCenter.default().postNotificationName(.init("SquirrelSyncNotification"), object: nil, userInfo: nil, deliverImmediately: true)
          return true
        case "--ascii":
          DistributedNotificationCenter.default().postNotificationName(.init("SquirrelToggleASCIIModeNotification"), object: "ascii", userInfo: nil, deliverImmediately: true)
          return true
        case "--nascii":
          DistributedNotificationCenter.default().postNotificationName(.init("SquirrelToggleASCIIModeNotification"), object: "nascii", userInfo: nil, deliverImmediately: true)
          return true
        case "--getascii":
          var responseReceived = false
          var asciiStatus = ""
          let observer = DistributedNotificationCenter.default().addObserver(
            forName: .init("SquirrelASCIIModeResponse"),
            object: nil,
            queue: .main
          ) { notification in
            if let status = notification.object as? String {
              asciiStatus = status
              responseReceived = true
            }
          }
          DistributedNotificationCenter.default().postNotificationName(.init("SquirrelGetASCIIModeNotification"), object: nil, userInfo: nil, deliverImmediately: true)
          let timeout = Date().addingTimeInterval(2.0)
          while !responseReceived && Date() < timeout {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
          }
          DistributedNotificationCenter.default().removeObserver(observer)
          if responseReceived {
            print(asciiStatus)
          } else {
            print("nascii")
          }
          return true
        case "--help":
          print(helpDoc)
          return true
        default:
          break
        }
      }
      return false
    }
    if handled {
      return
    }

    autoreleasepool {
      let main = Bundle.main
      let connectionName = main.object(forInfoDictionaryKey: "InputMethodConnectionName") as! String
      _ = IMKServer(name: connectionName, bundleIdentifier: main.bundleIdentifier!)
      let app = NSApplication.shared
      let delegate = SquirrelApplicationDelegate()
      app.delegate = delegate
      app.setActivationPolicy(.accessory)

      // OpenCC uses relative dictionary paths from SharedSupport.
      FileManager.default.changeCurrentDirectoryPath(main.sharedSupportPath!)

      if NSApp.squirrelAppDelegate.problematicLaunchDetected() {
        print("Problematic launch detected!")
        let args = ["Problematic launch detected! Squirrel may be suffering a crash due to improper configuration. Revert previous modifications to see if the problem recurs."]
        let task = Process()
        task.executableURL = "/usr/bin/say".withCString { dir in
          URL(fileURLWithFileSystemRepresentation: dir, isDirectory: false, relativeTo: nil)
        }
        task.arguments = args
        try? task.run()
      } else {
        NSApp.squirrelAppDelegate.setupRime()
        NSApp.squirrelAppDelegate.startRime(fullCheck: false)
        NSApp.squirrelAppDelegate.loadSettings()
        print("Squirrel reporting!")
      }

      app.run()
      print("Squirrel is quitting...")
      rimeAPI.finalize()
    }
    return
  }

  static let helpDoc = """
Supported arguments:
Perform actions:
  --quit                     quit all Squirrel process
  --reload                   deploy
  --sync                     sync user data
  --build                    build all schemas in current directory
  --ascii                    turn on ASCII mode
  --nascii                   turn off ASCII mode
  --getascii                 get current ASCII mode status
Install Squirrel:
  --quit-for-update                    quit Squirrel and bundled settings/pet apps
  --install, --register-input-source    register input source
  --check-registration                 check installed input-source registration
  --enable-input-source [source id...]  input source list optional
  --disable-input-source [source id...] input source list optional
  --select-input-source [source id]     input source optional
"""
}
