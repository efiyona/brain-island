import SwiftUI
import AppKit

private enum L {
  static let bg = P.windowBG
  static let side = P.fill(0.04)
  static let card = P.surface
  static let line = P.border
  static let text = P.text
  static let sub = P.sub
}

struct SCard<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 10) { content }
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 10).fill(L.card))
      .overlay(RoundedRectangle(cornerRadius: 10).stroke(L.line))
  }
}

struct SHeader: View {
  var title: String
  var sub: String? = nil
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 20, weight: .semibold))
      if let sub { Text(sub).font(.system(size: 12.5)).foregroundStyle(L.sub) }
    }
  }
}

struct SettingsView: View {
  @ObservedObject var model: AppModel
  @ObservedObject var log: Log
  var body: some View {
    HStack(spacing: 0) {
      sidebar
      Rectangle().fill(L.line).frame(width: 1)
      ScrollView {
        page.padding(26).frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(L.bg)
    }
    .environment(\.layoutDirection, .rightToLeft)
    .foregroundStyle(L.text)
    .tint(P.accent)
  }

  var sidebar: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 8) {
        Image(systemName: "brain").font(.system(size: 14)).frame(width: 26, height: 26).background(Circle().fill(P.fill(0.06)))
        Text(model.brainName).font(.system(size: 15, weight: .semibold))
        Circle().fill(model.health.color).frame(width: 7, height: 7)
        if model.protoUpdatePending { Circle().fill(St.timeout).frame(width: 7, height: 7).help("יש גרסת פרוטוקול חדשה") }
      }.padding(.bottom, 14).padding(.top, 8)
      ForEach(SettingsPage.allCases) { p in
        Button { model.settingsPage = p } label: {
          HStack(spacing: 9) {
            Image(systemName: p.icon).frame(width: 18)
            Text(p.title).font(.system(size: 13, weight: model.settingsPage == p ? .medium : .regular))
            Spacer()
          }
          .padding(.horizontal, 10).padding(.vertical, 6)
          .background(RoundedRectangle(cornerRadius: 7).fill(model.settingsPage == p ? P.fill(0.07) : Color.clear))
          .contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      Spacer()
      Text("גרסה \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") · פרוטוקול v\(BIProtocol.version)").font(.system(size: 11)).foregroundStyle(L.sub)
    }
    .padding(12).frame(width: 210).background(L.side)
  }

  @ViewBuilder var page: some View {
    switch model.settingsPage {
    case .general: GeneralPage(model: model)
    case .chat: ChatPage(model: model)
    case .hotkey: HotkeyPage(model: model)
    case .notifications: NotificationsPage(model: model)
    case .permissions: PermissionsPage(model: model)
    case .proto: ProtocolPage(model: model)
    case .log: LogPage(model: model, log: log)
    }
  }
}

struct GeneralPage: View {
  @ObservedObject var model: AppModel
  @State private var login = LoginItem.enabled
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SHeader(title: "כללי")
      SCard { UpdateSection() }
      SCard {
        Toggle("מצב בדיקות (ערוץ פקודות מקומי לבדיקות QA)", isOn: Binding(get: { DebugChannel.shared.enabled }, set: { DebugChannel.shared.enabled = $0 }))
        Text("כשמופעל, האפליקציה מבצעת פקודות מקובץ מקומי (Application Support/BrainIsland/debug-cmd). אפשר לכבות כאן.").font(.system(size: 11)).foregroundStyle(L.sub)
      }
      SCard {
        Toggle("הפעל את המוח בכניסה למק", isOn: Binding(get: { login }, set: { LoginItem.set($0); login = LoginItem.enabled }))
        Toggle("הצצה קצרה כשמגיעה תשובה", isOn: $model.settings.peek)
        Toggle("הצג באי גם הודעות רגילות (בלי הקידומת) בצבע עמום", isOn: $model.settings.showOther)
        Toggle("יומן דיבאג מפורט", isOn: $model.settings.verbose)
      }
      SCard {
        HStack {
          Text("השהיה לפני שליחה (אפשר לבטל בזמן הזה)")
          Spacer()
          Text(String(format: "%.1f שנ׳", model.settings.sendDelay)).monospacedDigit().foregroundStyle(L.sub)
        }
        Slider(value: $model.settings.sendDelay, in: 0...5, step: 0.5)
        HStack {
          Text("אחרי כמה זמן בלי תשובה להציע שליחה חוזרת")
          Spacer()
          Text("\(Int(model.settings.replyTimeoutMin)) דק׳").monospacedDigit().foregroundStyle(L.sub)
        }
        Slider(value: $model.settings.replyTimeoutMin, in: 1...30, step: 1)
      }
    }
  }
}

