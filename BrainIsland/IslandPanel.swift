import AppKit
import SwiftUI
import Combine

final class IslandPanel: NSPanel {
  /// Set by the controller: the collapsed pill never takes keyboard focus.
  var allowKey: () -> Bool = { true }
  override var canBecomeKey: Bool { allowKey() }
  override var canBecomeMain: Bool { false }
}

/// Pass-through hosting view: clicks outside the island content go to the windows below.
final class IslandHostingView: NSHostingView<IslandRootView> {
  private func dragInside(_ sender: NSDraggingInfo) -> Bool {
    let p = convert(sender.draggingLocation, from: nil)
    return islandRect?().insetBy(dx: -10, dy: -10).contains(p) ?? false
  }
  private func dragURLs(_ sender: NSDraggingInfo) -> [URL] {
    (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
  }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard dragInside(sender), !dragURLs(sender).isEmpty else { return [] }
    Task { @MainActor in
      let m = AppModel.shared
      m.dropTargeted = true
      if m.mode == .collapsed { withAnimation(islandSpring) { m.mode = .hover }; m.onModeChange?() }
    }
    return .copy
  }
  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    let inside = dragInside(sender)
    Task { @MainActor in if AppModel.shared.dropTargeted != inside { AppModel.shared.dropTargeted = inside } }
    return inside ? .copy : []
  }
  override func draggingExited(_ sender: NSDraggingInfo?) {
    Task { @MainActor in AppModel.shared.dropTargeted = false }
  }
  override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { dragInside(sender) }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let urls = dragURLs(sender)
    Task { @MainActor in
      let m = AppModel.shared
      m.dropTargeted = false
      for u in urls { m.addDraftFile(u) }
      Log.info("drop received \(urls.count) file(s)")
    }
    return !urls.isEmpty
  }

  var islandRect: (() -> CGRect)?
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    guard let r = islandRect?(), r.contains(local) else { return nil }
    return super.hitTest(point)
  }
}

/// The panel has a FIXED size (large enough for the expanded island). All size changes are animated
/// inside it by SwiftUI, so the window frame never moves and the island stays centered.
@MainActor
final class IslandController {
  let model: AppModel
  let panel: IslandPanel
  let host: IslandHostingView
  private var bag = Set<AnyCancellable>()
  private var clickMonitor: Any?
  private var globalMove: Any?
  private var localMove: Any?
  private var hoverPoll: Timer?
  private var hoverInside = false

