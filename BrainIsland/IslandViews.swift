import SwiftUI
import AppKit
import UniformTypeIdentifiers


/// Scrolls a chat ScrollView to the very bottom sentinel (after layout settles, so newly inserted rows are included).
@MainActor func scrollChatToBottom(_ proxy: ScrollViewProxy, id: String, animated: Bool = true) {
  let go = { proxy.scrollTo(id, anchor: .bottom) }
  DispatchQueue.main.async {
    if animated { withAnimation(.easeOut(duration: 0.3)) { go() } } else { go() }
  }
  DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
    if animated { withAnimation(.easeOut(duration: 0.22)) { go() } } else { go() }
  }
}


/// Build 23: top of the rendered chat window. Appearing (LazyVStack creates it only when scrolled near the top)
/// loads the next 20 older messages, keeping the previously-first message anchored; the button is a manual fallback.
struct LoadOlderHeader: View {
  @ObservedObject var model: AppModel
  let proxy: ScrollViewProxy
  /// Becomes true shortly after the chat opens; an appearance before that is the initial layout, not a scroll to the top.
  @State private var ready = false
  func load() {
    guard model.olderChatCount > 0, let anchor = model.pagedChatMessages.first?.id else { return }
    var t = Transaction(); t.disablesAnimations = true
    withTransaction(t) { model.loadOlderChat() }
    DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { proxy.scrollTo(anchor, anchor: .top) }
  }
  var body: some View {
    Button { load() } label: {
      Text("טען עוד הודעות (\(model.olderChatCount) קודמות)")
        .font(.system(size: 11, weight: .medium)).foregroundStyle(P.sub)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(P.surface2))
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity)
    .padding(.vertical, 2)
    .onAppear { if ready { load() } }
    .task {
      try? await Task.sleep(nanoseconds: 600_000_000)
      ready = true
    }
  }
}

struct IslandSizeKey: PreferenceKey {
  static var defaultValue: CGSize = .zero
  static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}
struct SmallSizeKey: PreferenceKey {
  static var defaultValue: CGSize = .zero
  static func reduce(value: inout CGSize, nextValue: () -> CGSize) { let n = nextValue(); if n != .zero { value = n } }
}
struct BigSizeKey: PreferenceKey {
  static var defaultValue: CGSize = .zero
  static func reduce(value: inout CGSize, nextValue: () -> CGSize) { let n = nextValue(); if n != .zero { value = n } }
}
struct ContentHKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct IslandRootView: View {
  @ObservedObject var model: AppModel
  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: 0) {
      HStack(alignment: .top, spacing: 6) {
        let showOrbs = model.mode == .collapsed && model.peek == nil && !model.activeTasks.isEmpty
        if showOrbs {
          // invisible mirror keeps the small pill centred on screen
          TaskOrbs(model: model, mirror: true).hidden().accessibilityHidden(true).allowsHitTesting(false)
        }
        IslandContainer(model: model)
          .background(OrbFrameReporter(id: "pill"))
        if showOrbs {
          TaskOrbs(model: model)
            .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing)))
        }
      }
      }
      .animation(islandSpring, value: model.orbDetailId)
      .padding(.horizontal, model.orbDetailId != nil && model.mode == .collapsed ? 130 : 0)
      .padding(.bottom, model.orbDetailId != nil && model.mode == .collapsed ? model.orbDetailHeight + 52 : 0)
      .animation(islandSpring, value: model.activeTasks.map(\.id))
      .animation(islandSpring, value: model.mode)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { g in Color.clear.preference(key: IslandSizeKey.self, value: g.size) })
        .background(SizeReporter { s in if s.width > 20, s.height > 20, s != model.islandSize { model.islandSize = s } })
      Spacer(minLength: 0)
    }
    .padding(.top, 6)
    .padding(.horizontal, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.settings.position == "left" ? .topLeading : (model.settings.position == "right" ? .topTrailing : .top))
    .onPreferenceChange(IslandSizeKey.self) { s in if s.width > 20, s.height > 20, s != model.islandSize { model.islandSize = s } }
    .environment(\.layoutDirection, .rightToLeft)
    .environment(\.colorScheme, .dark)
  }
}