struct ChatPage: View {
  @ObservedObject var model: AppModel
  @State private var manual = ""
  var chats: [ChatInfo] {
    let rec = model.recentChats.filter { $0.recommended }
    return rec + model.recentChats.filter { !$0.recommended }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SHeader(title: "צ׳אט המוח", sub: "בחר לאיזו שיחה ב-iMessage האי ישלח ויקרא תשובות. אפשר לשנות בכל רגע")
      if !model.health.dbOK {
        SCard {
          Text("כדי להציג את הצ׳אטים צריך גישה מלאה לדיסק").font(.system(size: 13))
          Button("לדף ההרשאות") { model.settingsPage = .permissions }
        }
      }
      SCard {
        HStack {
          Text("נבחר:").foregroundStyle(L.sub)
          Text(model.settings.chatIdentifier.isEmpty ? "עוד לא נבחר" : model.settings.chatLabel)
            .font(.system(size: 13, weight: .medium))
          if !model.settings.chatIdentifier.isEmpty, model.settings.chatLabel != model.settings.chatIdentifier {
            Text(model.settings.chatIdentifier).font(.system(size: 11.5)).foregroundStyle(L.sub).environment(\.layoutDirection, .leftToRight)
          }
          Spacer()
          Button { model.refreshChats() } label: { Label("רענן", systemImage: "arrow.clockwise") }
        }
        Divider()
        HStack {
          Text("שם התצוגה של הצד השני")
          Spacer()
          TextField("המוח", text: Binding(get: { model.prefs.brainName }, set: { model.prefs.brainName = $0; model.prefsChanged() }))
            .textFieldStyle(.roundedBorder).frame(width: 180)
        }
        Text("השם מופיע בכל האי: הכותרות, הגלולה, ההתראות וההודעות.").font(.system(size: 11.5)).foregroundStyle(L.sub)
      }
      VStack(spacing: 0) {
        ForEach(Array(chats.prefix(25).enumerated()), id: \.element.id) { i, c in
          Button { model.chooseChat(c) } label: { row(c) }.buttonStyle(.plain)
          if i < min(chats.count, 25) - 1 { Divider().padding(.leading, 52) }
        }
      }
      .background(RoundedRectangle(cornerRadius: 10).fill(L.card))
      .overlay(RoundedRectangle(cornerRadius: 10).stroke(L.line))
      HStack(spacing: 8) {
        TextField("או הזן טלפון / אימייל ידנית…", text: $manual)
          .textFieldStyle(.roundedBorder)
          .environment(\.layoutDirection, .leftToRight)
        Button("שמור") { model.chooseManual(manual); manual = "" }.disabled(manual.isEmpty)
      }
    }
  }
  func row(_ c: ChatInfo) -> some View {
    let sel = model.settings.chatIdentifier == c.identifier
    return HStack(spacing: 10) {
      Circle().fill(Color(hex: 0xE4E4E8)).frame(width: 30, height: 30)
        .overlay(Image(systemName: c.participants > 1 ? "person.3" : "person").font(.system(size: 12)).foregroundStyle(L.sub))
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 6) {
          Text(c.label).font(.system(size: 13, weight: .medium)).environment(\.layoutDirection, c.displayName.isEmpty ? .leftToRight : .rightToLeft)
          if c.recommended {
            Text("מומלץ").font(.system(size: 10, weight: .medium)).foregroundStyle(P.accent)
              .padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(P.accentSoft))
          }
          if c.service == "SMS" { Text("SMS").font(.system(size: 10)).foregroundStyle(St.timeout) }
        }
        Text("\(c.count) הודעות" + (c.lastDate.map { " · " + timeString($0) } ?? "")).font(.system(size: 11.5)).foregroundStyle(L.sub)
      }
      Spacer()
      Image(systemName: sel ? "checkmark.circle.fill" : "circle").font(.system(size: 16)).foregroundStyle(sel ? P.accent : P.fill(0.2))
    }
    .padding(.horizontal, 12).padding(.vertical, 8)
    .background(sel ? P.accent.opacity(0.06) : Color.clear)
    .contentShape(Rectangle())
  }
}

