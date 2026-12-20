import SwiftUI
import AppKit
import Carbon.HIToolbox

struct KeyCombo: Equatable {
  var keyCode: UInt32
  var mods: UInt32   // Carbon modifiers
  var label: String

  static let defaultOpen = KeyCombo(keyCode: UInt32(kVK_Space), mods: UInt32(optionKey), label: "⌥ Space")
  static let none = KeyCombo(keyCode: 0, mods: 0, label: "ללא")

  var encoded: String { "\(keyCode):\(mods):\(label)" }
  static func decode(_ s: String?) -> KeyCombo? {
    guard let s else { return nil }
    let p = s.split(separator: ":", maxSplits: 2).map(String.init)
    guard p.count == 3, let k = UInt32(p[0]), let m = UInt32(p[1]) else { return nil }
    return KeyCombo(keyCode: k, mods: m, label: p[2])
  }
  static func carbonMods(_ f: NSEvent.ModifierFlags) -> UInt32 {
    var m = 0
    if f.contains(.command) { m |= cmdKey }
    if f.contains(.option) { m |= optionKey }
    if f.contains(.control) { m |= controlKey }
    if f.contains(.shift) { m |= shiftKey }
    return UInt32(m)
  }
  static func label(_ e: NSEvent) -> String {
    var s = ""
    let f = e.modifierFlags
    if f.contains(.control) { s += "⌃" }
    if f.contains(.option) { s += "⌥" }
    if f.contains(.shift) { s += "⇧" }
    if f.contains(.command) { s += "⌘" }
    let special: [UInt16: String] = [49: "Space", 36: "↩", 48: "⇥", 53: "⎋", 123: "←", 124: "→", 125: "↓", 126: "↑"]
    let key = special[e.keyCode] ?? (e.charactersIgnoringModifiers ?? "").uppercased()
    return (s.isEmpty ? "" : s + " ") + key
  }
  var preset: HotkeyPreset { HotkeyPreset(id: "custom", label: label, keyCode: keyCode, mods: mods) }
}

/// Map legacy preset ids to combos.
func comboForSetting(_ id: String) -> KeyCombo {
  if let c = KeyCombo.decode(id) { return c }
  let p = Hotkeys.preset(id)
  if p.id == "none" { return .none }
  return KeyCombo(keyCode: p.keyCode, mods: p.mods, label: p.label)
}

struct HotkeyRecorder: View {
  let title: String
  @Binding var value: String   // encoded combo or legacy preset id
  var allowNone = true
  var defaultCombo: KeyCombo = .defaultOpen
  @State private var recording = false
  @State private var monitor: Any? = nil

  var combo: KeyCombo { comboForSetting(value) }

  var body: some View {
    HStack(spacing: 10) {
      Text(title).font(.system(size: 13))
      Spacer()
      Button {
        if recording { stop() } else { start() }
      } label: {
        Text(recording ? "לחץ על הקיצור… (⎋ לביטול)" : combo.label)
          .font(.system(size: 12.5, weight: .medium))
          .frame(minWidth: 120)
          .padding(.horizontal, 10).padding(.vertical, 5)
          .background(RoundedRectangle(cornerRadius: 7).fill(recording ? Color.accentColor.opacity(0.15) : Color.black.opacity(0.06)))
          .overlay(RoundedRectangle(cornerRadius: 7).stroke(recording ? Color.accentColor : Color.black.opacity(0.12)))
      }.buttonStyle(.plain)
      if allowNone { Button("נקה") { value = KeyCombo.none.encoded }.disabled(combo == .none) }
      if defaultCombo != .none { Button("ברירת מחדל") { value = defaultCombo.encoded } }
    }
    .onDisappear { stop() }
  }

  func start() {
    recording = true
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
      if e.keyCode == 53 { stop(); return nil }
      let mods = KeyCombo.carbonMods(e.modifierFlags)
      guard mods != 0 || e.keyCode >= 96 else { NSSound.beep(); return nil }
      value = KeyCombo(keyCode: UInt32(e.keyCode), mods: mods, label: KeyCombo.label(e)).encoded
      stop()
      return nil
    }
  }
  func stop() {
    recording = false
    if let m = monitor { NSEvent.removeMonitor(m) }
    monitor = nil
  }
}
