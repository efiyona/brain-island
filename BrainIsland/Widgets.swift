import SwiftUI
import AppKit
import ImageIO
import AVFoundation

// MARK: registry

@MainActor
struct WidgetContext {
  let msg: IslandMessage
  let payload: JSON
  let model: AppModel
  var state: [String: JSON] { model.widgetState[msg.id] ?? [:] }
  var done: Bool { state["done"]?.bool ?? false }
  /// Human label of the chosen answer, for the "נבחר: …" status line.
  var chosenLabel: String? {
    guard let v = value else { return nil }
    if let l = v["label"]?.string, !l.isEmpty { return l }
    if let ls = v["labels"]?.array { let t = ls.compactMap { $0.string }.joined(separator: ", "); if !t.isEmpty { return t } }
    if let a = v["answer"]?.string { return a }
    if let t = v["title"]?.string { return t }
    if let ch = v["choice"]?.string { return ch == "approve" || ch == "approved" ? "אושר" : ch }
    if let ap = v["approved"]?.bool { return ap ? ((v["edited"]?.bool ?? false) ? "ערוך" : "אושר") : "לא אושר" }
    if let cf = v["confirm"]?.bool { return cf ? "אושר" : "בוטל" }
    if let sl = v["slot"]?.string { return sl }
    return nil
  }
  var value: JSON? { state["value"] }
  func get(_ k: String) -> JSON? { state[k] }
  func set(_ k: String, _ v: JSON) { model.setState(msg.id, k, v) }
  func submit(_ v: JSON, files: [URL] = []) { model.respond(msg, value: v, files: files) }
  func str(_ k: String) -> String? { payload[k]?.string }
  func media(_ j: JSON?) -> MediaRef? { MediaRef.resolve(j, attachments: msg.attachments) }
  var doneAt: Date? { state["at"]?.double.map { Date(timeIntervalSince1970: $0) } }
}

struct WidgetSpec {
  let type: String
  let title: String
  let icon: String
  var validate: (JSON) -> Bool
  var applyAct: ((inout [String: JSON], JSON) -> Void)? = nil
  let sample: JSON
  let build: (WidgetContext) -> AnyView
}

/// Pluggable widget registry: add a new widget by registering one WidgetSpec.
final class WidgetRegistry {
  static let shared = WidgetRegistry()
  private(set) var specs: [String: WidgetSpec] = [:]
  private(set) var order: [String] = []

  func register(_ s: WidgetSpec) {
    if specs[s.type] == nil { order.append(s.type) }
    specs[s.type] = s
  }
  func spec(_ t: String) -> WidgetSpec? { specs[t] }
  func registerBuiltins() {
    guard specs.isEmpty else { return }
    (Array(BuiltinWidgets.extra().prefix(1)) + BuiltinWidgets.all() + BuiltinWidgets.extra().dropFirst() + [BuiltinWidgets.taskSpec()]).forEach(register)
  }
}

func optionLabels(_ j: JSON?) -> [String] {
  (j?.array ?? []).compactMap { $0.string ?? $0["label"]?.string ?? $0["title"]?.string }
}

// MARK: media

enum MediaRef: Equatable {
  case file(URL)
  case remote(URL)
  var url: URL {
    switch self { case .file(let u), .remote(let u): return u }
  }
  var ext: String { url.pathExtension.lowercased() }
  var isVideo: Bool { ["mov", "mp4", "m4v"].contains(ext) }
  var isAudio: Bool { ["m4a", "mp3", "wav", "caf", "aac", "aiff"].contains(ext) }