struct HotkeyPage: View {
  @ObservedObject var model: AppModel
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SHeader(title: "קיצור ומיקום")
      SCard {
        Text("קיצור מקלדת לפתיחה וסגירה של האי").font(.system(size: 13, weight: .medium))
        HotkeyRecorder(title: "קיצור", value: $model.settings.hotkey)
        Text("לחץ על השדה ואז על צירוף המקשים הרצוי. ברירת המחדל ⌥ Space. עובד מכל אפליקציה.").font(.system(size: 11.5)).foregroundStyle(L.sub)
      }
      SCard {
        Text("קיצור הקלטה קולית").font(.system(size: 13, weight: .medium))
        HotkeyRecorder(title: "קיצור", value: Binding(get: { model.prefs.voiceHotkey }, set: { model.prefs.voiceHotkey = $0; model.prefsChanged() }), defaultCombo: .none)
        Text("פותח את האי ומתחיל הקלטה קולית מיד. לחיצה נוספת תוך כדי הקלטה עוצרת ושולחת למוח.").font(.system(size: 11.5)).foregroundStyle(L.sub)
      }
      SCard {
        Text("קיצור לשליחת טקסט מסומן מכל אפליקציה").font(.system(size: 13, weight: .medium))
        HotkeyRecorder(title: "קיצור", value: Binding(get: { model.prefs.selectionHotkey }, set: { model.prefs.selectionHotkey = $0; model.prefsChanged() }))
        Text("הטקסט המסומן נכנס לשדה הכתיבה כציטוט עם שם האפליקציה. שום דבר לא נשלח אוטומטית. דורש הרשאת ״נגישות״. אפשר גם דרך תפריט ״שירותים״ ← ״שלח למוח״.").font(.system(size: 11.5)).foregroundStyle(L.sub)
        if !SelectionGrabber.trusted {
          HStack {
            Text("הרשאת נגישות לא אושרה").foregroundStyle(St.timeout).font(.system(size: 12))
            Button("בקש הרשאה") { SelectionGrabber.askTrust() }
            Button("פתח הגדרות") { SelectionGrabber.openAccessibilityPane() }
          }
        }
      }
      SCard {
        Text("מיקום האי בראש המסך").font(.system(size: 13, weight: .medium))
        Picker("", selection: $model.settings.position) {
          Text("ימין").tag("right")
          Text("מרכז").tag("center")
          Text("שמאל").tag("left")
        }
        .pickerStyle(.segmented).labelsHidden().frame(width: 260)
        Button("הצג את האי עכשיו") { model.openIslandForCompose() }
      }
    }
  }
}

struct ProtoNoticeLight: View {
  @ObservedObject var model: AppModel
  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(St.timeout)
      Text("יש גרסת פרוטוקול חדשה – צריך לעדכן את " + model.brainName).font(.system(size: 13, weight: .medium))
      Spacer()
      Button("שלח עדכון פרוטוקול ל" + model.brainName) { model.sendProtocolUpdate() }.disabled(model.target == nil)
    }
    .padding(12).background(RoundedRectangle(cornerRadius: 10).fill(St.timeout.opacity(0.1)))
  }
}

struct SoundRow: View {
  let title: String
  @Binding var value: String
  var volume: Double
  var body: some View {
    HStack {
      Text(title)
      Spacer()
      Picker("", selection: $value) { ForEach(SystemSounds.all, id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 160)
      Button { SystemSounds.play(value, volume: volume) } label: { Image(systemName: "play.fill") }.help("השמע")
    }
  }
}

struct NotificationsPage: View {
  @ObservedObject var model: AppModel
  func bind<T>(_ kp: WritableKeyPath<Prefs, T>) -> Binding<T> {
    Binding(get: { model.prefs[keyPath: kp] }, set: { model.prefs[keyPath: kp] = $0; model.prefsChanged() })
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SHeader(title: "התראות", sub: "צליל והתראה כשמגיעה תשובה. ״השתק התראות״ בתפריט שורת התפריטים גובר על הכול")
      SCard {
        Toggle("צליל כשמגיעה הודעה חדשה", isOn: bind(\.soundOn))
        SoundRow(title: "צליל", value: bind(\.soundName), volume: model.prefs.volume)
        SoundRow(title: "צליל להודעה דחופה (urgent)", value: bind(\.urgentSound), volume: model.prefs.volume)
        HStack {
          Text("עוצמה")
          Slider(value: bind(\.volume), in: 0...1)
          Text("\(Int(model.prefs.volume * 100))%").monospacedDigit().foregroundStyle(L.sub).frame(width: 40)
        }
      }
      SCard {
        Toggle("התראת באנר של macOS כשהאי סגור", isOn: Binding(get: { model.prefs.banner }, set: { model.prefs.banner = $0; model.prefsChanged(); if $0 { Banner.request() } }))
        Toggle("השתק התראות (כמו בתפריט)", isOn: bind(\.muted))
      }
    }
  }
}