struct IslandContainer: View {
  @ObservedObject var model: AppModel
  @State private var smallSize: CGSize = .zero
  @State private var bigSize: CGSize = CGSize(width: 430, height: 327)
  @State private var mountCompact: Bool = false
  @State private var unmountWork: DispatchWorkItem? = nil
  /// Build 19: true once the (re)mounted expanded content has been laid out hidden for one frame,
  /// so its fade-in animates from 0 instead of appearing fully opaque on the first opening frame.
  @State private var compactRevealed: Bool = false
  /// Last measured expanded size. Kept across unmounts: when CompactIsland is removed its size
  /// preference falls back to .zero, and losing the target made the opening frame jump straight
  /// to the unconstrained expanded layout (the "small pill vanishes, big island pops in" glitch).
  static var lastBigSize: CGSize = CGSize(width: 430, height: 327)
  var morphSize: CGSize? {
    let t = model.mode == .collapsed ? smallSize : bigSize
    return t.width > 20 && t.height > 10 ? t : nil
  }
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: model.mode == .collapsed ? 21 : 22, style: .continuous)
    ZStack(alignment: .top) {
      // Both contents stay alive; only opacity/scale crossfade, so the glass container morphs continuously both ways.
      let collapsedShown = model.mode == .collapsed
      Group {
        if let p = model.peek {
          PeekPill(model: model, msg: p)
        } else {
          CollapsedPill(model: model)
        }
      }
      .opacity(collapsedShown ? 1 : 0)
      .scaleEffect(collapsedShown ? 1 : 0.9, anchor: .top)
      .allowsHitTesting(collapsedShown)
      .accessibilityHidden(!collapsedShown)
      .animation(collapsedShown ? .easeOut(duration: 0.18).delay(0.06) : .easeIn(duration: 0.14), value: collapsedShown)
      .animation(islandSpring, value: model.peek?.id)
      .fixedSize()
      .background(GeometryReader { g in Color.clear.preference(key: SmallSizeKey.self, value: g.size) })

      if mountCompact {
        let compactShown = !collapsedShown && compactRevealed
        CompactIsland(model: model)
          .opacity(compactShown ? 1 : 0)
          .scaleEffect(compactShown ? 1 : 0.94, anchor: .top)
          .allowsHitTesting(!collapsedShown)
          .accessibilityHidden(collapsedShown)
          .animation(collapsedShown ? .easeIn(duration: 0.12) : .easeOut(duration: 0.22).delay(0.04), value: compactShown)
          .fixedSize()
          .background(GeometryReader { g in Color.clear.preference(key: BigSizeKey.self, value: g.size) })
      }
    }
    .frame(width: morphSize?.width, height: morphSize?.height, alignment: .top)
    .onPreferenceChange(SmallSizeKey.self) { if $0 != smallSize { smallSize = $0 } }
    .onPreferenceChange(BigSizeKey.self) { s in
      guard s.width > 20, s.height > 10 else { return }   // ignore the .zero sent when CompactIsland unmounts
      IslandContainer.lastBigSize = s
      if s != bigSize { bigSize = s }
    }
    .animation(model.mode == .collapsed ? islandCollapseSpring : islandSpring, value: model.mode)
    .onAppear {
      if bigSize != IslandContainer.lastBigSize { bigSize = IslandContainer.lastBigSize }
      mountCompact = model.mode != .collapsed
      compactRevealed = mountCompact
    }
    .onChange(of: model.mode) { _, m in
      unmountWork?.cancel(); unmountWork = nil
      if m != .collapsed {
        if mountCompact {
          compactRevealed = true   // still mounted from a close in progress: crossfade right away
        } else {
          mountCompact = true
          compactRevealed = false
          // next runloop turn: the content exists (hidden) and its size is known → fade it in during the morph
          DispatchQueue.main.async {
            guard model.mode != .collapsed else { return }
            compactRevealed = true
          }
        }
      } else {
        compactRevealed = false
        let w = DispatchWorkItem { mountCompact = false }
        unmountWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
      }
    }
    .background(GlassBackground(radius: model.mode == .collapsed ? 21 : 22).clipShape(shape))
    .background(shape.fill(P.island.opacity(0.28)))
    .overlay(shape.stroke(model.dropTargeted ? P.accent.opacity(0.9) : (model.popUrgent && model.peek != nil ? St.timeout.opacity(0.8) : P.border), lineWidth: model.dropTargeted || (model.popUrgent && model.peek != nil) ? 1.5 : 1))
    .overlay {
      if model.dropTargeted {
        shape.fill(P.accent.opacity(0.10)).allowsHitTesting(false).transition(.opacity)
        VStack { Spacer(); Label("שחרר כדי לצרף", systemImage: "tray.and.arrow.down").font(.system(size: 11.5, weight: .medium)).foregroundStyle(P.accent).padding(.bottom, 6) }.allowsHitTesting(false)
      }
    }
    .clipShape(shape)
    .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    .shadow(color: model.popUrgent && model.peek != nil ? St.timeout.opacity(0.45) : .clear, radius: 14)
    .scaleEffect(model.popUrgent && model.peek != nil ? 1.04 : 1, anchor: .top)
    .animation(.spring(response: 0.5, dampingFraction: 0.6), value: model.peek?.id)
    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.dropTargeted)
    .onDrop(of: [UTType.fileURL], isTargeted: $model.dropTargeted) { model.handleDrop($0) }
    .onChange(of: model.dropTargeted) { _, t in
      if t && model.mode == .collapsed { withAnimation(islandSpring) { model.mode = .hover } ; model.onModeChange?() }
    }
    .onExitCommand { model.handleEscape() }
    .animation(islandSpring, value: model.peek?.id)
  }
}


/// Circular Liquid Glass task orbs beside the collapsed small pill: SF Symbol icon + progress ring.
struct TaskOrbs: View {
  @ObservedObject var model: AppModel
  var mirror = false
  var body: some View {
    let tasks = model.activeTasks
    HStack(spacing: 6) {
      ForEach(Array(tasks.prefix(4))) { t in TaskOrb(model: model, task: t, report: !mirror) }
      if tasks.count > 4 {
        Text("+\(tasks.count - 4)").font(.system(size: 11, weight: .bold)).foregroundStyle(P.text)
          .frame(width: 36, height: 36)
          .background(GlassBackground(radius: 18).clipShape(Circle()))
          .background(Circle().fill(P.island.opacity(0.28)))
          .overlay(Circle().stroke(P.border, lineWidth: 1))
          .help("עוד \(tasks.count - 4) משימות פעילות")
      }
    }
    .frame(height: 38)
  }
}

enum TaskIcon {
  static let keys: [String: String] = [
    "video": "film.fill", "film": "film.fill", "movie": "film.fill",
    "design": "paintbrush.pointed.fill", "image": "photo.fill", "photo": "photo.fill",
    "code": "hammer.fill", "build": "hammer.fill", "app": "app.fill",
    "web": "globe", "site": "globe", "globe": "globe",
    "mail": "envelope.fill", "message": "bubble.left.fill", "chat": "bubble.left.fill",
    "calendar": "calendar", "doc": "doc.text.fill", "document": "doc.text.fill",
    "search": "magnifyingglass", "research": "magnifyingglass",
    "music": "waveform", "audio": "waveform", "sound": "waveform",
    "cart": "cart.fill", "shop": "cart.fill", "money": "banknote.fill", "invoice": "banknote.fill",
    "chart": "chart.bar.fill", "check": "checkmark.circle.fill", "bolt": "bolt.fill",
    "upload": "arrow.up.circle.fill", "backup": "arrow.up.circle.fill", "download": "arrow.down.circle.fill",
    "settings": "gearshape.fill", "social": "heart.fill", "school": "graduationcap.fill", "book": "book.fill",
    "presentation": "rectangle.on.rectangle", "slides": "rectangle.on.rectangle", "folder": "folder.fill",
  ]
  static let keywords: [([String], String)] = [
    (["סרטון", "וידאו", "וידיאו", "ריל", "עריכ", "video", "reel", "movie", "render", "רינדור"], "film.fill"),
    (["עיצוב", "פלייר", "לוגו", "תמונה", "גרפי", "design", "logo", "flyer", "image", "photo"], "paintbrush.pointed.fill"),
    (["קוד", "אפליקצי", "באג", "בילד", "תיקון", "code", "app", "bug", "build", "fix", "swift"], "hammer.fill"),
    (["אתר", "דף", "דומיין", "website", "site", "domain", "web"], "globe"),
    (["מייל", "אימייל", "דואר", "mail", "email"], "envelope.fill"),
    (["הודעה", "וואטסאפ", "צ׳אט", "message", "whatsapp", "chat"], "bubble.left.fill"),
    (["מצגת", "שקפים", "presentation", "slides", "deck"], "rectangle.on.rectangle"),
    (["יומן", "פגישה", "שבת", "תזמון", "לוח", "calendar", "meeting", "schedule", "shabbat"], "calendar"),
    (["מחקר", "חיפוש", "בדיקה", "בדיקת", "research", "search", "test", "qa"], "magnifyingglass"),
    (["מסמך", "טקסט", "ברושור", "כתיב", "doc", "text", "write", "pdf"], "doc.text.fill"),
    (["כסף", "חשבונית", "בנק", "תשלום", "קבלה", "invoice", "bank", "payment", "money", "receipt"], "banknote.fill"),
    (["קול", "סאונד", "מוזיקה", "שמע", "audio", "sound", "music", "voice"], "waveform"),
    (["העלאה", "גיבוי", "upload", "backup"], "arrow.up.circle.fill"),
    (["דוח", "נתונים", "סטטיסט", "chart", "report", "stats", "data"], "chart.bar.fill"),
    (["בית ספר", "תיכון", "מעיין", "שיעור", "school", "class"], "graduationcap.fill"),
  ]
  static var cache: [String: Bool] = [:]
  static func valid(_ name: String) -> Bool {
    if let v = cache[name] { return v }
    let ok = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    cache[name] = ok
    return ok
  }
  static func resolve(icon: String?, text: String) -> String {
    if let raw = icon?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
      let k = raw.lowercased()
      if let m = keys[k] { return m }
      if valid(raw) { return raw }
    }
    let t = text.lowercased()
    for (words, sym) in keywords where words.contains(where: { t.contains($0) }) { return sym }
    return "sparkles"
  }
}

