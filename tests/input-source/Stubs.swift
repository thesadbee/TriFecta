import Carbon
import Foundation

final class MockSource: NSObject {
  let id: CFString
  var enabled: Bool
  init(_ id: String, _ enabled: Bool = false) { self.id = id as CFString; self.enabled = enabled }
}
typealias TISInputSource = MockSource
let parentID = "im.rime.inputmethod.Squirrel"
let hansID = parentID + ".Hans"
let hantID = parentID + ".Hant"
var installed = [MockSource(parentID), MockSource(hansID), MockSource(hantID)]
var visibleIDs: Set<String> = []
var registerStatus: OSStatus = noErr
var operationStatus: OSStatus = noErr
var publishEnabled = true

func record(_ action: String, _ source: MockSource? = nil) {
  let name = source.map { ($0.id as String) == parentID ? "parent" : String(($0.id as String).split(separator: ".").last!) }
  print("CALL " + action + (name.map { " " + $0 } ?? ""))
}
func TestTISCreateInputSourceList(_ filter: CFDictionary?, _ all: Bool) -> Unmanaged<CFArray>! {
  guard (filter as NSDictionary?)?[kTISPropertyBundleID as String] as? String == parentID else {
    fputs("Input-source enumeration must not load unrelated bundles\n", stderr)
    exit(3)
  }
  return .passRetained((all ? installed : installed.filter { visibleIDs.contains($0.id as String) }) as CFArray)
}
func TestTISGetInputSourceProperty(_ source: MockSource, _ key: CFString) -> UnsafeMutableRawPointer? {
  if key == kTISPropertyInputSourceID { return Unmanaged.passUnretained(source.id).toOpaque() }
  return Unmanaged.passUnretained(source.enabled ? kCFBooleanTrue! : kCFBooleanFalse!).toOpaque()
}
func TestTISRegisterInputSource(_ url: CFURL) -> OSStatus { record("register"); return registerStatus }
func TestTISEnableInputSource(_ source: MockSource) -> OSStatus {
  record("enable", source)
  if operationStatus != noErr { return operationStatus }
  if source.id as String != parentID && !visibleIDs.contains(parentID) { return OSStatus(paramErr) }
  if publishEnabled { source.enabled = true; visibleIDs.insert(source.id as String) }
  return noErr
}
func TestTISDisableInputSource(_ source: MockSource) -> OSStatus {
  record("disable", source)
  if operationStatus == noErr { visibleIDs.remove(source.id as String) }
  return operationStatus
}
func TestTISSelectInputSource(_ source: MockSource) -> OSStatus { record("select", source); return operationStatus }
func TestTISCopyCurrentKeyboardInputSource() -> Unmanaged<MockSource>! { .passRetained(installed[0]) }
enum SquirrelApp { static let appDir = URL(fileURLWithPath: "/nonexistent-test-only/Squirrel.app") }

final class MockRunningApplication {
  let bundleID: String
  init(_ bundleID: String) { self.bundleID = bundleID }
  static func runningApplications(withBundleIdentifier id: String) -> [MockRunningApplication] {
    [MockRunningApplication(id)]
  }
  func terminate() { print("CALL quit " + bundleID) }
}