struct PermRow: View {
  var name: String
  var desc: String
  var state: String
  var ok: Bool
  var buttons: [(String, () -> Void)]
  var body: some View {
    HStack(spacing: 10) {
      Circle().fill(ok ? St.delivered : St.failed).frame(width: 9, height: 9)
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.system(size: 13, weight: .medium))
        Text(desc).font(.system(size: 11.5)).foregroundStyle(L.sub)
        Text(state).font(.system(size: 11.5, weight: .medium)).foregroundStyle(ok ? St.delivered : St.failed)
      }
      Spacer()
      ForEach(buttons.indices, id: \.self) { i in Button(buttons[i].0, action: buttons[i].1) }
    }
  }
}

struct PermissionsPage: View {
  @ObservedObject var model: AppModel
  var autoText: String {
    switch model.health.automation {
    case .granted: return "מאושר"
    case .denied: return "נחסם – צריך להדליק ב״אוטומציה״"
    case .notDetermined: return "עוד לא אושר – המק ישאל בשליחה הראשונה"
    case .notRunning: return "Messages סגור – אבדוק כשהוא פתוח"
    case .unknown: return "לא ידוע"
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SHeader(title: "הרשאות", sub: "שתי הרשאות. האפליקציה חתומה בחתימה קבועה, אז הן נשמרות גם אחרי עדכון")
      SCard {
        PermRow(name: "גישה מלאה לדיסק", desc: "כדי לקרוא את התשובות של המוח מ-Messages (קריאה בלבד)",
                state: model.health.dbOK ? "מאושר" : "חסר – הוסף את ״המוח״ ברשימה והדלק",
                ok: model.health.dbOK,
                buttons: [("פתח הגדרות", { Panes.open(Panes.fullDisk) }), ("בדוק שוב", { model.openDB() })])
        if !model.health.dbOK {
          Text("אחרי שמדליקים: לפעמים צריך להפעיל את המוח מחדש").font(.system(size: 11.5)).foregroundStyle(L.sub)
          Button("הפעל את המוח מחדש") { relaunch() }
        }
      }
      SCard {
        PermRow(name: "אוטומציה ← Messages", desc: "כדי לשלוח את ההודעות שלך למוח ברקע",
                state: autoText, ok: model.health.automation == .granted,
                buttons: [("בקש הרשאה", { model.requestAutomation() }), ("פתח הגדרות", { Panes.open(Panes.automation) })])
      }
      SCard {
        HStack {
          Circle().fill(model.health.color).frame(width: 9, height: 9)
          Text("מצב כללי: " + model.health.summary).font(.system(size: 13, weight: .medium))
        }
      }
    }
  }
  func relaunch() {
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in
      DispatchQueue.main.async { NSApp.terminate(nil) }
    }
  }
}