struct TaskOrb: View {
  @ObservedObject var model: AppModel
  let task: IslandMessage
  var report = true
  var p: JSON { task.payload ?? .object([:]) }
  var state: String { (p["state"]?.string ?? "active").lowercased() }
  var steps: [JSON] { p["steps"]?.array ?? [] }
  func stepStatus(_ s: JSON) -> String { (s["status"]?.string ?? s["s"]?.string ?? "pending").lowercased() }
  func stepLabel(_ s: JSON) -> String { s.string ?? s["label"]?.string ?? s["title"]?.string ?? "" }
  var title: String { p["title"]?.string ?? p["name"]?.string ?? "משימה" }
  var step: String {
    if let cur = p["current"]?.string ?? p["currentStep"]?.string, !cur.isEmpty { return cur }
    if let a = steps.first(where: { ["active", "current", "running"].contains(stepStatus($0)) }) {
      let l = stepLabel(a); if !l.isEmpty { return l }
    }
    if state.contains("waiting") { return "מחכה לך" }
    if state == "stuck" { return "תקוע" }
    if TaskStates.isCanceled(state) { return "בוטל" }
    if state == "done" { return "הושלם" }
    return "בעבודה"
  }
  var pct: Double? {
    if let v = p["pct"]?.double ?? p["progress"]?.double { return min(1, max(0, v > 1 ? v / 100 : v)) }
    guard !steps.isEmpty else { return nil }
    return Double(steps.filter { stepStatus($0) == "done" }.count) / Double(steps.count)
  }
  var color: Color {
    switch state {
    case "waiting-for-efi", "waiting_for_efi", "waiting": return St.timeout
    case "stuck", "failed": return St.failed
    case "canceled", "cancelled", "closed", "cancelled_by_user": return P.sub
    default: return P.accent
    }
  }
  var icon: String { TaskIcon.resolve(icon: p["icon"]?.string, text: title + " " + step) }
  var expanded: Bool { report && model.orbDetailId == task.id && model.mode == .collapsed }
  var body: some View {
    let cardShape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    ZStack(alignment: .top) {
      // Build 19: the circular orb ALWAYS stays visible in its row; the detail card opens as a separate
      // glass card underneath it (it no longer morphs out of / replaces the circle).
      ZStack {
        Circle().stroke(P.borderStrong, lineWidth: 2.5).padding(1.5)
        if let f = pct {
          Circle().trim(from: 0, to: max(0.04, f))
            .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .rotationEffect(.degrees(-90)).padding(1.5)
        } else {
          Circle().stroke(color.opacity(0.7), lineWidth: 2.5).padding(1.5)
        }
        Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(P.text)
      }
      .frame(width: 36, height: 36)
      .background(GlassBackground(radius: 18).clipShape(Circle()))
      .background(Circle().fill(P.island.opacity(0.28)))
      .overlay(Circle().stroke(expanded ? color.opacity(0.85) : P.border, lineWidth: expanded ? 1.5 : 1))
      .clipShape(Circle())
      .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
      .animation(.easeOut(duration: 0.18), value: expanded)
      .background(Group { if report { OrbFrameReporter(id: "orb:" + task.id) } })

      if report {
        // detail card below the orb (8pt gap bridged by the hover zone, see IslandController.orbHover)
        OrbTaskDetail(model: model, task: task)
          .fixedSize()
          .background(GeometryReader { g in Color.clear.onAppear { model.orbDetailHeight = g.size.height }.onChange(of: g.size.height) { _, h in model.orbDetailHeight = h } })
          .background(GlassBackground(radius: 16).clipShape(cardShape))
          .background(cardShape.fill(P.island.opacity(0.28)))
          .overlay(cardShape.stroke(P.border, lineWidth: 1))
          .clipShape(cardShape)
          .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
          .background(Group { if expanded { OrbFrameReporter(id: "detail") } })
          .opacity(expanded ? 1 : 0)
          .scaleEffect(expanded ? 1 : 0.85, anchor: .top)
          .offset(y: expanded ? 44 : 38)
          .allowsHitTesting(expanded)
          .accessibilityHidden(!expanded)
          .animation(expanded ? islandSpring : islandCollapseSpring, value: expanded)
      }
    }
    .frame(width: 36, height: 36, alignment: .top)
    .zIndex(expanded ? 5 : 0)
    .help(title + " — " + step)
    .accessibilityLabel(title + " — " + step)
  }
  var t0: IslandMessage { task }
}

