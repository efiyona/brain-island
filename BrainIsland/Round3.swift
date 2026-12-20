import Carbon.HIToolbox
import SwiftUI
import AppKit
import ApplicationServices
import UserNotifications

// MARK: preferences stored in separate keys (keeps the existing settings blob intact)
struct Prefs: Equatable {
  var selectionHotkey: String = KeyCombo.none.encoded
  var voiceHotkey: String = KeyCombo.none.encoded
  var brainName: String = "המוח"
  var soundOn: Bool = true
  var soundName: String = "Pop"
  var urgentSound: String = "Glass"
  var volume: Double = 0.7
  var banner: Bool = false
  var muted: Bool = false
  var sentProtoVersion: String = ""

  static func load(_ d: UserDefaults) -> Prefs {
    var p = Prefs()
    if let v = d.string(forKey: "bi.selectionHotkey") { p.selectionHotkey = v }
    if let v = d.string(forKey: "bi.voiceHotkey") { p.voiceHotkey = v }
    if let v = d.string(forKey: "bi.brainName"), !v.isEmpty { p.brainName = v }
    if d.object(forKey: "bi.soundOn") != nil { p.soundOn = d.bool(forKey: "bi.soundOn") }
    if let v = d.string(forKey: "bi.soundName") { p.soundName = v }
    if let v = d.string(forKey: "bi.urgentSound") { p.urgentSound = v }
    if d.object(forKey: "bi.volume") != nil { p.volume = d.double(forKey: "bi.volume") }
    p.banner = d.bool(forKey: "bi.banner")
    p.muted = d.bool(forKey: "bi.muted")
    p.sentProtoVersion = d.string(forKey: "bi.sentProtoVersion") ?? ""
    return p
  }
  func save(_ d: UserDefaults) {
    d.set(selectionHotkey, forKey: "bi.selectionHotkey")
    d.set(voiceHotkey, forKey: "bi.voiceHotkey")
    d.set(brainName, forKey: "bi.brainName")
    d.set(soundOn, forKey: "bi.soundOn")
    d.set(soundName, forKey: "bi.soundName")
    d.set(urgentSound, forKey: "bi.urgentSound")
    d.set(volume, forKey: "bi.volume")
    d.set(banner, forKey: "bi.banner")
    d.set(muted, forKey: "bi.muted")
    d.set(sentProtoVersion, forKey: "bi.sentProtoVersion")
  }
}

enum SystemSounds {
  static let none = "ללא"
  static var all: [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? []
    return [none] + names.filter { $0.hasSuffix(".aiff") }.map { ($0 as NSString).deletingPathExtension }.sorted()
  }
  static func play(_ name: String, volume: Double) {
    guard name != none, let s = NSSound(named: NSSound.Name(name)) else { return }
    s.volume = Float(max(0, min(1, volume)))
    s.play()
  }
}

// MARK: protocol version + changelog
enum ProtoInfo {
  static let version = "2.2"
  /// newest first
  static let changelog: [(String, String)] = [
    ("2.2", "כרטיס התקדמות משימה (task) פעיל; דגל urgent לתשובות שחשוב לשים לב אליהן; מגש פעולות לכרטיסים שמחכים לאפי, כולל סגירה עם closed; סנכרון גרסת פרוטוקול עם כפתור עדכון."),
    ("2.1", "id חדש תמיד להודעות שהמוח יוזם; התאמת קבצים לכרטיס לפי שם; תשובה בלי כותרת מצטרפת לשרשור של השאלה; רשימת קודים פעילים בכל setup/upd."),
    ("2.0", "קידומת ⟦ב⟧, id בן 4 תווים, חותמת זמן, שרשורים, 22 ווידג׳טים."),
  ]
  static func parts(_ v: String) -> [Int] { v.split(separator: ".").map { Int($0) ?? 0 } }
  static func newer(_ a: String, than b: String) -> Bool {
    if b.isEmpty { return !a.isEmpty }
    let x = parts(a), y = parts(b)
    for i in 0..<max(x.count, y.count) {
      let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
      if l != r { return l > r }
    }
    return false
  }
  static func since(_ last: String) -> String {
    changelog.filter { newer($0.0, than: last) }.map { "v\($0.0): \($0.1)" }.joined(separator: "\n")
  }
}

// MARK: selected text from any app
enum SelectionGrabber {
  static var trusted: Bool { AXIsProcessTrusted() }
  static func askTrust() {
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(opts)
  }
  static func openAccessibilityPane() {
    if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
  }