  init(model: AppModel) {
    self.model = model
    panel = IslandPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 800), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isFloatingPanel = true
    panel.level = .statusBar
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.isMovable = false
    panel.acceptsMouseMovedEvents = true
    panel.becomesKeyOnlyIfNeeded = false
    host = IslandHostingView(rootView: IslandRootView(model: model))
    host.wantsLayer = true
    host.registerForDraggedTypes([.fileURL, .png, .tiff])
    host.layer?.backgroundColor = NSColor.clear.cgColor
    panel.contentView = host
    panel.allowKey = { [weak self] in self?.model.mode != .collapsed }
    host.islandRect = { [weak self] in self?.islandRectInHost() ?? .zero }
    model.onModeChange = { [weak self] in self?.modeChanged() }
    model.onPositionChange = { [weak self] in self?.placePanel() }
    model.$islandSize.removeDuplicates().sink { [weak self] _ in
      DispatchQueue.main.async { self?.updateMousePassthrough(); self?.logFrame("size") }
    }.store(in: &bag)
    model.$mode.removeDuplicates().sink { [weak self] _ in DispatchQueue.main.async { self?.logFrame("mode") } }.store(in: &bag)
    NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
      .sink { [weak self] _ in self?.placePanel() }.store(in: &bag)
    clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
      Task { @MainActor in
        let m = AppModel.shared
        // outside click closes a pinned hover island (draft is kept in the persistent draft)
        guard m.mode == .hover && m.pinnedOpen, !m.modalOpen else { return }
        m.collapse()
      }
    }
    // Hover: mouse-moved monitors (event driven, no timers while idle) + a slow poll only while hovered,
    // so leaving is detected even if the cursor jumps out.
    globalMove = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { _ in
      Task { @MainActor in IslandController.current?.checkHover() }
    }
    // Safety net: cheap cursor check 5x/s, only compares two points; catches missed mouse-moved events.
    let t = Timer(timeInterval: 0.2, repeats: true) { _ in
      Task { @MainActor in IslandController.current?.checkHover() }
    }
    t.tolerance = 0.1
    RunLoop.main.add(t, forMode: .common)
    safetyTimer = t
    localClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { e in
      let type = e.type
      let win = e.window
      let loc = e.locationInWindow
      let clicks = e.clickCount
      MainActor.assumeIsolated {
        guard let c = IslandController.current else { return }
        Log.d("click \(type == .leftMouseDown ? "down" : "up") inside=\(c.islandScreenRect().contains(NSEvent.mouseLocation)) mode=\(c.model.mode) ignores=\(c.panel.ignoresMouseEvents)")
        if win === c.panel { c.trackClick(type: type, location: loc, clickCount: clicks) }
      }
      return e
    }
    scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { e in
      let win = e.window
      let dy = e.scrollingDeltaY
      let dx = e.scrollingDeltaX
      let phase = e.phase
      let loc = e.locationInWindow
      MainActor.assumeIsolated {
        guard let c = IslandController.current, win === c.panel else { return }
        c.trackScroll(dx: dx, dy: dy, location: loc, began: phase.contains(.began), ended: phase.contains(.ended) || phase.contains(.cancelled))
      }
      return e
    }
    editMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { e in
      var handled = false
      MainActor.assumeIsolated {
        guard let c = IslandController.current, let w = e.window else { return }
        guard w === c.panel || w === FullChatWindow.shared.window else { return }
        handled = c.handleEditShortcut(e)
      }
      return handled ? nil : e
    }
    localMove = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { e in
      Task { @MainActor in IslandController.current?.checkHover() }
      return e
    }
    IslandController.current = self
    placePanel()
    panel.orderFrontRegardless()
  }
  static weak var current: IslandController?
  private var safetyTimer: Timer?
  private var localClick: Any?
  private var editMonitor: Any?
  private var scrollMonitor: Any?
  private var downPoint: NSPoint?
  private var downMode: IslandMode?
  private var scrollAccum: CGFloat = 0

  private var screen: NSScreen { NSScreen.main ?? NSScreen.screens[0] }

  func placePanel() {
    let f = screen.frame
    let vf = screen.visibleFrame
    let w = min(f.width - 20, 760)
    let h = min(vf.height - 4, 860)
    let x: CGFloat
    switch model.settings.position {
    case "left": x = f.minX + 4
    case "right": x = f.maxX - w - 4
    default: x = f.midX - w / 2
    }
    panel.setFrame(NSRect(x: round(x), y: round(vf.maxY - h), width: round(w), height: round(h)), display: true)
    logFrame("place")
  }

  /// Island content rect in host coordinates.
  /// Current island size, never smaller than the collapsed pill (guards against a bad/zero measurement).
  private var islandSizeSafe: CGSize {
    let s = model.islandSize
    if s.width > 20, s.height > 20 { return s }
    return CGSize(width: 150, height: 38)
  }

  private func islandRectInHost() -> CGRect {
    let s = islandSizeSafe
    let b = host.bounds
    let x: CGFloat
    switch model.settings.position {
    case "left": x = 12
    case "right": x = b.maxX - s.width - 12
    default: x = b.midX - s.width / 2
    }
    let y = host.isFlipped ? 6 : b.height - 6 - s.height
    return CGRect(x: x, y: y, width: s.width, height: s.height).insetBy(dx: -4, dy: -4)
  }

  private func islandScreenRect() -> CGRect {
    let r = islandRectInHost()
    let inWindow = host.convert(r, to: nil)
    return panel.convertToScreen(inWindow)
  }

  /// Click-to-expand: in collapsed/hover a click anywhere on the island (except buttons/fields) opens the full chat.
  /// Handled at the AppKit level because hover swaps the collapsed pill (which owns the SwiftUI tap) for the compact view before mouse-up.
  func trackClick(type: NSEvent.EventType, location: NSPoint, clickCount: Int) {
    if type == .leftMouseDown {
      downPoint = location
      downMode = model.mode
      return
    }
    guard type == .leftMouseUp, let d = downPoint else { return }
    let startMode = downMode
    downPoint = nil; downMode = nil
    guard hypot(location.x - d.x, location.y - d.y) < 6 else { return }
    guard model.mode == .collapsed || model.mode == .hover else { return }
    let lp = host.convert(location, from: nil)
    guard islandRectInHost().insetBy(dx: -8, dy: -8).contains(lp) else { Log.d("click-expand skipped (outside island rect)"); return }
    if startMode == .hover || model.mode == .hover {
      // let interactive controls in the compact view keep their own clicks
      var v: NSView? = host.hitTest(host.superview?.convert(location, from: nil) ?? location)
      var chain: [String] = []
      var w = v
      while let cur = w, cur !== host { chain.append(String(describing: Swift.type(of: cur))); w = cur.superview }
      Log.d("click hit chain: " + chain.joined(separator: " < "))
      while let cur = v, cur !== host {
        // the composer text view: a click there places the cursor, don't expand
        if cur is NSControl || cur is NSScroller || cur is SendTextView { Log.d("click-expand skipped (control)"); return }
        let n = String(describing: Swift.type(of: cur))
        if n.contains("Button") || n.contains("TextField") || n.contains("TextEditor") { Log.d("click-expand skipped (\(n))"); return }
        v = cur.superview
      }
    }
    if model.mode == .collapsed {
      Log.info("click-open hover view from collapsed")
      model.openPinned()
    } else {
      // hover view: keep the same shape; a click pins it open
      if !model.pinnedOpen { model.pinnedOpen = true; Log.info("click on hover view: pinned open") }
    }
  }

  /// Trackpad swipe (two-finger scroll) on the collapsed/hover island opens the full chat.
  func trackScroll(dx: CGFloat, dy: CGFloat, location: NSPoint, began: Bool, ended: Bool) {
    if began { scrollAccum = 0 }
    // only a swipe on the collapsed pill opens; scrolling inside the expanded island must scroll the chat
    guard model.mode == .collapsed else { scrollAccum = 0; return }
    guard islandRectInHost().insetBy(dx: -8, dy: -8).contains(host.convert(location, from: nil)) else { return }
    scrollAccum += abs(dy) >= abs(dx) ? dy : dx
    if abs(scrollAccum) > 24 {
      scrollAccum = 0
      Log.info("swipe-open hover view from \(model.mode)")
      if model.mode == .collapsed { model.openPinned() } else { model.pinnedOpen = true }
    }
    if ended { scrollAccum = 0 }
  }

  func islandScreenRectForDebug() -> CGRect { islandScreenRect() }

  func resignIslandKey() {
    // Never orderOut/orderFront here: that made the island blink out for a frame during collapse.
    let wasKey = panel.isKeyWindow
    let hadResponder = panel.firstResponder !== panel && panel.firstResponder != nil
    panel.makeFirstResponder(nil)
    if wasKey || hadResponder || NSApp.isActive {
      KeyReturn.resign(panel)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
      guard let self, self.model.mode == .collapsed else { return }
      if self.panel.firstResponder !== self.panel { self.panel.makeFirstResponder(nil) }
      let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
      Log.info("after collapse key=\(self.panel.isKeyWindow) firstResponder=\(String(describing: type(of: self.panel.firstResponder as Any))) front=\(front)")
    }
  }

  func setIslandHidden(_ hidden: Bool) {
    if hidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
  }

  func focusComposerSoon() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
      guard let self, self.model.mode == .hover, !self.model.fullWindowOpen else { return }
      self.panel.makeKey()
      if let tv = Self.findTextView(self.host) { self.panel.makeFirstResponder(tv) }
    }
  }

  static func findTextView(_ v: NSView) -> NSTextView? {
    if let t = v as? NSTextView { return t }
    for c in v.subviews { if let t = findTextView(c) { return t } }
    return nil
  }

  /// Standard edit shortcuts by physical key code, so they work with the Hebrew layout too.
  func handleEditShortcut(_ e: NSEvent) -> Bool {
    guard e.modifierFlags.contains(.command), !e.modifierFlags.contains(.option), !e.modifierFlags.contains(.control) else { return false }
    let shift = e.modifierFlags.contains(.shift)
    let sel: Selector?
    switch e.keyCode {
    case 0: sel = shift ? nil : #selector(NSText.selectAll(_:))
    case 8: sel = #selector(NSText.copy(_:))
    case 9: sel = #selector(NSText.paste(_:))
    case 7: sel = #selector(NSText.cut(_:))
    case 6: sel = shift ? Selector(("redo:")) : Selector(("undo:"))
    default: sel = nil
    }
    guard let sel else { return false }
    let ok = NSApp.sendAction(sel, to: nil, from: nil)
    Log.d("edit shortcut keyCode=\(e.keyCode) handled=\(ok)")
    return ok
  }

  func checkHover() {
    let inside = islandScreenRect().contains(NSEvent.mouseLocation)
    if inside != hoverInside {
      hoverInside = inside
      Log.d("hover \(inside ? "enter" : "leave") mode=\(model.mode)")
      model.setHover(inside)
      if inside { startPoll() } else { hoverPoll?.invalidate(); hoverPoll = nil }
    }
    updateMousePassthrough()
  }

  private func startPoll() {
    guard hoverPoll == nil else { return }
    hoverPoll = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.checkHover() }
    }
  }

  /// Outside the island the panel ignores clicks (they reach the app underneath).
  func updateMousePassthrough() {
    let inside = islandScreenRect().insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation)
    let ignore = !inside && !model.dropTargeted && model.mode != .expanded
    if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
  }

  func logFrame(_ why: String) {
    let ir = islandScreenRect()
    let sc = screen.frame
    let centerOffset = model.settings.position == "center" ? ir.midX - sc.midX : 0
    Log.d(String(format: "frame(%@) mode=%@ island x=%.1f w=%.1f h=%.1f midX=%.1f screenMidX=%.1f offset=%.1f panel=%@",
                 why, String(describing: model.mode), ir.minX, ir.width, ir.height, ir.midX, sc.midX, centerOffset, NSStringFromRect(panel.frame)))
  }

  private func modeChanged() {
    switch model.mode {
    case .expanded:
      panel.ignoresMouseEvents = false
      panel.makeKey()
    case .collapsed:
      resignIslandKey()
    case .hover:
      // take keyboard focus without activating over the front app (non-activating panel)
      KeyReturn.noteFrontApp()
      panel.makeKey()
      focusComposerSoon()
    }
    updateMousePassthrough()
  }
}

/// Gives keyboard focus back to the previously active app without hiding the panel.
enum KeyReturn {
  static var previousApp: NSRunningApplication?
  static func noteFrontApp() {
    if let a = NSWorkspace.shared.frontmostApplication, a.processIdentifier != ProcessInfo.processInfo.processIdentifier {
      previousApp = a
    }
  }
  static func resign(_ panel: NSPanel) {
    let me = ProcessInfo.processInfo.processIdentifier
    if previousApp == nil || previousApp?.isTerminated == true {
      previousApp = NSWorkspace.shared.runningApplications.first { $0.isActive && $0.processIdentifier != me }
    }
    if NSWorkspace.shared.frontmostApplication?.processIdentifier == me, previousApp == nil {
      previousApp = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }
    }
    // A non-activating panel stops being key once another app is activated; re-activating the
    // app that was in front before the island took focus returns typing there, with no visual blink.
    guard let a = previousApp, !a.isTerminated else { return }
    a.activate(options: [])
  }
}
