import SwiftUI
import AppKit

/// Multiline composer: wraps long text, grows up to ~6 lines, then scrolls. Enter sends, Shift+Enter newline.
struct ComposerTextView: NSViewRepresentable {
  @Binding var text: String
  @Binding var height: CGFloat
  var placeholder: String
  var focusTick: Int
  var onSend: () -> Void
  var onKey: ((NSEvent) -> Bool)? = nil
  var onPasteMedia: (() -> Bool)? = nil

  static let lineH: CGFloat = 18
  static let vPad: CGFloat = 8
  static var minH: CGFloat { lineH + vPad * 2 }
  static var maxH: CGFloat { lineH * 6 + vPad * 2 }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .noBorder
    let tv = SendTextView()
    tv.delegate = context.coordinator
    tv.isRichText = false
    tv.drawsBackground = false
    tv.font = .systemFont(ofSize: 13.5)
    tv.textColor = .labelColor
    tv.insertionPointColor = .labelColor
    tv.isVerticallyResizable = true
    tv.isHorizontallyResizable = false
    tv.textContainerInset = NSSize(width: 6, height: Self.vPad)
    tv.textContainer?.widthTracksTextView = true
    tv.textContainer?.lineBreakMode = .byWordWrapping
    tv.autoresizingMask = [.width]
    tv.allowsUndo = true
    tv.placeholder = placeholder
    tv.onSend = onSend
    tv.onKey = onKey
    tv.onPasteMedia = onPasteMedia
    tv.string = text
    applyDirection(tv)
    scroll.documentView = tv
    context.coordinator.tv = tv
    DispatchQueue.main.async { context.coordinator.recalc() }
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let tv = scroll.documentView as? SendTextView else { return }
    context.coordinator.parent = self
    tv.onSend = onSend
    tv.onKey = onKey
    tv.onPasteMedia = onPasteMedia
    tv.placeholder = placeholder
    if tv.string != text { tv.string = text; applyDirection(tv) }
    if context.coordinator.lastFocus != focusTick {
      context.coordinator.lastFocus = focusTick
      DispatchQueue.main.async {
        guard let w = tv.window else { return }
        if let ip = w as? IslandPanel, !ip.allowKey() { return } // collapsed island must not grab the keyboard
        w.makeFirstResponder(tv)
      }
    }
    DispatchQueue.main.async { context.coordinator.recalc() }
  }

  func applyDirection(_ tv: NSTextView) {
    let rtl = Self.isRTL(tv.string.isEmpty ? placeholder : tv.string)
    tv.alignment = rtl ? .right : .left
    tv.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
  }

  static func isRTL(_ s: String) -> Bool {
    for u in s.unicodeScalars {
      if (0x0590...0x08FF).contains(u.value) { return true }
      if CharacterSet.letters.contains(u) { return false }
    }
    return true
  }

  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: ComposerTextView
    weak var tv: NSTextView?
    var lastFocus = -1
    init(_ p: ComposerTextView) { parent = p }
    func textDidChange(_ n: Notification) {
      guard let tv = tv else { return }
      parent.text = tv.string
      parent.applyDirection(tv)
      recalc()
    }
    func recalc() {
      guard let tv = tv, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
      lm.ensureLayout(for: tc)
      let used = lm.usedRect(for: tc).height
      let h = min(max(used + ComposerTextView.vPad * 2, ComposerTextView.minH), ComposerTextView.maxH)
      if abs(parent.height - h) > 0.5 {
        let b = parent.$height
        DispatchQueue.main.async { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { b.wrappedValue = h } }
      }
      tv.scrollRangeToVisible(tv.selectedRange())
    }
  }
}

final class SendTextView: NSTextView {
  var onSend: (() -> Void)?
  var onKey: ((NSEvent) -> Bool)?
  var onPasteMedia: (() -> Bool)?
  var placeholder = "" { didSet { needsDisplay = true } }

  override func paste(_ sender: Any?) {
    if let onPasteMedia, onPasteMedia() { return }
    super.paste(sender)
  }

  override func keyDown(with e: NSEvent) {
    if let onKey, onKey(e) { return }
    if e.keyCode == 36 || e.keyCode == 76 { // return / enter
      if e.modifierFlags.contains(.shift) { insertNewline(nil) } else { onSend?() }
      return
    }
    super.keyDown(with: e)
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    if string.isEmpty, !placeholder.isEmpty {
      let rtl = ComposerTextView.isRTL(placeholder)
      let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.placeholderTextColor, .font: NSFont.systemFont(ofSize: 13.5)]
      let size = (placeholder as NSString).size(withAttributes: attrs)
      let x = rtl ? bounds.width - size.width - 11 : 11
      (placeholder as NSString).draw(at: NSPoint(x: x, y: textContainerInset.height), withAttributes: attrs)
    }
  }
}
