import SwiftUI
import AppKit
import UniformTypeIdentifiers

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
      IslandContainer(model: model)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { g in Color.clear.preference(key: IslandSizeKey.self, value: g.size) })
        .background(SizeReporter { s in if s.width > 20, s.height > 20, s != model.islandSize { model.islandSize = s } })
      Spacer(minLength: 0)
    }
    .padding(.top, 6)
    .padding(.horizontal, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.settings.position == "left" ? .topLeading : (model.settings.position == "right" ? .topTrailing : .top))
    .onPreferenceChange(IslandSizeKey.self) { s in if s.width > 20, s.height > 20 { model.islandSize = s } }
    .environment(\.layoutDirection, .rightToLeft)
    .environment(\.colorScheme, .dark)
  }
}

struct IslandContainer: View {
  @ObservedObject var model: AppModel
  @State private var smallSize: CGSize = .zero
  @State private var bigSize: CGSize = .zero
  var morphSize: CGSize? {
    let t = model.mode == .collapsed ? smallSize : bigSize
    return t.width > 20 && t.height > 10 ? t : nil
  }
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: model.mode == .collapsed ? 21 : 22, style: .continuous)
    ZStack(alignment: .top) {
      // Both contents stay alive; only opacity/scale crossfade, so the glass container morphs continuously both ways.
      let collapsedShown = model.mode == .collapsed
      let peeking = collapsedShown && model.peek != nil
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
      .animation(collapsedShown ? .easeOut(duration: 0.18).delay(0.06) : .easeIn(duration: 0.08), value: collapsedShown)
      .animation(islandSpring, value: model.peek?.id)
      .fixedSize()
      .background(GeometryReader { g in Color.clear.preference(key: SmallSizeKey.self, value: g.size) })

      CompactIsland(model: model)
        .opacity(collapsedShown ? 0 : 1)
        .scaleEffect(collapsedShown ? 0.94 : 1, anchor: .top)
        .allowsHitTesting(!collapsedShown)
        .accessibilityHidden(collapsedShown)
        .animation(collapsedShown ? .easeIn(duration: 0.09) : .easeOut(duration: 0.2).delay(0.05), value: collapsedShown)
        .fixedSize()
        .background(GeometryReader { g in Color.clear.preference(key: BigSizeKey.self, value: g.size) })
    }
    .frame(width: morphSize?.width, height: morphSize?.height, alignment: .top)
    .onPreferenceChange(SmallSizeKey.self) { smallSize = $0 }
    .onPreferenceChange(BigSizeKey.self) { bigSize = $0 }
    .animation(model.mode == .collapsed ? islandCollapseSpring : islandSpring, value: model.mode)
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

