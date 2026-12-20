import AppKit

/// Local QA command channel (no Apple Events). Enabled only when Settings → "מצב בדיקות" is on.
/// Commands are JSON lines appended to ~/Library/Application Support/BrainIsland/debug-cmd/cmd.jsonl
/// {"cmd":"sendProtocolUpdate"} | {"cmd":"send","text":"…","re":"<protoId optional>","t":"<thread optional>"}
/// {"cmd":"tap","id":"<protoId>","action":"approve|edit|reject|confirm|cancel|option|slot|answer","index":0,"text":"…"}
/// {"cmd":"expand"} | {"cmd":"collapse"} | {"cmd":"dump"}
@MainActor
final class DebugChannel {
  static let shared = DebugChannel()
  let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/BrainIsland/debug-cmd")
  var file: URL { dir.appendingPathComponent("cmd.jsonl") }
  private var offset: UInt64 = 0
  private var timer: Timer?
  private var src: DispatchSourceFileSystemObject?

  var enabled: Bool {
    get { UserDefaults.standard.bool(forKey: "bi.testMode") }
    set { UserDefaults.standard.set(newValue, forKey: "bi.testMode"); Log.info("test mode \(newValue ? "on" : "off")") }
  }

  func start() {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
    offset = size()
    let fd = open(dir.path, O_EVTONLY)
    if fd >= 0 {
      let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename], queue: .main)
      s.setEventHandler { [weak self] in self?.poll() }
      s.setCancelHandler { close(fd) }
      s.resume()
      src = s
    }
    let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in Task { @MainActor in self?.poll() } }
    t.tolerance = 0.5
    RunLoop.main.add(t, forMode: .common)
    timer = t
    Log.info("debug channel ready testMode=\(enabled)")
  }

  private func size() -> UInt64 {
    ((try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? NSNumber)?.uint64Value ?? 0
  }

  private func poll() {
    let sz = size()
    if sz < offset { offset = 0 }
    guard sz > offset, let h = try? FileHandle(forReadingFrom: file) else { return }
    try? h.seek(toOffset: offset)
    let data = (try? h.readToEnd()) ?? Data()
    try? h.close()
    offset = sz
    guard let text = String(data: data, encoding: .utf8) else { return }
    for line in text.split(separator: "\n") {
      let l = line.trimmingCharacters(in: .whitespaces)
      if l.isEmpty { continue }
      guard enabled else { Log.info("debug cmd ignored (test mode off)"); continue }
      guard let j = JSON.parse(l) else { Log.warn("debug cmd bad json len=\(l.count)"); continue }
      run(j)
    }
  }

  private func find(_ id: String) -> IslandMessage? {
    AppModel.shared.messages.last { $0.kind == .brain && $0.protoId == id && !$0.closed }
      ?? AppModel.shared.messages.last { $0.kind == .brain && $0.protoId == id }
  }

  func run(_ j: JSON) {
    let m = AppModel.shared
    let cmd = j["cmd"]?.string ?? ""
    switch cmd {
    case "sendProtocolUpdate":
      Log.info("debug cmd sendProtocolUpdate")
      m.sendProtocolUpdate()
    case "send":
      let text = j["text"]?.string ?? ""
      guard !text.isEmpty else { return }
      let saved = m.draft
      let savedFiles = m.draftFiles
      if let fs = j["files"]?.array { m.draftFiles = fs.compactMap { $0.string }.map { URL(fileURLWithPath: $0) } }
      let savedReply = m.replyTo
      if let re = j["re"]?.string, let target = find(re) { m.replyTo = target } else { m.replyTo = nil }
      m.draft = text
      m.sendDraft()
      m.draft = saved
      m.draftFiles = savedFiles
      m.replyTo = savedReply
      Log.info("debug cmd send len=\(text.count)")
    case "tap":
      guard let id = j["id"]?.string, let msg = find(id) else { Log.warn("debug tap: no card"); return }
      let action = j["action"]?.string ?? ""
      let idx = Int(j["index"]?.double ?? 0)
      let p = msg.payload
      var v: JSON? = nil
      switch (msg.type, action) {
      case ("approve", "approve"): v = .object(["approved": .bool(true), "edited": .bool(false)])
      case ("approve", "edit"): v = .object(["approved": .bool(true), "edited": .bool(true), "text": .string(j["text"]?.string ?? "")])
      case ("approve", "reject"): v = .object(["approved": .bool(false)])
      case ("confirm", "confirm"): v = .object(["confirm": .bool(true)])
      case ("confirm", "cancel"): v = .object(["confirm": .bool(false)])
      case ("choice", _), ("poll", _), ("slots", _):
        let key = msg.type == "slots" ? "slots" : "options"
        let opts = p?[key]?.array ?? []
        guard idx >= 0, idx < opts.count else { Log.warn("debug tap: bad index"); return }
        let label = opts[idx].string ?? opts[idx]["label"]?.string ?? ""
        v = .object(["index": .num(idx), "label": .string(label)])
      case ("task", "answer"):
        let opts = p?["waitingForEfi"]?["options"]?.array ?? []
        let a = j["text"]?.string ?? (idx < opts.count ? (opts[idx].string ?? "") : "")
        v = .object(["answer": .string(a), "label": .string(a)])
      default:
        if let raw = j["value"] { v = raw }
      }
      guard let value = v else { Log.warn("debug tap: unsupported type=\(msg.type) action=\(action)"); return }
      m.respond(msg, value: value)
      Log.info("debug cmd tap id=\(id) type=\(msg.type) action=\(action)")
    case "expand": m.expand(focus: false)
    case "collapse": m.collapse()
    case "simclick", "simswipe":
      // Runs the AppKit click/swipe-to-expand logic at the centre of the island (no real mouse event).
      guard let c = IslandController.current else { return }
      let r = c.islandScreenRectForDebug()
      let wp = c.panel.convertPoint(fromScreen: NSPoint(x: r.midX, y: r.midY))
      if cmd == "simclick" {
        c.trackClick(type: .leftMouseDown, location: wp, clickCount: 1)
        c.trackClick(type: .leftMouseUp, location: wp, clickCount: 1)
      } else {
        c.trackScroll(dx: 0, dy: -30, location: wp, began: true, ended: true)
      }
      Log.info("debug cmd \(cmd) mode=\(AppModel.shared.mode)")
    case "settings": FullChatWindow.shared.show(settings: true)
    case "closeFull": FullChatWindow.shared.window?.close()
    case "hoverpin": m.openIslandForCompose()
    case "localmsg":
      var d = IslandMessage(id: "d-" + BIProtocol.newId(), protoId: "demo", kind: (j["brain"]?.bool ?? false) ? .brain : .user, fromMe: !(j["brain"]?.bool ?? false), type: "plain", text: j["text"]?.string ?? "הודעת בדיקה מקומית (לא נשלחה) – שורה ארוכה כדי שהבועה תהיה גבוהה ונוכל לראות את הגלילה לתחתית הרשימה.")
      d.demo = true
      d.status = .delivered
      m.messages.append(d)
      Log.info("debug local demo message appended (not sent)")
    case "demo":
      let types = j["types"]?.array.compactMap { $0.string }
      m.injectDemo(types: types)
    case "localcard":
      var d = IslandMessage(id: "d-" + BIProtocol.newId(), protoId: j["id"]?.string ?? "demotask", kind: .brain, fromMe: false, type: j["type"]?.string ?? "task", text: "", payload: j["payload"])
      d.demo = true
      m.messages.append(d)
      Log.info("debug local demo card appended (not sent)")
    case "cleardemo": m.messages.removeAll { $0.demo }; m.loadHistory()
    case "dump": dump()
    default: Log.warn("debug cmd unknown")
    }
  }

  func dump() {
    let m = AppModel.shared
    var arr: [[String: Any]] = []
    for x in m.messages.suffix(60) {
      var d: [String: Any] = ["id": x.protoId, "kind": String(describing: x.kind), "type": x.type, "thread": x.category,
                              "len": x.text.count, "atts": x.attachments.count, "closed": x.closed, "malformed": x.malformed,
                              "urgent": x.urgent, "edited": x.edited, "status": String(describing: x.status), "demo": x.demo]
      if let re = x.replyTo { d["re"] = re }
      if let p = x.payload { d["keys"] = Array((p.object ?? [:]).keys).sorted(); if let s = p["state"]?.string { d["state"] = s }; if let pc = p["pct"]?.double { d["pct"] = pc } }
      if let st = m.widgetState[x.id] { d["done"] = st["done"]?.bool ?? false }
      if x.type == "plain" {
        let blocks = MDParser.parse(x.text)
        d["blocks"] = blocks.map { String(describing: $0).prefix(12).description }
      }
      let df = DateFormatter(); df.dateFormat = "HH:mm:ss"
      d["at"] = df.string(from: x.date)
      arr.append(d)
    }
    let tray = m.trayItems.map { $0.protoId + ":" + $0.type }
    let tasks = m.activeTasks.map { $0.protoId }
    let out: [String: Any] = ["mode": String(describing: m.mode), "mainChat": m.mainChat, "tray": tray, "activeTasks": tasks,
                              "connected": m.settings.connected, "sentProto": m.prefs.sentProtoVersion, "messages": arr]
    let data = (try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])) ?? Data()
    let dst = dir.appendingPathComponent("state.json")
    try? data.write(to: dst)
    Log.info("debug dump msgs=\(arr.count) tray=\(tray.count) tasks=\(tasks.count)")
  }
}

extension DebugChannel {
  static var isEnabledForLog: Bool { UserDefaults.standard.bool(forKey: "bi.testMode") }
}
