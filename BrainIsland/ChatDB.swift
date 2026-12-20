import Foundation
import SQLite3

/// Read-only access to ~/Library/Messages/chat.db (needs Full Disk Access).
final class ChatDB {
  static let path = NSHomeDirectory() + "/Library/Messages/chat.db"
  private var db: OpaquePointer?
  private(set) var lastError: String?
  private let TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  var isOpen: Bool { db != nil }

  @discardableResult
  func open() -> Bool {
    if db != nil { return true }
    var p: OpaquePointer?
    let rc = sqlite3_open_v2(Self.path, &p, SQLITE_OPEN_READONLY, nil)
    guard rc == SQLITE_OK, let h = p else {
      lastError = "open rc=\(rc)"
      if p != nil { sqlite3_close(p) }
      return false
    }
    sqlite3_busy_timeout(h, 1500)
    db = h
    if scalar("SELECT COUNT(*) FROM chat") == nil { close(); return false }
    lastError = nil
    return true
  }

  func close() {
    if let d = db { sqlite3_close(d) }
    db = nil
  }

  typealias Row = [String: Any]

  func rows(_ sql: String, _ binds: [Any] = []) -> [Row]? {
    guard let db else { return nil }
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else {
      lastError = String(cString: sqlite3_errmsg(db)); return nil
    }
    defer { sqlite3_finalize(st) }
    for (i, b) in binds.enumerated() {
      let idx = Int32(i + 1)
      switch b {
      case let v as Int64: sqlite3_bind_int64(st, idx, v)
      case let v as Int: sqlite3_bind_int64(st, idx, Int64(v))
      case let v as String: sqlite3_bind_text(st, idx, v, -1, TRANSIENT)
      default: sqlite3_bind_null(st, idx)
      }
    }
    var out: [Row] = []
    while true {
      let rc = sqlite3_step(st)
      if rc == SQLITE_DONE { break }
      guard rc == SQLITE_ROW else { lastError = String(cString: sqlite3_errmsg(db)); return nil }
      var r: Row = [:]
      for c in 0..<sqlite3_column_count(st) {
        let name = String(cString: sqlite3_column_name(st, c))
        switch sqlite3_column_type(st, c) {
        case SQLITE_INTEGER: r[name] = sqlite3_column_int64(st, c)
        case SQLITE_FLOAT: r[name] = sqlite3_column_double(st, c)
        case SQLITE_TEXT: if let t = sqlite3_column_text(st, c) { r[name] = String(cString: t) }
        case SQLITE_BLOB:
          let n = Int(sqlite3_column_bytes(st, c))
          if let p = sqlite3_column_blob(st, c), n > 0 { r[name] = Data(bytes: p, count: n) }
        default: break
        }
      }
      out.append(r)
    }
    return out
  }

  func scalar(_ sql: String) -> Int64? {
    guard let r = rows(sql)?.first, let v = r.values.first else { return nil }
    return v as? Int64
  }

  static func date(_ v: Any?) -> Date {
    guard let n = v as? Int64 else { return Date.distantPast }
    let secs = n > 1_000_000_000_000 ? Double(n) / 1e9 : Double(n)
    return Date(timeIntervalSinceReferenceDate: secs)
  }

  func maxRowID() -> Int64 { scalar("SELECT MAX(ROWID) FROM message") ?? 0 }

