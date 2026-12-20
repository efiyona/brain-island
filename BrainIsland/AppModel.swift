import Combine
import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum IslandMode: Equatable { case collapsed, hover, expanded }

enum SettingsPage: String, CaseIterable, Identifiable {
  case general, chat, hotkey, notifications, permissions, proto, log
  var id: String { rawValue }
  var title: String {
    switch self {
    case .general: return "כללי"
    case .chat: return "צ׳אט המוח"
    case .hotkey: return "קיצור ומיקום"
    case .notifications: return "התראות"
    case .permissions: return "הרשאות"
    case .proto: return "ווידג׳טים ופרוטוקול"
    case .log: return "יומן דיבאג"
    }
  }
  var icon: String {
    switch self {
    case .general: return "gearshape"
    case .chat: return "brain"
    case .hotkey: return "keyboard"
    case .notifications: return "bell"
    case .permissions: return "lock.shield"
    case .proto: return "square.grid.2x2"
    case .log: return "ladybug"
    }
  }
}

struct Health: Equatable {
  var dbOK = false
  var dbError: String? = nil
  var automation: AutomationState = .unknown
  var chatChosen = false
  var connected = false
  enum Level { case ok, partial, bad }
  var level: Level {
    if !dbOK || !chatChosen || automation == .denied { return .bad }
    if !connected { return .partial }
    return .ok
  }
  var summary: String {
    if !dbOK { return "אין גישה להודעות" }
    if !chatChosen { return "לא נבחר צ׳אט" }
    if automation == .denied { return "אין הרשאה לשלוח" }
    if !connected { return "לא מחובר – צריך הגדרה" }
    return "מחובר"
  }
}

let islandSpring = Animation.spring(response: 0.42, dampingFraction: 0.82)
/// Quick, smooth collapse when the pointer leaves the hover island.
let islandCollapseSpring = Animation.spring(response: 0.26, dampingFraction: 0.9)

@MainActor
final class AppModel: ObservableObject {
  static let shared = AppModel()

  @Published var messages: [IslandMessage] = []
  @Published var widgetState: [String: [String: JSON]] = [:]
  @Published var mode: IslandMode = .collapsed {
    // Build 23: collapsing resets the rendered chat window back to the last 8 messages.
    didSet { if mode == .collapsed && oldValue != .collapsed { chatWindowLimit = Self.chatInitialWindow } }
  }
  @Published var peek: IslandMessage? = nil
  @Published var islandSize: CGSize = CGSize(width: 150, height: 38)
  @Published var health = Health()
  @Published var draft = "" { didSet { if draft != oldValue { defaults.set(draft, forKey: "bi.draft") } } }
  @Published var replyTo: IslandMessage? = nil
  /// Build 20: task context set by clicking a task orb (distinct from replying to a message).
  /// While set, the composer shows a task banner and the sent message goes out with the task's id.
  @Published var replyTask: IslandMessage? = nil
  @Published var smsWarning = false
  // threads (UI after basic install)
  @Published var threads: [String: BrainThread] = [:]
  @Published var activeThread: String = BIProtocol.generalThread
  @Published var pinnedThreads: [String] = []
  @Published var threadScreen = false
  @Published var mainChat = true
  @Published var prefs = Prefs()
  @Published var popUrgent = false
  @Published var trayExpanded = false
  @Published var focusedBubble: String? = nil
  @Published var taskRotation = 0
  /// Task orb hover: id of the task whose detail card is shown under the collapsed island (nil = none).
  @Published var orbDetailId: String? = nil
  @Published var orbDetailHeight: CGFloat = 220
  var orbDetailTask: IslandMessage? { guard let id = orbDetailId else { return nil }; return activeTasks.first { $0.id == id } }
  @Published var searchActive = false
  @Published var searchText = ""
  @Published var updateAvailable = false
  var brainName: String { prefs.brainName.isEmpty ? "המוח" : prefs.brainName }
  var protoUpdatePending: Bool { ProtoInfo.newer(ProtoInfo.version, than: prefs.sentProtoVersion) }
  @Published var showArchive = false
  var activeThreadArchived: Bool { threads[activeThread]?.archived ?? false }
  var totalUnread: Int { threads.values.reduce(0) { $0 + $1.unread } }
  func threadOf(_ m: IslandMessage) -> String {
    if m.kind == .system { return BIProtocol.systemThread }
    let c = m.category ?? BIProtocol.generalThread
    return threads[c] == nil ? BIProtocol.generalThread : c
  }
  var threadMessages: [IslandMessage] { mainChat ? visibleMessages : visibleMessages.filter { threadOf($0) == activeThread } }
  // MARK: Build 23 chat pagination (only limits what the chat views render; all messages stay loaded)
  static let chatInitialWindow = 8
  static let chatPageSize = 20
  @Published var chatWindowLimit = AppModel.chatInitialWindow
  /// Messages rendered in the chat: the newest chatWindowLimit messages of chatMessages.
  var pagedChatMessages: [IslandMessage] {
    let all = chatMessages
    return all.count <= chatWindowLimit ? all : Array(all.suffix(chatWindowLimit))
  }
  var olderChatCount: Int { max(0, chatMessages.count - chatWindowLimit) }
  func loadOlderChat() {
    guard olderChatCount > 0 else { return }
    chatWindowLimit += Self.chatPageSize
  }
  func resetChatWindow() { if chatWindowLimit != Self.chatInitialWindow { chatWindowLimit = Self.chatInitialWindow } }
  /// Makes sure a message (e.g. reached by keyboard focus) is inside the rendered window.
  func ensureChatVisible(_ id: String) {
    let all = chatMessages
    guard let idx = all.firstIndex(where: { $0.id == id }) else { return }
    let needed = all.count - idx
    if needed > chatWindowLimit { chatWindowLimit = needed + 2 }
  }

  var chatMessages: [IslandMessage] {
    let q = searchText.trimmingCharacters(in: .whitespaces)
    guard searchActive, !q.isEmpty else { return threadMessages }
    return threadMessages.filter { $0.text.localizedCaseInsensitiveContains(q) || previewText($0).localizedCaseInsensitiveContains(q) }
  }

  /// Cards awaiting Efi in the action tray.
  static let trayTypes: Set<String> = ["approve", "choice", "multi", "poll", "slots", "date", "confirm", "compare", "swipe", "rating", "form", "file", "slider"]
  var trayItems: [IslandMessage] {
    messages.filter { m in
      guard m.kind == .brain, !m.closed, !m.malformed, let p = m.payload else { return false }
      let st = widgetState[m.id] ?? [:]
      // answered cards stay in the tray showing the chosen option until the brain closes them ({"closed":true})
      if st["closed"]?.bool ?? false { return false }
      if m.type == "task" {
        let s = (p["state"]?.string ?? "").lowercased()
        return s.hasPrefix("waiting-for-efi") || s == "waiting_for_efi"
      }
      return Self.trayTypes.contains(m.type)
    }
  }
  /// Active task cards (pinned at top of their thread, inline in main chat).
  var activeTasks: [IslandMessage] {
    messages.filter { m in
      guard m.kind == .brain, m.type == "task", let p = m.payload, !m.closed else { return false }
      // Build 22: done / failed / canceled / cancelled / closed tasks are no longer active.
      return !TaskStates.isTerminal(p["state"]?.string)
    }
  }
  var rotatedTask: IslandMessage? {
    let t = activeTasks
    guard !t.isEmpty else { return nil }
    let waiting = t.filter { ($0.payload?["state"]?.string ?? "").lowercased().contains("waiting-for-efi") || ($0.payload?["state"]?.string ?? "").lowercased() == "waiting_for_efi" }
    let pool = waiting.isEmpty ? t : waiting
    return pool[taskRotation % pool.count]
  }

  func threadPreview(_ id: String) -> String {
    guard let m = visibleMessages.last(where: { threadOf($0) == id && $0.kind != .system }) ?? visibleMessages.last(where: { threadOf($0) == id }) else { return "" }
    return (m.kind == .user ? "אתה: " : "") + previewText(m)
  }
  func showThreadList() { resetChatWindow(); withAnimation(islandSpring) { threadScreen = true; mainChat = false } }
  /// Archiving a thread also clears its unread badge.
  func archiveThread(_ id: String) {
    guard let t = threads[id], !t.permanent else { return }
    threads[id]?.archived = true
    threads[id]?.unread = 0
    if activeThread == id { activeThread = BIProtocol.generalThread; threadScreen = true }
    saveThreads()
  }
  var waitingCount: Int { threads.values.filter { $0.status == .waiting && !$0.archived }.count }
  var sortedThreads: [BrainThread] {
    let live = threads.values.filter { !$0.archived }
    let pins = pinnedThreads.compactMap { threads[$0] }.filter { !$0.archived }
    return pins + live.filter { !pinnedThreads.contains($0.id) }.sorted { $0.lastActivity > $1.lastActivity }
  }
  var archivedThreads: [BrainThread] { threads.values.filter { $0.archived }.sorted { $0.lastActivity > $1.lastActivity } }
  func threadName(_ id: String?) -> String { threads[id ?? BIProtocol.generalThread]?.name ?? "כללי" }
  @Published var draftFiles: [URL] = [] { didSet { defaults.set(draftFiles.map { $0.path }, forKey: "bi.draftFiles") } }
  @Published var dropTargeted = false
  @Published var focusTick = 0
  let voice = VoiceRecorder()
  private var voiceBag: AnyCancellable?
  private var voiceKeyMonitor: Any?
  private var autoPlayedKeys = Set<String>()
  let launchedAt = Date()
  @Published var lastPingMs: Int? = nil
  @Published var pingInFlight = false
  @Published var recentChats: [ChatInfo] = []
  @Published var unread = 0
  @Published var settingsPage: SettingsPage = .chat
  @Published var settings: AppSettings {
    didSet {
      guard settings != oldValue else { return }
      settings.save(defaults)
      settingsChanged(oldValue)
    }
  }

