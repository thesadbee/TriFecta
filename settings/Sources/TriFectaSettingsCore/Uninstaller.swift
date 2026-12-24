//
//  彻底卸载 TriFecta（Squirrel.app）：
//   1. 通过系统原生管理员授权（osascript with administrator privileges）启动脱离当前 app 的临时脚本；
//   2. 等待设置窗口安全退出后，以登录用户身份禁用输入源、清理 HIToolbox 残留；
//   3. 精准结束 Squirrel 进程、删除系统/用户目录的 Squirrel.app、清除 pkg 收据；
//   4. 扫描并注销 LaunchServices 中所有 im.rime.inputmethod.Squirrel(.settings) 登记路径，根治「幽灵鼠须管」；
//   5. 清理偏好设置与缓存，按用户选择决定是否删除 ~/Library/Rime，最后刷新系统输入法服务并弹完成提示。
//
import Foundation

public struct UninstallOptions: Equatable {
  public var loginUser: String
  public var userHome: URL
  public var systemAppURL: URL
  public var userAppURL: URL
  public var userDataURL: URL
  public var removeUserData: Bool
  public var settingsPID: Int32?
  public var showCompletionDialog: Bool

  public init(
    loginUser: String,
    userHome: URL,
    systemAppURL: URL = URL(fileURLWithPath: "/Library/Input Methods/Squirrel.app", isDirectory: true),
    userAppURL: URL? = nil,
    userDataURL: URL? = nil,
    removeUserData: Bool = false,
    settingsPID: Int32? = nil,
    showCompletionDialog: Bool = true
  ) {
    self.loginUser = loginUser
    self.userHome = userHome
    self.systemAppURL = systemAppURL
    self.userAppURL = userAppURL ?? userHome
      .appendingPathComponent("Library", isDirectory: true)
      .appendingPathComponent("Input Methods", isDirectory: true)
      .appendingPathComponent("Squirrel.app", isDirectory: true)
    self.userDataURL = userDataURL ?? userHome
      .appendingPathComponent("Library", isDirectory: true)
      .appendingPathComponent("Rime", isDirectory: true)
    self.removeUserData = removeUserData
    self.settingsPID = settingsPID
    self.showCompletionDialog = showCompletionDialog
  }

  public static func current(
    paths: ConfigPaths = .autodetect(),
    removeUserData: Bool = false,
    showCompletionDialog: Bool = true
  ) -> UninstallOptions {
    let home = FileManager.default.homeDirectoryForCurrentUser
    return UninstallOptions(
      loginUser: NSUserName(),
      userHome: home,
      systemAppURL: paths.imeAppURL,
      userAppURL: home
        .appendingPathComponent("Library", isDirectory: true)
        .appendingPathComponent("Input Methods", isDirectory: true)
        .appendingPathComponent("Squirrel.app", isDirectory: true),
      userDataURL: paths.userDir,
      removeUserData: removeUserData,
      settingsPID: ProcessInfo.processInfo.processIdentifier,
      showCompletionDialog: showCompletionDialog
    )
  }
}

public enum UninstallLaunchOutcome: Equatable {
  case started
  case cancelled
}

public enum UninstallError: LocalizedError, Equatable {
  case invalidOptions(String)
  case scriptCreationFailed(String)
  case authorizationFailed(String)

  public var errorDescription: String? {
    switch self {
    case .invalidOptions(let detail):
      return "卸载参数无效：\(detail)"
    case .scriptCreationFailed(let detail):
      return "无法准备卸载脚本：\(detail)"
    case .authorizationFailed(let detail):
      return "管理员授权或启动卸载失败：\(detail)"
    }
  }
}

public enum Uninstaller {
  public static let imeBundleID = Deployer.imeBundleID
  public static let settingsBundleID = "im.rime.inputmethod.Squirrel.settings"
  public static let petBundleID = PetIPC.petBundleID
  public static let lsregisterPath =
    "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

  /// POSIX sh 安全单引号转义。
  public static func shellSingleQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// AppleScript 双引号字符串字面量转义。
  public static func appleScriptEscape(_ value: String) -> String {
    value
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
  }