  /// Returns (selected text, source app name). Uses Accessibility first, falls back to ⌘C on the pasteboard.
  static func grab(_ done: @escaping (String?, String) -> Void) {
    let app = NSWorkspace.shared.frontmostApplication
    let name = app?.localizedName ?? ""
    if let pid = app?.processIdentifier, trusted {
      let el = AXUIElementCreateApplication(pid)
      var focused: CFTypeRef?
      if AXUIElementCopyAttributeValue(el, kAXFocusedUIElementAttribute as CFString, &focused) == .success, let f = focused {
        var sel: CFTypeRef?
        if AXUIElementCopyAttributeValue(f as! AXUIElement, kAXSelectedTextAttribute as CFString, &sel) == .success,
           let s = sel as? String, !s.isEmpty {
          done(s, name); return
        }
      }
    }
    // fallback: simulate ⌘C (requires Accessibility too)
    guard trusted else { done(nil, name); return }
    let pb = NSPasteboard.general
    let before = pb.changeCount
    let src = CGEventSource(stateID: .combinedSessionState)
    let down = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: true)
    let up = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: false)
    down?.flags = .maskCommand; up?.flags = .maskCommand
    down?.post(tap: .cghidEventTap); up?.post(tap: .cghidEventTap)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
      if pb.changeCount != before, let s = pb.string(forType: .string), !s.isEmpty { done(s, name) }
      else { done(nil, name) }
    }
  }
}

/// macOS Services entry "שלח למוח"
final class ServicesProvider: NSObject {
  @objc func sendToBrain(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
    guard let s = pboard.string(forType: .string), !s.isEmpty else { return }
    let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
    Task { @MainActor in AppModel.shared.prefillQuote(s, source: app) }
  }
}

// MARK: second global hotkey (selected text)
final class SelectionHotKey {
  static let shared = SelectionHotKey()
  private var ref: EventHotKeyRef?
  private var installed = false
  var onPress: (() -> Void)?
  func ensureHandler() {
    guard !installed else { return }
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
      var hk = EventHotKeyID()
      GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
      if hk.id == 2 { DispatchQueue.main.async { SelectionHotKey.shared.onPress?() } }
      else if hk.id == 3 { DispatchQueue.main.async { VoiceHotKey.shared.onPress?() } }
      else { DispatchQueue.main.async { HotKeyManager.shared.onPress?() } }
      return noErr
    }, 1, &spec, nil, nil)
    installed = true
  }
  func register(_ c: KeyCombo) {
    if let r = ref { UnregisterEventHotKey(r); ref = nil }
    guard c != .none else { return }
    ensureHandler()
    if false {
      var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
        var hk = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
        if hk.id == 2 { DispatchQueue.main.async { SelectionHotKey.shared.onPress?() } }
        else if hk.id == 3 { DispatchQueue.main.async { VoiceHotKey.shared.onPress?() } }
        else { DispatchQueue.main.async { HotKeyManager.shared.onPress?() } }
        return noErr
      }, 1, &spec, nil, nil)
      installed = true
    }
    let id = EventHotKeyID(signature: OSType(0x42524E49), id: 2)
    let st = RegisterEventHotKey(c.keyCode, c.mods, id, GetApplicationEventTarget(), 0, &ref)
    Log.info("selection hotkey register status=\(st)")
  }
}

final class VoiceHotKey {
  static let shared = VoiceHotKey()
  private var ref: EventHotKeyRef?
  var onPress: (() -> Void)?
  func register(_ c: KeyCombo) {
    if let r = ref { UnregisterEventHotKey(r); ref = nil }
    guard c != .none else { return }
    // Ensure the shared Carbon hotkey handler is installed (SelectionHotKey installs it once for ids 1,2,3)
    SelectionHotKey.shared.ensureHandler()
    let id = EventHotKeyID(signature: OSType(0x42524E49), id: 3)
    let st = RegisterEventHotKey(c.keyCode, c.mods, id, GetApplicationEventTarget(), 0, &ref)
    Log.info("voice hotkey register status=\(st)")
  }
}

// MARK: banners
enum Banner {
  static func request() {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in Log.info("banner permission=\(ok)") }
  }
  static func post(title: String, body: String) {
    let c = UNMutableNotificationContent()
    c.title = title
    c.body = body
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
  }
}