  let defaults: UserDefaults
  let db = ChatDB()
  let sender: MessageSending
  var modalOpen = false
  var onSettingsRequest: (() -> Void)?
  var onModeChange: (() -> Void)?
  var onHotkeyChange: (() -> Void)?
  var onPositionChange: (() -> Void)?

  private var watcher: FileWatcher?
  private(set) var lastRowID: Int64 = 0
  private var seenRows = Set<Int64>()
  private(set) var queue: [OutItem] = []
  private(set) var sendingKey: String? = nil
  private var queueTimer: Timer?
  private var pendingPings: [String: Date] = [:]
  var hoverInside = false
  private var hoverWork: DispatchWorkItem?
  /// Opened by click/swipe: same hover view, but stays open after the pointer leaves until an outside click or Esc.
  var pinnedOpen = false
  var onCollapseFocus: (() -> Void)?
  @Published var fullWindowOpen = false
  @Published var fullWindowSettings = false
  /// Bumped whenever the chat must scroll to the very bottom (send, incoming reply, island opens).
  @Published var scrollBottomTick = 0
  @Published var swipeReplyId: String? = nil
  @Published var swipeReplyX: CGFloat = 0
  func requestScrollToBottom() { scrollBottomTick += 1 }
  private var peekWork: DispatchWorkItem?
  private var lastBrainForAtt: (id: String, date: Date)? = nil
  private var tick: Timer?
  private var periodicCount = 0
  private var malformedStreak = 0
  private var lastEditDate: Int64? = nil
  /// ids already handled (acts sent / replies shown) – persisted so reopen + retries never duplicate.
  private var handledIds: [String] = []

  init(defaults: UserDefaults = .standard, sender: MessageSending = MessagesSender()) {
    self.defaults = defaults
    self.sender = sender
    self.settings = AppSettings.load(defaults)
    health.chatChosen = !settings.chatIdentifier.isEmpty
    health.connected = settings.connected
    WidgetRegistry.shared.registerBuiltins()
    draft = defaults.string(forKey: "bi.draft") ?? ""
    draftFiles = (defaults.stringArray(forKey: "bi.draftFiles") ?? []).filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    handledIds = defaults.stringArray(forKey: "bi.handledIds") ?? []
    prefs = Prefs.load(defaults)
    voiceBag = voice.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    loadThreads()
  }

  // MARK: threads
  private func loadThreads() {
    if let d = defaults.data(forKey: "bi.threads"), let t = try? JSONDecoder().decode([String: BrainThread].self, from: d) { threads = t }
    if threads[BIProtocol.generalThread] == nil { threads[BIProtocol.generalThread] = .general }
    if threads[BIProtocol.systemThread] == nil { threads[BIProtocol.systemThread] = .system }
    pinnedThreads = Array((defaults.stringArray(forKey: "bi.pinned") ?? []).prefix(2))
  }
  private func saveThreads() {
    if let d = try? JSONEncoder().encode(threads) { defaults.set(d, forKey: "bi.threads") }
  }
  func togglePin(_ id: String) {
    if let i = pinnedThreads.firstIndex(of: id) { pinnedThreads.remove(at: i) }
    else { pinnedThreads.append(id); if pinnedThreads.count > 2 { pinnedThreads.removeFirst() } }
    defaults.set(pinnedThreads, forKey: "bi.pinned")
  }
  func openThread(_ id: String) {
    resetChatWindow()
    activeThread = id
    threadScreen = false
    mainChat = false
    threads[id]?.unread = 0
    saveThreads()
  }
  /// Efi reopens an archived thread locally (and the brain is told via the next message's t=).
  func reopenThread(_ id: String) {
    threads[id]?.archived = false
    threads[id]?.status = .open
    openThread(id)
  }
  /// Thread a brain message belongs to: its t=, else system for protocol types, else כללי. Never guessed.
  func threadFor(type: String, tid: String?) -> String {
    if BIProtocol.systemTypes.contains(type) { return BIProtocol.systemThread }
    guard let t = tid, !t.isEmpty else { return BIProtocol.generalThread }
    return t
  }
  private func touchThread(_ id: String, at: Date, unread: Bool) {
    var t = threads[id] ?? BrainThread(id: id, name: id)
    if at > t.lastActivity { t.lastActivity = at }
    if unread && id != activeThread { t.unread += 1 }
    threads[id] = t
    saveThreads()
  }
  private func applyThreadOp(_ tid: String, _ body: String, at: Date, historical: Bool) {
    guard let j = JSON.parse(body) else { return }
    var t = threads[tid] ?? BrainThread(id: tid, name: j["name"]?.string ?? tid)
    if let n = j["name"]?.string, !n.isEmpty { t.name = n }
    switch j["op"]?.string ?? "status" {
    case "open", "reopen": t.archived = false; t.status = .open
    case "close": t.archived = !t.permanent; t.status = .done
    default: break
    }
    if let s = j["status"]?.string, let st = ThreadStatus(rawValue: s == "waiting-for-efi" ? "waiting" : s) { t.status = st; if st == .done && !t.permanent { t.archived = true } }
    t.lastActivity = max(t.lastActivity, at)
    threads[tid] = t
    if let mv = j["move"]?.string {
      for i in messages.indices where messages[i].protoId == mv { messages[i].category = tid }
    }
    saveThreads()
    if !historical { Log.info("thread \(tid) op=\(j["op"]?.string ?? "status") status=\(t.status.rawValue)") }
  }

  private func markHandled(_ key: String) {
    guard !handledIds.contains(key) else { return }
    handledIds.append(key)
    if handledIds.count > 600 { handledIds.removeFirst(handledIds.count - 600) }
    defaults.set(handledIds, forKey: "bi.handledIds")
  }
  func isHandled(_ key: String) -> Bool { handledIds.contains(key) }

  private func saveLastSeen() { defaults.set(lastRowID, forKey: "bi.lastSeenRowID") }

  /// Full Disk Access probe – red dot immediately when lost.
  private func probeFDA() {
    guard health.dbOK else { return }
    if !ChatDB.probeReadable() { lostDB("probe") }
  }
  private func lostDB(_ why: String) {
    health.dbOK = false
    health.dbError = "אין גישה ל-chat.db"
    db.close()
    Log.error("chat.db access lost (\(why)) – Full Disk Access?")
    addSystem("⚠︎ אין גישה להודעות – בדוק גישה מלאה לדיסק")
  }