  /// 解析 `lsregister -dump` 输出中匹配指定 Bundle ID 的所有登记路径（自动剥离尾部 `(0x...)`）。
  public static func parseRegisteredBundlePaths(
    fromDump dump: String,
    bundleIdentifiers: Set<String> = [imeBundleID, settingsBundleID, petBundleID]
  ) -> [String] {
    var result: [String] = []
    var seen = Set<String>()
    var currentID: String?
    var currentPath: String?

    func flush() {
      if let id = currentID, bundleIdentifiers.contains(id),
         let path = currentPath, !path.isEmpty, !seen.contains(path) {
        seen.insert(path)
        result.append(path)
      }
      currentID = nil
      currentPath = nil
    }

    for rawLine in dump.split(separator: "\n", omittingEmptySubsequences: false) {
      let line = String(rawLine)
      if line.hasPrefix("--------------------") {
        flush()
        continue
      }
      if line.hasPrefix("path:") {
        var value = line.dropFirst("path:".count).trimmingCharacters(in: .whitespaces)
        if let hexRange = value.range(of: #"\s+\(0x[0-9a-fA-F]+\)$"#, options: .regularExpression) {
          value.removeSubrange(hexRange)
        }
        currentPath = value
      } else if line.hasPrefix("identifier:") {
        currentID = line.dropFirst("identifier:".count).trimmingCharacters(in: .whitespaces)
      }
    }
    flush()
    return result
  }

  /// 校验参数，防止异常路径（如 `/` 或空用户名）进入删除命令。
  public static func validate(options: UninstallOptions) throws {
    let user = options.loginUser.trimmingCharacters(in: .whitespacesAndNewlines)
    if user.isEmpty || user == "root" {
      throw UninstallError.invalidOptions("无法识别当前登录用户")
    }
    let homePath = options.userHome.standardizedFileURL.path
    if homePath.isEmpty || homePath == "/" {
      throw UninstallError.invalidOptions("用户主目录路径异常")
    }
    let sysApp = options.systemAppURL.standardizedFileURL.path
    if !sysApp.hasSuffix(".app") || sysApp == "/" {
      throw UninstallError.invalidOptions("输入法安装路径异常：\(sysApp)")
    }
    let userData = options.userDataURL.standardizedFileURL.path
    if userData.isEmpty || userData == "/" || userData == homePath {
      throw UninstallError.invalidOptions("用户数据目录路径异常：\(userData)")
    }
  }

  /// 生成清理 com.apple.HIToolbox 残留输入源条目的 JXA 脚本（零第三方/Python 依赖，原生支持 macOS）。
  public static func buildHIToolboxCleanupJXA(
    domain: String = "com.apple.HIToolbox",
    bundleID: String = imeBundleID
  ) -> String {
    let escapedDomain = appleScriptEscape(domain)
    let escapedBundleID = appleScriptEscape(bundleID)
    return """
    ObjC.import("Foundation");
    var bundleID = "\(escapedBundleID)";
    var domain = "\(escapedDomain)";
    var defaults = $.NSUserDefaults.standardUserDefaults;
    var current = defaults.persistentDomainForName(domain);
    if (current && !current.isNil()) {
      var dict = current.mutableCopy;
      var changed = false;
      var abc = $.NSDictionary.dictionaryWithObjectsForKeys(
        $(["Keyboard Layout", 252, "ABC"]),
        $(["InputSourceKind", "KeyboardLayout ID", "KeyboardLayout Name"])
      );

      function filterArray(key) {
        var arr = dict.objectForKey(key);
        if (!arr || arr.isNil()) return null;
        var out = $.NSMutableArray.array;
        var count = Number(arr.count);
        for (var i = 0; i < count; i++) {
          var item = arr.objectAtIndex(i);
          var bid = item.objectForKey("Bundle ID");
          if (bid && !bid.isNil() && ObjC.unwrap(bid) === bundleID) {
            changed = true;
          } else {
            out.addObject(item);
          }
        }
        return out;
      }

      var enabled = filterArray("AppleEnabledInputSources");
      if (enabled) {
        var hasKeyboard = false;
        var enabledCount = Number(enabled.count);
        for (var i = 0; i < enabledCount; i++) {
          var kind = enabled.objectAtIndex(i).objectForKey("InputSourceKind");
          var k = kind && !kind.isNil() ? ObjC.unwrap(kind) : "";
          if (k === "Keyboard Layout" || k === "Input Mode") {
            hasKeyboard = true;
            break;
          }
        }
        if (!hasKeyboard) {
          enabled.insertObjectAtIndex(abc, 0);
          changed = true;
        }
        dict.setObjectForKey(enabled, "AppleEnabledInputSources");
      }

      var selected = filterArray("AppleSelectedInputSources");
      if (selected) {
        if (Number(selected.count) === 0) {
          var fallback = abc;
          if (enabled) {
            var enabledLen = Number(enabled.count);
            for (var j = 0; j < enabledLen; j++) {
              var item = enabled.objectAtIndex(j);
              var kind = item.objectForKey("InputSourceKind");
              if (kind && !kind.isNil() && ObjC.unwrap(kind) === "Keyboard Layout") {
                fallback = item;
                break;
              }
            }
          }
          selected.addObject(fallback);
          changed = true;
        }
        dict.setObjectForKey(selected, "AppleSelectedInputSources");
      }

      var history = filterArray("AppleInputSourceHistory");
      if (history) {
        dict.setObjectForKey(history, "AppleInputSourceHistory");
      }

      if (changed) {
        defaults.setPersistentDomainForName(dict, domain);
        defaults.synchronize;
      }
    }
    """
  }

