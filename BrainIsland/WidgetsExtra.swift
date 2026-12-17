import SwiftUI
import AppKit

extension BuiltinWidgets {
  static func extra() -> [WidgetSpec] {
    [
      WidgetSpec(type: "approve", title: "אישור לפני שליחה", icon: "paperplane", validate: has("text"),
                 sample: j(["q": "לשלוח את זה לוועד ההורים?", "to": "ועד הורים י׳", "channel": "WhatsApp",
                            "text": "שלום לכולם, תזכורת: מחר בשעה 18:00 ערב הורים בספרייה. נשמח לראותכם! אפי"]),
                 build: { AnyView(ApproveWidget(c: $0)) }),
      WidgetSpec(type: "slots", title: "בחירת חלון זמן", icon: "clock", validate: nonEmpty("slots"),
                 sample: j(["q": "מתי נוח לפגישה עם אורית?", "slots": ["2026-12-18 09:30", "2026-12-18 13:00", "2026-12-20 19:30"], "duration": 30]),
                 build: { AnyView(SlotsWidget(c: $0)) }),
      WidgetSpec(type: "fileready", title: "קובץ מוכן", icon: "doc.badge.checkmark", validate: { j in j["path"] != nil || j["file"] != nil || j["title"] != nil },
                 sample: j(["title": "עלון מעיין השבוע – גרסה סופית", "path": "/System/Library/CoreServices/Finder.app", "desc": "PDF · 2 עמודים"]),
                 build: { AnyView(FileReadyWidget(c: $0)) }),
      WidgetSpec(type: "brainstatus", title: "מה המוח עושה עכשיו", icon: "waveform.path.ecg", validate: nonEmpty("items"),
                 sample: j(["title": "סטטוס חי", "items": [["label": "סרטון זמני שבת", "state": "running", "detail": "מרנדר · 60%"],
                                                         ["label": "עלון מעיין השבוע", "state": "done", "detail": "נשלח לסוכן"],
                                                         ["label": "חידה שבועית", "state": "waiting", "detail": "מחכה לאישור שלך"]]]),
                 build: { AnyView(BrainStatusWidget(c: $0)) }),
    ]
  }
}

// MARK: approve (first-class)
struct ApproveWidget: View {
  let c: WidgetContext
  @State private var editing = false
  @State private var text = ""
  var original: String { c.str("text") ?? "" }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      HStack(spacing: 6) {
        if let to = c.str("to") { Badge(text: "אל: " + to) }
        if let ch = c.str("channel") { Badge(text: ch) }
        Spacer()
        MetaText(text: "יוצא בשמך")
      }
      if editing {
        TextEditor(text: $text)
          .font(.system(size: 13))
          .scrollContentBackground(.hidden)
          .frame(minHeight: 70, maxHeight: 160)
          .padding(6)
          .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
          .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.accent.opacity(0.6)))
      } else {
        Text(sentText)
          .font(.system(size: 13))
          .foregroundStyle(P.text)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(10)
          .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
          .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border))
      }
      if c.done {
        DoneFooter(c: c, text: (c.value?["edited"]?.bool ?? false) ? "נשלח נוסח ערוך למוח" : (c.value?["approved"]?.bool ?? false ? "אושר" : "נדחה"))
      } else if editing {
        HStack(spacing: 8) {
          Spacer()
          TextButton(title: "ביטול") { editing = false }
          PrimaryButton(title: "שלח נוסח ערוך", icon: "paperplane", disabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            let edited = text != original
            c.submit(.object(["approved": .bool(true), "edited": .bool(edited), "text": .string(text)]))
            editing = false
          }
        }
      } else {
        HStack(spacing: 8) {
          TextButton(title: "לא לשלוח", color: P.sub) { c.submit(.object(["approved": .bool(false)])) }
          Spacer()
          OutlineButton(title: "ערוך", icon: "pencil") { text = original; editing = true; c.model.modalOpen = true }
          PrimaryButton(title: "אשר", icon: "checkmark") { c.submit(.object(["approved": .bool(true), "edited": .bool(false)])) }
        }
      }
    }
    .onChange(of: editing) { _, e in if !e { c.model.modalOpen = false } }
  }
  var sentText: String { c.done ? (c.value?["text"]?.string ?? original) : original }
}