struct OrbTaskDetail: View {
  @ObservedObject var model: AppModel
  let task: IslandMessage
  var p: JSON { task.payload ?? .object([:]) }
  var state: String { (p["state"]?.string ?? "active").lowercased() }
  var steps: [JSON] { p["steps"]?.array ?? [] }
  func stepStatus(_ s: JSON) -> String { (s["status"]?.string ?? s["s"]?.string ?? "pending").lowercased() }
  func stepLabel(_ s: JSON) -> String { s.string ?? s["label"]?.string ?? s["title"]?.string ?? "" }
  var title: String { p["title"]?.string ?? p["name"]?.string ?? "משימה" }
  var color: Color {
    switch state {
    case "waiting-for-efi", "waiting_for_efi", "waiting": return St.timeout
    case "stuck", "failed": return St.failed
    case "canceled", "cancelled", "closed", "cancelled_by_user": return P.sub
    case "done": return St.delivered
    default: return P.accent
    }
  }
  var stateLabel: String {
    switch state {
    case "waiting-for-efi", "waiting_for_efi", "waiting": return "מחכה לך"
    case "stuck": return "תקוע"
    case "failed": return "נכשל"
    case "done": return "הושלם"
    case "canceled", "cancelled", "closed", "cancelled_by_user": return "בוטל"
    case "waiting-on-third-party", "waiting_on_third_party": return "מחכה לגורם שלישי"
    default: return "בעבודה"
    }
  }
  var pct: Double? {
    if let v = p["pct"]?.double ?? p["progress"]?.double { return min(1, max(0, v > 1 ? v / 100 : v)) }
    guard !steps.isEmpty else { return nil }
    return Double(steps.filter { stepStatus($0) == "done" }.count) / Double(steps.count)
  }
  var currentStep: String {
    if let c = p["current"]?.string ?? p["currentStep"]?.string { return c }
    if let a = steps.first(where: { ["active", "current", "running"].contains(stepStatus($0)) }) { return stepLabel(a) }
    return ""
  }
  var icon: String { TaskIcon.resolve(icon: p["icon"]?.string, text: title + " " + currentStep) }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
          .frame(width: 26, height: 26).background(Circle().fill(color.opacity(0.15)))
        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text).lineLimit(2)
        Spacer(minLength: 6)
        Text(stateLabel).font(.system(size: 10.5, weight: .medium)).foregroundStyle(color)
          .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(color.opacity(0.14)))
      }
      if let f = pct { ProgressBar(fraction: f, color: color) }
      if !steps.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(steps.indices, id: \.self) { i in
            let st = stepStatus(steps[i])
            HStack(spacing: 7) {
              Image(systemName: st == "done" ? "checkmark.circle.fill" : (["active", "current", "running"].contains(st) ? "circle.inset.filled" : "circle"))
                .font(.system(size: 11)).foregroundStyle(st == "done" ? St.delivered : (st == "pending" || st == "future" ? P.muted : color))
              Text(stepLabel(steps[i])).font(.system(size: 12, weight: ["active", "current", "running"].contains(st) ? .medium : .regular))
                .foregroundStyle(st == "pending" || st == "future" ? P.sub : P.text)
                .strikethrough(st == "done", color: P.muted)
            }
          }
        }
      }
      if let cur = p["current"]?.string ?? p["currentStep"]?.string { MetaText(text: "עכשיו: " + cur) }
      if let q = p["waitingForEfi"]?["q"]?.string ?? p["question"]?.string, state.hasPrefix("waiting") {
        Text(q).font(.system(size: 12)).foregroundStyle(P.text).padding(7)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 8).fill(St.timeout.opacity(0.1)))
      }
      if let r = p["reason"]?.string, state == "stuck" || state == "failed" {
        Text(r).font(.system(size: 12)).foregroundStyle(St.failed).fixedSize(horizontal: false, vertical: true)
      }
      let outs = p["outputs"]?.array ?? []
      if !outs.isEmpty {
        VStack(alignment: .leading, spacing: 3) {
          ForEach(outs.indices, id: \.self) { i in
            let o = outs[i]
            let s = o.string ?? o["url"]?.string ?? o["path"]?.string ?? o["title"]?.string ?? ""
            Button {
              if let u = URL(string: s), u.scheme?.hasPrefix("http") == true { NSWorkspace.shared.open(u) }
              else if s.hasPrefix("/") || s.hasPrefix("~") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: (s as NSString).expandingTildeInPath)]) }
            } label: {
              Label(o["title"]?.string ?? (s as NSString).lastPathComponent, systemImage: s.hasPrefix("http") ? "link" : "doc")
                .font(.system(size: 11.5)).foregroundStyle(P.accent).lineLimit(1)
            }.buttonStyle(.plain)
          }
        }
      }
      // Build 20: the "פתח בשיחה" button was removed (Efi); clicking the orb opens the task context instead.
      HStack(spacing: 8) {
        if let eta = p["eta"]?.string { MetaText(text: "צפוי: " + eta) }
        Spacer()
        MetaText(text: "עודכן " + timeString(task.date))
      }
    }
    .padding(12)
    .frame(width: 290)
    .contentShape(Rectangle())
  }
}

struct CollapsedPill: View {
  @ObservedObject var model: AppModel
  var body: some View {
    let pend = model.pending
    HStack(spacing: 8) {
      BrainGlyph(size: 24, model: model)
      Text(pend.isEmpty ? model.brainName : "ממתין…").font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
      PillAudioControls()
      if model.updateAvailable { Circle().fill(Color.orange).frame(width: 6, height: 6).help("עדכון חדש זמין") }
      if model.protoUpdatePending { Circle().fill(St.timeout).frame(width: 6, height: 6).help("יש גרסת פרוטוקול חדשה – צריך לעדכן את " + model.brainName) }
      if !model.trayItems.isEmpty, pend.isEmpty {
        Text("\(model.trayItems.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
          .frame(minWidth: 16, minHeight: 16).background(Circle().fill(St.timeout)).help("כרטיסים שמחכים לך")
      }
    }
    .padding(.horizontal, 8).frame(height: 38)
    .contentShape(Rectangle())
    .onTapGesture { model.openPinned() }
  }
}

struct PeekPill: View {
  @ObservedObject var model: AppModel
  let msg: IslandMessage
  var body: some View {
    HStack(spacing: 10) {
      BrainGlyph(size: 26, model: model)
      VStack(alignment: .leading, spacing: 1) {
        Text(peekTitle(msg)).font(.system(size: 10.5, weight: .medium)).foregroundStyle(P.sub)
        Text(model.previewText(msg)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(P.text).lineLimit(msg.urgent ? 3 : 2)
      }
      Spacer(minLength: 6)
    }
    .padding(.horizontal, 12).padding(.vertical, 8).frame(width: msg.urgent ? 420 : 360)
    .frame(minHeight: msg.urgent ? 64 : 48)
    .contentShape(Rectangle())
    .onTapGesture { model.openPinned() }
  }
  func peekTitle(_ msg: IslandMessage) -> String {
    var t = msg.urgent ? "❗ " : ""
    t += model.brainName + (msg.payload != nil && !msg.malformed ? " שואל" : " ענה")
    if let c = msg.category, c != BIProtocol.generalThread { t += " · " + model.threadName(c) }
    return t
  }
}

struct HealthLine: View {
  @ObservedObject var model: AppModel
  var body: some View {
    HStack(spacing: 5) {
      Circle().fill(model.health.color).frame(width: 7, height: 7)
      Text(model.health.level == .ok ? "מחובר" : model.health.summary).font(.system(size: 11)).foregroundStyle(P.sub)
      if model.smsWarning {
        Button { model.smsWarning = false } label: {
          Label("SMS", systemImage: "exclamationmark.triangle.fill").font(.system(size: 10.5, weight: .medium)).foregroundStyle(St.timeout)
        }.buttonStyle(.plain).help("הודעה יצאה כ-SMS ולא כ-iMessage. לחץ להסתרה")
      }
    }
  }
}

struct CompactIsland: View {
  @ObservedObject var model: AppModel
  @State private var compactContentH: CGFloat = 0
  /// Readable chat area: at least ~215pt (2–4 messages), grows with content up to ~380pt.
  var compactMaxScroll: CGFloat { min(380, (NSScreen.main?.visibleFrame.height ?? 900) * 0.45) }
  let compactMinScroll: CGFloat = 215
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        BrainGlyph(size: 24, model: model)
        Text(model.brainName).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
        HealthLine(model: model)
        Spacer()
        IconButton(icon: "arrow.up.left.and.arrow.down.right", help: "פתח שיחה מלאה") { model.expand() }
      }
      if model.chatMessages.isEmpty {
        EmptyHint(model: model)
      } else {
        ScrollViewReader { proxy in
          ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(spacing: 10) {
              if model.olderChatCount > 0 { LoadOlderHeader(model: model, proxy: proxy) }
              ForEach(model.pagedChatMessages) { m in
                SwipeReplyContainer(model: model, msg: m) { MessageRow(model: model, msg: m) }.id(m.id)
              }
              Color.clear.frame(height: 1).id("compact-bottom")
            }
            .padding(.vertical, 2)
            .background(GeometryReader { g in Color.clear.preference(key: ContentHKey.self, value: g.size.height) })
          }
          .frame(height: min(max(compactContentH, compactMinScroll), compactMaxScroll))
          .onPreferenceChange(ContentHKey.self) { compactContentH = $0 }
          .onAppear { scrollChatToBottom(proxy, id: "compact-bottom", animated: false) }
          .onChange(of: model.messages.count) { _, _ in scrollChatToBottom(proxy, id: "compact-bottom") }
          .onChange(of: model.chatMessages.last?.id) { _, _ in scrollChatToBottom(proxy, id: "compact-bottom") }
          .onChange(of: model.scrollBottomTick) { _, _ in scrollChatToBottom(proxy, id: "compact-bottom") }
          .onChange(of: model.mode) { _, m in if m == .hover { scrollChatToBottom(proxy, id: "compact-bottom", animated: false) } }
        }
      }
      if model.dropTargeted { DropZone() }
      Composer(model: model)
    }
    .padding(12)
    .frame(width: 430)
  }
}

