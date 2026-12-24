#!/bin/bash
#
# TriFecta 彻底卸载脚本（命令行兜底入口，与设置页「一键卸载」保持同源逻辑）
#
# 用法：
#   sudo bash scripts/uninstall.sh                    # 卸载输入法，保留 ~/Library/Rime 词库与配置
#   sudo bash scripts/uninstall.sh --remove-user-data # 同时删除 ~/Library/Rime
#
set -u

REMOVE_USER_DATA=0
for arg in "$@"; do
    case "$arg" in
        --remove-user-data)
            REMOVE_USER_DATA=1
            ;;
        -h|--help)
            echo "用法: sudo bash $0 [--remove-user-data]"
            exit 0
            ;;
        *)
            echo "未知参数: $arg" >&2
            exit 2
            ;;
    esac
done

if [ "$(/usr/bin/id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行此脚本：sudo bash $0" >&2
    exit 1
fi

LOGIN_USER="${SUDO_USER:-$(/usr/bin/stat -f%Su /dev/console 2>/dev/null || true)}"
if [ -z "$LOGIN_USER" ] || [ "$LOGIN_USER" = "root" ]; then
    echo "无法识别当前登录用户，请在图形会话下通过 sudo 运行。" >&2
    exit 1
fi

LOGIN_UID="$(/usr/bin/id -u "$LOGIN_USER")"
USER_HOME="$(/usr/bin/dscl . -read "/Users/$LOGIN_USER" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{print $2}')"
if [ -z "$USER_HOME" ] || [ "$USER_HOME" = "/" ]; then
    USER_HOME="/Users/$LOGIN_USER"
fi

SYSTEM_APP="/Library/Input Methods/Squirrel.app"
USER_APP="$USER_HOME/Library/Input Methods/Squirrel.app"
USER_DATA="$USER_HOME/Library/Rime"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
IME_BUNDLE_ID="im.rime.inputmethod.Squirrel"
SETTINGS_BUNDLE_ID="im.rime.inputmethod.Squirrel.settings"
PET_BUNDLE_ID="im.rime.inputmethod.Squirrel.pet"

run_as_user() {
    if [ -n "$LOGIN_UID" ] && /bin/launchctl asuser "$LOGIN_UID" /usr/bin/true >/dev/null 2>&1; then
        /bin/launchctl asuser "$LOGIN_UID" /usr/bin/sudo -u "$LOGIN_USER" -H "$@"
    else
        /usr/bin/sudo -u "$LOGIN_USER" -H "$@"
    fi
}

echo ">>> 1. 以用户 ${LOGIN_USER} 身份禁用输入源"
for app_path in "$SYSTEM_APP" "$USER_APP"; do
    if [ -x "$app_path/Contents/MacOS/Squirrel" ]; then
        run_as_user "$app_path/Contents/MacOS/Squirrel" --disable-input-source || true
    fi
done

echo ">>> 2. 清理 HIToolbox 输入源残留"
run_as_user /usr/bin/osascript -l JavaScript <<'JXA' || true
ObjC.import("Foundation");
var bundleID = "im.rime.inputmethod.Squirrel";
var domain = "com.apple.HIToolbox";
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
      if (k === "Keyboard Layout" || k === "Input Mode") { hasKeyboard = true; break; }
    }
    if (!hasKeyboard) { enabled.insertObjectAtIndex(abc, 0); changed = true; }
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
          if (kind && !kind.isNil() && ObjC.unwrap(kind) === "Keyboard Layout") { fallback = item; break; }
        }
      }
      selected.addObject(fallback);
      changed = true;
    }
    dict.setObjectForKey(selected, "AppleSelectedInputSources");
  }
  var history = filterArray("AppleInputSourceHistory");
  if (history) dict.setObjectForKey(history, "AppleInputSourceHistory");
  if (changed) {
    defaults.setPersistentDomainForName(dict, domain);
    defaults.synchronize;
  }
}
JXA

echo ">>> 3. 结束 Squirrel、TriFectaSettings 与 TriFectaPet 进程"
/usr/bin/pkill -x Squirrel >/dev/null 2>&1 || true
/usr/bin/pkill -x TriFectaSettings >/dev/null 2>&1 || true
/usr/bin/pkill -x TriFectaPet >/dev/null 2>&1 || true
/bin/sleep 0.5
/usr/bin/pkill -9 -x Squirrel >/dev/null 2>&1 || true
/usr/bin/pkill -9 -x TriFectaSettings >/dev/null 2>&1 || true
/usr/bin/pkill -9 -x TriFectaPet >/dev/null 2>&1 || true

echo ">>> 4. 删除输入法本体与 pkg 收据"
/bin/rm -rf "$SYSTEM_APP" "$USER_APP"
/usr/sbin/pkgutil --forget "$IME_BUNDLE_ID" >/dev/null 2>&1 || true

echo ">>> 5. 清理 LaunchServices 注册记录（消除系统设置幽灵项）"
if [ -x "$LSREG" ]; then
    run_as_user "$LSREG" -u "$SYSTEM_APP" >/dev/null 2>&1 || true
    run_as_user "$LSREG" -u "$SYSTEM_APP/Contents/MacOS/TriFectaSettings.app" >/dev/null 2>&1 || true
    run_as_user "$LSREG" -u "$SYSTEM_APP/Contents/MacOS/TriFectaPet.app" >/dev/null 2>&1 || true
    run_as_user "$LSREG" -u "$USER_APP" >/dev/null 2>&1 || true
    run_as_user "$LSREG" -u "$USER_APP/Contents/MacOS/TriFectaSettings.app" >/dev/null 2>&1 || true
    run_as_user "$LSREG" -u "$USER_APP/Contents/MacOS/TriFectaPet.app" >/dev/null 2>&1 || true
    while IFS= read -r reg_path; do
        if [ -n "$reg_path" ]; then
            echo "  注销: $reg_path"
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
            sub(/[[:space:]]+\(0x[0-9a-fA-F]+\)$/, "", p)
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

echo ">>> 6. 清理偏好设置与缓存"
/bin/rm -f "$USER_HOME/Library/Preferences/${IME_BUNDLE_ID}.plist" \
           "$USER_HOME/Library/Preferences/${SETTINGS_BUNDLE_ID}.plist" \
           "$USER_HOME/Library/Preferences/${PET_BUNDLE_ID}.plist"
/bin/rm -rf "$USER_HOME/Library/Caches/${IME_BUNDLE_ID}"* "/tmp/rime.squirrel"

if [ "$REMOVE_USER_DATA" -eq 1 ]; then
    echo ">>> 6b. 删除用户词库与配置 ($USER_DATA)"
    /bin/rm -rf "$USER_DATA"
else
    echo "  (已保留用户词库与配置：$USER_DATA；如需一并删除请加 --remove-user-data)"
fi

echo ">>> 7. 刷新输入法系统服务"
run_as_user /usr/bin/killall TextInputMenuAgent >/dev/null 2>&1 || true
run_as_user /usr/bin/killall TextInputSwitcher >/dev/null 2>&1 || true
run_as_user /usr/bin/killall SystemUIServer >/dev/null 2>&1 || true

echo ">>> 8. 验证"
if [ -e "$SYSTEM_APP" ] || [ -e "$USER_APP" ]; then
    echo "  ✘ 卸载未完成：Squirrel.app 仍存在" >&2
    exit 1
fi
echo "  ✔ TriFecta 已彻底卸载（若「系统设置」窗口正打开，请关闭后重开即可刷新列表）"
