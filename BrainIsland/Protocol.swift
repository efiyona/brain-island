import Foundation

/// Island <-> brain wire protocol v2. See docs/PROTOCOL.md.
/// Header line: ⟦ב⟧<id>|<type>[|t=<task>][|v2][|@yyyy-MM-dd HH:mm:ss][|re=<id>]
enum BIProtocol {
  /// U+27E6 MATHEMATICAL LEFT WHITE SQUARE BRACKET, U+05D1 HEBREW LETTER BET, U+27E7 MATHEMATICAL RIGHT WHITE SQUARE BRACKET
  static let prefix = "\u{27E6}\u{05D1}\u{27E7}"
  /// Tolerated variants (ASCII brackets, a stray space, the old v1 prefix).
  static let acceptedPrefixes = ["\u{27E6}\u{05D1}\u{27E7} ", "\u{27E6}\u{05D1}\u{27E7}", "[\u{05D1}] ", "[\u{05D1}]", "🧠BI|", "🧠 BI|"]
  static let version = 2
  /// Doc revision (v2.1 = brain review fixes: brain ids, att matching, thread of unprefixed reply, active type list).
  static let docRevision = "2.2"
  /// Max characters of a card (widget) JSON body. Longer, or JSON split over bubbles = malformed → shown as text.
  static let maxCardChars = 2000
  /// Max size of a file dragged/attached in the island.
  static let maxFileBytes: Int64 = 100 * 1024 * 1024
  static let connectedText = "מחובר"

  static let islandTypes = ["msg", "act", "ping", "setup", "upd", "connected"]
  static let brainTypes = ["plain", "ack", "pong", "status", "hb", "thread", "upd"]
  /// Permanent threads. Every other thread is opened/closed by the brain per task.
  static let generalThread = "g"
  static let systemThread = "s"
  static let systemTypes: Set<String> = ["setup", "upd", "ack", "ping", "pong", "connected"]

  struct Header: Equatable {
    var id: String
    var type: String
    var version: Int? = nil
    var ts: String? = nil
    var re: String? = nil
    var cat: String? = nil
    var urgent: Bool = false
  }

  static func stripPrefix(_ raw: String) -> String? {
    let text = raw.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    // RTL marks some clients insert
    let clean = text.replacingOccurrences(of: "\u{200F}", with: "").replacingOccurrences(of: "\u{200E}", with: "")
    guard let p = acceptedPrefixes.first(where: { clean.hasPrefix($0) }) else { return nil }
    return String(clean.dropFirst(p.count))
  }

  static func parse(_ raw: String) -> (header: Header, body: String)? {
    guard let text = stripPrefix(raw) else { return nil }
    let nl = text.firstIndex(of: "\n")
    let line = nl.map { String(text[..<$0]) } ?? text
    var body = nl.map { String(text[text.index(after: $0)...]) } ?? ""
    let parts = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count >= 2 else { return nil }
    let id = parts[0]
    guard !id.isEmpty, id.count <= 12, !id.contains(" ") else { return nil }
    var type = parts[1]
    var inline: [String] = []
    if let sp = type.firstIndex(of: " ") {
      inline.append(String(type[type.index(after: sp)...]))
      type = String(type[..<sp])
    }
    var h = Header(id: id, type: "")
    for f in parts.dropFirst(2) {
      let lower = f.lowercased()
      if lower.count <= 4, lower.hasPrefix("v"), let n = Int(lower.dropFirst()) { h.version = n }
      else if f.hasPrefix("@") { h.ts = String(f.dropFirst()) }
      else if lower.hasPrefix("re=") { h.re = String(f.dropFirst(3)) }
      else if lower == "urgent" || lower == "!urgent" || lower == "urgent=1" || lower == "urgent=true" { h.urgent = true }
      else if lower.hasPrefix("t=") || lower.hasPrefix("cat=") || lower.hasPrefix("task=") { h.cat = String(f.split(separator: "=", maxSplits: 1).last ?? "") }
      else { inline.append(f) }
    }
    type = type.lowercased()
    if type == "heartbeat" { type = "hb" }
    guard !type.isEmpty, type.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else { return nil }
    h.type = type
    let inl = inline.joined(separator: "|")
    if !inl.isEmpty { body = inl + (body.isEmpty ? "" : "\n" + body) }
    return (h, body.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  static let tsFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f
  }()

  /// Every island→brain message carries a local timestamp. version only on setup / upd.
  static func build(id: String, type: String, version: Int? = nil, re: String? = nil, cat: String? = nil, date: Date = Date(), body: String) -> String {
    var h = prefix + id + "|" + type
    if let v = version { h += "|v\(v)" }
    h += "|@" + tsFormatter.string(from: date)
    if let re, !re.isEmpty { h += "|re=" + re }
    if let cat, !cat.isEmpty { h += "|t=" + cat }
    return body.isEmpty ? h : h + "\n" + body
  }

  /// Build 21: first body line that marks a message written in a task context (task orb click).
  static let taskContextPrefix = "[הקשר משימה: "
  static func taskContextLine(title: String, id: String) -> String {
    let t = title.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "]", with: ")")
    return taskContextPrefix + t + " (#" + id + ")]"
  }
  /// Splits a leading "[הקשר משימה: <title> (#<id>)]" line off a body. Returns nil if there is none.
  static func splitTaskContext(_ body: String) -> (title: String, id: String, rest: String)? {
    guard body.hasPrefix(taskContextPrefix) else { return nil }
    let nl = body.firstIndex(of: "\n")
    let first = nl.map { String(body[..<$0]) } ?? body
    guard first.hasSuffix(")]"), let r = first.range(of: " (#", options: .backwards) else { return nil }
    let title = String(first[first.index(first.startIndex, offsetBy: taskContextPrefix.count)..<r.lowerBound])
    let id = String(first[r.upperBound..<first.index(first.endIndex, offsetBy: -2)])
    guard !id.isEmpty else { return nil }
    let rest = nl.map { String(body[body.index(after: $0)...]) } ?? ""
    return (title, id, rest)
  }