  // MARK: lifecycle
  func start() {
    Log.verbose = settings.verbose
    let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    Log.info("start v\(v) proto v\(BIProtocol.version) chat=\(settings.chatIdentifier.isEmpty ? "none" : "…" + String(settings.chatIdentifier.suffix(4))) connected=\(settings.connected)")
    openDB()
    refreshAutomation()
    tick = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.periodic() }
    }
  }

  private func periodic() {
    periodicCount += 1
    checkTimeouts()
    probeFDA()
    if !health.dbOK { openDB() }
    else if periodicCount % 2 == 0 { onDBChange(reason: "safety") }
    if periodicCount % 8 == 0 { refreshAutomation() }
  }

  func openDB() {
    let ok = db.open()
    health.dbOK = ok
    health.dbError = ok ? nil : db.lastError
    if ok {
      Log.info("chat.db open ok")
      recentChats = db.recentChats()
      lastEditDate = db.maxEditDate()
      loadHistory()
      startWatcher()
    } else {
      Log.warn("chat.db not readable (\(db.lastError ?? "?")) – Full Disk Access needed")
    }
  }

  func refreshChats() { if health.dbOK { recentChats = db.recentChats() } }

  func loadHistory() {
    messages.removeAll { !$0.demo }
    widgetState = widgetState.filter { k, _ in messages.contains { $0.id == k } }
    seenRows.removeAll()
    lastBrainForAtt = nil
    guard health.dbOK, !settings.chatIdentifier.isEmpty else { lastRowID = db.maxRowID(); return }
    let rows = db.lastMessages(chat: settings.chatIdentifier, limit: 300)
    lastRowID = rows.last?.rowid ?? db.maxRowID()
    let lastSeen = Int64(defaults.integer(forKey: "bi.lastSeenRowID"))
    for r in rows { ingest(r, historical: true) }
    if lastSeen > 0, let newest = messages.last(where: { $0.kind == .brain && ($0.rowid ?? 0) > lastSeen }) {
      unread = messages.filter { $0.kind == .brain && ($0.rowid ?? 0) > lastSeen }.count
      Log.info("\(unread) reply(ies) arrived while closed")
      showPeek(newest)
    }
    saveLastSeen()
    Log.info("history rows=\(rows.count) shown=\(messages.filter { $0.kind != .other }.count)")
  }

  private func startWatcher() {
    guard watcher == nil else { return }
    let base = NSHomeDirectory() + "/Library/Messages/"
    watcher = FileWatcher(paths: [base + "chat.db", base + "chat.db-wal"]) { [weak self] in
      Task { @MainActor in self?.onDBChange(reason: "fs") }
    }
    watcher?.start()
  }

  func onDBChange(reason: String) {
    guard health.dbOK, !settings.chatIdentifier.isEmpty else { return }
    guard let rows = db.messages(chat: settings.chatIdentifier, after: lastRowID) else {
      Log.error("db read failed: \(db.lastError ?? "?")")
      if !ChatDB.probeReadable() { lostDB("read") }
      return
    }
    if let m = rows.last?.rowid { lastRowID = max(lastRowID, m) }
    if !rows.isEmpty { Log.d("db change (\(reason)) new rows=\(rows.count)") }
    for r in rows { ingest(r, historical: false) }
    if !rows.isEmpty { saveLastSeen() }
    checkEdits()
    refreshOutgoingStatuses()
  }

  // MARK: ingest
  func ingest(_ r: DBMessage, historical: Bool) {
    if (2000...2006).contains(r.assocType) || (3000...3006).contains(r.assocType) {
      handleTapback(r, historical: historical)
      return
    }
    if r.assocType != 0 || r.itemType != 0 { return }
    if seenRows.contains(r.rowid) { return }
    seenRows.insert(r.rowid)
    if r.fromMe, r.service == "SMS", !historical, !smsWarning {
      smsWarning = true
      Log.warn("outgoing message went as SMS, not iMessage")
      addSystem("⚠︎ ההודעה נשלחה כ-SMS ולא כ-iMessage – בדוק את החיבור")
    }
    let atts = r.hasAttachments ? db.attachments(messageRowID: r.rowid) : []
    if let parsed = BIProtocol.parse(r.text) {
      if r.fromMe { ingestOwn(r, parsed.header, parsed.body) }
      else { ingestBrain(r, parsed.header, parsed.body, atts, historical: historical) }
      return
    }
    let bare = r.text.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    if !r.fromMe, !atts.isEmpty, bare.isEmpty {
      if routeAttachments(atts, at: r.date, historical: historical) { return }
    }
    // Unprefixed reply while exactly one question is open → attach to it as plain.
    if !r.fromMe, !bare.isEmpty, pending.count == 1, let open = pending.first {
      let tid = open.category == BIProtocol.generalThread ? nil : open.category
      ingestBrain(r, BIProtocol.Header(id: open.protoId, type: "plain", cat: tid), bare, atts, historical: historical)
      return
    }
    messages.append(IslandMessage(id: "r\(r.rowid)", protoId: "", kind: .other, fromMe: r.fromMe, type: "other",
                                  text: String(bare.prefix(300)), attachments: atts, status: .sent, date: r.date, rowid: r.rowid))
    // Build 16: an unprefixed reply / attachment from MOACH also answers earlier outgoing messages.
    if !r.fromMe {
      markAnswered(before: r.date)
      if !historical { autoPlayIncoming(atts, key: "r\(r.rowid)") }
    }
  }

  private func ingestOwn(_ r: DBMessage, _ h: BIProtocol.Header, _ body: String) {
    switch h.type {
    case "msg":
      // Build 20: messages sent with a task context reuse the task id, so the same id can appear more than once.
      // Match the local bubble still waiting for its row first, then a bubble already tied to this row.
      let sameId = messages.indices.filter { messages[$0].kind == .user && messages[$0].protoId == h.id }
      if let i = sameId.first(where: { messages[$0].rowid == nil }) ?? sameId.first(where: { messages[$0].rowid == r.rowid }) {
        if messages[i].rowid == nil { messages[i].rowid = r.rowid }
        messages[i].guid = r.guid
        applyRowStatus(i, delivered: r.delivered, error: r.error)
      } else {
        // Build 21: a leading task-context line becomes bubble metadata and is not shown as text.
        let ctx = BIProtocol.splitTaskContext(body)
        let lines = (ctx?.rest ?? body).components(separatedBy: "\n")
        let text = lines.filter { !$0.hasPrefix("📎 ") }.joined(separator: "\n")
        let names = lines.filter { $0.hasPrefix("📎 ") }.map { l -> String in
          let n = String(l.dropFirst(2))
          if let p = n.range(of: " (", options: .backwards) { return String(n[..<p.lowerBound]) }
          return n
        }
        var m = IslandMessage(id: "r\(r.rowid)", protoId: h.id, kind: .user, fromMe: true, type: "msg", text: text, date: r.date, rowid: r.rowid)
        m.guid = r.guid
        m.replyTo = h.re
        m.taskContextId = ctx?.id
        m.taskContextTitle = ctx?.title
        m.category = h.cat ?? BIProtocol.generalThread
        m.service = r.service
        m.attachments = names.map { Attachment(path: "", name: $0.trimmingCharacters(in: .whitespaces), mime: nil, bytes: 0) }
        m.status = r.error != 0 ? .failed : (r.delivered ? .delivered : .sent)
        m.sentAt = r.date
        messages.append(m)
      }
    case "act":
      if let j = JSON.parse(body), let re = j["re"]?.string, let w = j["w"]?.string, let v = j["value"],
         let i = messages.lastIndex(where: { $0.kind == .brain && $0.protoId == re && $0.type == w }) {
        applyAct(messageId: messages[i].id, type: w, value: v, at: r.date)
      }
    default:
      break
    }
  }

  private func ingestBrain(_ r: DBMessage, _ header: BIProtocol.Header, _ body: String, _ atts: [Attachment], historical: Bool) {
    var h = header
    // Build 21: MOACH sometimes answers with the island's own text type "msg" instead of "plain".
    // Treat it as a normal plain-text reply (no malformed warning, no malformed streak).
    if h.type == "msg" { h.type = "plain" }
    switch h.type {
    case "ack": handleAck(h, body, historical: historical); return
    case "pong": handlePong(h); return
    case "thread":
      if let tid = h.cat, !tid.isEmpty { applyThreadOp(tid, body, at: r.date, historical: historical) }
      return
    case "hb":
      for i in messages.indices where messages[i].kind == .user && (h.id == messages[i].protoId || pending.count == 1) && [.sent, .delivered, .waiting, .timeout].contains(messages[i].status) {
        messages[i].status = .waiting
        messages[i].sentAt = Date()
        messages[i].statusNote = (JSON.parse(body)?["text"]?.string ?? "המוח עדיין עובד") + " · " + timeString(r.date)
      }
      if !historical { Log.d("heartbeat id=\(h.id)") }
      return
    case "status":
      if let i = messages.lastIndex(where: { $0.kind == .user && $0.protoId == h.id }), messages[i].status != .replied {
        messages[i].status = .waiting
        messages[i].statusNote = JSON.parse(body)?["text"]?.string ?? String(body.prefix(80))
      }
      return
    default: break
    }
    // Dedupe: a resend of the same reply (network drop / retry) must not show twice.
    if messages.contains(where: { $0.kind == .brain && $0.protoId == h.id && $0.type == h.type && $0.text == body && $0.rowid != r.rowid }) {
      Log.d("duplicate reply id=\(h.id) type=\(h.type) skipped")
      return
    }
    var m = IslandMessage(id: "r\(r.rowid)", protoId: h.id, kind: .brain, fromMe: false, type: h.type, text: body,
                          attachments: atts, status: .sent, date: r.date, rowid: r.rowid)
    m.category = threadFor(type: h.type, tid: h.cat)
    m.urgent = h.urgent
    // update/close of an existing card with the same id (upd, or same id with new body)
    if let p = JSON.parse(body), (p["closed"]?.bool ?? false) {
      for i in messages.indices where messages[i].kind == .brain && messages[i].protoId == h.id && messages[i].rowid != r.rowid {
        messages[i].closed = true
      }
      m.closed = true
    }
    if h.type == "upd" || (h.type == "task") {
      // Build 22: always update the task card itself. MOACH reuses the task id on its text replies
      // (⟦ב⟧jbs2|msg …), so "last brain message with this id" could be a text bubble, and the task card
      // never received its done/canceled update.
      let sameId = messages.indices.filter { messages[$0].kind == .brain && messages[$0].protoId == h.id && messages[$0].rowid != r.rowid }
      if let i = sameId.last(where: { messages[$0].type == "task" })
        ?? (h.type == "upd" ? sameId.last(where: { messages[$0].payload != nil }) : nil) {
        if let p = JSON.parse(body), body.count <= BIProtocol.maxCardChars {
          var merged = messages[i].payload?.object ?? [:]
          for (k, v) in (p.object ?? [:]) { merged[k] = v }
          messages[i].payload = .object(merged)
          messages[i].date = r.date
          if p["closed"]?.bool ?? false { messages[i].closed = true }
          if let t = p["title"]?.string { _ = t }
        }
        Log.info("card \(h.id) updated in place")
        return
      }
      if h.type == "upd" { return }
    }
    m.replyTo = h.re
    touchThread(m.category ?? BIProtocol.generalThread, at: r.date, unread: !historical)
    if h.type != "plain" {
      if let spec = WidgetRegistry.shared.spec(h.type) {
        if body.count > BIProtocol.maxCardChars { m.malformed = true; Log.warn("card '\(h.type)' id=\(h.id) too long (\(body.count) > \(BIProtocol.maxCardChars)) → text") }
        else if let j = JSON.parse(body), spec.validate(j) { m.payload = j }
        else { m.malformed = true; Log.warn("malformed '\(h.type)' payload id=\(h.id) len=\(body.count) → shown as text") }
      } else {
        m.malformed = true
        Log.warn("unknown type '\(h.type)' id=\(h.id) → shown as text")
      }
    }
    messages.append(m)
    requestScrollToBottom()
    lastBrainForAtt = (m.id, r.date)
    claimHeld(for: m.id)
    markAnswered(before: r.date)
    if !historical { autoPlayIncoming(messages.first(where: { $0.id == m.id })?.attachments ?? atts, key: m.id, player: m.type == "player") }
    if !historical && h.type != "plain" {
      if m.malformed {
        malformedStreak += 1
        if malformedStreak >= 3 && target != nil {
          malformedStreak = 0
          Log.warn("3 malformed replies in a row → resending setup")
          addSystem("3 תשובות לא תקינות ברצף – שולח למוח את ההגדרה שוב")
          runSetup(update: settings.connected)
        }
      } else { malformedStreak = 0 }
    }
    if let i = messages.lastIndex(where: { $0.kind == .user && $0.protoId == h.id }) {
      messages[i].status = .replied
      messages[i].statusNote = nil
    }
    if !historical {
      Log.info("reply id=\(h.id) type=\(h.type)\(m.malformed ? " (fallback)" : "") len=\(body.count) atts=\(atts.count)")
      popForReply(m)
      notifyReply(m)
    }
  }

  // MARK: pop on reply
  func popForReply(_ m: IslandMessage) {
    unread += 1
    guard mode == .collapsed else { return }
    popUrgent = m.urgent
    withAnimation(islandSpring) { peek = m }
    peekWork?.cancel()
    if m.urgent { return } // urgent stays until hovered / opened
    let w = DispatchWorkItem { [weak self] in
      guard let self, !self.hoverInside else { return }
      withAnimation(islandSpring) { self.peek = nil; self.popUrgent = false }
    }
    peekWork = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: w)
  }

  func notifyReply(_ m: IslandMessage) {
    guard !prefs.muted else { return }
    if prefs.soundOn {
      SystemSounds.play(m.urgent ? prefs.urgentSound : prefs.soundName, volume: prefs.volume)
    }
    if prefs.banner, mode == .collapsed {
      Banner.post(title: brainName + (m.urgent ? " · חשוב" : ""), body: String(previewText(m).prefix(140)))
    }
  }

  /// iMessage edits: re-read edited brain messages and update the same bubble in place.
  private func checkEdits() {
    guard let since = lastEditDate else { return }
    let rows = db.edited(chat: settings.chatIdentifier, since: since)
    for (r, ded) in rows {
      lastEditDate = max(lastEditDate ?? 0, ded)
      guard !r.fromMe, let i = messages.firstIndex(where: { $0.rowid == r.rowid }) else { continue }
      let parsed = BIProtocol.parse(r.text)
      let body = parsed?.body ?? r.text.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
      messages[i].text = body
      messages[i].edited = true
      if let t = parsed?.header.type, t != "plain", t != "msg", let spec = WidgetRegistry.shared.spec(t),
         body.count <= BIProtocol.maxCardChars, let j = JSON.parse(body), spec.validate(j) {
        messages[i].type = t; messages[i].payload = j; messages[i].malformed = false
      }
      Log.info("edited reply updated in place id=\(messages[i].protoId)")
    }
  }

  private func applyRowStatus(_ i: Int, delivered: Bool, error: Int) {
    if error != 0 {
      messages[i].status = .failed
      messages[i].statusNote = "שגיאת iMessage \(error)"
      Log.warn("iMessage error \(error) for id=\(messages[i].protoId)")
    } else if delivered, [.sent, .sending, .queued].contains(messages[i].status) {
      messages[i].status = .delivered
      scheduleWaiting(messages[i].id, after: 1.2)
    }
  }

  private func refreshOutgoingStatuses() {
    let watch = messages.filter { $0.kind == .user && !$0.demo && $0.rowid != nil && [.sent, .delivered, .waiting].contains($0.status) }
    guard !watch.isEmpty else { return }
    let st = db.statuses(rowids: watch.compactMap { $0.rowid })
    for m in watch {
      guard let rid = m.rowid, let s = st[rid], let i = messages.firstIndex(where: { $0.id == m.id }) else { continue }
      if s.error != 0 || (s.delivered && messages[i].status == .sent) { applyRowStatus(i, delivered: s.delivered, error: s.error) }
    }
  }

  private func handleAck(_ h: BIProtocol.Header, _ body: String, historical: Bool) {
    let j = JSON.parse(body)
    let code = j?["code"]?.string ?? body
    guard !settings.ackCode.isEmpty, code.contains(settings.ackCode) || body.contains(settings.ackCode) else {
      if !historical { Log.warn("ack with wrong/old code id=\(h.id)") }
      return
    }
    if settings.connected && historical { return }
    var s = settings
    s.connected = true
    s.protoVersion = j?["v"]?.int ?? BIProtocol.version
    s.connectedAt = Date()
    s.pendingSetupId = ""
    settings = s
    health.connected = true
    Log.info("handshake ok · protocol v\(s.protoVersion)")
    if !historical {
      addSystem("המוח מחובר ✓ · פרוטוקול v\(s.protoVersion)")
      let cid = BIProtocol.newId()
      enqueue(OutItem(key: cid, msgId: nil, fullText: BIProtocol.build(id: cid, type: "connected", re: h.id, body: BIProtocol.connectedText), files: [], notBefore: Date(), label: "connected"))
    }
  }

  private func handlePong(_ h: BIProtocol.Header) {
    guard let start = pendingPings.removeValue(forKey: h.id) else { return }
    let ms = Int(Date().timeIntervalSince(start) * 1000)
    lastPingMs = ms
    pingInFlight = false
    Log.info("pong id=\(h.id) rtt=\(ms)ms")
    addSystem("פינג: \(ms) ms")
  }

  // MARK: widget state
  func setState(_ id: String, _ k: String, _ v: JSON) {
    var st = widgetState[id] ?? [:]
    st[k] = v
    widgetState[id] = st
  }

  func applyAct(messageId: String, type: String, value: JSON, at: Date) {
    var st = widgetState[messageId] ?? [:]
    if let custom = WidgetRegistry.shared.spec(type)?.applyAct { custom(&st, value) }
    else { st["value"] = value; st["done"] = .bool(true) }
    st["at"] = .number(at.timeIntervalSince1970)
    widgetState[messageId] = st
  }

  func respond(_ m: IslandMessage, value: JSON, files: [URL] = []) {
    let key = "act:" + m.protoId + ":" + m.type + ":" + m.id
    if (widgetState[m.id]?["done"]?.bool ?? false) && m.type != "checklist" && isHandled(key) { return }
    applyAct(messageId: m.id, type: m.type, value: value, at: Date())
    if m.demo { Log.info("demo act w=\(m.type) – not sent"); return }
    guard target != nil else { addSystem("לא נבחר צ׳אט – התשובה לא נשלחה"); return }
    let pid = BIProtocol.newId()
    let q = m.payload?["q"]?.string ?? m.payload?["title"]?.string ?? WidgetRegistry.shared.spec(m.type)?.title ?? ""
    var o: [String: JSON] = ["re": .string(m.protoId), "w": .string(m.type), "q": .string(q), "value": value]
    if let l = value["label"]?.string { o["label"] = .string(l) }
    else if let ls = value["labels"]?.array { o["label"] = .string(ls.compactMap { $0.string }.joined(separator: ", ")) }
    let payload = JSON.object(o)
    markHandled(key)
    enqueue(OutItem(key: pid, msgId: nil, fullText: BIProtocol.build(id: pid, type: "act", re: m.protoId, cat: m.category, body: payload.serialized()), files: files, notBefore: Date(), label: "act"))
    Log.info("act queued re=\(m.protoId) w=\(m.type) files=\(files.count)")
  }

  // MARK: sending
  var target: SendTarget? {
    if !settings.chatGuid.isEmpty { return .chat(guid: settings.chatGuid) }
    if !settings.chatIdentifier.isEmpty { return .handle(settings.chatIdentifier) }
    return nil
  }

  func sendDraft() {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    let files = draftFiles
    guard !text.isEmpty || !files.isEmpty else { return }
    guard target != nil else {
      addSystem("קודם צריך לבחור את הצ׳אט של המוח בהגדרות")
      settingsPage = .chat
      onSettingsRequest?()
      return
    }
    let task = replyTask
    // Build 20: a message written in a task context is sent in that task's thread: ⟦ב⟧<task id>|msg|…
    let pid = (task?.protoId.isEmpty == false) ? task!.protoId : BIProtocol.newId()
    var body = text
    for f in files { body += (body.isEmpty ? "" : "\n") + BIProtocol.fileLine(f) }
    let re = replyTo?.protoId
    let tid = task != nil ? threadOf(task!) : (mainChat ? BIProtocol.generalThread : activeThread)
    var m = IslandMessage(id: "l-" + UUID().uuidString, protoId: pid, kind: .user, fromMe: true, type: "msg", text: text)
    m.replyTo = re
    m.category = tid
    if let task, !task.protoId.isEmpty {
      // Build 21: the body says which task this is about, so MOACH sees the task title and id.
      let title = taskTitle(task)
      body = BIProtocol.taskContextLine(title: title, id: task.protoId) + (body.isEmpty ? "" : "\n" + body)
      m.taskContextId = task.protoId
      m.taskContextTitle = title
    }
    replyTo = nil
    if task != nil { withAnimation(islandSpring) { replyTask = nil } }
    m.attachments = files.map { Attachment(local: $0) }
    m.status = .queued
    withAnimation(islandSpring) { messages.append(m) }
    requestScrollToBottom()
    draft = ""
    draftFiles = []
    enqueue(OutItem(key: pid, msgId: m.id, fullText: BIProtocol.build(id: pid, type: "msg", re: re, cat: tid == BIProtocol.generalThread ? nil : tid, body: body), files: files,
                    notBefore: Date().addingTimeInterval(settings.sendDelay), label: "msg"))
    Log.info("queued msg id=\(pid) len=\(text.count) files=\(files.count) delay=\(settings.sendDelay)s")
  }

  // MARK: explicit ⌘V paste of files/images (no automatic clipboard detection)
  func pasteFromClipboardIfMedia() -> Bool {
    if let urls = SmartClipboard.shared.fileURLs(), !urls.isEmpty {
      for u in urls where !draftFiles.contains(u) && fileOK(u) { draftFiles.append(u) }
      return true
    }
    let pb = NSPasteboard.general
    let hasPlainText = !(pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    if !hasPlainText, let img = SmartClipboard.shared.image(from: pb),
       let u = SmartClipboard.shared.saveImageToTempPNG(img), fileOK(u) {
      draftFiles.append(u)
      return true
    }
    return false
  }

  // MARK: voice messages
  func startVoiceRecording() {
    voice.start { [weak self] err in self?.removeVoiceKeys(); self?.addSystem(err) }
    installVoiceKeys()
  }

  /// While recording: Return/Enter = stop & send, Esc = cancel. Monitor exists only while recording (0% idle CPU).
  private func installVoiceKeys() {
    guard voiceKeyMonitor == nil else { return }
    voiceKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self else { return e }
      guard self.voice.isRecording else { return e }   // permission prompt may still be pending
      if e.keyCode == 36 || e.keyCode == 76 { self.sendVoiceRecording(); return nil }
      if e.keyCode == 53 { self.cancelVoiceRecording(); return nil }
      return e
    }
  }

  private func removeVoiceKeys() {
    if let m = voiceKeyMonitor { NSEvent.removeMonitor(m); voiceKeyMonitor = nil }
  }

  func cancelVoiceRecording() {
    voice.cancel()
    removeVoiceKeys()
  }

  func sendVoiceRecording() {
    let url = voice.stopAndFinish()
    removeVoiceKeys()
    guard let url else { return }
    guard target != nil else {
      addSystem("קודם צריך לבחור את הצ׳אט של המוח בהגדרות")
      settingsPage = .chat
      onSettingsRequest?()
      return
    }
    let task = replyTask
    let pid = (task?.protoId.isEmpty == false) ? task!.protoId : BIProtocol.newId()
    var body = BIProtocol.fileLine(url)
    let re = replyTo?.protoId
    let tid = task != nil ? threadOf(task!) : (mainChat ? BIProtocol.generalThread : activeThread)
    var m = IslandMessage(id: "l-" + UUID().uuidString, protoId: pid, kind: .user, fromMe: true, type: "msg", text: "")
    m.replyTo = re
    m.category = tid
    if let task, !task.protoId.isEmpty {
      let title = taskTitle(task)
      body = BIProtocol.taskContextLine(title: title, id: task.protoId) + "\n" + body
      m.taskContextId = task.protoId
      m.taskContextTitle = title
    }
    replyTo = nil
    if task != nil { withAnimation(islandSpring) { replyTask = nil } }
    m.attachments = [Attachment(local: url)]
    m.status = .queued
    withAnimation(islandSpring) { messages.append(m) }
    requestScrollToBottom()
    enqueue(OutItem(key: pid, msgId: m.id, fullText: BIProtocol.build(id: pid, type: "msg", re: re, cat: tid == BIProtocol.generalThread ? nil : tid, body: body), files: [url],
                    notBefore: Date(), label: "voice"))
    Log.info("queued voice msg id=\(pid) file=\(url.lastPathComponent)")
  }

  func toggleVoiceFromHotkey() {
    if voice.isRecording {
      sendVoiceRecording()
    } else {
      if fullWindowOpen {
        FullChatWindow.shared.show(settings: false)
      } else {
        openIslandForCompose(focus: false)
      }
      startVoiceRecording()
    }
  }

  func enqueue(_ item: OutItem) {
    queue.append(item)
    pumpQueue()
  }

  func pumpQueue() {
    queueTimer?.invalidate()
    queueTimer = nil
    guard sendingKey == nil else { return }
    let now = Date()
    guard let idx = queue.firstIndex(where: { $0.notBefore <= now }) else {
      if let next = queue.map({ $0.notBefore }).min() {
        queueTimer = Timer.scheduledTimer(withTimeInterval: max(0.05, next.timeIntervalSince(now)), repeats: false) { [weak self] _ in
          Task { @MainActor in self?.pumpQueue() }
        }
      }
      return
    }
    guard let target else {
      let item = queue.remove(at: idx)
      setStatus(item.msgId, .failed, note: "לא נבחר צ׳אט")
      pumpQueue()
      return
    }
    var item = queue[idx]
    item.attempts += 1
    queue[idx] = item
    sendingKey = item.key
    setStatus(item.msgId, .sending, note: item.attempts > 1 ? "שולח · ניסיון \(item.attempts)" : nil)
    Log.info("sending \(item.label) id=\(item.key) attempt=\(item.attempts)")
    let started = Date()
    let key = item.key
    sender.send(text: item.fullText, files: item.files, target: target) { [weak self] result in
      Task { @MainActor in self?.finishSend(key: key, result: result, started: started) }
    }
  }

  private func finishSend(key: String, result: Result<Void, SendError>, started: Date) {
    sendingKey = nil
    guard let idx = queue.firstIndex(where: { $0.key == key }) else { pumpQueue(); return }
    var item = queue[idx]
    switch result {
    case .success:
      queue.remove(at: idx)
      Log.info("sent \(item.label) id=\(key) in \(Int(Date().timeIntervalSince(started) * 1000))ms")
      if let mid = item.msgId, let i = messages.firstIndex(where: { $0.id == mid }) {
        messages[i].status = .sent
        messages[i].statusNote = nil
        messages[i].sentAt = Date()
        scheduleWaiting(mid, after: 4)
      }
      if item.label == "ping" { pendingPings[key] = started }
      if item.label == "protoupd" || item.label == "setup" {
        prefs.sentProtoVersion = ProtoInfo.version
        prefs.save(defaults)
        objectWillChange.send()
      }
      if health.automation != .granted { health.automation = .granted }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.onDBChange(reason: "after-send") }
    case .failure(let e):
      Log.error("send failed \(item.label) id=\(key) code=\(e.code) \(String(e.message.prefix(140)))")
      if e.isPermission {
        queue.remove(at: idx)
        health.automation = .denied
        setStatus(item.msgId, .failed, note: "אין הרשאה לשלוט ב-Messages")
        if item.label == "ping" { pingInFlight = false }
      } else if item.attempts < 4 {
        let delays: [Double] = [0, 3, 10, 30]
        item.notBefore = Date().addingTimeInterval(delays[min(item.attempts, 3)])
        queue[idx] = item
        setStatus(item.msgId, .queued, note: "Messages לא זמין · ניסיון חוזר")
      } else {
        queue.remove(at: idx)
        setStatus(item.msgId, .failed, note: nil)
        if item.label == "ping" { pingInFlight = false }
      }
    }
    pumpQueue()
  }

  private func setStatus(_ msgId: String?, _ s: MsgStatus, note: String?) {
    guard let msgId, let i = messages.firstIndex(where: { $0.id == msgId }) else { return }
    messages[i].status = s
    messages[i].statusNote = note
  }

  private func scheduleWaiting(_ msgId: String, after: Double) {
    DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
      guard let self, let i = self.messages.firstIndex(where: { $0.id == msgId }) else { return }
      if [.sent, .delivered].contains(self.messages[i].status) { self.messages[i].status = .waiting }
    }
  }

  func canCancel(_ m: IslandMessage) -> Bool {
    if m.demo { return m.status == .queued }
    return queue.contains { $0.msgId == m.id && $0.key != sendingKey }
  }

  func cancel(_ msgId: String) {
    if let i = messages.firstIndex(where: { $0.id == msgId }), messages[i].demo {
      messages[i].status = .cancelled; return
    }
    guard let idx = queue.firstIndex(where: { $0.msgId == msgId }) else { return }
    if queue[idx].key == sendingKey { Log.warn("cancel too late – already sending"); return }
    let item = queue.remove(at: idx)
    setStatus(msgId, .cancelled, note: nil)
    Log.info("cancelled id=\(item.key) before send")
    pumpQueue()
  }

  func retry(_ m: IslandMessage) {
    if m.demo {
      setStatus(m.id, .sending, note: nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.setStatus(m.id, .sent, note: nil) }
      return
    }
    let local = m.attachments.filter { !$0.path.isEmpty && FileManager.default.fileExists(atPath: $0.path) }.map { $0.url }
    var body = m.text
    if !local.isEmpty { body += (body.isEmpty ? "" : "\n") + "📎 " + local.map { $0.lastPathComponent }.joined(separator: ", ") }
    if let cid = m.taskContextId { body = BIProtocol.taskContextLine(title: m.taskContextTitle ?? "משימה", id: cid) + (body.isEmpty ? "" : "\n" + body) }
    setStatus(m.id, .queued, note: nil)
    if let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i].sentAt = nil }
    let cat = m.category ?? BIProtocol.generalThread
    enqueue(OutItem(key: m.protoId, msgId: m.id, fullText: BIProtocol.build(id: m.protoId, type: "msg", re: m.replyTo, cat: cat == BIProtocol.generalThread ? nil : cat, body: body), files: local, notBefore: Date(), label: "msg"))
    Log.info("resend id=\(m.protoId)")
  }

  private func checkTimeouts() {
    let limit = settings.replyTimeoutMin * 60
    for i in messages.indices where messages[i].kind == .user && !messages[i].demo && [.sent, .delivered, .waiting].contains(messages[i].status) {
      if let s = messages[i].sentAt, Date().timeIntervalSince(s) > limit {
        messages[i].status = .timeout
        Log.warn("timeout id=\(messages[i].protoId)")
      }
    }
  }

  // MARK: setup / ping
  func runSetup(update: Bool = false) {
    guard target != nil else { addSystem("קודם בחר את הצ׳אט של המוח"); return }
    let pid = BIProtocol.newId()
    let code = BIProtocol.newAckCode()
    var s = settings
    s.ackCode = code
    s.pendingSetupId = pid
    if !update { s.connected = false; s.protoVersion = 0 }
    settings = s
    health.connected = s.connected
    let text = BIProtocol.build(id: pid, type: update ? "upd" : "setup", version: BIProtocol.version, body: BIProtocol.setupBody(id: pid, code: code, update: update))
    pendingPings[pid] = Date()
    malformedStreak = 0
    enqueue(OutItem(key: pid, msgId: nil, fullText: text, files: [], notBefore: Date(), label: update ? "upd" : "setup"))
    Log.info("\(update ? "update" : "setup") queued id=\(pid)")
    addSystem(update ? "נשלח עדכון פרוטוקול למוח" : "נשלחה הודעת הגדרה למוח · ממתין לאישור")
  }

  var setupPreview: String {
    BIProtocol.build(id: "abcd", type: "setup", version: BIProtocol.version, body: BIProtocol.setupBody(id: "abcd", code: "ACK-XXXXXX", update: false))
  }

  func ping() {
    guard target != nil else { return }
    let pid = BIProtocol.newId()
    pingInFlight = true
    enqueue(OutItem(key: pid, msgId: nil, fullText: BIProtocol.build(id: pid, type: "ping", body: ""), files: [], notBefore: Date(), label: "ping"))
    DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in
      guard let self, self.pendingPings[pid] != nil else { return }
      self.pendingPings[pid] = nil
      self.pingInFlight = false
      Log.warn("ping \(pid) no pong in 180s")
    }
  }

  // MARK: settings
  func prefsChanged() {
    prefs.save(defaults)
    SelectionHotKey.shared.register(comboForSetting(prefs.selectionHotkey))
    VoiceHotKey.shared.register(comboForSetting(prefs.voiceHotkey))
  }

  // MARK: protocol update (only when Efi presses the button)
  func sendProtocolUpdate() {
    guard target != nil else { addSystem("קודם בחר את הצ׳אט של " + brainName); return }
    let pid = BIProtocol.newId()
    let last = prefs.sentProtoVersion
    let body = BIProtocol.setupBody(id: pid, code: settings.ackCode.isEmpty ? "—" : settings.ackCode, update: true)
      + "\n\nגרסה: v\(ProtoInfo.version)\nשינויים מאז v\(last.isEmpty ? "2.0" : last):\n" + (ProtoInfo.since(last).isEmpty ? ProtoInfo.since("") : ProtoInfo.since(last))
      + "\n\nהמפרט המלא מצורף: PROTOCOL.md"
    var files: [URL] = []
    if let u = Bundle.main.url(forResource: "PROTOCOL", withExtension: "md") {
      let dst = FileManager.default.temporaryDirectory.appendingPathComponent("PROTOCOL.md")
      try? FileManager.default.removeItem(at: dst)
      try? FileManager.default.copyItem(at: u, to: dst)
      files = [dst]
    }
    enqueue(OutItem(key: pid, msgId: nil, fullText: BIProtocol.build(id: pid, type: "upd", version: BIProtocol.version, body: body), files: files, notBefore: Date(), label: "protoupd"))
    Log.info("protocol update v\(ProtoInfo.version) queued id=\(pid) files=\(files.count)")
    addSystem("נשלח עדכון פרוטוקול v\(ProtoInfo.version) ל" + brainName)
  }

  // MARK: quote selected text
  func prefillQuote(_ text: String, source: String) {
    let quoted = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
    let head = source.isEmpty ? "" : "(מתוך \(source))\n"
    draft = (draft.isEmpty ? "" : draft + "\n") + head + quoted + "\n"
    threadScreen = false
    resetChatWindow()
    mainChat = true
    openIslandForCompose()
    Log.info("selection prefilled len=\(text.count)")
  }
  func grabSelection() {
    if !SelectionGrabber.trusted {
      SelectionGrabber.askTrust()
      addSystem("כדי לקלוט טקסט מסומן צריך לאשר ״נגישות״ (Accessibility) ל\"המוח\": הגדרות המערכת ← פרטיות ואבטחה ← נגישות")
      settingsPage = .permissions
      onSettingsRequest?()
      return
    }
    SelectionGrabber.grab { [weak self] s, app in
      guard let self else { return }
      if let s { self.prefillQuote(s, source: app) }
      else { self.openIslandForCompose(); self.addSystem("לא נמצא טקסט מסומן") }
    }
  }

  private func settingsChanged(_ old: AppSettings) {
    Log.verbose = settings.verbose
    health.chatChosen = !settings.chatIdentifier.isEmpty
    health.connected = settings.connected
    if settings.chatIdentifier != old.chatIdentifier {
      Log.info("chat changed → …\(settings.chatIdentifier.suffix(4))")
      loadHistory()
    }
    if settings.hotkey != old.hotkey { onHotkeyChange?() }
    if settings.position != old.position { onPositionChange?() }
  }

  func chooseChat(_ c: ChatInfo) {
    var s = settings
    if s.chatIdentifier != c.identifier { s.connected = false; s.protoVersion = 0 }
    s.chatIdentifier = c.identifier
    s.chatGuid = c.guid
    s.chatLabel = c.label
    settings = s
  }

  func chooseManual(_ raw: String) {
    let h = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
    guard !h.isEmpty else { return }
    if let c = recentChats.first(where: { $0.identifier == h }) { chooseChat(c); return }
    var s = settings
    if s.chatIdentifier != h { s.connected = false; s.protoVersion = 0 }
    s.chatIdentifier = h
    s.chatGuid = ""
    s.chatLabel = h
    settings = s
  }

  func refreshAutomation(ask: Bool = false) {
    DispatchQueue.global().async {
      let st = Automation.status(ask: ask)
      DispatchQueue.main.async {
        AppModel.shared.health.automation = st
        Log.d("automation(Messages)=\(st.rawValue)")
      }
    }
  }

  func requestAutomation() {
    let ws = NSWorkspace.shared
    if let url = ws.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS") {
      let cfg = NSWorkspace.OpenConfiguration()
      cfg.activates = false
      ws.openApplication(at: url, configuration: cfg) { _, _ in
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { AppModel.shared.refreshAutomation(ask: true) }
      }
    }
  }

  // MARK: island state
  var pending: [IslandMessage] { messages.filter { $0.kind == .user && [.queued, .sending, .sent, .delivered, .waiting].contains($0.status) } }
  var visibleMessages: [IslandMessage] { settings.showOther ? messages : messages.filter { $0.kind != .other } }
  var compactItems: [IslandMessage] {
    let vis = messages.filter { $0.kind == .user || $0.kind == .brain || $0.kind == .system }
    return Array(vis.suffix(3))
  }
  var hotkeyLabel: String? {
    let p = Hotkeys.preset(settings.hotkey)
    return p.id == "none" ? nil : p.label
  }

  func previewText(_ m: IslandMessage) -> String {
    if let p = m.payload, !m.malformed {
      return p["q"]?.string ?? p["title"]?.string ?? WidgetRegistry.shared.spec(m.type)?.title ?? ""
    }
    let t = m.text.components(separatedBy: "\n").first ?? ""
    return t.isEmpty ? (m.attachments.isEmpty ? "תשובה חדשה" : "📎 קובץ מצורף") : t
  }

  /// Opens the real full app window (the old 3rd island state is gone).
  func expand(focus: Bool = true) {
    FullChatWindow.shared.show()
  }

  private func expandLegacyUnused(focus: Bool = true) {
    if mode != .expanded {
      threadScreen = false
      resetChatWindow()
      mainChat = true
    }
    pinnedOpen = false
    popUrgent = false
    withAnimation(islandSpring) {
      mode = .expanded
      peek = nil
    }
    unread = 0
    if focus { focusTick += 1 }
    onModeChange?()
  }

  /// Local system notes belong to "מערכת".

  /// Click/swipe on the collapsed island: open the hover view (same shape as hover), pinned.
  /// Opens the island in its expanded (hover) view, pinned, with the composer focused.
  /// Used by attachments, reply, selection quote, hotkey – never opens the full window.
  func openIslandForCompose(focus: Bool = true, pin: Bool = true) {
    if fullWindowOpen { if focus { focusTick += 1 }; return }
    if pin { pinnedOpen = true }
    popUrgent = false
    if mode != .hover {
      withAnimation(islandSpring) { mode = .hover; peek = nil }
      unread = 0
      onModeChange?()
    }
    if focus { focusTick += 1; IslandController.current?.focusComposerSoon() }
    requestScrollToBottom()
  }

  func openPinned() {
    pinnedOpen = true
    popUrgent = false
    if mode != .hover {
      withAnimation(islandSpring) { mode = .hover; peek = nil }
      unread = 0
      onModeChange?()
    }
    Log.info("opened by click/swipe (pinned hover view)")
    requestScrollToBottom()
  }

  func collapse() {
    pinnedOpen = false
    IslandController.current?.resignIslandKey()
    withAnimation(islandSpring) { mode = .collapsed }
    onModeChange?()
  }

  func toggle() { mode == .hover && pinnedOpen ? collapse() : openIslandForCompose() }

  func setHover(_ inside: Bool) {
    guard inside != hoverInside else { return }
    hoverInside = inside
    hoverWork?.cancel()
    let w = DispatchWorkItem { [weak self] in
      guard let self else { return }
      if inside, self.mode == .collapsed {
        withAnimation(islandSpring) { self.mode = .hover; self.peek = nil }
        self.unread = 0
        self.onModeChange?()
        self.focusTick += 1
        Log.d("hover expand -> focus composer")
        self.requestScrollToBottom()
      } else if !inside, self.mode == .hover, !self.pinnedOpen, !self.dropTargeted, !self.modalOpen, !self.voice.isRecording {
        // Hover-exit always collapses, even with typed text or attachments; the draft is kept.
        withAnimation(islandCollapseSpring) { self.mode = .collapsed }
        self.onModeChange?()
        IslandController.current?.resignIslandKey()
        Log.d("hover exit -> collapsed, key resigned")
      }
    }
    hoverWork = w
    DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.12 : 0.13), execute: w)
  }

  func showPeek(_ m: IslandMessage) {
    guard mode == .collapsed else { return }
    unread += 1
    guard settings.peek else { return }
    withAnimation(islandSpring) { peek = m }
    peekWork?.cancel()
    let w = DispatchWorkItem { [weak self] in withAnimation(islandSpring) { self?.peek = nil } }
    peekWork = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
  }

  func startReply(_ m: IslandMessage) {
    replyTo = m
    replyTask = nil
    openIslandForCompose()
  }

  /// Build 20: click (not hover) on a task orb -> expanded island with that task's context banner above the
  /// composer and the keyboard in the composer, ready to type.
  func openTaskContext(_ task: IslandMessage) {
    // Remember the app Efi was typing in before the island takes the keyboard (collapse returns focus to it).
    KeyReturn.noteFrontApp()
    orbDetailId = nil
    replyTo = nil
    withAnimation(islandSpring) { replyTask = task }
    openIslandForCompose()
    Log.info("task orb click -> task context id=\(task.protoId) thread=\(threadOf(task))")
  }

  func taskTitle(_ t: IslandMessage) -> String {
    let p = t.payload ?? .object([:])
    return p["title"]?.string ?? p["name"]?.string ?? "משימה"
  }

  func clearTaskContext() {
    withAnimation(islandSpring) { replyTask = nil }
  }

  func addSystem(_ text: String) {
    withAnimation(islandSpring) {
      var sm = IslandMessage(id: "s-" + UUID().uuidString, protoId: "", kind: .system, fromMe: false, type: "system", text: text)
      sm.category = BIProtocol.systemThread
      messages.append(sm)
    }
  }

  // MARK: files
  func pickDraftFiles() {
    openFilePanel(types: [], multiple: true) { [weak self] urls in
      guard let self else { return }
      for u in urls where !self.draftFiles.contains(u) && self.fileOK(u) { self.draftFiles.append(u) }
      if !urls.isEmpty { Log.info("attached \(urls.count) file(s) via picker") }
    }
  }

  func openFilePanel(types: [String], multiple: Bool, done: @escaping ([URL]) -> Void) {
    modalOpen = true
    let p = NSOpenPanel()
    p.allowsMultipleSelection = multiple
    p.canChooseDirectories = false
    p.canChooseFiles = true
    let uts = types.compactMap { UTType(filenameExtension: $0) }
    if !uts.isEmpty { p.allowedContentTypes = uts }
    NSApp.activate(ignoringOtherApps: true)
    p.begin { [weak self] resp in
      Task { @MainActor in
        self?.modalOpen = false
        done(resp == .OK ? p.urls : [])
      }
    }
  }

  func handleDrop(_ providers: [NSItemProvider]) -> Bool {
    var any = false
    for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      any = true
      _ = p.loadObject(ofClass: URL.self) { url, _ in
        guard let url else { return }
        Task { @MainActor in AppModel.shared.addDraftFile(url) }
      }
    }
    return any
  }

  /// 100MB limit with a clear message in the island.
  func fileOK(_ u: URL) -> Bool {
    let size = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    if size > BIProtocol.maxFileBytes {
      addSystem("⚠︎ \(u.lastPathComponent) גדול מדי (\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))) – המקסימום 100MB")
      Log.warn("file over limit rejected size=\(size)")
      if mode != .expanded { openIslandForCompose(focus: false) }
      return false
    }
    return true
  }

  /// Screenshot of a region (screencapture -i) → attached to the draft.
  /// Captures the ENTIRE screen under the pointer immediately (no region selection) and attaches it to the draft.
  func captureScreenshot() {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("BrainIsland", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HH.mm.ss"
    let url = dir.appendingPathComponent("צילום מסך \(f.string(from: Date())).png")
    let fromWindow = fullWindowOpen
    let mouse = NSEvent.mouseLocation
    let screens = NSScreen.screens
    let idx = screens.firstIndex { $0.frame.contains(mouse) } ?? 0
    modalOpen = true
    if !fromWindow { IslandController.current?.setIslandHidden(true) }
    let fw = FullChatWindow.shared.window
    let fwVisible = fromWindow && (fw?.isVisible ?? false)
    if fwVisible { fw?.alphaValue = 0 }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
      p.arguments = ["-x", "-D", "\(idx + 1)", url.path]
      p.terminationHandler = { _ in
        Task { @MainActor in
          let m = AppModel.shared
          m.modalOpen = false
          if fwVisible { fw?.alphaValue = 1; fw?.makeKeyAndOrderFront(nil) }
          if !fromWindow { IslandController.current?.setIslandHidden(false) }
          if FileManager.default.fileExists(atPath: url.path) {
            if !m.draftFiles.contains(url) { m.draftFiles.append(url) }
            Log.info("full screenshot attached fromWindow=\(fromWindow)")
          } else {
            Log.warn("screenshot failed (screen recording permission?)")
          }
          if fromWindow { m.focusTick += 1 } else { m.openIslandForCompose() }
        }
      }
      do { try p.run() } catch {
        Task { @MainActor in
          AppModel.shared.modalOpen = false
          if fwVisible { fw?.alphaValue = 1 }
          if !fromWindow { IslandController.current?.setIslandHidden(false) }
        }
        Log.error("screencapture failed")
      }
    }
  }


  func addDraftFile(_ u: URL) {
    guard fileOK(u) else { return }
    if !draftFiles.contains(u) { draftFiles.append(u) }
    Log.info("file attached via drop")
    openIslandForCompose()
  }

  // MARK: demo (local only – never sent)
  func injectDemo(types: [String]? = nil) {
    let list = types ?? WidgetRegistry.shared.order
    let pid = "demo" + BIProtocol.newId()
    var u = IslandMessage(id: "d-" + pid, protoId: pid, kind: .user, fromMe: true, type: "msg", text: "דמו: תראה לי ווידג׳טים")
    u.demo = true
    u.status = .replied
    messages.append(u)
    for (i, t) in list.enumerated() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 * Double(i)) { [weak self] in
        guard let self, let spec = WidgetRegistry.shared.spec(t) else { return }
        var m = IslandMessage(id: "d-\(t)-\(BIProtocol.newId())", protoId: pid, kind: .brain, fromMe: false, type: t, text: "", payload: spec.sample)
        m.demo = true
        withAnimation(islandSpring) { self.messages.append(m) }
      }
    }
    if mode != .expanded { openIslandForCompose(focus: false) }
    Log.info("demo injected \(list.count) widget(s)")
  }

  func injectStatusDemo() {
    let samples: [(String, MsgStatus)] = [("הודעה בתור (אפשר לבטל)", .queued), ("הודעה שנשלחת", .sending), ("הודעה שנשלחה", .sent),
                                           ("הודעה שנמסרה", .delivered), ("המוח חושב על זה", .waiting), ("הודעה שלא נשלחה", .failed), ("אין תשובה עדיין", .timeout)]
    for (t, s) in samples {
      var m = IslandMessage(id: "d-" + BIProtocol.newId(), protoId: "demo", kind: .user, fromMe: true, type: "msg", text: t)
      m.demo = true
      m.status = s
      messages.append(m)
    }
    if mode != .expanded { openIslandForCompose(focus: false) }
  }

  func injectPeekDemo(interactive: Bool) {
    collapse()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
      guard let self else { return }
      var m: IslandMessage
      if interactive, let spec = WidgetRegistry.shared.spec("choice") {
        m = IslandMessage(id: "d-" + BIProtocol.newId(), protoId: "demo", kind: .brain, fromMe: false, type: "choice", text: "", payload: spec.sample)
      } else {
        m = IslandMessage(id: "d-" + BIProtocol.newId(), protoId: "demo", kind: .brain, fromMe: false, type: "plain", text: "דמו: הסרטון של זמני שבת **מוכן לצפייה** ✨")
      }
      m.demo = true
      self.messages.append(m)
      self.showPeek(m)
    }
  }

  func injectMalformedDemo() {
    var m = IslandMessage(id: "d-" + BIProtocol.newId(), protoId: "demo", kind: .brain, fromMe: false, type: "choice", text: "{\"q\": \"שאלה עם JSON שבור\", \"options\": [")
    m.demo = true
    m.malformed = true
    messages.append(m)
    if mode != .expanded { openIslandForCompose(focus: false) }
  }

  func clearLocal() {
    messages.removeAll()
    widgetState.removeAll()
    loadHistory()
  }

  // MARK: attachments by filename (cards list their expected filenames; order is not guaranteed)
  struct HeldAtt { var att: Attachment; var date: Date }
  private var heldAtts: [HeldAtt] = []
  private var heldTimer: Timer?

  static func expectedFiles(_ m: IslandMessage) -> [String] {
    var out: [String] = []
    func walk(_ j: JSON) {
      switch j {
      case .string(let s):
        let n = (s as NSString).lastPathComponent
        if n.contains("."), !s.hasPrefix("http"), n.count < 200 { out.append(n) }
      case .array(let a): a.forEach(walk)
      case .object(let o): o.values.forEach(walk)
      default: break
      }
    }
    if let p = m.payload { walk(p) }
    if let f = m.payload?["files"]?.array { out += f.compactMap { $0.string ?? $0["name"]?.string } }
    return out
  }

  /// true = handled (attached or held).
  private func routeAttachments(_ atts: [Attachment], at: Date, historical: Bool) -> Bool {
    var rest: [Attachment] = []
    let recent = messages.indices.filter { messages[$0].kind == .brain && abs(at.timeIntervalSince(messages[$0].date)) < 600 }
    for a in atts {
      if let i = recent.last(where: { Self.expectedFiles(messages[$0]).contains(a.name) }) {
        messages[i].attachments.append(a)
        Log.d("attachment matched by name to card \(messages[i].protoId)")
      } else { rest.append(a) }
    }
    guard !rest.isEmpty else { return true }
    let expecting = recent.contains { !Self.expectedFiles(messages[$0]).isEmpty && messages[$0].attachments.isEmpty }
    // Build 17: audio that follows a player card still waiting for its file belongs to that card,
    // even when the file name differs from the name in the card.
    if rest.allSatisfy({ $0.isAudio }), let ci = waitingAudioCard(before: at) {
      messages[ci].attachments += rest
      Log.d("audio attached to waiting player card \(messages[ci].protoId)")
      if at > launchedAt || !historical { autoPlayIncoming(rest, key: messages[ci].id, player: true) }
      return true
    }
    if !historical, expecting {
      heldAtts += rest.map { HeldAtt(att: $0, date: at) }
      Log.d("holding \(rest.count) unmatched attachment(s) up to 30s")
      heldTimer?.invalidate()
      heldTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in Task { @MainActor in self?.flushHeld(force: true) } }
      return true
    }
    if let lb = lastBrainForAtt, at.timeIntervalSince(lb.date) < 180, at >= lb.date, let idx = messages.firstIndex(where: { $0.id == lb.id }) {
      messages[idx].attachments += rest
      Log.d("attached \(rest.count) file(s) to reply \(messages[idx].protoId)")
      return true
    }
    // historical attachment-only rows with no card: keep old behaviour (not shown), never invent כללי bubbles on reload
    if historical { return false }
    if !heldAtts.isEmpty || !expecting { return fallbackHeld(rest, at: at) }
    return false
  }

  /// Latest player card (audio, or unknown media) from the last 10 min that still has no file.
  func waitingAudioCard(before at: Date) -> Int? {
    messages.lastIndex { m in
      m.kind == .brain && m.type == "player" && m.attachments.isEmpty && !m.demo
        && at.timeIntervalSince(m.date) > -5 && at.timeIntervalSince(m.date) < 600
        && m.payload?["video"] == nil
    }
  }

  private func fallbackHeld(_ atts: [Attachment], at: Date) -> Bool {
    if atts.allSatisfy({ $0.isAudio }), let ci = waitingAudioCard(before: at.addingTimeInterval(60)) {
      messages[ci].attachments += atts
      Log.d("held audio attached to waiting player card \(messages[ci].protoId)")
      if at > launchedAt { autoPlayIncoming(atts, key: messages[ci].id, player: true) }
      return true
    }
    var m = IslandMessage(id: "h-" + UUID().uuidString, protoId: "", kind: .brain, fromMe: false, type: "plain", text: "", attachments: atts, status: .sent, date: at)
    m.category = BIProtocol.generalThread
    messages.append(m)
    touchThread(BIProtocol.generalThread, at: at, unread: false)
    markAnswered(before: at)
    if at > launchedAt { autoPlayIncoming(atts, key: m.id) }
    Log.d("\(atts.count) unmatched attachment(s) → כללי")
    return true
  }

  /// After a card arrives, give it held attachments whose names it lists.
  private func claimHeld(for id: String) {
    guard let i = messages.firstIndex(where: { $0.id == id }), !heldAtts.isEmpty else { return }
    let want = Self.expectedFiles(messages[i])
    guard !want.isEmpty else { return }
    var hit = heldAtts.filter { want.contains($0.att.name) }
    if hit.isEmpty, messages[i].type == "player", messages[i].payload?["video"] == nil {
      let audio = heldAtts.filter { $0.att.isAudio }
      if !audio.isEmpty { hit = audio }
    }
    guard !hit.isEmpty else { return }
    messages[i].attachments += hit.map { $0.att }
    if messages[i].date > launchedAt { autoPlayIncoming(hit.map { $0.att }, key: messages[i].id, player: messages[i].type == "player") }
    heldAtts.removeAll { h in hit.contains { $0.att.name == h.att.name } }
    Log.d("claimed \(hit.count) held attachment(s) for card \(messages[i].protoId)")
  }

  private func flushHeld(force: Bool) {
    guard force, !heldAtts.isEmpty else { return }
    let old = heldAtts
    heldAtts = []
    _ = fallbackHeld(old.map { $0.att }, at: old[0].date)
  }
}