struct ExpandedIsland: View {
  @ObservedObject var model: AppModel
  var inWindow: Bool = false
  @State private var contentH: CGFloat = 0
  var maxScroll: CGFloat { min(max(340, ((NSScreen.main?.visibleFrame.height ?? 900) - 250) * 1.5), (NSScreen.main?.visibleFrame.height ?? 900) * 0.68) }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        BrainGlyph(size: 28, model: model)
        VStack(alignment: .leading, spacing: 1) {
          Text(model.brainName).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(P.text)
          HealthLine(model: model)
        }
        Spacer()
        if !model.pending.isEmpty { Badge(text: "\(model.pending.count) ממתינות") }
        IconButton(icon: "gearshape", help: "הגדרות") { if inWindow { model.fullWindowSettings = true } else { model.onSettingsRequest?() } }
        if !inWindow { IconButton(icon: "chevron.up", help: "סגור") { model.collapse() } }
      }
      if model.protoUpdatePending && (model.mainChat || model.activeThread == BIProtocol.systemThread) && !model.threadScreen {
        ProtoNoticeCard(model: model).transition(.opacity.combined(with: .move(edge: .top)))
      }
      if !model.trayItems.isEmpty && !model.threadScreen {
        ActionTray(model: model).transition(.opacity.combined(with: .move(edge: .top)))
      }
      if model.searchActive {
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass").foregroundStyle(P.sub)
          TextField("חיפוש בשיחה…", text: $model.searchText).textFieldStyle(.plain).font(.system(size: 12.5)).foregroundStyle(P.text)
          Text("\(model.chatMessages.count)").font(.system(size: 11)).foregroundStyle(P.sub)
          Button { model.searchActive = false; model.searchText = "" } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(P.sub) }.buttonStyle(.plain)
        }
        .padding(6).background(RoundedRectangle(cornerRadius: 8).fill(P.surface2))
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
      if model.threadScreen && !inWindow {
        Divider().overlay(P.border)
        ThreadListView(model: model).transition(.opacity.combined(with: .offset(x: -12)))
      } else {
      if !model.mainChat {
        threadHeader
      } else {
        mainHeader
      }
      if !model.mainChat, !model.activeTasks.filter({ model.threadOf($0) == model.activeThread }).isEmpty {
        ForEach(model.activeTasks.filter { model.threadOf($0) == model.activeThread }) { t in
          if let p = t.payload, let spec = WidgetRegistry.shared.spec("task") { WidgetCard(spec: spec, ctx: WidgetContext(msg: t, payload: p, model: model)) }
        }
      }
      Divider().overlay(P.border)
      if model.chatMessages.isEmpty {
        EmptyHint(model: model)
      } else {
        ScrollViewReader { proxy in
          ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 12) {
              if model.olderChatCount > 0 { LoadOlderHeader(model: model, proxy: proxy) }
              ForEach(model.pagedChatMessages) { m in
                SwipeReplyContainer(model: model, msg: m) { MessageRow(model: model, msg: m) }
                  .id(m.id)
                  .overlay(RoundedRectangle(cornerRadius: 14).stroke(model.focusedBubble == m.id ? P.accent.opacity(0.8) : .clear, lineWidth: 1.5))
                  .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)).combined(with: .scale(scale: 0.98)), removal: .opacity))
              }
              Color.clear.frame(height: 1).id("full-bottom")
            }
            .padding(.vertical, 2)
            .background(GeometryReader { g in Color.clear.preference(key: ContentHKey.self, value: g.size.height) })
          }
          .frame(height: inWindow ? nil : min(max(contentH, 40), maxScroll))
          .frame(maxHeight: inWindow ? .infinity : nil)
          .onPreferenceChange(ContentHKey.self) { contentH = $0 }
          .onAppear { scrollChatToBottom(proxy, id: "full-bottom", animated: false) }
          .onChange(of: model.messages.count) { _, _ in scrollChatToBottom(proxy, id: "full-bottom") }
          .onChange(of: model.chatMessages.last?.id) { _, _ in scrollChatToBottom(proxy, id: "full-bottom") }
          .onChange(of: model.scrollBottomTick) { _, _ in scrollChatToBottom(proxy, id: "full-bottom") }
          .onChange(of: model.focusedBubble) { _, f in
            if let f { withAnimation(islandSpring) { proxy.scrollTo(f, anchor: .center) } }
          }
        }
      }
      if model.activeThreadArchived {
        HStack(spacing: 8) {
          Image(systemName: "archivebox").foregroundStyle(P.sub)
          Text("שרשור בארכיון – קריאה בלבד").font(.system(size: 12.5)).foregroundStyle(P.sub)
          Spacer()
          OutlineButton(title: "פתח מחדש", icon: "arrow.uturn.backward") { model.reopenThread(model.activeThread) }
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(P.surface))
      } else {
        if model.dropTargeted { DropZone() }
        Composer(model: model)
      }
      }
    }
    .padding(16)
      .frame(width: inWindow ? nil : 500)
    .frame(maxWidth: inWindow ? .infinity : nil, maxHeight: inWindow ? .infinity : nil, alignment: .top)
    .animation(islandSpring, value: model.threadScreen)
    .animation(islandSpring, value: model.mainChat)
    .animation(islandSpring, value: model.trayItems.count)
    .animation(islandSpring, value: model.messages.count)
    .background(KeyboardCatcher(model: model))
  }

  /// Scroll to the newest unread reply if there is one, else to the bottom.
  var scrollTarget: String? {
    if model.unread > 0, let u = model.chatMessages.last(where: { $0.kind == .brain }) { return u.id }
    return model.chatMessages.last?.id
  }

  var mainHeader: some View {
    HStack(spacing: 8) {
      IconButton(icon: "list.bullet", help: "שרשורים") { model.showThreadList() }
      Text("צ׳אט ראשי").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(P.text)
      if model.waitingCount > 0 { Badge(text: "\(model.waitingCount) מחכים לך") }
      Spacer()
    }
  }

  var threadHeader: some View {
    HStack(spacing: 8) {
      IconButton(icon: "chevron.right", help: "כל השרשורים") { model.showThreadList() }
      Text(model.threadName(model.activeThread)).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
      if model.threads[model.activeThread]?.status == .waiting { Badge(text: "מחכה לך") }
      if model.pinnedThreads.contains(model.activeThread) { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(P.sub) }
      Spacer()
      if !model.threads[model.activeThread, default: .general].permanent, !model.activeThreadArchived {
        IconButton(icon: "pin", help: "נעץ בראש הרשימה") { model.togglePin(model.activeThread) }
      }
    }
  }
}