  static func newId() -> String {
    let chars = Array("abcdefghjkmnpqrstuvwxyz23456789")
    return String((0..<4).map { _ in chars.randomElement()! })
  }
  static func newAckCode() -> String {
    let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    return "ACK-" + String((0..<6).map { _ in chars.randomElement()! })
  }

  /// "📎 name (type, size)" line for each file the island sends.
  static func fileLine(_ u: URL) -> String {
    let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
    let ext = u.pathExtension.isEmpty ? "file" : u.pathExtension.lowercased()
    return "📎 \(u.lastPathComponent) (\(ext), \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)))"
  }

  static var activeTypes: [String] { islandTypes + brainTypes + widgetSchemas.map { $0.0 } }

  static let widgetSchemas: [(String, String)] = [
    ("task", "{\"title\":\"…\",\"state\":\"active|waiting-for-efi|waiting-on-third-party|stuck|failed|done\",\"steps\":[{\"label\":\"…\",\"status\":\"done|active|pending\"}],\"pct\":40} – עדכון במקום עם אותו id (upd)"),
    ("approve", "{\"q\":\"…\",\"to\":\"נמען\",\"channel\":\"WhatsApp|Mail|…\",\"text\":\"הטקסט המדויק שיוצא בשם אפי\"} – עדיפות עליונה"),
    ("choice", "{\"q\":\"…\",\"options\":[\"…\",\"…\"]}"),
    ("multi", "{\"q\":\"…\",\"options\":[…],\"min\":1,\"max\":3}"),
    ("poll", "{\"q\":\"…\",\"options\":[{\"label\":\"…\",\"image\":\"https://…|att:0\",\"votes\":3}]}"),
    ("compare", "{\"q\":\"…\",\"a\":{\"title\":\"…\",\"image\":\"…\",\"points\":[…]},\"b\":{…}}"),
    ("swipe", "{\"q\":\"…\",\"items\":[{\"image\":\"…\",\"caption\":\"…\"}]}"),
    ("gallery", "{\"title\":\"…\",\"items\":[\"att:0\",\"https://…\",{\"video\":\"att:1\"}]}"),
    ("player", "{\"title\":\"…\",\"video\":\"att:0\"} או {\"audio\":\"…\"}, \"actions\":[\"אשר\",\"בקש שינוי\"]"),
    ("date", "{\"q\":\"…\",\"mode\":\"date|time|datetime\"} – בחירה חופשית"),
    ("slots", "{\"q\":\"…\",\"slots\":[\"2026-12-18 19:30\",\"2026-12-19 10:00\"],\"duration\":30}"),
    ("slider", "{\"q\":\"…\",\"min\":0,\"max\":10,\"step\":1,\"value\":5,\"unit\":\"…\"}"),
    ("form", "{\"title\":\"…\",\"fields\":[{\"key\":\"k\",\"label\":\"…\",\"type\":\"text|number|long\",\"required\":true}]}"),
    ("checklist", "{\"title\":\"…\",\"items\":[\"…\",\"…\"]}"),
    ("link", "{\"url\":\"https://…\",\"title\":\"…\",\"desc\":\"…\",\"image\":\"…\"}"),
    ("copy", "{\"title\":\"…\",\"text\":\"…\"}"),
    ("rating", "{\"q\":\"…\",\"style\":\"stars|emoji\",\"max\":5}"),
    ("stat", "{\"title\":\"…\",\"items\":[{\"label\":\"…\",\"value\":\"12,480\",\"trend\":\"+18%\"}],\"series\":[3,5,8]}"),
    ("map", "{\"title\":\"…\",\"lat\":32.08,\"lon\":34.78} או {\"title\":\"…\",\"address\":\"…\"}"),
    ("file", "{\"q\":\"…\",\"types\":[\"png\",\"pdf\"],\"multiple\":false} – המוח מבקש קובץ מהמק"),
    ("fileready", "{\"title\":\"…\",\"path\":\"/Users/efi/…\",\"desc\":\"…\"} – קובץ מוכן, כפתור פתח ב-Finder"),
    ("brainstatus", "{\"title\":\"…\",\"items\":[{\"label\":\"…\",\"state\":\"running|done|waiting|error\",\"detail\":\"…\"}]}"),
    ("thread", "{\"op\":\"open\",\"name\":\"מעיין-פלייר\",\"status\":\"open|waiting|done\",\"move\":\"<id להעביר>\"} – פתיחה/סגירה/סטטוס של שרשור"),
    ("confirm", "{\"q\":\"…\",\"detail\":\"…\",\"confirm\":\"אשר\",\"cancel\":\"בטל\"} – נדיר, רק לפעולות רגישות"),
  ]