  func recentChats(limit: Int = 40) -> [ChatInfo] {
    let sql = """
    SELECT c.ROWID AS rid, c.guid AS guid, c.chat_identifier AS ident, c.display_name AS dname, c.service_name AS svc,
      MAX(m.date) AS last, COUNT(m.ROWID) AS cnt,
      (SELECT COUNT(*) FROM chat_handle_join h WHERE h.chat_id = c.ROWID) AS parts
    FROM chat c JOIN chat_message_join cmj ON cmj.chat_id = c.ROWID JOIN message m ON m.ROWID = cmj.message_id
    GROUP BY c.ROWID ORDER BY last DESC LIMIT ?
    """
    return (rows(sql, [limit]) ?? []).map { r in
      ChatInfo(id: r["rid"] as? Int64 ?? 0, guid: r["guid"] as? String ?? "", identifier: r["ident"] as? String ?? "",
               displayName: r["dname"] as? String ?? "", service: r["svc"] as? String ?? "",
               lastDate: Self.date(r["last"]), count: Int(r["cnt"] as? Int64 ?? 0), participants: Int(r["parts"] as? Int64 ?? 0))
    }
  }

  private let cols = "m.ROWID AS rid, m.guid AS guid, m.text AS text, m.attributedBody AS ab, m.is_from_me AS me, m.date AS date, m.is_delivered AS del, m.is_sent AS sent, m.error AS err, m.cache_has_attachments AS att, m.associated_message_type AS amt, m.item_type AS itype, m.service AS svcm, m.associated_message_guid AS amg, m.associated_message_emoji AS ame"
  private let joins = "FROM message m JOIN chat_message_join cmj ON cmj.message_id = m.ROWID JOIN chat c ON c.ROWID = cmj.chat_id"

  func messages(chat: String, after: Int64, limit: Int = 400) -> [DBMessage]? {
    rows("SELECT \(cols) \(joins) WHERE c.chat_identifier = ? AND m.ROWID > ? ORDER BY m.ROWID ASC LIMIT ?", [chat, after, limit])?.map(toMsg)
  }

  /// Raw max(date_edited); nil when the column doesn't exist (older macOS) → edits not tracked.
  func maxEditDate() -> Int64? { scalar("SELECT COALESCE(MAX(date_edited), 0) FROM message") }

  /// Messages in the chat edited after the given raw date_edited value.
  func edited(chat: String, since: Int64) -> [(DBMessage, Int64)] {
    (rows("SELECT \(cols), m.date_edited AS ded \(joins) WHERE c.chat_identifier = ? AND m.date_edited > ? ORDER BY m.date_edited ASC LIMIT 50", [chat, since]) ?? [])
      .map { (toMsg($0), $0["ded"] as? Int64 ?? 0) }
  }

  /// Cheap probe: can we still open the file (Full Disk Access)?
  static func probeReadable() -> Bool {
    let fd = Darwin.open(path, O_RDONLY)
    if fd < 0 { return false }
    Darwin.close(fd)
    return true
  }

  func lastMessages(chat: String, limit: Int) -> [DBMessage] {
    (rows("SELECT \(cols) \(joins) WHERE c.chat_identifier = ? ORDER BY m.ROWID DESC LIMIT ?", [chat, limit]) ?? []).map(toMsg).reversed()
  }

  func statuses(rowids: [Int64]) -> [Int64: (delivered: Bool, sent: Bool, error: Int)] {
    guard !rowids.isEmpty else { return [:] }
    let list = rowids.map(String.init).joined(separator: ",")
    var out: [Int64: (Bool, Bool, Int)] = [:]
    for r in rows("SELECT ROWID AS rid, is_delivered AS del, is_sent AS sent, error AS err FROM message WHERE ROWID IN (\(list))") ?? [] {
      out[r["rid"] as? Int64 ?? 0] = ((r["del"] as? Int64 ?? 0) != 0, (r["sent"] as? Int64 ?? 0) != 0, Int(r["err"] as? Int64 ?? 0))
    }
    return out.mapValues { (delivered: $0.0, sent: $0.1, error: $0.2) }
  }