struct EmptyHint: View {
  @ObservedObject var model: AppModel
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !model.health.dbOK {
        Text("אין לי גישה להודעות. צריך לאשר גישה מלאה לדיסק").font(.system(size: 13)).foregroundStyle(P.text)
        OutlineButton(title: "פתח הגדרות הרשאות", icon: "lock.shield") { model.settingsPage = .permissions; model.onSettingsRequest?() }
      } else if !model.health.chatChosen {
        Text("עוד לא נבחר הצ׳אט של המוח").font(.system(size: 13)).foregroundStyle(P.text)
        OutlineButton(title: "בחר צ׳אט", icon: "brain") { model.settingsPage = .chat; model.onSettingsRequest?() }
      } else if !model.health.connected {
        Text("החיבור למוח עוד לא הוגדר. ההגדרה שולחת למוח הודעה אחת שמסבירה לו איך לענות לאי").font(.system(size: 13)).foregroundStyle(P.text)
          .fixedSize(horizontal: false, vertical: true)
        HStack {
          PrimaryButton(title: "התחל חיבור עם המוח", icon: "bolt.horizontal") { model.runSetup() }
          Spacer()
        }
      } else {
        Text("כתוב משהו למוח 👇").font(.system(size: 13)).foregroundStyle(P.sub)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct DropZone: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 14, style: .continuous).fill(P.accentSoft)
      RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])).foregroundStyle(P.accent.opacity(0.7))
      VStack(spacing: 8) {
        Image(systemName: "tray.and.arrow.down").font(.system(size: 24, weight: .light)).foregroundStyle(P.accent)
        Text("שחרר כאן כדי לצרף למוח").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(P.text)
      }
    }
    .frame(height: 120)
  }
}

/// Build 20: task context banner above the composer (set by clicking a task orb). Same placement as the
/// reply-to-message bar, but with the task's colored icon, its title, an "הקשר משימה" label and a × to clear.
struct TaskContextBanner: View {
  @ObservedObject var model: AppModel
  let task: IslandMessage
  var p: JSON { task.payload ?? .object([:]) }
  var state: String { (p["state"]?.string ?? "active").lowercased() }
  var title: String { p["title"]?.string ?? p["name"]?.string ?? "משימה" }
  var color: Color {
    switch state {
    case "waiting-for-efi", "waiting_for_efi", "waiting": return St.timeout
    case "stuck", "failed": return St.failed
    case "canceled", "cancelled", "closed", "cancelled_by_user": return P.sub
    case "done": return St.delivered
    default: return P.accent
    }
  }
  var stateLabel: String {
    switch state {
    case "waiting-for-efi", "waiting_for_efi", "waiting": return "מחכה לך"
    case "stuck": return "תקוע"
    case "failed": return "נכשל"
    case "done": return "הושלם"
    case "canceled", "cancelled", "closed", "cancelled_by_user": return "בוטל"
    case "waiting-on-third-party", "waiting_on_third_party": return "מחכה לגורם שלישי"
    default: return "בעבודה"
    }
  }
  var icon: String { TaskIcon.resolve(icon: p["icon"]?.string, text: title) }
  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
        .frame(width: 22, height: 22).background(Circle().fill(color.opacity(0.16)))
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 5) {
          Text("הקשר משימה").font(.system(size: 10.5, weight: .medium)).foregroundStyle(color)
          Text(stateLabel).font(.system(size: 9.5, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(color.opacity(0.14)))
        }
        Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(P.text).lineLimit(1)
      }
      Spacer(minLength: 6)
      Button { model.clearTaskContext() } label: {
        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(P.sub)
          .frame(width: 18, height: 18).contentShape(Rectangle())
      }.buttonStyle(.plain).help("הסר את הקשר המשימה")
    }
    .padding(.horizontal, 7).padding(.vertical, 5)
    .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.08)))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.28), lineWidth: 1))
    .environment(\.layoutDirection, .rightToLeft)
  }
}

