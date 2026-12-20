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
    installEditMenu()
    model.onHotkeyChange = { [weak self] in self?.applyHotkey() }
    model.start()
    UpdateChecker.shared.start()
    DebugChannel.shared.start()
    UpdateChecker.shared.$available.sink { u in Task { @MainActor in AppModel.shared.updateAvailable = u != nil } }.store(in: &updateBag)
    island = IslandController(model: model)
    SwipeReplyMonitor.shared.start()
    setupStatusItem()
    HotKeyManager.shared.onPress = { [weak self] in self?.hotkey() }
    applyHotkey()
    SelectionHotKey.shared.onPress = { [weak self] in self?.model.grabSelection() }
    SelectionHotKey.shared.register(comboForSetting(model.prefs.selectionHotkey))
    VoiceHotKey.shared.onPress = { [weak self] in self?.model.toggleVoiceFromHotkey() }
    VoiceHotKey.shared.register(comboForSetting(model.prefs.voiceHotkey))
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
    model.toggle()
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
    menu.addItem(ClosureMenuItem("פתח את האי" + hk) { [weak self] in self?.model.openIslandForCompose() })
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
    // Settings live inside the unified full app window (no separate settings window).
    settingsWindow?.orderOut(nil)
    FullChatWindow.shared.show(settings: true)
  }

}

extension AppDelegate {
  /// Standard Edit menu so Cmd+A/C/V/X/Z/Shift+Z work (macOS maps menu equivalents by physical key, Hebrew layout included).
  func installEditMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem(); appItem.submenu = NSMenu(); main.addItem(appItem)
    let editItem = NSMenuItem(title: "עריכה", action: nil, keyEquivalent: "")
    let edit = NSMenu(title: "עריכה")
    edit.addItem(withTitle: "בטל", action: Selector(("undo:")), keyEquivalent: "z")
    let redo = edit.addItem(withTitle: "בצע שוב", action: Selector(("redo:")), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    edit.addItem(.separator())
    edit.addItem(withTitle: "גזור", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "העתק", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "הדבק", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "בחר הכול", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit
    main.addItem(editItem)
    NSApp.mainMenu = main
  }
}