  static func resolve(_ j: JSON?, attachments: [Attachment]) -> MediaRef? {
    guard let j else { return nil }
    if let o = j.object {
      for k in ["image", "video", "audio", "url", "path", "src", "att"] {
        if let v = o[k], let r = resolve(v, attachments: attachments) { return r }
      }
      return nil
    }
    if case .number(let n) = j {
      let i = Int(n)
      return (i >= 0 && i < attachments.count) ? .file(attachments[i].url) : nil
    }
    guard let s = j.string?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
    if s.hasPrefix("att:"), let i = Int(s.dropFirst(4)) {
      return (i >= 0 && i < attachments.count) ? .file(attachments[i].url) : nil
    }
    if s.hasPrefix("http://") || s.hasPrefix("https://"), let u = URL(string: s) { return .remote(u) }
    if s.hasPrefix("file://"), let u = URL(string: s) { return .file(u) }
    if s.hasPrefix("/") || s.hasPrefix("~") { return .file(URL(fileURLWithPath: (s as NSString).expandingTildeInPath)) }
    return nil
  }
}

enum ImageLoader {
  static let cache = NSCache<NSURL, NSImage>()
  static func thumbnail(_ u: URL, max: Int = 900) -> NSImage? {
    if let i = cache.object(forKey: u as NSURL) { return i }
    guard let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
    let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: max, kCGImageSourceCreateThumbnailWithTransform: true]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
    let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    cache.setObject(img, forKey: u as NSURL)
    return img
  }
  static func videoFrame(_ u: URL) async -> NSImage? {
    if let i = cache.object(forKey: u as NSURL) { return i }
    let gen = AVAssetImageGenerator(asset: AVURLAsset(url: u))
    gen.appliesPreferredTrackTransform = true
    gen.maximumSize = CGSize(width: 900, height: 900)
    guard let cg = try? await gen.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image else { return nil }
    let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    cache.setObject(img, forKey: u as NSURL)
    return img
  }
}

struct MediaImage: View {
  let ref: MediaRef?
  var showPlay: Bool = true
  @State private var img: NSImage?
  var body: some View {
    ZStack {
      LinearGradient(colors: [P.surface2, P.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
      if let img {
        Image(nsImage: img).resizable().scaledToFill()
      } else {
        Image(systemName: ref?.isAudio == true ? "waveform" : "photo").font(.system(size: 18)).foregroundStyle(P.muted)
      }
      if showPlay, ref?.isVideo == true {
        Image(systemName: "play.fill").font(.system(size: 14)).foregroundStyle(.white)
          .frame(width: 34, height: 34).background(Circle().fill(.black.opacity(0.45)))
      }
    }
    .clipped()
    .task(id: ref?.url) { await load() }
  }
  private func load() async {
    guard let ref else { return }
    switch ref {
    case .file(let u):
      if ref.isVideo { img = await ImageLoader.videoFrame(u) }
      else { img = await Task.detached(priority: .userInitiated) { ImageLoader.thumbnail(u) }.value }
    case .remote(let u):
      if let (d, _) = try? await URLSession.shared.data(from: u), let i = NSImage(data: d) { img = i }
    }
  }
}

struct DoneFooter: View {
  let c: WidgetContext
  var text: String? = nil
  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: "checkmark.circle").foregroundStyle(St.delivered)
      Text(text ?? ((c.chosenLabel.map { "נבחר: " + $0 + " · " } ?? "") + (c.msg.demo ? "דמו · לא נשלח" : "נשלח ✓" + (c.doneAt.map { " · " + timeString($0) } ?? ""))))
    }
    .font(.system(size: 11.5)).foregroundStyle(P.sub)
  }
}

// MARK: card host

struct WidgetCard: View {
  let spec: WidgetSpec
  let ctx: WidgetContext
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      BrainGlyph(size: 20)
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 6) {
          Image(systemName: spec.icon).font(.system(size: 11, weight: .medium)).foregroundStyle(P.sub)
          Text(spec.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(P.text.opacity(0.85))
          Spacer()
          if ctx.done { Badge(text: "הושלם") }
          if ctx.msg.demo { Badge(text: "דמו") }
          MetaText(text: timeString(ctx.msg.date))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        Divider().overlay(P.border)
        spec.build(ctx)
          .padding(12)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(P.surface))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(P.border, lineWidth: 1))
    }
  }
}

// MARK: builtins