  static func setupBody(id: String, code: String, update: Bool) -> String {
    let p = prefix
    let schemas = widgetSchemas.map { "\($0.0) \($0.1)" }.joined(separator: "\n")
    return """
    שלום המוח 👋 \(update ? "עדכון פרוטוקול" : "הודעת הגדרה") מהאפליקציה "המוח" – אי צף במק של אפי שמדבר איתך דרך iMessage.
    פרוטוקול v\(version) · קידומת: \(p)  (שלושה תווים: U+27E6 U+05D1 U+27E7)

    מבנה: שורה ראשונה = כותרת (מוסתרת באי), ואחריה הגוף.
    \(p)<id>|<type>
    <גוף>

    כללים:
    • <id> = ה-id (4 תווים) מההודעה של אפי שאתה עונה עליה. אם יש רק שאלה פתוחה אחת, מותר לענות גם בלי כותרת – זה יוצמד אליה. id חובה כשיש כמה משימות במקביל.
    • שרשורים: כל תשובה שלך כוללת |t=<task id, 2–3 תווים> מיד אחרי ה-type. אין קטגוריות קבועות – אתה פותח וסוגר שרשור לכל משימה:
      \(p)<id>|thread|t=<tid>
      {"op":"open|close|reopen|status","name":"שם קצר, למשל מעיין-פלייר","status":"open|waiting|done"}
      waiting = מחכה לאפי. close = לארכיון (קריאה בלבד). קבועים: g = כללי, s = מערכת. בלי t → כללי. האי לא מנחש.
      הודעות של אפי נושאות את ה-t של השרשור שממנו נשלחו.
    • plain = טקסט רגיל (Markdown בסיסי וקישורים).
    • status = {"text":"עובד על זה…"} – עדכון ביניים. hb = דופק "עדיין עובד" במשימה ארוכה (גוף ריק או {"text":"…"}).
    • id שהמוח יוצר בעצמו (קובץ מוכן, פתיחת שרשור, עדכון יזום): תמיד חדש, בלי שימוש חוזר תוך 24 שעות.
    • קבצים לכרטיס: שלח אותם מיד אחרי הכרטיס, ברצף, בלי הודעה אחרת ביניהם, וציין בכרטיס "files":["שם1","שם2"]. האי מתאים לפי שם הקובץ.
    • קודים פעילים כרגע (השתמש רק באלה): \(Self.activeTypes.joined(separator: ", "))
    • ווידג׳ט = JSON תקין בגוף, הכול בבועה אחת, עד \(maxCardChars) תווים. JSON שבור/מפוצל יוצג כטקסט.
    סוגים:
    \(schemas)
    • מדיה: קישור https, או "att:0" = הקובץ הראשון שתשלח מיד אחרי ההודעה (att:1 השני…).
    • ממני תקבל: msg (טקסט + שורת 📎 שם (סוג, גודל) לכל קובץ), act (תגובה לווידג׳ט, כולל טקסט השאלה), ping, connected.
      act: {"re":"<id של הווידג׳ט>","w":"<type>","q":"<השאלה>","value":…,"label":"…"}
      |re=<id> בכותרת של msg = אפי מצטט את ההודעה הזו שלך.
      כל הודעה ממני כוללת |@<זמן מקומי>.
    • תגובות (tapback) מתעלמים מהן. עריכת הודעה שלך תעדכן את אותה בועה.

    לאישור ענה עכשיו בדיוק כך:
    \(p)\(id)|ack
    {"code":"\(code)","v":\(version)}
    ובנוסף, בדיקת פינג – ענה:
    \(p)\(id)|pong
    אחרי האישור אשלח "\(connectedText)".

    (Island protocol v\(version) – full spec: docs/PROTOCOL.md)
    """
  }
}