  /// 生成脱离设置窗口运行的独立卸载脚本（执行完毕后通过 EXIT trap 自删）。
  public static func buildWorkerScript(
    options: UninstallOptions,
    workDir: URL,
    logURL: URL
  ) -> String {
    let loginUser = shellSingleQuote(options.loginUser)
    let userHome = shellSingleQuote(options.userHome.standardizedFileURL.path)
    let systemApp = shellSingleQuote(options.systemAppURL.standardizedFileURL.path)
    let userApp = shellSingleQuote(options.userAppURL.standardizedFileURL.path)
    let userData = shellSingleQuote(options.userDataURL.standardizedFileURL.path)
    let workDirPath = shellSingleQuote(workDir.standardizedFileURL.path)
    let logPath = shellSingleQuote(logURL.standardizedFileURL.path)
    let lsreg = shellSingleQuote(lsregisterPath)
    let imeID = shellSingleQuote(imeBundleID)
    let settingsID = shellSingleQuote(settingsBundleID)
    let petID = shellSingleQuote(petBundleID)
    let pidValue = options.settingsPID.map(String.init) ?? ""
    let removeDataFlag = options.removeUserData ? "1" : "0"
    let showDialogFlag = options.showCompletionDialog ? "1" : "0"
    let hitoolboxJXA = buildHIToolboxCleanupJXA()

    return """
    #!/bin/bash
    set -u

    LOGIN_USER=\(loginUser)
    LOGIN_UID="$(/usr/bin/id -u "$LOGIN_USER" 2>/dev/null || true)"
    USER_HOME=\(userHome)
    SYSTEM_APP=\(systemApp)
    USER_APP=\(userApp)
    USER_DATA=\(userData)
    REMOVE_USER_DATA=\(removeDataFlag)
    SETTINGS_PID=\(shellSingleQuote(pidValue))
    SHOW_DIALOG=\(showDialogFlag)
    WORK_DIR=\(workDirPath)
    LOG_FILE=\(logPath)
    LSREG=\(lsreg)
    IME_BUNDLE_ID=\(imeID)
    SETTINGS_BUNDLE_ID=\(settingsID)
    PET_BUNDLE_ID=\(petID)

    cleanup_self() {
      /bin/rm -rf "$WORK_DIR" >/dev/null 2>&1 || true
    }
    trap cleanup_self EXIT

    run_as_user() {
      if [ "$(/usr/bin/id -u)" -eq 0 ] && [ -n "$LOGIN_USER" ] && [ "$LOGIN_USER" != "root" ]; then
        if [ -n "$LOGIN_UID" ] && /bin/launchctl asuser "$LOGIN_UID" /usr/bin/true >/dev/null 2>&1; then
          /bin/launchctl asuser "$LOGIN_UID" /usr/bin/sudo -u "$LOGIN_USER" -H "$@"
        else
          /usr/bin/sudo -u "$LOGIN_USER" -H "$@"
        fi
      else
        "$@"
      fi
    }

    echo "=== TriFecta Uninstall Started: $(/bin/date) ==="

    # 1. 等待 TriFectaSettings 设置窗口自行退出，避免持有已删 bundle 句柄
    if [ -n "$SETTINGS_PID" ]; then
      for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        if ! /bin/kill -0 "$SETTINGS_PID" >/dev/null 2>&1; then
          break
        fi
        /bin/sleep 0.2
      done
      if /bin/kill -0 "$SETTINGS_PID" >/dev/null 2>&1; then
        /bin/kill -TERM "$SETTINGS_PID" >/dev/null 2>&1 || true
        /bin/sleep 0.4
      fi
    fi

    # 2. 先以登录用户身份禁用输入源（必须在删除 Squirrel.app 之前）
    for app_path in "$SYSTEM_APP" "$USER_APP"; do
      if [ -x "$app_path/Contents/MacOS/Squirrel" ]; then
        echo "Disabling input source via $app_path"
        run_as_user "$app_path/Contents/MacOS/Squirrel" --disable-input-source || true
      fi
    done

    # 3. 清理 com.apple.HIToolbox 中残留的 Squirrel 输入源条目，防止 HIToolbox 自动拉起输入法
    echo "Cleaning HIToolbox input source entries"
    run_as_user /usr/bin/osascript -l JavaScript <<'JXA' || true
    \(hitoolboxJXA)
    JXA

    # 4. 精准终止 Squirrel、TriFectaSettings 与 TriFectaPet 进程
    echo "Stopping Squirrel, TriFectaSettings and TriFectaPet processes"
    /usr/bin/pkill -x Squirrel >/dev/null 2>&1 || true
    /usr/bin/pkill -x TriFectaSettings >/dev/null 2>&1 || true
    /usr/bin/pkill -x TriFectaPet >/dev/null 2>&1 || true
    /bin/sleep 0.5
    /usr/bin/pkill -9 -x Squirrel >/dev/null 2>&1 || true
    /usr/bin/pkill -9 -x TriFectaSettings >/dev/null 2>&1 || true
    /usr/bin/pkill -9 -x TriFectaPet >/dev/null 2>&1 || true

    # 5. 删除主程序（系统级 + 可能存在的用户级）与 pkg 安装收据
    echo "Removing app bundles"
    if [ -e "$SYSTEM_APP" ]; then
      /bin/rm -rf "$SYSTEM_APP" || true
    fi
    if [ -e "$USER_APP" ]; then
      /bin/rm -rf "$USER_APP" || true
    fi
    /usr/sbin/pkgutil --forget "$IME_BUNDLE_ID" >/dev/null 2>&1 || true

    # 6. 注销 LaunchServices 中所有相关登记路径（彻底消除系统设置里的幽灵「鼠须管」）
    if [ -x "$LSREG" ]; then
      echo "Unregistering LaunchServices entries"
      run_as_user "$LSREG" -u "$SYSTEM_APP" >/dev/null 2>&1 || true
      run_as_user "$LSREG" -u "$SYSTEM_APP/Contents/MacOS/TriFectaSettings.app" >/dev/null 2>&1 || true
      run_as_user "$LSREG" -u "$SYSTEM_APP/Contents/MacOS/TriFectaPet.app" >/dev/null 2>&1 || true
      run_as_user "$LSREG" -u "$USER_APP" >/dev/null 2>&1 || true
      run_as_user "$LSREG" -u "$USER_APP/Contents/MacOS/TriFectaSettings.app" >/dev/null 2>&1 || true
      run_as_user "$LSREG" -u "$USER_APP/Contents/MacOS/TriFectaPet.app" >/dev/null 2>&1 || true

      while IFS= read -r reg_path; do
        if [ -n "$reg_path" ]; then
          echo "  lsregister -u $reg_path"
          run_as_user "$LSREG" -u "$reg_path" >/dev/null 2>&1 || true
        fi
      done < <(run_as_user "$LSREG" -dump 2>/dev/null | /usr/bin/awk -v id1="$IME_BUNDLE_ID" -v id2="$SETTINGS_BUNDLE_ID" -v id3="$PET_BUNDLE_ID" '
        /^-{20,}/ {
          if ((id == id1 || id == id2 || id == id3) && path != "") print path
          id = ""; path = ""
          next
        }
        /^path:[[:space:]]+/ {
          p = $0
          sub(/^path:[[:space:]]+/, "", p)
          sub(/[[:space:]]+\\(0x[0-9a-fA-F]+\\)$/, "", p)
          path = p
        }
        /^identifier:[[:space:]]+/ {
          i = $0
          sub(/^identifier:[[:space:]]+/, "", i)
          sub(/[[:space:]]+$/, "", i)
          id = i
        }
        END {
          if ((id == id1 || id == id2 || id == id3) && path != "") print path
        }
      ')
    fi

    # 7. 清理应用偏好设置与缓存；仅在用户勾选时删除 ~/Library/Rime
    echo "Cleaning preferences and caches"
    /bin/rm -f "$USER_HOME/Library/Preferences/${IME_BUNDLE_ID}.plist" >/dev/null 2>&1 || true
    /bin/rm -f "$USER_HOME/Library/Preferences/${SETTINGS_BUNDLE_ID}.plist" >/dev/null 2>&1 || true
    /bin/rm -f "$USER_HOME/Library/Preferences/${PET_BUNDLE_ID}.plist" >/dev/null 2>&1 || true
    /bin/rm -rf "$USER_HOME/Library/Caches/${IME_BUNDLE_ID}"* >/dev/null 2>&1 || true
    /bin/rm -rf "/tmp/rime.squirrel" >/dev/null 2>&1 || true

    if [ "$REMOVE_USER_DATA" = "1" ] && [ -n "$USER_DATA" ] && [ "$USER_DATA" != "/" ] && [ "$USER_DATA" != "$USER_HOME" ]; then
      echo "Removing user Rime data at $USER_DATA"
      /bin/rm -rf "$USER_DATA" || true
    fi

    # 8. 刷新输入法相关系统服务，让系统设置列表立即更新
    echo "Restarting TextInput agents and SystemUIServer"
    run_as_user /usr/bin/killall TextInputMenuAgent >/dev/null 2>&1 || true
    run_as_user /usr/bin/killall TextInputSwitcher >/dev/null 2>&1 || true
    run_as_user /usr/bin/killall SystemUIServer >/dev/null 2>&1 || true

    # 9. 核验卸载结果并反馈给用户
    FAILED=0
    if [ -e "$SYSTEM_APP" ] || [ -e "$USER_APP" ]; then
      FAILED=1
    fi

    if [ "$FAILED" -eq 0 ]; then
      echo "=== TriFecta Uninstall Succeeded ==="
      if [ "$SHOW_DIALOG" = "1" ]; then
        if [ "$REMOVE_USER_DATA" = "1" ]; then
          MSG=$'TriFecta 已彻底卸载（含个人词库与配置），并已清理系统输入法注册缓存。\n\n若「系统设置」窗口当前正打开，请关闭后重新打开即可看到列表已清空。'
        else
          MSG=$'TriFecta 已彻底卸载，并已清理系统输入法注册缓存。\n\n您的个人词库与配置仍保留在 ~/Library/Rime；若「系统设置」窗口当前正打开，请关闭后重新打开即可看到列表已清空。'
        fi
        run_as_user /usr/bin/osascript - "TriFecta 卸载完成" "$MSG" <<'APPLESCRIPT' >/dev/null 2>&1 || true
    on run argv
      activate
      display dialog (item 2 of argv) with title (item 1 of argv) buttons {"好"} default button 1 with icon note
    end run
    APPLESCRIPT
      fi
      /bin/rm -f "$LOG_FILE" >/dev/null 2>&1 || true
      exit 0
    else
      echo "=== TriFecta Uninstall Failed: app bundle still exists ==="
      if [ "$SHOW_DIALOG" = "1" ]; then
        ERR_MSG="卸载未完全完成，输入法目录仍存在。请查看日志：$LOG_FILE"
        run_as_user /usr/bin/osascript - "TriFecta 卸载失败" "$ERR_MSG" <<'APPLESCRIPT' >/dev/null 2>&1 || true
    on run argv
      activate
      display dialog (item 2 of argv) with title (item 1 of argv) buttons {"好"} default button 1 with icon stop
    end run
    APPLESCRIPT
      fi
      exit 1
    fi
    """
  }