enum BuiltinWidgets {
  static func has(_ keys: String...) -> (JSON) -> Bool { { j in keys.allSatisfy { j[$0] != nil } } }
  static func nonEmpty(_ k: String) -> (JSON) -> Bool { { j in !(j[k]?.array.isEmpty ?? true) } }
  static func j(_ o: [String: Any]) -> JSON { JSON(any: o) }

  static func all() -> [WidgetSpec] {
    let img = DemoAssets.img
    return [
      WidgetSpec(type: "choice", title: "בחירה", icon: "hand.tap", validate: nonEmpty("options"),
                 sample: j(["q": "באיזה פתיח להשתמש בסרטון זמני השבת?", "options": ["פתיח מעיין הרגיל", "פתיח חנוכה", "בלי פתיח"]]),
                 build: { AnyView(ChoiceWidget(c: $0)) }),
      WidgetSpec(type: "multi", title: "בחירה מרובה", icon: "checklist.unchecked", validate: nonEmpty("options"),
                 sample: j(["q": "לאן לפרסם את הרילס?", "options": ["אינסטגרם", "טיקטוק", "פייסבוק", "יוטיוב"], "min": 1, "max": 3]),
                 build: { AnyView(MultiWidget(c: $0)) }),
      WidgetSpec(type: "poll", title: "סקר", icon: "square.grid.2x2", validate: nonEmpty("options"),
                 sample: j(["q": "איזו תמונת פתיחה לעלון?", "options": [["label": "עיצוב א׳", "image": img(0), "votes": 6], ["label": "עיצוב ב׳", "image": img(1), "votes": 4], ["label": "עיצוב ג׳", "image": img(2), "votes": 3]]]),
                 build: { AnyView(PollWidget(c: $0)) }),
      WidgetSpec(type: "compare", title: "השוואה", icon: "rectangle.split.2x1", validate: has("a", "b"),
                 sample: j(["q": "איזו גרסה לפרסם?", "a": ["title": "גרסה קצרה", "image": img(3), "points": ["18 שניות", "כתוביות גדולות", "מוזיקה שקטה"]], "b": ["title": "גרסה מלאה", "image": img(4), "points": ["34 שניות", "כתוביות רגילות", "מוזיקה קצבית"]]]),
                 build: { AnyView(CompareWidget(c: $0)) }),
      WidgetSpec(type: "swipe", title: "גלריה לבחירה", icon: "rectangle.stack", validate: nonEmpty("items"),
                 sample: j(["q": "אילו תמונות להכניס לסרטון?", "items": [["image": img(5), "caption": "פתיחה"], ["image": img(6), "caption": "אמצע"], ["image": img(7), "caption": "סיום"], ["image": img(8), "caption": "בונוס"]]]),
                 build: { AnyView(SwipeWidget(c: $0)) }),
      WidgetSpec(type: "gallery", title: "מדיה", icon: "photo.on.rectangle", validate: { _ in true },
                 sample: j(["title": "תמונות מהטיול", "items": [img(0), img(1), img(2), img(3), img(4), img(5)]]),
                 build: { AnyView(GalleryWidget(c: $0)) }),
      WidgetSpec(type: "player", title: "נגן", icon: "play.rectangle", validate: { _ in true },
                 sample: j(["title": "הודעה קולית (דמו)", "audio": DemoAssets.audio, "actions": ["אשר", "בקש שינוי"]]),
                 build: { AnyView(PlayerWidget(c: $0)) }),
      WidgetSpec(type: "date", title: "בחירת מועד", icon: "calendar", validate: { _ in true },
                 sample: j(["q": "מתי לתזמן את הפרסום?", "mode": "datetime", "slots": ["17:00", "18:30", "19:30", "20:00"]]),
                 build: { AnyView(DateWidget(c: $0)) }),
      WidgetSpec(type: "slider", title: "כוונון", icon: "slider.horizontal.3", validate: { _ in true },
                 sample: j(["q": "כמה זמן להציג כל שקופית?", "min": 1, "max": 8, "step": 0.5, "value": 4, "unit": "שנ׳"]),
                 build: { AnyView(SliderWidget(c: $0)) }),
      WidgetSpec(type: "form", title: "טופס קצר", icon: "square.and.pencil", validate: nonEmpty("fields"),
                 sample: j(["title": "פרטי העלון", "fields": [["key": "title", "label": "כותרת העלון", "required": true, "placeholder": "מעיין השבוע – …"], ["key": "date", "label": "תאריך", "placeholder": "18.12"], ["key": "note", "label": "הערה (לא חובה)", "type": "long"]]]),
                 build: { AnyView(FormWidget(c: $0)) }),
      WidgetSpec(type: "checklist", title: "רשימת משימות", icon: "checklist", validate: nonEmpty("items"),
                 applyAct: { st, v in
                   if let i = v["item"]?.int, let d = v["done"]?.bool {
                     var t = st["ticks"]?.object ?? [:]
                     t[String(i)] = .bool(d)
                     st["ticks"] = .object(t)
                   }
                 },
                 sample: j(["title": "מה נשאר לשבוע", "items": ["עלון מעיין השבוע", "סרטון זמני שבת", "חידה שבועית", "פוסט סיכום טיול"]]),
                 build: { AnyView(ChecklistWidget(c: $0)) }),
      WidgetSpec(type: "link", title: "קישור", icon: "link", validate: has("url"),
                 sample: j(["url": "https://www.apple.com/macos/", "title": "macOS – Apple", "desc": "דוגמה לכרטיס קישור עם תצוגה מקדימה"]),
                 build: { AnyView(LinkWidget(c: $0)) }),
      WidgetSpec(type: "copy", title: "טקסט להעתקה", icon: "doc.on.doc", validate: has("text"),
                 sample: j(["title": "טקסט לפוסט", "text": "שבת שלום לקהילת מעיין 🌿\nזמני השבת: כניסה 16:12 · יציאה 17:24"]),
                 build: { AnyView(CopyWidget(c: $0)) }),
      WidgetSpec(type: "rating", title: "דירוג", icon: "star", validate: { _ in true },
                 sample: j(["q": "איך יצאה התצוגה המקדימה?", "style": "stars", "max": 5]),
                 build: { AnyView(RatingWidget(c: $0)) }),
      WidgetSpec(type: "stat", title: "נתונים", icon: "chart.bar", validate: nonEmpty("items"),
                 sample: j(["title": "סיכום שבועי", "items": [["label": "צפיות", "value": "12,480", "trend": "+18%"], ["label": "לייקים", "value": "934", "trend": "+6%"], ["label": "שיתופים", "value": "57", "trend": "-3%"]], "series": [4, 5.5, 3.5, 7, 6, 8.5, 10]]),
                 build: { AnyView(StatWidget(c: $0)) }),
      WidgetSpec(type: "map", title: "מיקום", icon: "mappin.and.ellipse", validate: { j in (j["lat"] != nil && j["lon"] != nil) || j["address"] != nil },
                 sample: j(["title": "כיכר רבין, תל אביב", "subtitle": "דוגמה למיקום", "lat": 32.0809, "lon": 34.7806]),
                 build: { AnyView(MapWidget(c: $0)) }),
      WidgetSpec(type: "file", title: "המוח מבקש קובץ", icon: "folder", validate: { _ in true },
                 sample: j(["q": "בחר את הלוגו האנכי של מעיין", "types": ["png", "jpg", "pdf"], "multiple": false]),
                 build: { AnyView(FilePickWidget(c: $0)) }),
      WidgetSpec(type: "confirm", title: "דרוש אישור", icon: "exclamationmark.shield", validate: has("q"),
                 sample: j(["q": "למחוק את הטיוטה הישנה?", "detail": "פעולה רגישה – המוח שואל רק במקרים כאלה", "confirm": "מחק", "cancel": "בטל", "destructive": true]),
                 build: { AnyView(ConfirmWidget(c: $0)) }),
    ]
  }
}
