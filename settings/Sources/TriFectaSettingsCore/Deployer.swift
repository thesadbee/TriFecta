//
//  保存后让配置立即生效：投递 SquirrelReloadNotification 通知运行中的输入法，
//  未运行时改在 SharedSupport 目录直接跑 `Squirrel --build`。
//
import Foundation
import AppKit

public enum Deployer {
  public static let imeBundleID = "im.rime.inputmethod.Squirrel"

  public static var isIMERunning: Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: imeBundleID).isEmpty
  }

  /// 触发重新部署；返回输入法是否在运行。
  @discardableResult
  public static func reload(paths: ConfigPaths = .autodetect()) -> Bool {
    let running = isIMERunning
    if running {
      DistributedNotificationCenter.default().postNotificationName(
        .init("SquirrelReloadNotification"),
        object: nil,
        userInfo: nil,
        deliverImmediately: true
      )
    } else {
      // 后台重建（不阻塞）
      let process = Process()
      process.executableURL = paths.imeExecutable
      process.arguments = ["--build"]
      process.currentDirectoryURL = paths.sharedSupport
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      try? process.run()
    }
    return running
  }

  /// 同步执行 `Squirrel --build`，等 Rime 完整重新编译（含 build/squirrel.yaml）后返回。
  /// 适用于导入备份包等在输入法停机状态下修改了配置/词典的场景。
  @discardableResult
  public static func buildSync(paths: ConfigPaths = .autodetect()) -> Bool {
    guard FileManager.default.isExecutableFile(atPath: paths.imeExecutable.path) else {
      return false
    }
    let process = Process()
    process.executableURL = paths.imeExecutable
    process.arguments = ["--build"]
    process.currentDirectoryURL = paths.sharedSupport
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
      process.waitUntilExit()
      return process.terminationStatus == 0
    } catch {
      return false
    }
  }

  /// 仅当输入法进程已在运行时投递重新部署通知（让运行中的进程立刻重新 loadSettings）。
  @discardableResult
  public static func notifyReloadIfRunning() -> Bool {
    guard isIMERunning else { return false }
    DistributedNotificationCenter.default().postNotificationName(
      .init("SquirrelReloadNotification"),
      object: nil,
      userInfo: nil,
      deliverImmediately: true
    )
    return true
  }

  /// 结束运行中的输入法进程。
  /// 备份/还原用户词典（*.userdb 目录）需要独占访问，否则 LevelDB 会被锁定。
  @discardableResult
  public static func stopIME() -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
    process.arguments = ["Squirrel"]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      return false
    }
    // 给 LevelDB 释放文件锁留一点时间
    Thread.sleep(forTimeInterval: 0.6)
    return true
  }

  /// 同步用户数据：复用输入法监听的通知（等价 Squirrel --sync）
  public static func syncUserData() {
    DistributedNotificationCenter.default().postNotificationName(
      .init("SquirrelSyncNotification"),
      object: nil,
      userInfo: nil,
      deliverImmediately: true
    )
  }
}