// MARK: Build 16 – stuck "ממתין" fix + auto-play of incoming voice messages
extension AppModel {
  /// Any inbound content from MOACH answers every earlier outgoing message that is still waiting for a reply,
  /// even when MOACH replies with a different id (or no id / a bare attachment).
  func markAnswered(before date: Date) {
    for i in messages.indices where messages[i].kind == .user && !messages[i].demo
      && [.sent, .delivered, .waiting, .timeout].contains(messages[i].status)
      && (messages[i].sentAt ?? messages[i].date) <= date.addingTimeInterval(1) {
      messages[i].status = .replied
      messages[i].statusNote = nil
    }
  }

  /// Build 24: MOACH acknowledges with an iMessage tapback. Never shown as a bubble; marks Efi's message
  /// as answered (so "ממתין…" clears) and stores the reaction emoji on that bubble.
  func handleTapback(_ r: DBMessage, historical: Bool) {
    if seenRows.contains(r.rowid) { return }
    seenRows.insert(r.rowid)
    guard !r.fromMe else { return }
    let remove = r.assocType >= 3000
    let kind = remove ? r.assocType - 1000 : r.assocType
    let emoji: String = {
      switch kind {
      case 2000: return "❤️"
      case 2001: return "👍"
      case 2002: return "👎"
      case 2003: return "😂"
      case 2004: return "‼️"
      case 2005: return "❓"
      default: return r.assocEmoji.isEmpty ? "👍" : r.assocEmoji
      }
    }()
    var target: Int? = nil
    // 1) by guid: associated_message_guid is "p:<part>/<guid>" or "bp:<guid>"
    var g = r.assocGuid
    if let slash = g.lastIndex(of: "/") { g = String(g[g.index(after: slash)...]) }
    if g.hasPrefix("bp:") { g = String(g.dropFirst(3)) }
    if !g.isEmpty { target = messages.lastIndex { $0.kind == .user && $0.guid == g } }
    // 2) by protocol id quoted in the tapback text
    if target == nil, let parsed = BIProtocol.parse(r.text.components(separatedBy: "\u{201C}").last?.components(separatedBy: "\u{201D}").first ?? r.text) ?? BIProtocol.parse(r.text) {
      target = messages.lastIndex { $0.kind == .user && $0.protoId == parsed.header.id }
    }
    if target == nil, let q1 = r.text.firstIndex(of: "\u{201C}") {
      let inner = String(r.text[r.text.index(after: q1)...])
      if let parsed = BIProtocol.parse(inner) { target = messages.lastIndex { $0.kind == .user && $0.protoId == parsed.header.id } }
    }
    if let i = target { messages[i].reaction = remove ? nil : emoji }
    if !remove {
      if let i = target, [.sent, .delivered, .waiting, .timeout, .queued, .sending].contains(messages[i].status) {
        messages[i].status = .replied
        messages[i].statusNote = nil
      }
      // Same rule as any inbound content from MOACH: earlier waiting messages are answered too.
      markAnswered(before: r.date)
    }
    if !historical { Log.info("tapback \(remove ? "removed" : emoji) target=\(target.map { messages[$0].protoId } ?? "?")") }
  }

  /// Plays a newly arrived voice message / audio attachment / audio player card once (never historical ones).
  func autoPlayIncoming(_ atts: [Attachment], key: String, player: Bool = false) {
    guard !autoPlayedKeys.contains(key) else { return }
    guard let a = atts.first(where: { $0.isAudio && !$0.path.isEmpty && FileManager.default.fileExists(atPath: $0.path) }) else { return }
    autoPlayedKeys.insert(key)
    if VoicePlayback.shared.currentPath == a.path && VoicePlayback.shared.playing { return }
    VoicePlayback.shared.toggle(a.url)
    Log.info("auto-play voice \(a.name)\(player ? " (player card)" : "")")
  }
}