  /// 生成触发系统管理员授权并后台脱离运行卸载脚本的 AppleScript。
  /// 按 Apple TN2065 规范重定向 stdin/stdout/stderr 并在后台运行，确保授权通过后立刻返回，
  /// 让 TriFectaSettings 可以在脚本删除 Squirrel.app 前干净退出。
  public static func buildAuthorizationAppleScript(
    workerScriptURL: URL,
    logURL: URL
  ) -> String {
    let workerPath = shellSingleQuote(workerScriptURL.standardizedFileURL.path)
    let logPath = shellSingleQuote(logURL.standardizedFileURL.path)
    let shellCmd = "/bin/bash \(workerPath) </dev/null >\(logPath) 2>&1 &"
    let escapedCmd = appleScriptEscape(shellCmd)
    let prompt = "TriFecta 需要管理员权限以彻底卸载输入法并清理系统注册。"
    return "do shell script \"\(escapedCmd)\" with administrator privileges with prompt \"\(prompt)\""
  }

  /// 判断 osascript 错误是否为用户点击了授权弹窗的「取消」。
  public static func isUserCancellation(exitCode: Int32, stderr: String) -> Bool {
    guard exitCode != 0 else { return false }
    let lower = stderr.lowercased()
    return lower.contains("-128")
      || lower.contains("user canceled")
      || lower.contains("user cancelled")
      || stderr.contains("用户已取消")
  }