struct CollapsedPill: View {
  @ObservedObject var model: AppModel
  var body: some View {
    let pend = model.pending
    HStack(spacing: 8) {
      BrainGlyph(size: 24, style: pend.isEmpty ? .still : .thinking).id(pend.isEmpty)
      Text(pend.isEmpty ? model.brainName : "ממתין…").font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
      if model.updateAvailable { Circle().fill(Color.orange).frame(width: 6, height: 6).help("עדכון חדש זמין") }
      if model.protoUpdatePending { Circle().fill(St.timeout).frame(width: 6, height: 6).help("יש גרסת פרוטוקול חדשה – צריך לעדכן את " + model.brainName) }
      if let t = model.rotatedTask, pend.isEmpty {
        HStack(spacing: 4) {
          Image(systemName: "chart.bar.doc.horizontal").font(.system(size: 10)).foregroundStyle(P.accent)
          Text("\(model.activeTasks.count)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(P.text)
          Text(t.payload?["title"]?.string ?? t.payload?["name"]?.string ?? "").font(.system(size: 11)).foregroundStyle(P.sub).lineLimit(1).frame(maxWidth: 120)
        }
        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(P.surface2))
        .id(t.id).transition(.opacity)
      }
      if !model.trayItems.isEmpty, pend.isEmpty {
        Text("\(model.trayItems.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
          .frame(minWidth: 16, minHeight: 16).background(Circle().fill(St.timeout)).help("כרטיסים שמחכים לך")
      }
      if !pend.isEmpty {
        HStack(spacing: 4) {
          ForEach(pend.suffix(5)) { m in PulseDot(color: m.status.color, pulse: m.status.pulses).id(m.id + m.status.rawValue) }
        }
        if pend.count > 1 {
          Text("\(pend.count)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(P.text)
            .frame(width: 18, height: 18).background(Circle().fill(P.surface2))
        }
      } else if model.unread > 0 {
        Circle().fill(P.accent).frame(width: 7, height: 7)
      } else if model.health.level != .ok {
        Circle().fill(model.health.color).frame(width: 7, height: 7).help(model.health.summary)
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
      BrainGlyph(size: 26)
      VStack(alignment: .leading, spacing: 1) {
        Text(peekTitle(msg)).font(.system(size: 10.5, weight: .medium)).foregroundStyle(P.sub)
        Text(model.previewText(msg)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(P.text).lineLimit(msg.urgent ? 3 : 2)
      }
      Spacer(minLength: 6)
      Circle().fill(P.accent).frame(width: 8, height: 8)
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
        BrainGlyph(size: 24, style: model.pending.isEmpty ? .still : .thinking).id(model.pending.isEmpty)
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
            VStack(spacing: 10) {
              ForEach(model.chatMessages) { m in
                MessageRow(model: model, msg: m).id(m.id)
              }
            }
            .padding(.vertical, 2)
            .background(GeometryReader { g in Color.clear.preference(key: ContentHKey.self, value: g.size.height) })
          }
          .frame(height: min(max(compactContentH, compactMinScroll), compactMaxScroll))
          .onPreferenceChange(ContentHKey.self) { compactContentH = $0 }
          .onAppear { DispatchQueue.main.async { proxy.scrollTo(model.chatMessages.last?.id, anchor: .bottom) } }
          .onChange(of: model.messages.count) { _, _ in
            withAnimation(islandSpring) { proxy.scrollTo(model.chatMessages.last?.id, anchor: .bottom) }
          }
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
        BrainGlyph(size: 28, style: model.pending.isEmpty ? .still : .thinking).id(model.pending.isEmpty)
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
            VStack(spacing: 12) {
              ForEach(model.chatMessages) { m in
                MessageRow(model: model, msg: m)
                  .id(m.id)
                  .overlay(RoundedRectangle(cornerRadius: 14).stroke(model.focusedBubble == m.id ? P.accent.opacity(0.8) : .clear, lineWidth: 1.5))
                  .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)).combined(with: .scale(scale: 0.98)), removal: .opacity))
              }
            }
            .padding(.vertical, 2)
            .background(GeometryReader { g in Color.clear.preference(key: ContentHKey.self, value: g.size.height) })
          }
          .frame(height: inWindow ? nil : min(max(contentH, 40), maxScroll))
          .frame(maxHeight: inWindow ? .infinity : nil)
          .onPreferenceChange(ContentHKey.self) { contentH = $0 }
          .onAppear {
            DispatchQueue.main.async { proxy.scrollTo(scrollTarget, anchor: .bottom) }
          }
          .onChange(of: model.messages.count) { _, _ in
            withAnimation(islandSpring) { proxy.scrollTo(model.chatMessages.last?.id, anchor: .bottom) }
          }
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

struct Composer: View {
  @ObservedObject var model: AppModel
  @State private var composerH: CGFloat = ComposerTextView.minH
  var canSend: Bool { !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.draftFiles.isEmpty }
  var body: some View {
    VStack(spacing: 8) {
      if let r = model.replyTo {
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
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      HStack(spacing: 8) {
        IconButton(icon: "paperclip", help: "צרף קובץ (עד 100MB)") { model.pickDraftFiles() }
        IconButton(icon: "camera.viewfinder", help: "צלם את כל המסך וצרף להודעה") { model.captureScreenshot() }
        ComposerTextView(text: $model.draft, height: $composerH, placeholder: "כתוב ל" + model.brainName + "…", focusTick: model.focusTick,
                         onSend: { model.sendDraft() }, onKey: { e in model.handleNavKey(e) })
          .frame(height: composerH)
          .padding(.horizontal, 4)
          .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(P.surface))
          .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(P.border, lineWidth: 1))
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

struct UserBubble: View {
  @ObservedObject var model: AppModel
  let msg: IslandMessage
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      VStack(alignment: .leading, spacing: 6) {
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
        PulseDot(color: msg.status.color, pulse: msg.status.pulses).id(msg.status)
        Text(msg.status.label + (msg.statusNote.map { " · " + $0 } ?? "")).font(.system(size: 10.5)).foregroundStyle(msg.status.color)
        if model.canCancel(msg) {
          TextButton(title: "בטל", icon: "xmark", color: P.sub) { model.cancel(msg.id) }.font(.system(size: 10.5))
        }
        if msg.status == .failed || msg.status == .timeout {
          TextButton(title: msg.status == .failed ? "נסה שוב" : "שלח שוב", icon: "arrow.clockwise", color: msg.status.color) { model.retry(msg) }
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
            .onTapGesture { NSWorkspace.shared.open(a.url) }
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
