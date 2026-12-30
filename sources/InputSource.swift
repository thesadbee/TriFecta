//
//  InputSource.swift
//  Squirrel
//
//  Created by Leo Liu on 5/10/24.
//

import Carbon
import Foundation
import InputMethodKit

final class SquirrelInstaller {
  enum InputMode: String, CaseIterable {
    static let primary = Self.hans
    case hans = "im.rime.inputmethod.Squirrel.Hans"
    case hant = "im.rime.inputmethod.Squirrel.Hant"
  }

  private func loadInputSources(includeAllInstalled: Bool = true) -> [String: TISInputSource]? {
    // Enumerating unrelated installed sources can pollute this process's enabled-source cache.
    let filter = [kTISPropertyBundleID: "im.rime.inputmethod.Squirrel"] as CFDictionary
    guard let list = TISCreateInputSourceList(filter, includeAllInstalled)?.takeRetainedValue() as? [TISInputSource] else {
      return nil
    }
    var sources = [String: TISInputSource]()
    for source in list {
      guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { continue }
      let id = Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
      sources[id] = source
    }
    return sources
  }

  func isRegistered() -> Bool {
    guard let sources = loadInputSources() else { return false }
    let ids = ["im.rime.inputmethod.Squirrel"] + InputMode.allCases.map { $0.rawValue }
    return ids.allSatisfy { sources[$0] != nil }
  }

  func register() -> OSStatus {
    let status = TISRegisterInputSource(SquirrelApp.appDir as CFURL)
    if status != noErr {
      fputs("Input source registration failed: \(status)\n", stderr)
    }
    return status
  }

  func enable(modes: [InputMode] = []) -> OSStatus {
    guard let enabled = loadInputSources(includeAllInstalled: false),
          let installed = loadInputSources() else { return OSStatus(paramErr) }
    let existing = InputMode.allCases.filter { enabled[$0.rawValue] != nil }
    let desired = modes.isEmpty ? (existing.isEmpty ? [.primary] : existing) : modes
    // Enable the parent first, without toggling modes already in the enabled list.
    let ids = ["im.rime.inputmethod.Squirrel"] + desired.map { $0.rawValue }
    for id in ids where enabled[id] == nil {
      guard let source = installed[id] else {
        fputs("Missing input source: \(id)\n", stderr)
        return OSStatus(paramErr)
      }
      let status = TISEnableInputSource(source)
      if status != noErr {
        fputs("Input source enable failed for \(id): \(status)\n", stderr)
        return status
      }
    }
    guard let after = loadInputSources(includeAllInstalled: false),
          ids.allSatisfy({ after[$0] != nil }) else {
      fputs("Input source is not visible after enable\n", stderr)
      return OSStatus(paramErr)
    }
    return noErr
  }

  func select(mode: InputMode? = nil) -> OSStatus {
    let desired = mode ?? .primary
    if mode != nil {
      let status = enable(modes: [desired])
      guard status == noErr else { return status }
    }
    guard let source = loadInputSources(includeAllInstalled: false)?[desired.rawValue] else {
      fputs("Input source is not enabled: \(desired.rawValue)\n", stderr)
      return OSStatus(paramErr)
    }
    let status = TISSelectInputSource(source)
    if status != noErr {
      fputs("Input source selection failed: \(status)\n", stderr)
    }
    return status
  }

  static func currentInputSourceID() -> String? {
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
    return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
  }

  func disable(modes: [InputMode] = []) -> OSStatus {
    guard let enabled = loadInputSources(includeAllInstalled: false) else { return OSStatus(paramErr) }
    let desired = modes.isEmpty ? InputMode.allCases : modes
    for mode in desired {
      guard let source = enabled[mode.rawValue] else { continue }
      let status = TISDisableInputSource(source)
      if status != noErr {
        fputs("Input source disable failed for \(mode.rawValue): \(status)\n", stderr)
        return status
      }
    }
    guard let after = loadInputSources(includeAllInstalled: false),
          desired.allSatisfy({ after[$0.rawValue] == nil }) else { return OSStatus(paramErr) }
    return noErr
  }
}
