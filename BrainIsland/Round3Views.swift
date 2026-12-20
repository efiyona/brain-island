import SwiftUI
import AppKit

// MARK: protocol update notice
struct ProtoNoticeCard: View {
  @ObservedObject var model: AppModel
  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(St.timeout)
      VStack(alignment: .leading, spacing: 2) {
        Text("יש גרסת פרוטוקול חדשה – צריך לעדכן את " + model.brainName).font(.system(size: 12.5, weight: .medium)).foregroundStyle(P.text)
        Text("v\(ProtoInfo.version) · נשלח לאחרונה: \(model.prefs.sentProtoVersion.isEmpty ? "—" : "v" + model.prefs.sentProtoVersion)").font(.system(size: 11)).foregroundStyle(P.sub)
      }
      Spacer()
      PrimaryButton(title: "שלח עדכון פרוטוקול ל" + model.brainName, icon: "paperplane") { model.sendProtocolUpdate() }
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 10).fill(St.timeout.opacity(0.08)))
    .overlay(RoundedRectangle(cornerRadius: 10).stroke(St.timeout.opacity(0.35)))
  }
}

// MARK: action tray
struct ActionTray: View {
  @ObservedObject var model: AppModel
  var items: [IslandMessage] { model.trayItems }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "tray.full").font(.system(size: 11)).foregroundStyle(St.timeout)
        Text("מחכה לך").font(.system(size: 12, weight: .semibold)).foregroundStyle(P.text)
        Text("\(items.count)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
          .frame(minWidth: 17, minHeight: 17).background(Circle().fill(St.timeout))
        Spacer()
        if items.count > 1 {
          Button {
            withAnimation(islandSpring) { model.trayExpanded.toggle() }
          } label: {
            Label(model.trayExpanded ? "כווץ" : "הצג הכול", systemImage: model.trayExpanded ? "chevron.up" : "chevron.down")
              .font(.system(size: 11)).foregroundStyle(P.sub)
          }.buttonStyle(.plain)
        }
      }
      let shown = (items.count > 1 && !model.trayExpanded) ? Array(items.suffix(1)) : items
      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 8) {
          ForEach(shown) { m in
            if let p = m.payload, let spec = WidgetRegistry.shared.spec(m.type) {
              WidgetCard(spec: spec, ctx: WidgetContext(msg: m, payload: p, model: model))
                .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity.combined(with: .scale(scale: 0.96))))
            }
          }
        }
      }
      .frame(maxHeight: model.trayExpanded ? 330 : 260)
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 12).fill(P.fill(0.035)))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(St.timeout.opacity(0.3)))
    .animation(islandSpring, value: items.map { $0.id })
  }
}

// MARK: thread tag
struct ThreadTag: View {
  @ObservedObject var model: AppModel
  let msg: IslandMessage
  var body: some View {
    let t = model.threadOf(msg)
    if model.mainChat, t != BIProtocol.generalThread {
      Text(model.threadName(t)).font(.system(size: 10, weight: .medium)).foregroundStyle(P.accent)
        .padding(.horizontal, 6).padding(.vertical, 1)
        .background(Capsule().fill(P.accent.opacity(0.12)))
    }
  }
}

struct ClosedNote: View {
  var body: some View {
    Label("לא רלוונטי", systemImage: "minus.circle").font(.system(size: 11)).foregroundStyle(P.muted)
  }
}

// MARK: keyboard navigation
extension AppModel {
  func handleEscape() {
    if replyTo != nil { replyTo = nil; return }
    if replyTask != nil { replyTask = nil; return }
    if focusedBubble != nil { focusedBubble = nil; return }
    if threadScreen { resetChatWindow(); withAnimation(islandSpring) { threadScreen = false; mainChat = true }; return }
    if !mainChat { showThreadList(); return }
    if mode == .hover { pinnedOpen = false }
    collapse()
  }

  func moveFocus(_ delta: Int) {
    let list = chatMessages.filter { $0.kind == .user || $0.kind == .brain }
    guard !list.isEmpty else { return }
    let idx = focusedBubble.flatMap { f in list.firstIndex { $0.id == f } } ?? list.count
    let n = min(max(idx + delta, 0), list.count - 1)
    ensureChatVisible(list[n].id)
    withAnimation(islandSpring) { focusedBubble = list[n].id }
  }

  func handleNavKey(_ e: NSEvent) -> Bool {
    guard mode == .expanded else { return false }
    let cmd = e.modifierFlags.contains(.command)
    switch e.keyCode {
    case 126 where !cmd: // up
      if draft.isEmpty || focusedBubble != nil { moveFocus(-1); return true }
    case 125: // down
      if focusedBubble != nil { moveFocus(1); return true }
    case 53:
      handleEscape(); return true
    default: break
    }
    return false
  }
}

struct KeyboardCatcher: NSViewRepresentable {
  let model: AppModel
  func makeNSView(context: Context) -> NSView {
    let v = NSView()
    context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak model] e in
      guard let model, e.window is IslandPanel else { return e }
      // only navigation keys when the composer isn't handling them itself
      if e.keyCode == 53 { MainActor.assumeIsolated { model.handleEscape() }; return nil }
      if e.keyCode == 126 || e.keyCode == 125 {
        let handled = MainActor.assumeIsolated { () -> Bool in
          guard model.mode == .expanded, !model.modalOpen else { return false }
          let plain = !e.modifierFlags.contains(.command) && !e.modifierFlags.contains(.option)
          guard plain else { return false }
          // plain arrows navigate bubbles only when the composer is empty or a bubble is already focused
          guard model.draft.isEmpty || model.focusedBubble != nil else { return false }
          model.moveFocus(e.keyCode == 126 ? -1 : 1)
          return true
        }
        if handled { return nil }
      }
      if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "f" {
        MainActor.assumeIsolated { model.searchActive = true; if model.mode != .hover { model.openIslandForCompose(focus: false) } }
        return nil
      }
      return e
    }
    return v
  }
  func updateNSView(_ v: NSView, context: Context) {}
  func makeCoordinator() -> Coord { Coord() }
  static func dismantleNSView(_ v: NSView, coordinator: Coord) { if let m = coordinator.monitor { NSEvent.removeMonitor(m) } }
  final class Coord { var monitor: Any? }
}
