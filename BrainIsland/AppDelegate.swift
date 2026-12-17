import Combine
import AppKit
import SwiftUI

final class ClosureMenuItem: NSMenuItem {
  var handler: (() -> Void)?
  convenience init(_ title: String, key: String = "", enabled: Bool = true, handler: @escaping () -> Void) {
    self.init(title: title, action: #selector(fire), keyEquivalent: key)
    self.target = self
    self.handler = handler
    self.isEnabled = enabled
  }
  @objc func fire() { handler?() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let model = AppModel.shared
  var island: IslandController?
  var statusItem: NSStatusItem?
  var settingsWindow: NSWindow?
  var updateBag = Set<AnyCancellable>()
  let services = ServicesProvider()

  func applicationDidFinishLaunching(_ notification: Notification) {
    if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
    model.onSettingsRequest = { [weak self] in self?.openSettings() }
    model.onHotkeyChange = { [weak self] in self?.applyHotkey() }
    model.start()
    UpdateChecker.shared.start()
    DebugChannel.shared.start()
    UpdateChecker.shared.$available.sink { u in Task { @MainActor in AppModel.shared.updateAvailable = u != nil } }.store(in: &updateBag)
    island = IslandController(model: model)
    setupStatusItem()
    HotKeyManager.shared.onPress = { [weak self] in self?.hotkey() }
    applyHotkey()
    SelectionHotKey.shared.onPress = { [weak self] in self?.model.grabSelection() }
    SelectionHotKey.shared.register(comboForSetting(model.prefs.selectionHotkey))
    NSApp.servicesProvider = services
    NSUpdateDynamicServices()
    if model.settings.chatIdentifier.isEmpty || !model.health.dbOK {
      model.settingsPage = model.health.dbOK ? .chat : .permissions
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.openSettings() }
    }
  }

  func applyHotkey() {
    HotKeyManager.shared.register(comboForSetting(model.settings.hotkey).preset)
  }

  func hotkey() {
    if model.mode == .expanded { model.collapse() } else { model.expand() }
  }

  func setupStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let img = NSImage(systemSymbolName: "brain", accessibilityDescription: "המוח")
    img?.isTemplate = true
    item.button?.image = img
    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
    statusItem = item
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    menu.addItem(ClosureMenuItem("● " + model.health.summary, enabled: false) {})
    menu.addItem(.separator())
    let hk = model.hotkeyLabel.map { "  (\($0))" } ?? ""
    menu.addItem(ClosureMenuItem("פתח את האי" + hk) { [weak self] in self?.model.expand() })
    if model.health.connected {
      menu.addItem(ClosureMenuItem("שלח פינג למוח") { [weak self] in self?.model.ping() })
    }
    menu.addItem(ClosureMenuItem(model.prefs.muted ? "בטל השתקת התראות" : "השתק התראות") { [weak self] in
      guard let self else { return }
      self.model.prefs.muted.toggle(); self.model.prefsChanged()
    })
    if model.protoUpdatePending {
      menu.addItem(ClosureMenuItem("● יש גרסת פרוטוקול חדשה – צריך לעדכן את " + model.brainName) { [weak self] in
        self?.model.settingsPage = .proto; self?.openSettings()
      })
    }
    if model.updateAvailable {
      menu.addItem(ClosureMenuItem("● עדכון חדש זמין") { [weak self] in self?.model.settingsPage = .general; self?.openSettings() })
    }
    menu.addItem(ClosureMenuItem("הגדרות…", key: ",") { [weak self] in self?.openSettings() })
    menu.addItem(.separator())

    let debug = NSMenu()
    debug.addItem(ClosureMenuItem("הצג את כל הווידג׳טים (דמו)") { [weak self] in self?.model.injectDemo() })
    let single = NSMenu()
    for t in WidgetRegistry.shared.order {
      let title = (WidgetRegistry.shared.spec(t)?.title ?? t) + "  ·  " + t
      single.addItem(ClosureMenuItem(title) { [weak self] in self?.model.injectDemo(types: [t]) })
    }
    let singleItem = NSMenuItem(title: "ווידג׳ט בודד (דמו)", action: nil, keyEquivalent: "")
    singleItem.submenu = single
    debug.addItem(singleItem)
    debug.addItem(ClosureMenuItem("הדמיית סטטוסים") { [weak self] in self?.model.injectStatusDemo() })
    debug.addItem(ClosureMenuItem("הדמיית הצצה לתשובה") { [weak self] in self?.model.injectPeekDemo(interactive: false) })
    debug.addItem(ClosureMenuItem("הדמיית הצצה לשאלה") { [weak self] in self?.model.injectPeekDemo(interactive: true) })
    debug.addItem(ClosureMenuItem("הדמיית תשובה לא תקינה") { [weak self] in self?.model.injectMalformedDemo() })
    debug.addItem(.separator())
    debug.addItem(ClosureMenuItem("נקה תצוגה וטען מחדש") { [weak self] in self?.model.clearLocal() })
    debug.addItem(ClosureMenuItem("פתח את יומן הדיבאג") { [weak self] in
      self?.model.settingsPage = .log
      self?.openSettings()
    })
    let debugItem = NSMenuItem(title: "דיבאג", action: nil, keyEquivalent: "")
    debugItem.submenu = debug
    menu.addItem(debugItem)
    menu.addItem(.separator())
    menu.addItem(ClosureMenuItem("צא מהמוח", key: "q") { NSApp.terminate(nil) })
  }

  func openSettings() {
    if settingsWindow == nil {
      let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 640), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
      w.title = "הגדרות – המוח"
      w.isReleasedWhenClosed = false
      w.appearance = NSAppearance(named: .aqua)
      w.contentViewController = NSHostingController(rootView: SettingsView(model: model, log: Log.shared))
      w.center()
      settingsWindow = w
    }
    model.refreshChats()
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow?.makeKeyAndOrderFront(nil)
  }
}
