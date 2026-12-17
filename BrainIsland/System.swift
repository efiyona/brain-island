import Foundation
import AppKit
import Carbon
import CoreServices
import ServiceManagement

/// Watches chat.db / chat.db-wal with DispatchSource (vnode events) – no tight polling.
final class FileWatcher {
  private var sources: [DispatchSourceFileSystemObject] = []
  private let paths: [String]
  private let onChange: () -> Void
  private var pending: DispatchWorkItem?

  init(paths: [String], onChange: @escaping () -> Void) {
    self.paths = paths
    self.onChange = onChange
  }

  func start() {
    stop()
    for p in paths {
      let fd = open(p, O_EVTONLY)
      guard fd >= 0 else { Log.d("watch: cannot open \((p as NSString).lastPathComponent)"); continue }
      let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .delete, .rename, .link], queue: .main)
      src.setEventHandler { [weak self, weak src] in
        guard let self, let src else { return }
        let ev = src.data
        self.fire()
        if ev.contains(.delete) || ev.contains(.rename) {
          Log.d("watch: \((p as NSString).lastPathComponent) replaced – re-arming")
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.start() }
        }
      }
      src.setCancelHandler { close(fd) }
      src.resume()
      sources.append(src)
    }
    Log.d("watch: armed \(sources.count) file(s)")
  }

  func stop() {
    sources.forEach { $0.cancel() }
    sources.removeAll()
  }

  private func fire() {
    pending?.cancel()
    let w = DispatchWorkItem { [weak self] in self?.onChange() }
    pending = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
  }
}

struct HotkeyPreset: Identifiable, Hashable {
  let id: String
  let label: String
  let keyCode: UInt32
  let mods: UInt32
}

enum Hotkeys {
  static let presets: [HotkeyPreset] = [
    HotkeyPreset(id: "opt-space", label: "⌥ Space", keyCode: UInt32(kVK_Space), mods: UInt32(optionKey)),
    HotkeyPreset(id: "ctrl-opt-space", label: "⌃⌥ Space", keyCode: UInt32(kVK_Space), mods: UInt32(controlKey | optionKey)),
    HotkeyPreset(id: "opt-cmd-b", label: "⌥⌘ B", keyCode: UInt32(kVK_ANSI_B), mods: UInt32(cmdKey | optionKey)),
    HotkeyPreset(id: "ctrl-opt-m", label: "⌃⌥ M", keyCode: UInt32(kVK_ANSI_M), mods: UInt32(controlKey | optionKey)),
    HotkeyPreset(id: "none", label: "ללא קיצור", keyCode: 0, mods: 0),
  ]
  static func preset(_ id: String) -> HotkeyPreset { presets.first { $0.id == id } ?? presets[0] }
}

/// Global hotkey via Carbon RegisterEventHotKey – needs no extra permission.
final class HotKeyManager {
  static let shared = HotKeyManager()
  private var ref: EventHotKeyRef?
  private var installed = false
  var onPress: (() -> Void)?

  @discardableResult
  func register(_ p: HotkeyPreset) -> Bool {
    unregister()
    guard p.id != "none" else { return true }
    if !installed {
      var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
        DispatchQueue.main.async { HotKeyManager.shared.onPress?() }
        return noErr
      }, 1, &spec, nil, nil)
      installed = true
    }
    let hkID = EventHotKeyID(signature: OSType(0x42524E49), id: 1)
    let st = RegisterEventHotKey(p.keyCode, p.mods, hkID, GetApplicationEventTarget(), 0, &ref)
    Log.info("hotkey \(p.id) register status=\(st)")
    return st == noErr
  }

  func unregister() {
    if let r = ref { UnregisterEventHotKey(r) }
    ref = nil
  }
}

enum AutomationState: String { case unknown, granted, denied, notDetermined, notRunning }

enum Automation {
  /// Checks (and optionally asks) the Automation → Messages permission. Blocking – call off main.
  static func status(ask: Bool) -> AutomationState {
    var addr = AEAddressDesc()
    let bid = "com.apple.MobileSMS"
    let err = bid.withCString { AECreateDesc(DescType(typeApplicationBundleID), $0, bid.utf8.count, &addr) }
    guard err == noErr else { return .unknown }
    defer { AEDisposeDesc(&addr) }
    let st = AEDeterminePermissionToAutomateTarget(&addr, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
    switch st {
    case 0: return .granted
    case -1743: return .denied
    case -1744: return .notDetermined
    case -600: return .notRunning
    default: return .unknown
    }
  }
}

enum LoginItem {
  static var enabled: Bool { SMAppService.mainApp.status == .enabled }
  static func set(_ on: Bool) {
    do {
      if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
      Log.info("launch at login → \(on)")
    } catch {
      Log.error("launch at login failed: \(error.localizedDescription)")
    }
  }
}

enum Panes {
  static func open(_ s: String) {
    if let u = URL(string: s) { NSWorkspace.shared.open(u) }
  }
  static let fullDisk = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
  static let automation = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
}

enum DemoAssets {
  static let images: [String] = {
    var out: [String] = []
    for d in ["/System/Library/Desktop Pictures", "/Library/Desktop Pictures"] {
      if let items = try? FileManager.default.contentsOfDirectory(atPath: d) {
        for f in items.sorted() where ["heic", "jpg", "jpeg", "png"].contains((f as NSString).pathExtension.lowercased()) {
          out.append(d + "/" + f)
        }
      }
    }
    return out
  }()
  static func img(_ i: Int) -> String { images.isEmpty ? "" : images[i % images.count] }
  static let audio = "/System/Library/Sounds/Glass.aiff"
}