// MARK: slots
struct SlotsWidget: View {
  let c: WidgetContext
  var slots: [String] { (c.payload["slots"]?.array ?? []).compactMap { $0.string ?? $0["label"]?.string } }
  var sel: Int? { c.value?["index"]?.int }
  static let inF: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"; return f }()
  static let dayF: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "he_IL"); f.dateFormat = "EEEE d.M"; return f }()
  static let timeF: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
  func parts(_ s: String) -> (String, String) {
    if let d = Self.inF.date(from: s) { return (Self.dayF.string(from: d), Self.timeF.string(from: d)) }
    return ("", s)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      if let dur = c.payload["duration"]?.int { MetaText(text: "\(dur) דק׳") }
      VStack(spacing: 6) {
        ForEach(slots.indices, id: \.self) { i in
          let (day, time) = parts(slots[i])
          Button {
            guard !c.done else { return }
            c.submit(.object(["index": .num(i), "label": .string(slots[i])]))
          } label: {
            HStack {
              Image(systemName: sel == i ? "checkmark.circle.fill" : "clock").foregroundStyle(sel == i ? P.accent : P.sub)
              Text(day).foregroundStyle(P.text)
              Spacer()
              Text(time).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(P.text)
            }
            .font(.system(size: 12.5))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(sel == i ? P.accent.opacity(0.15) : Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(sel == i ? P.accent.opacity(0.7) : P.border))
            .opacity(c.done && sel != i ? 0.45 : 1)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
      if c.done { DoneFooter(c: c) }
    }
  }
}

// MARK: file ready
struct FileReadyWidget: View {
  let c: WidgetContext
  var url: URL? {
    if let p = c.str("path") ?? c.str("file") {
      if p.hasPrefix("att:"), let i = Int(p.dropFirst(4)), i < c.msg.attachments.count { return c.msg.attachments[i].url }
      return URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
    }
    return c.msg.attachments.first?.url
  }
  var exists: Bool { url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        Group {
          if let u = url, exists { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable() }
          else { Image(systemName: "doc").font(.system(size: 22)).foregroundStyle(P.sub) }
        }
        .frame(width: 36, height: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text(c.str("title") ?? url?.lastPathComponent ?? "קובץ").font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
          MetaText(text: c.str("desc") ?? url?.lastPathComponent ?? "")
        }
        Spacer()
      }
      HStack(spacing: 8) {
        if !exists { MetaText(text: "הקובץ לא נמצא במק") }
        Spacer()
        OutlineButton(title: "פתח", icon: "arrow.up.forward.app", disabled: !exists) { if let u = url { NSWorkspace.shared.open(u) } }
        PrimaryButton(title: "פתח ב-Finder", icon: "folder", disabled: !exists) { if let u = url { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
      }
    }
  }
}

// MARK: brain status
struct BrainStatusWidget: View {
  let c: WidgetContext
  var items: [JSON] { c.payload["items"]?.array ?? [] }
  func color(_ s: String) -> Color {
    switch s { case "done": return St.delivered; case "error", "failed": return St.failed; case "waiting": return St.timeout; default: return P.accent }
  }
  func label(_ s: String) -> String {
    switch s { case "done": return "הושלם"; case "error", "failed": return "תקלה"; case "waiting": return "ממתין"; case "idle": return "פנוי"; default: return "בעבודה" }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let t = c.str("title") { QText(text: t) }
      ForEach(items.indices, id: \.self) { i in
        let it = items[i]
        let st = it["state"]?.string ?? "running"
        HStack(spacing: 8) {
          PulseDot(color: color(st), pulse: st == "running")
          Text(it["label"]?.string ?? "").font(.system(size: 12.5, weight: .medium)).foregroundStyle(P.text)
          Spacer()
          if let d = it["detail"]?.string { MetaText(text: d) }
          Text(label(st)).font(.system(size: 11)).foregroundStyle(color(st))
        }
        if let p = it["progress"]?.double { ProgressBar(fraction: p > 1 ? p / 100 : p) }
      }
      MetaText(text: "עודכן " + timeString(c.msg.date))
    }
  }
}
