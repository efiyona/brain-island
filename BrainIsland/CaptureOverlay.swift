import AppKit

/// Custom region selection: dimmed overlay fades in, selection rectangle with size readout, crosshair cursor, Esc cancels with fade-out.
@MainActor
final class CaptureOverlay {
  static let shared = CaptureOverlay()
  private var windows: [NSWindow] = []
  private var completion: ((CGRect?) -> Void)?

  func begin(_ done: @escaping (CGRect?) -> Void) {
    guard windows.isEmpty else { return }
    completion = done
    for s in NSScreen.screens {
      let w = OverlayWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
      w.level = .screenSaver
      w.isOpaque = false
      w.backgroundColor = .clear
      w.hasShadow = false
      w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      let v = SelectionView(frame: NSRect(origin: .zero, size: s.frame.size))
      v.onFinish = { [weak self] r in self?.finish(r) }
      w.contentView = v
      w.alphaValue = 0
      w.orderFrontRegardless()
      windows.append(w)
    }
    NSCursor.crosshair.push()
    windows.first?.makeKey()
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.18
      windows.forEach { $0.animator().alphaValue = 1 }
    }
  }

  private func finish(_ rect: CGRect?) {
    NSCursor.pop()
    let ws = windows
    windows = []
    let cb = completion
    completion = nil
    NSAnimationContext.runAnimationGroup({ ctx in
      ctx.duration = 0.16
      ws.forEach { $0.animator().alphaValue = 0 }
    }, completionHandler: {
      ws.forEach { $0.orderOut(nil) }
      cb?(rect)
    })
  }
}

final class OverlayWindow: NSWindow {
  override var canBecomeKey: Bool { true }
}

final class SelectionView: NSView {
  var onFinish: ((CGRect?) -> Void)?
  private var start: NSPoint?
  private var current: NSPoint?

  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

  private var sel: NSRect? {
    guard let a = start, let b = current else { return nil }
    return NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.black.withAlphaComponent(0.32).setFill()
    bounds.fill()
    guard let r = sel, r.width > 1, r.height > 1 else { return }
    NSGraphicsContext.current?.compositingOperation = .clear
    r.fill()
    NSGraphicsContext.current?.compositingOperation = .sourceOver
    NSColor.white.withAlphaComponent(0.9).setStroke()
    let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5))
    p.lineWidth = 1
    p.stroke()
    let label = "\(Int(r.width)) × \(Int(r.height))"
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white]
    let size = (label as NSString).size(withAttributes: attrs)
    var box = NSRect(x: r.minX, y: r.minY - size.height - 10, width: size.width + 12, height: size.height + 6)
    if box.minY < 2 { box.origin.y = r.maxY + 4 }
    NSColor.black.withAlphaComponent(0.75).setFill()
    NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
    (label as NSString).draw(at: NSPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attrs)
  }

  override func mouseDown(with e: NSEvent) { start = convert(e.locationInWindow, from: nil); current = start; needsDisplay = true }
  override func mouseDragged(with e: NSEvent) { current = convert(e.locationInWindow, from: nil); needsDisplay = true }
  override func mouseUp(with e: NSEvent) {
    current = convert(e.locationInWindow, from: nil)
    guard let r = sel, r.width > 4, r.height > 4, let win = window else { onFinish?(nil); return }
    let screenRect = win.convertToScreen(r)
    onFinish?(screenRect)
  }
  override func keyDown(with e: NSEvent) {
    if e.keyCode == 53 { onFinish?(nil) } else { super.keyDown(with: e) }
  }
  override func cancelOperation(_ sender: Any?) { onFinish?(nil) }
}
