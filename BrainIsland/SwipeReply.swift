
import AppKit
import SwiftUI

/// Frames (screen coordinates) of replyable bubbles, updated by SwiftUI geometry. Read only on scroll events.
@MainActor
final class BubbleFrameRegistry {
  static let shared = BubbleFrameRegistry()
  var frames: [String: CGRect] = [:]
  func bubble(at screenPoint: NSPoint) -> String? {
    var best: (String, CGFloat)? = nil
    for (id, f) in frames where f.insetBy(dx: -6, dy: -2).contains(screenPoint) {
      if best == nil || f.height < best!.1 { best = (id, f.height) }
    }
    return best?.0
  }
}

struct BubbleFrameReporter: NSViewRepresentable {
  let id: String
  func makeNSView(context: Context) -> ReporterView { let v = ReporterView(); v.id = id; return v }
  func updateNSView(_ v: ReporterView, context: Context) { v.id = id; v.report() }
  static func dismantleNSView(_ v: ReporterView, coordinator: ()) {
    let id = v.id
    MainActor.assumeIsolated { BubbleFrameRegistry.shared.frames[id] = nil }
  }
  final class ReporterView: NSView {
    var id = ""
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); report() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); report() }
    func report() {
      guard let w = window, !id.isEmpty else { return }
      let inWin = convert(bounds, to: nil)
      let screen = w.convertToScreen(inWin)
      let key = id
      DispatchQueue.main.async { BubbleFrameRegistry.shared.frames[key] = screen }
    }
  }
}

/// Two-finger horizontal trackpad swipe over a bubble → reply. Event-driven, no timers.
@MainActor
final class SwipeReplyMonitor {
  static let shared = SwipeReplyMonitor()
  private var monitor: Any?
  private var activeId: String?
  private var accum: CGFloat = 0
  private var horizontal: Bool? = nil
  private var crossed = false
  private let threshold: CGFloat = 40
  private let maxOffset: CGFloat = 56

  func start() {
    guard monitor == nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { e in
      let dx = e.scrollingDeltaX, dy = e.scrollingDeltaY
      let phase = e.phase
      let momentum = e.momentumPhase
      let precise = e.hasPreciseScrollingDeltas
      let win = e.window
      let loc = e.locationInWindow
      let consumed = MainActor.assumeIsolated { () -> Bool in
        SwipeReplyMonitor.shared.handle(dx: dx, dy: dy, phase: phase, momentum: momentum, precise: precise, window: win, location: loc)
      }
      return consumed ? nil : e
    }
  }

  private func rubber(_ x: CGFloat) -> CGFloat {
    let a = abs(x)
    let r = maxOffset * (1 - 1 / (a / maxOffset + 1)) * 1.6
    return (x < 0 ? -1 : 1) * min(r, maxOffset)
  }

  private func handle(dx: CGFloat, dy: CGFloat, phase: NSEvent.Phase, momentum: NSEvent.Phase, precise: Bool, window: NSWindow?, location: NSPoint) -> Bool {
    if phase.isEmpty, momentum.isEmpty { return false } // ignore momentum / legacy wheel without phase
    guard momentum.isEmpty else {
      if activeId != nil, momentum.contains(.ended) || momentum.contains(.cancelled) { finish() }
      return false
    }
    _ = precise
    let m = AppModel.shared
    let inIsland = window === IslandController.current?.panel && m.mode == .hover
    let inFull = FullChatWindow.shared.isOpen && window === FullChatWindow.shared.window
    guard inIsland || inFull, let window else { if activeId != nil && phase.contains(.ended) { finish() }; return false }

    if phase.contains(.began) || phase.contains(.mayBegin) {
      activeId = nil; accum = 0; horizontal = nil; crossed = false
      let screenPt = window.convertPoint(toScreen: location)
      if let id = BubbleFrameRegistry.shared.bubble(at: screenPt),
         let msg = m.messages.first(where: { $0.id == id }), msg.kind == .user || msg.kind == .brain {
        activeId = id
      }
      return false
    }
    guard let id = activeId else { return false }
    if phase.contains(.changed) {
      if horizontal == nil, abs(dx) + abs(dy) > 2 { horizontal = abs(dx) > abs(dy) * 1.2 }
      guard horizontal == true else { return false }
      accum += dx
      m.swipeReplyId = id
      m.swipeReplyX = rubber(accum)
      if !crossed, abs(accum) >= threshold {
        crossed = true
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
      } else if crossed, abs(accum) < threshold * 0.7 {
        crossed = false
      }
      return true
    }
    if phase.contains(.ended) || phase.contains(.cancelled) {
      let wasHorizontal = horizontal == true
      finish()
      return wasHorizontal
    }
    return false
  }

  private func finish() {
    let m = AppModel.shared
    defer { activeId = nil; accum = 0; horizontal = nil; crossed = false }
    guard let id = activeId, horizontal == true else { return }
    if crossed, let msg = m.messages.first(where: { $0.id == id }) {
      m.replyTo = msg
      m.focusTick += 1
      Log.info("swipe-to-reply on bubble")
    }
    withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
      m.swipeReplyX = 0
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if m.swipeReplyX == 0 { m.swipeReplyId = nil } }
  }
}

/// Wraps a message row: sideways offset while swiping + reply icon revealed beside it.
struct SwipeReplyContainer<Content: View>: View {
  @ObservedObject var model: AppModel
  let msg: IslandMessage
  @ViewBuilder var content: Content
  var active: Bool { model.swipeReplyId == msg.id && model.swipeReplyX != 0 }
  var x: CGFloat { active ? model.swipeReplyX : 0 }
  var progress: CGFloat { min(1, abs(x) / 40) }
  var body: some View {
    if msg.kind == .user || msg.kind == .brain {
      ZStack {
        HStack {
          if x < 0 { Spacer() }
          Image(systemName: "arrowshape.turn.up.left.fill")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(progress >= 1 ? Color.white : P.sub)
            .frame(width: 28, height: 28)
            .background(Circle().fill(progress >= 1 ? P.accent : P.surface2))
            .scaleEffect(0.5 + 0.5 * progress)
            .opacity(Double(progress))
            .padding(.horizontal, 6)
          if x > 0 { Spacer() }
        }
        content
          .offset(x: x)
      }
      .background(BubbleFrameReporter(id: msg.id))
    } else {
      content
    }
  }
}