struct Composer: View {
  @ObservedObject var model: AppModel
  @State private var composerH: CGFloat = ComposerTextView.minH
  var canSend: Bool { !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.draftFiles.isEmpty }
  var body: some View {
    VStack(spacing: 8) {
      if let t = model.replyTask {
        TaskContextBanner(model: model, task: t)
          .transition(.opacity.combined(with: .move(edge: .bottom)))
      } else if let r = model.replyTo {
        HStack(spacing: 6) {
          Rectangle().fill(P.accent).frame(width: 2, height: 22)
          VStack(alignment: .leading, spacing: 1) {
            Text("תגובה להודעה של " + model.brainName).font(.system(size: 10.5, weight: .medium)).foregroundStyle(P.accent)
            Text(model.previewText(r)).font(.system(size: 11.5)).foregroundStyle(P.sub).lineLimit(1)
          }
          Spacer()
          Button { model.replyTo = nil } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(P.sub) }.buttonStyle(.plain)
        }
        .padding(6).background(RoundedRectangle(cornerRadius: 8).fill(P.surface2))
      }
      if !model.draftFiles.isEmpty {
        Flow {
          ForEach(model.draftFiles, id: \.self) { u in
            HStack(spacing: 6) {
              let a = Attachment(local: u)
              if a.isImage {
                MediaImage(ref: .file(u), showPlay: false).frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 5))
              } else {
                Image(systemName: "doc").font(.system(size: 11)).foregroundStyle(P.sub)
              }
              Text(u.lastPathComponent).font(.system(size: 11.5)).foregroundStyle(P.text).lineLimit(1)
              Button { model.draftFiles.removeAll { $0 == u } } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(P.sub)
              }.buttonStyle(.plain)
            }
            .padding(5).padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 7).fill(P.surface2))
            .contentShape(Rectangle())
            .onTapGesture {
              let media = model.draftFiles.filter { let x = Attachment(local: $0); return x.isImage || x.isVideo }
              if media.contains(u) { MediaLightbox.shared.open(media.map { .file($0) }, at: media.firstIndex(of: u) ?? 0) }
              else { NSWorkspace.shared.open(u) }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      if model.voice.isRecording {
        HStack(spacing: 8) {
          Button { model.cancelVoiceRecording() } label: {
            Image(systemName: "trash").font(.system(size: 12.5, weight: .medium)).foregroundStyle(St.failed)
              .frame(width: 28, height: 28).background(Circle().fill(St.failed.opacity(0.14)))
          }
          .buttonStyle(.plain)
          .help("בטל הקלטה")
          HStack(spacing: 2.5) {
            ForEach(model.voice.levels.indices, id: \.self) { i in
              Capsule()
                .fill(P.accent)
                .frame(width: 2.5, height: max(4, model.voice.levels[i] * 20))
            }
          }
          .frame(maxWidth: .infinity, alignment: .center)
          .frame(height: 22)
          Text(model.voice.formattedElapsed)
            .font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(P.text)
          Button { model.sendVoiceRecording() } label: {
            Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
              .frame(width: 30, height: 30).background(Circle().fill(P.accent))
          }
          .buttonStyle(.plain)
          .help("שלח הודעה קולית")
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(P.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(P.accent.opacity(0.5), lineWidth: 1))
      } else {
        HStack(spacing: 8) {
          IconButton(icon: "paperclip", help: "צרף קובץ (עד 100MB)") { model.pickDraftFiles() }
          IconButton(icon: "camera.viewfinder", help: "צלם את כל המסך וצרף להודעה") { model.captureScreenshot() }
          ComposerTextView(text: $model.draft, height: $composerH, placeholder: "כתוב ל" + model.brainName + "…", focusTick: model.focusTick,
                           onSend: { model.sendDraft() }, onKey: { e in model.handleNavKey(e) },
                           onPasteMedia: { model.pasteFromClipboardIfMedia() })
            .frame(height: composerH)
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(P.surface))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(P.border, lineWidth: 1))
          IconButton(icon: "mic.fill", help: "הקלט הודעה קולית") { model.startVoiceRecording() }
          Button { model.sendDraft() } label: {
            Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
              .frame(width: 30, height: 30).background(Circle().fill(canSend ? P.accent : P.surface2))
          }
          .buttonStyle(.plain)
          .disabled(!canSend)
        }
      }
    }

  }
}

struct MessageRow: View {
  @ObservedObject var model: AppModel
  let msg: IslandMessage
  var body: some View {
    switch msg.kind {
    case .user:
      UserBubble(model: model, msg: msg)
    case .brain:
      Group {
        if !msg.malformed, msg.type != "plain", let p = msg.payload, let spec = WidgetRegistry.shared.spec(msg.type) {
          WidgetCard(spec: spec, ctx: WidgetContext(msg: msg, payload: p, model: model))
        } else {
          BrainText(msg: msg)
        }
      }
      .contextMenu {
        Button("הגב להודעה הזו") { model.startReply(msg) }
        if !msg.text.isEmpty {
          Button("העתק טקסט") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(msg.text, forType: .string) }
        }
      }
    case .system:
      HStack(spacing: 8) {
        Rectangle().fill(P.border).frame(height: 1)
        Text(msg.text).font(.system(size: 11)).foregroundStyle(P.sub).fixedSize()
        Rectangle().fill(P.border).frame(height: 1)
      }
    case .other:
      VStack(alignment: .leading, spacing: 2) {
        Text(msg.fromMe ? "הודעה רגילה ממך" : "הודעה רגילה (לא לאי)").font(.system(size: 10)).foregroundStyle(P.muted)
        Text(msg.text.isEmpty ? "📎" : msg.text).font(.system(size: 12)).foregroundStyle(P.sub).lineLimit(2)
      }
      .padding(8).frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 10).fill(P.fill(0.03)))
    }
  }
}

/// Build 21: compact task-context chip inside Efi's bubble (same look as the composer task banner).
struct TaskContextChip: View {
  @ObservedObject var model: AppModel
  let id: String
  let title: String
  var task: IslandMessage? { model.messages.last { $0.kind == .brain && $0.type == "task" && $0.protoId == id } }
  var color: Color {
    switch (task?.payload?["state"]?.string ?? "active").lowercased() {
    case "waiting-for-efi", "waiting_for_efi", "waiting": return St.timeout
    case "stuck", "failed": return St.failed
    case "canceled", "cancelled", "closed", "cancelled_by_user": return P.sub
    case "done": return St.delivered
    default: return P.accent
    }
  }
  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: TaskIcon.resolve(icon: task?.payload?["icon"]?.string, text: title))
        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(color)
        .frame(width: 17, height: 17).background(Circle().fill(color.opacity(0.16)))
      Text("הקשר משימה").font(.system(size: 10, weight: .medium)).foregroundStyle(color)
      Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(P.text).lineLimit(1)
    }
    .padding(.horizontal, 6).padding(.vertical, 3)
    .background(RoundedRectangle(cornerRadius: 7).fill(color.opacity(0.08)))
    .overlay(RoundedRectangle(cornerRadius: 7).stroke(color.opacity(0.25), lineWidth: 1))
  }
}