struct ProtocolPage: View {
  @ObservedObject var model: AppModel
  var stateText: String {
    if model.settings.connected {
      return "מחובר · פרוטוקול v\(model.settings.protoVersion)" + (model.settings.connectedAt.map { " · מאז " + timeString($0) } ?? "")
    }
    if !model.settings.pendingSetupId.isEmpty { return "הודעת הגדרה נשלחה – ממתין ל-ack מהמוח" }
    return "לא מחובר"
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SHeader(title: "ווידג׳טים ופרוטוקול", sub: "הודעת הגדרה אחת מסבירה למוח איך לענות. התשובות שלו מופיעות באי כווידג׳טים")
      if model.protoUpdatePending { ProtoNoticeLight(model: model) }
      SCard {
        Text("גרסת פרוטוקול באפליקציה: v\(ProtoInfo.version) · נשלחה ל\(model.brainName): \(model.prefs.sentProtoVersion.isEmpty ? "—" : "v" + model.prefs.sentProtoVersion)").font(.system(size: 12.5))
        ForEach(ProtoInfo.changelog, id: \.0) { c in
          Text("v\(c.0): \(c.1)").font(.system(size: 11.5)).foregroundStyle(L.sub).fixedSize(horizontal: false, vertical: true)
        }
      }
      SCard {
        HStack {
          Circle().fill(model.settings.connected ? St.delivered : St.timeout).frame(width: 9, height: 9)
          Text(stateText).font(.system(size: 13, weight: .medium))
          Spacer()
        }
        HStack(spacing: 8) {
          Button(model.settings.connected ? "שלח הגדרה שוב" : "התחל חיבור (שולח הודעת הגדרה)") { model.runSetup() }
            .disabled(model.target == nil)
          Button("שלח עדכון פרוטוקול ל" + model.brainName) { model.sendProtocolUpdate() }.disabled(model.target == nil)
          Button(model.pingInFlight ? "ממתין לפונג…" : "פינג") { model.ping() }.disabled(model.target == nil || model.pingInFlight)
          if let ms = model.lastPingMs { Text("זמן הלוך-חזור: \(ms) ms").foregroundStyle(L.sub) }
        }
        Text("הכפתורים האלה שולחים הודעת iMessage אמיתית למוח").font(.system(size: 11)).foregroundStyle(L.sub)
      }
      SCard {
        HStack {
          Text("ההודעה שתישלח למוח").font(.system(size: 13, weight: .medium))
          Spacer()
          Button("העתק") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(model.setupPreview, forType: .string)
          }
        }
        ScrollView {
          Text(model.setupPreview).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 220)
        .padding(8).background(RoundedRectangle(cornerRadius: 6).fill(P.fill(0.04)))
      }
      SCard {
        HStack {
          Text("ווידג׳טים רשומים (\(WidgetRegistry.shared.order.count))").font(.system(size: 13, weight: .medium))
          Spacer()
          Button("הצג דוגמאות באי") { model.injectDemo() }
        }
        Flow(spacing: 6) {
          ForEach(WidgetRegistry.shared.order, id: \.self) { t in
            let s = WidgetRegistry.shared.spec(t)
            HStack(spacing: 5) {
              Image(systemName: s?.icon ?? "square")
              Text(s?.title ?? t)
              Text(t).foregroundStyle(L.sub).environment(\.layoutDirection, .leftToRight)
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(P.fill(0.05)))
          }
        }
      }
    }
  }
}

struct LogPage: View {
  @ObservedObject var model: AppModel
  @ObservedObject var log: Log
  @State private var onlyWarn = false
  var lines: [LogLine] { onlyWarn ? log.lines.filter { $0.level == "WRN" || $0.level == "ERR" } : log.lines }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      SHeader(title: "יומן דיבאג", sub: "ביומן נרשמים רק מזהים, סוגים ואורכים, בלי תוכן ההודעות")
      HStack(spacing: 8) {
        Toggle("רק אזהרות ושגיאות", isOn: $onlyWarn)
        Spacer()
        Button("העתק הכול") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(log.allText, forType: .string)
        }
        Button("הצג בקובץ") { NSWorkspace.shared.activateFileViewerSelecting([log.fileURL]) }
        Button("נקה") { log.clear() }
      }
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(lines) { l in
              HStack(alignment: .top, spacing: 6) {
                Text(log.stamp(l.date).suffix(12)).foregroundStyle(L.sub)
                Text(l.level).foregroundStyle(l.level == "ERR" ? St.failed : (l.level == "WRN" ? St.timeout : L.sub))
                Text(l.text).textSelection(.enabled)
              }
              .font(.system(size: 11, design: .monospaced))
              .id(l.id)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .environment(\.layoutDirection, .leftToRight)
        }
        .frame(height: 430)
        .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(L.card))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(L.line))
        .onAppear { proxy.scrollTo(lines.last?.id, anchor: .bottom) }
        .onChange(of: log.lines.count) { _, _ in proxy.scrollTo(lines.last?.id, anchor: .bottom) }
      }
    }
  }
}