  /// 准备独立卸载脚本并请求管理员授权启动。
  /// 返回 `.started` 后调用方应立即退出自身应用（`NSApp.terminate(nil)`）；
  /// 返回 `.cancelled` 说明用户取消了授权弹窗，系统未做任何更改。
  public static func launchUninstall(
    options: UninstallOptions = .current(),
    tempBaseDir: URL = URL(fileURLWithPath: "/tmp", isDirectory: true)
  ) throws -> UninstallLaunchOutcome {
    try validate(options: options)

    let fm = FileManager.default
    let token = UUID().uuidString
    let workDir = tempBaseDir.appendingPathComponent("trifecta-uninstall-\(token)", isDirectory: true)
    let workerURL = workDir.appendingPathComponent("worker.sh")
    let logURL = tempBaseDir.appendingPathComponent("trifecta-uninstall.log")

    do {
      try fm.createDirectory(at: workDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let script = buildWorkerScript(options: options, workDir: workDir, logURL: logURL)
      try script.write(to: workerURL, atomically: true, encoding: .utf8)
      try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: workerURL.path)
    } catch {
      try? fm.removeItem(at: workDir)
      throw UninstallError.scriptCreationFailed(error.localizedDescription)
    }

    let appleScript = buildAuthorizationAppleScript(workerScriptURL: workerURL, logURL: logURL)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-e", appleScript]
    let errPipe = Pipe()
    process.standardOutput = FileHandle.nullDevice
    process.standardError = errPipe

    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      try? fm.removeItem(at: workDir)
      throw UninstallError.authorizationFailed(error.localizedDescription)
    }

    if process.terminationStatus == 0 {
      return .started
    }

    // 授权取消或失败时立即清掉临时目录，不留垃圾
    try? fm.removeItem(at: workDir)
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if isUserCancellation(exitCode: process.terminationStatus, stderr: errText) {
      return .cancelled
    }
    throw UninstallError.authorizationFailed(errText.isEmpty ? "exit \(process.terminationStatus)" : errText)
  }
}