  func attachments(messageRowID: Int64) -> [Attachment] {
    let sql = "SELECT a.filename AS fn, a.mime_type AS mime, a.transfer_name AS tn, a.total_bytes AS tb FROM attachment a JOIN message_attachment_join j ON j.attachment_id = a.ROWID WHERE j.message_id = ?"
    return (rows(sql, [messageRowID]) ?? []).compactMap { r in
      guard let fn = r["fn"] as? String else { return nil }
      let path = (fn as NSString).expandingTildeInPath
      return Attachment(path: path, name: r["tn"] as? String ?? (path as NSString).lastPathComponent, mime: r["mime"] as? String, bytes: r["tb"] as? Int64 ?? 0)
    }
  }

  private func toMsg(_ r: Row) -> DBMessage {
    let raw = r["text"] as? String
    var text = raw ?? ""
    if text.isEmpty, let ab = r["ab"] as? Data { text = Self.decodeAttributedBody(ab) ?? "" }
    return DBMessage(rowid: r["rid"] as? Int64 ?? 0, guid: r["guid"] as? String ?? "", text: text, rawTextWasNull: raw == nil,
                     fromMe: (r["me"] as? Int64 ?? 0) != 0, date: Self.date(r["date"]),
                     delivered: (r["del"] as? Int64 ?? 0) != 0, sent: (r["sent"] as? Int64 ?? 0) != 0,
                     error: Int(r["err"] as? Int64 ?? 0), hasAttachments: (r["att"] as? Int64 ?? 0) != 0,
                     assocType: Int(r["amt"] as? Int64 ?? 0), itemType: Int(r["itype"] as? Int64 ?? 0), service: r["svcm"] as? String ?? "",
                     assocGuid: r["amg"] as? String ?? "", assocEmoji: r["ame"] as? String ?? "")
  }

  /// Extracts the plain string from a typedstream-archived NSAttributedString (message.attributedBody).
  static func decodeAttributedBody(_ data: Data) -> String? {
    let bytes = [UInt8](data)
    let marker = Array("NSString".utf8)
    guard bytes.count > marker.count + 6 else { return nil }
    var found: Int? = nil
    outer: for i in 0...(bytes.count - marker.count) {
      for j in 0..<marker.count where bytes[i + j] != marker[j] { continue outer }
      found = i; break
    }
    guard let r = found else { return nil }
    var i = r + marker.count + 5
    guard i < bytes.count else { return nil }
    var len = 0
    if bytes[i] == 0x81 {
      guard i + 2 < bytes.count else { return nil }
      len = Int(bytes[i + 1]) | (Int(bytes[i + 2]) << 8); i += 3
    } else if bytes[i] == 0x82 {
      guard i + 4 < bytes.count else { return nil }
      len = Int(bytes[i + 1]) | (Int(bytes[i + 2]) << 8) | (Int(bytes[i + 3]) << 16) | (Int(bytes[i + 4]) << 24); i += 5
    } else {
      len = Int(bytes[i]); i += 1
    }
    guard len > 0, i + len <= bytes.count else { return nil }
    return String(decoding: bytes[i..<(i + len)], as: UTF8.self)
  }
}

enum SelfTest {
  static func runDB() {
    let db = ChatDB()
    guard db.open() else { print("DB: cannot open (\(db.lastError ?? "?"))"); return }
    let chats = db.recentChats(limit: 40)
    let args = CommandLine.arguments
    let target = args.firstIndex(of: "--chat").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "+16506654890"
    let msgs = db.lastMessages(chat: target, limit: 500)
    let nullText = msgs.filter { $0.rawTextWasNull }.count
    let decoded = msgs.filter { $0.rawTextWasNull && !$0.text.isEmpty }.count
    let proto = msgs.filter { BIProtocol.parse($0.text) != nil }.count
    print("DB ok · recent chats=\(chats.count) · target in list=\(chats.contains { $0.identifier == target })")
    print("rows=\(msgs.count) textNull=\(nullText) decodedFromAttributedBody=\(decoded) protocolMsgs=\(proto) withAttachments=\(msgs.filter { $0.hasAttachments }.count)")
    print("maxRowID=\(db.maxRowID())")
  }
}