struct UserBubble: View {
  @ObservedObject var model: AppModel
  let msg: IslandMessage
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      VStack(alignment: .leading, spacing: 6) {
        if let cid = msg.taskContextId {
          TaskContextChip(model: model, id: cid, title: msg.taskContextTitle ?? "משימה")
        }
        if !msg.text.isEmpty {
          Text(msg.text).font(.system(size: 13.5))
            .foregroundStyle(msg.status == .cancelled ? P.muted : P.text)
            .strikethrough(msg.status == .cancelled, color: P.muted)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        if !msg.attachments.isEmpty { AttachmentStrip(atts: msg.attachments) }
      }
      .padding(.horizontal, 12).padding(.vertical, 8)
      .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(P.surface2))
      .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke([.failed, .timeout].contains(msg.status) ? msg.status.color.opacity(0.5) : P.border, lineWidth: 1))
      HStack(spacing: 6) {
        Text(BITime.hm.string(from: msg.date)).font(.system(size: 10)).monospacedDigit().foregroundStyle(P.muted)
        if let e = msg.reaction {
          Text(e).font(.system(size: 10))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill(P.surface2))
            .overlay(Capsule().stroke(P.border, lineWidth: 0.5))
            .help(model.brainName + " הגיב להודעה")
        }
        StatusTicks(status: msg.status, note: msg.statusNote).id(msg.status)
        if msg.status == .cancelled { Text("בוטל").font(.system(size: 10.5)).foregroundStyle(P.muted) }
        if let n = msg.statusNote, !n.isEmpty, msg.status == .failed || msg.status == .timeout {
          Text(n).font(.system(size: 10.5)).foregroundStyle(msg.status.color).lineLimit(1)
        }
        if model.canCancel(msg) {
          TextButton(title: "בטל", icon: "xmark", color: P.sub) { model.cancel(msg.id) }.font(.system(size: 10.5))
        }
        if msg.status == .failed || msg.status == .timeout {
          TextButton(title: "שלח שוב", icon: "arrow.clockwise", color: msg.status.color) { model.retry(msg) }
        }
        if msg.demo { MetaText(text: "· דמו") }
      }
      .padding(.horizontal, 2)
      .frame(height: 20)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct AttachmentStrip: View {
  let atts: [Attachment]
  var body: some View {
    Flow(spacing: 5) {
      ForEach(atts) { a in
        if a.isImage || a.isVideo, !a.path.isEmpty {
          MediaImage(ref: .file(a.url)).frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture {
              let media = atts.filter { ($0.isImage || $0.isVideo) && !$0.path.isEmpty }
              MediaLightbox.shared.open(media.map { .file($0.url) }, at: media.firstIndex(of: a) ?? 0, captions: media.map { $0.name })
            }
            .help("תצוגה מהירה")
        } else if a.isAudio, !a.path.isEmpty {
          VoiceMessagePlayer(url: a.url)
        } else {
          HStack(spacing: 6) {
            Image(systemName: a.isAudio ? "waveform" : "doc").font(.system(size: 12)).foregroundStyle(P.sub)
            Text(a.name).font(.system(size: 11.5)).foregroundStyle(P.text).lineLimit(1)
          }
          .padding(.horizontal, 8).padding(.vertical, 5)
          .background(RoundedRectangle(cornerRadius: 7).fill(P.surface))
          .onTapGesture { if !a.path.isEmpty { NSWorkspace.shared.open(a.url) } }
        }
      }
    }
  }
}

struct BrainText: View {
  @ObservedObject var model: AppModel = .shared
  let msg: IslandMessage
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      BrainGlyph(size: 20)
      VStack(alignment: .leading, spacing: 6) {
        if !msg.text.isEmpty {
          RichText(text: msg.text)
        }
        ThreadTag(model: model, msg: msg)
        if msg.closed { ClosedNote() }
        if msg.edited { MetaText(text: "נערך") }
        if msg.malformed {
          Label("הגיע בפורמט לא תקין – מוצג כטקסט", systemImage: "exclamationmark.triangle").font(.system(size: 11)).foregroundStyle(St.timeout)
        }
        if !msg.attachments.isEmpty { AttachmentStrip(atts: msg.attachments) }
      }
      .padding(.top, 1)
      Spacer(minLength: 0)
    }
  }
  static func render(_ s: String) -> AttributedString {
    var a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    let plain = String(a.characters)
    if let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
      for m in det.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
        guard let r = Range(m.range, in: plain), let url = m.url,
              let lo = AttributedString.Index(r.lowerBound, within: a), let hi = AttributedString.Index(r.upperBound, within: a) else { continue }
        if a[lo..<hi].link == nil { a[lo..<hi].link = url }
      }
    }
    return a
  }
}

/// AppKit-backed size reporter (does not depend on SwiftUI preference propagation).
struct SizeReporter: NSViewRepresentable {
  var onChange: (CGSize) -> Void
  func makeNSView(context: Context) -> ReporterView { let v = ReporterView(); v.onChange = onChange; return v }
  func updateNSView(_ v: ReporterView, context: Context) { v.onChange = onChange; v.report() }
  final class ReporterView: NSView {
    var onChange: ((CGSize) -> Void)?
    override func layout() { super.layout(); report() }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); report() }
    func report() {
      let s = bounds.size
      DispatchQueue.main.async { [weak self] in self?.onChange?(s) }
    }
  }
}


/// Build 16 – compact play/pause + level bars inside the small collapsed pill while a voice message is playing/paused.
/// Static bars (no animation timer) → 0% extra CPU; hidden entirely when no track is active.
struct PillAudioControls: View {
  @ObservedObject private var pb = VoicePlayback.shared
  var body: some View {
    if pb.active {
      HStack(spacing: 5) {
        Button { pb.toggleCurrent() } label: {
          Image(systemName: pb.playing ? "pause.fill" : "play.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
            .frame(width: 20, height: 20).background(Circle().fill(P.accent))
        }
        .buttonStyle(.plain)
        .help(pb.playing ? "השהה הודעה קולית" : "המשך הודעה קולית")
        HStack(alignment: .center, spacing: 1.5) {
          ForEach(0..<4, id: \.self) { i in
            Capsule().fill(pb.playing ? P.accent : P.sub.opacity(0.6))
              .frame(width: 2, height: pb.playing ? [7, 13, 9, 12][i] : 4)
          }
        }
        .frame(height: 14)
        Button { pb.stop() } label: {
          Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(P.sub).frame(width: 14, height: 14)
        }
        .buttonStyle(.plain)
        .help("עצור וסגור")
      }
      .transition(.opacity)
    }
  }
}
