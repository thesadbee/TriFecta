import Carbon
import Foundation

switch ProcessInfo.processInfo.environment["SCENARIO"]! {
case "registration-error": registerStatus = -50
case "stale-enabled": installed[1].enabled = true
case "parent-disabled": break
case "enable-error": operationStatus = -50
case "missing-source": installed = []
case "partial-registration": installed.removeLast()
case "not-visible-after-enable":
  publishEnabled = false
  visibleIDs = [parentID]
case "preserve-hant": visibleIDs = [parentID, hantID]
case "already-enabled": visibleIDs = [parentID, hansID]
case "disable-error", "select-error":
  visibleIDs = [parentID, hansID]
  operationStatus = -50
default: fatalError("Unknown test scenario")
}
