
import SwiftUI
import AppKit

extension Color {
  init(hex: UInt32, a: Double = 1) {
    self.init(.sRGB, red: Double((hex >> 16) & 0xff)/255, green: Double((hex >> 8) & 0xff)/255, blue: Double(hex & 0xff)/255, opacity: a)
  }
}

// Flat, calm palette
enum P {
  static let island = Color(hex: 0x18181B)
  static let surface = Color(hex: 0x212124)
  static let surface2 = Color(hex: 0x2A2A2E)
  static let border = Color.white.opacity(0.09)
  static let borderStrong = Color.white.opacity(0.16)
  static let text = Color(hex: 0xECECEF)
  static let sub = Color(hex: 0x9C9CA6)
  static let muted = Color(hex: 0x6E6E78)
  static let accent = Color(hex: 0x5B7CFA)      // restrained indigo
  static let accentSoft = Color(hex: 0x5B7CFA).opacity(0.14)
  static let wallpaper = Color(hex: 0xE6E6EA)
  static let wallpaper2 = Color(hex: 0xDADAE0)
}

enum St: CaseIterable {
  case sending, sent, delivered, waiting, failed
  var color: Color {
    switch self {
    case .sending: return Color(hex: 0x8A8A94)
    case .sent: return Color(hex: 0x6E93D6)
    case .delivered: return Color(hex: 0x5FAF84)
    case .waiting: return Color(hex: 0xA08AD0)
    case .failed: return Color(hex: 0xD8737B)
    }
  }
  var label: String {
    switch self {
    case .sending: return "שולח…"
    case .sent: return "נשלח"
    case .delivered: return "נמסר"
    case .waiting: return "ממתין לתשובה"
    case .failed: return "לא נשלח · נסה שוב"
    }
  }
  var icon: String {
    switch self {
    case .sending: return "circle.dotted"
    case .sent: return "checkmark"
    case .delivered: return "checkmark.circle"
    case .waiting: return "ellipsis"
    case .failed: return "exclamationmark.circle"
    }
  }
}

struct BrainGlyph: View {
  var size: CGFloat
  var tint: Color = P.text
  var body: some View {
    ZStack {
      Circle().fill(P.surface2)
      Circle().stroke(P.borderStrong, lineWidth: 1)
      Image(systemName: "brain").font(.system(size: size * 0.52, weight: .medium)).foregroundStyle(tint)
    }.frame(width: size, height: size)
  }
}

struct Dot: View {
  var s: St
  var body: some View { Circle().fill(s.color).frame(width: 7, height: 7) }
}

// MARK: user messages
struct UserMsg: View {
  var text: String
  var status: St
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(text).font(.system(size: 13.5)).foregroundStyle(P.text)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(P.surface2))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(status == .failed ? St.failed.color.opacity(0.5) : P.border, lineWidth: 1))
      HStack(spacing: 4) {
        Dot(s: status)
        Text(status.label).font(.system(size: 10.5)).foregroundStyle(status.color)
      }.padding(.horizontal, 2)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct UserFile: View {
  var name: String; var meta: String; var status: St; var icon: String
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 10) {
        ZStack { RoundedRectangle(cornerRadius: 6).fill(P.surface); Image(systemName: icon).font(.system(size: 14)).foregroundStyle(P.sub) }
          .frame(width: 30, height: 30)
        VStack(alignment: .leading, spacing: 1) {
          Text(name).font(.system(size: 13)).foregroundStyle(P.text)
          Text(meta).font(.system(size: 11)).foregroundStyle(P.sub)
        }
      }
      .padding(8)
      .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(P.surface2))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(P.border, lineWidth: 1))
      HStack(spacing: 4) { Dot(s: status); Text(status.label).font(.system(size: 10.5)).foregroundStyle(status.color) }.padding(.horizontal, 2)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct PlainReply: View {
  var text: String
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      BrainGlyph(size: 20)
      Text(text).font(.system(size: 13.5)).foregroundStyle(P.text).lineSpacing(2).multilineTextAlignment(.leading)
        .padding(.top, 1)
      Spacer(minLength: 0)
    }.frame(maxWidth: .infinity, alignment: .trailing)
  }
}

// MARK: card shell (ChatGPT-like inline card)
struct ICard<Content: View>: View {
  var icon: String
  var title: String
  var meta: String? = nil
  var badge: String? = nil
  @ViewBuilder var content: Content
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      BrainGlyph(size: 20)
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 6) {
          Image(systemName: icon).font(.system(size: 11, weight: .medium)).foregroundStyle(P.sub)
          Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(P.text.opacity(0.85))
          Spacer()
          if let b = badge {
            Text(b).font(.system(size: 10.5, weight: .medium)).foregroundStyle(P.sub)
              .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(P.surface2))
          }
          if let m = meta { Text(m).font(.system(size: 11)).foregroundStyle(P.muted) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        Divider().overlay(P.border)
        VStack(alignment: .leading, spacing: 10) { content }
          .padding(12)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(P.surface))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(P.border, lineWidth: 1))
    }
  }
}


struct Flow: Layout {
  var spacing: CGFloat = 6
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let maxW = proposal.width ?? 10000
    var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, w: CGFloat = 0
    for v in subviews {
      let s = v.sizeThatFits(.unspecified)
      if x > 0 && x + s.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
      x += s.width + spacing; rowH = max(rowH, s.height); w = max(w, x - spacing)
    }
    return CGSize(width: min(w, maxW), height: y + rowH)
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
    for v in subviews {
      let s = v.sizeThatFits(.unspecified)
      if x > 0 && x + s.width > bounds.width { y += rowH + spacing; x = 0; rowH = 0 }
      v.place(at: CGPoint(x: bounds.maxX - x - s.width, y: bounds.minY + y), proposal: ProposedViewSize(s))
      x += s.width + spacing; rowH = max(rowH, s.height)
    }
  }
}

struct Chip: View {
  var text: String
  var selected: Bool = false
  var disabled: Bool = false
  var multi: Bool = false
  var icon: String? = nil
  var body: some View {
    HStack(spacing: 6) {
      if multi {
        ZStack {
          RoundedRectangle(cornerRadius: 4).stroke(selected ? P.accent : P.borderStrong, lineWidth: 1.2)
          if selected { RoundedRectangle(cornerRadius: 4).fill(P.accent); Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) }
        }.frame(width: 14, height: 14)
      }
      if let i = icon { Image(systemName: i).font(.system(size: 11)) }
      Text(text).font(.system(size: 12.5, weight: selected ? .semibold : .regular))
      if selected && !multi { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
    }
    .foregroundStyle(disabled ? P.muted : (selected ? Color.white : P.text))
    .padding(.horizontal, 11).frame(height: 30)
    .background(Capsule().fill(selected ? P.accent : (disabled ? Color.white.opacity(0.03) : P.surface2)))
    .overlay(Capsule().stroke(selected ? P.accent : P.borderStrong, lineWidth: 1))
  }
}

struct PrimaryBtn: View {
  var text: String
  var icon: String? = nil
  var disabled: Bool = false
  var body: some View {
    HStack(spacing: 5) { if let i = icon { Image(systemName: i) }; Text(text) }
      .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(disabled ? P.muted : .white)
      .padding(.horizontal, 14).frame(height: 30)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(disabled ? P.surface2 : P.accent))
  }
}
struct TextBtn: View {
  var text: String
  var icon: String? = nil
  var color: Color = P.sub
  var body: some View {
    HStack(spacing: 5) { if let i = icon { Image(systemName: i) }; Text(text) }
      .font(.system(size: 12.5, weight: .medium)).foregroundStyle(color)
      .padding(.horizontal, 10).frame(height: 30)
  }
}
struct OutlineBtn: View {
  var text: String
  var icon: String? = nil
  var tint: Color = P.text
  var body: some View {
    HStack(spacing: 5) { if let i = icon { Image(systemName: i) }; Text(text) }
      .font(.system(size: 12.5, weight: .medium)).foregroundStyle(tint)
      .padding(.horizontal, 12).frame(height: 30)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(P.surface2))
      .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(P.borderStrong, lineWidth: 1))
  }
}

struct Thumb: View {
  var a: UInt32; var b: UInt32
  var icon: String? = nil
  var body: some View {
    LinearGradient(colors: [Color(hex: a).opacity(0.85), Color(hex: b).opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
      .overlay {
        ZStack {
          Circle().fill(.white.opacity(0.7)).frame(width: 16).offset(x: 18, y: -12)
          Ellipse().fill(.black.opacity(0.18)).frame(width: 140, height: 46).offset(x: -20, y: 30)
          if let i = icon { Image(systemName: i).font(.system(size: 20)).foregroundStyle(.white.opacity(0.95)) }
        }
      }
      .clipped()
  }
}

// 1 choice single
struct ChoiceSingle: View {
  var body: some View {
    ICard(icon: "hand.tap", title: "בחירה אחת", meta: "הגדרה ראשונית · 1/3") {
      Text("באיזה פתיח להשתמש בסרטון זמני השבת?").font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text)
      Flow {
        Chip(text: "פתיח מעיין הרגיל", selected: true)
        Chip(text: "פתיח חנוכה")
        Chip(text: "בלי פתיח")
      }
      HStack(spacing: 6) {
        Image(systemName: "checkmark.circle").foregroundStyle(St.delivered.color)
        Text("נבחר: פתיח מעיין הרגיל · נשלח למוח").foregroundStyle(P.sub)
      }.font(.system(size: 11.5))
    }
  }
}
// 2 multi choice
struct ChoiceMulti: View {
  var body: some View {
    ICard(icon: "checklist.unchecked", title: "בחירה מרובה", badge: "2 נבחרו") {
      Text("לאן לפרסם את הרילס?").font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text)
      Flow {
        Chip(text: "אינסטגרם", selected: true, multi: true)
        Chip(text: "טיקטוק", selected: true, multi: true)
        Chip(text: "פייסבוק", multi: true)
        Chip(text: "יוטיוב", disabled: true, multi: true)
      }
      HStack { Spacer(); TextBtn(text: "דלג"); PrimaryBtn(text: "שלח בחירה (2)") }
    }
  }
}
// 3 poll with thumbnails
struct PollCard: View {
  let opts: [(String, UInt32, UInt32, Int, Bool)] = [("עיצוב א׳", 0x8FA3C8, 0x5E74A0, 46, true), ("עיצוב ב׳", 0xC9A58C, 0x9A7460, 31, false), ("עיצוב ג׳", 0x9BB8A6, 0x5F8570, 23, false)]
  var body: some View {
    ICard(icon: "square.grid.2x2", title: "סקר עם תמונות", meta: "13 קולות") {
      Text("איזו תמונת פתיחה לעלון?").font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text)
      HStack(spacing: 8) {
        ForEach(Array(opts.enumerated()), id: \.offset) { _, o in
          VStack(alignment: .leading, spacing: 6) {
            Thumb(a: o.1, b: o.2).frame(height: 72).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
              .overlay(alignment: .topTrailing) {
                if o.4 { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white).frame(width: 18, height: 18).background(Circle().fill(P.accent)).padding(5) }
              }
            HStack { Text(o.0).font(.system(size: 12, weight: .medium)).foregroundStyle(P.text); Spacer(); Text("\(o.3)%").font(.system(size: 11)).foregroundStyle(P.sub) }
            GeometryReader { g in ZStack(alignment: .trailing) { Capsule().fill(P.surface2); Capsule().fill(o.4 ? P.accent : P.muted).frame(width: g.size.width * Double(o.3) / 100) } }.frame(height: 4)
          }
          .padding(6)
          .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(o.4 ? P.accentSoft : Color.clear))
          .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(o.4 ? P.accent.opacity(0.6) : P.border, lineWidth: 1))
        }
      }
    }
  }
}
// 4 A/B compare
struct CompareCard: View {
  var body: some View {
    ICard(icon: "rectangle.split.2x1", title: "השוואה") {
      HStack(alignment: .top, spacing: 8) {
        CompareCol(tag: "א׳", title: "גרסה קצרה", a: 0x8FA3C8, b: 0x5E74A0, rows: ["אורך: 18 שניות", "כתוביות גדולות", "מוזיקה שקטה"], chosen: true)
        CompareCol(tag: "ב׳", title: "גרסה מלאה", a: 0xC9A58C, b: 0x9A7460, rows: ["אורך: 34 שניות", "כתוביות רגילות", "מוזיקה קצבית"], chosen: false)
      }
    }
  }
}
struct CompareCol: View {
  var tag: String; var title: String; var a: UInt32; var b: UInt32; var rows: [String]; var chosen: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      ZStack(alignment: .topTrailing) {
        Thumb(a: a, b: b).frame(height: 84).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        Text(tag).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).frame(width: 22, height: 22).background(Circle().fill(.black.opacity(0.35))).padding(6)
      }
      Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
      ForEach(rows, id: \.self) { r in HStack(spacing: 5) { Circle().fill(P.muted).frame(width: 3, height: 3); Text(r).font(.system(size: 11.5)).foregroundStyle(P.sub) } }
      if chosen {
        HStack(spacing: 4) { Image(systemName: "checkmark"); Text("נבחרה") }.font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
          .frame(maxWidth: .infinity).frame(height: 28).background(RoundedRectangle(cornerRadius: 7).fill(P.accent))
      } else {
        Text("בחר ב׳").font(.system(size: 12, weight: .medium)).foregroundStyle(P.text)
          .frame(maxWidth: .infinity).frame(height: 28).background(RoundedRectangle(cornerRadius: 7).fill(P.surface2))
          .overlay(RoundedRectangle(cornerRadius: 7).stroke(P.borderStrong, lineWidth: 1))
      }
    }
    .padding(7)
    .frame(maxWidth: .infinity)
    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(chosen ? P.accentSoft : Color.clear))
    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(chosen ? P.accent.opacity(0.5) : P.border, lineWidth: 1))
  }
}
// 5 swipe gallery
struct SwipeCard: View {
  var body: some View {
    ICard(icon: "rectangle.stack", title: "גלריה לבחירה", meta: "3 / 8") {
      ZStack {
        Thumb(a: 0x6E6E78, b: 0x3E3E46).frame(width: 230, height: 150).clipShape(RoundedRectangle(cornerRadius: 10)).rotationEffect(.degrees(4)).offset(x: -6, y: 6).opacity(0.6)
        Thumb(a: 0x9BB8A6, b: 0x5F8570).frame(width: 240, height: 160).clipShape(RoundedRectangle(cornerRadius: 10))
          .overlay(alignment: .bottomLeading) { Text("IMG_2038 · מהחזרה").font(.system(size: 11)).foregroundStyle(.white).padding(6).background(Capsule().fill(.black.opacity(0.35))).padding(8) }
          .rotationEffect(.degrees(-2))
      }.frame(height: 176).frame(maxWidth: .infinity)
      HStack(spacing: 14) {
        Spacer()
        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(St.failed.color).frame(width: 40, height: 40).background(Circle().fill(P.surface2)).overlay(Circle().stroke(P.borderStrong))
        HStack(spacing: 4) { ForEach(0..<8) { i in Capsule().fill(i == 2 ? P.text : P.surface2).frame(width: i == 2 ? 14 : 5, height: 5) } }
        Image(systemName: "heart.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(hex: 0xD98A9A)).frame(width: 40, height: 40).background(Circle().fill(P.surface2)).overlay(Circle().stroke(P.borderStrong))
        Spacer()
      }
      Text("החלק ימינה כדי לבחור, שמאלה כדי לדלג").font(.system(size: 11)).foregroundStyle(P.muted).frame(maxWidth: .infinity)
    }
  }
}
// 6 media gallery
struct MediaGallery: View {
  var body: some View {
    ICard(icon: "photo.on.rectangle", title: "תמונות מהטיול", badge: "6 פריטים") {
      HStack(spacing: 4) {
        Thumb(a: 0xC9A58C, b: 0x9A7460).frame(width: 170, height: 132).clipShape(RoundedRectangle(cornerRadius: 8))
        VStack(spacing: 4) {
          Thumb(a: 0x8FA3C8, b: 0x5E74A0).frame(width: 170, height: 64).clipShape(RoundedRectangle(cornerRadius: 8))
          ZStack {
            Thumb(a: 0x9BB8A6, b: 0x5F8570)
            Color.black.opacity(0.45)
            Text("+3").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
          }.frame(width: 170, height: 64).clipShape(RoundedRectangle(cornerRadius: 8))
        }
      }
      HStack { TextBtn(text: "הצג הכול", icon: "arrow.up.left.and.arrow.down.right"); TextBtn(text: "שמור לתיקייה", icon: "square.and.arrow.down"); Spacer() }
    }
  }
}
// 7 audio/video player
struct PlayerCard: View {
  var body: some View {
    ICard(icon: "play.rectangle", title: "תצוגה מקדימה") {
      ZStack {
        Thumb(a: 0x5A5F6E, b: 0x2E3140)
        Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white).frame(width: 44, height: 44).background(Circle().fill(.black.opacity(0.45)))
      }.frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 8))
      HStack(spacing: 10) {
        Image(systemName: "pause.fill").font(.system(size: 11)).foregroundStyle(P.text)
        Text("0:12").font(.system(size: 11, design: .monospaced)).foregroundStyle(P.sub)
        GeometryReader { g in ZStack(alignment: .trailing) { Capsule().fill(P.surface2); Capsule().fill(P.accent).frame(width: g.size.width * 0.36); Circle().fill(.white).frame(width: 10, height: 10).offset(x: -g.size.width * 0.36 + 5) } }.frame(height: 4)
        Text("0:34").font(.system(size: 11, design: .monospaced)).foregroundStyle(P.sub)
        Image(systemName: "speaker.wave.2").font(.system(size: 11)).foregroundStyle(P.sub)
        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 10)).foregroundStyle(P.sub)
      }
      Divider().overlay(P.border)
      HStack(spacing: 10) {
        Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(P.text).frame(width: 28, height: 28).background(Circle().fill(P.surface2))
        HStack(alignment: .center, spacing: 2) {
          ForEach(Array([6, 12, 18, 10, 22, 16, 8, 20, 14, 24, 12, 18, 9, 15, 21, 11, 7, 17, 13, 19, 8, 14, 10, 6, 12, 9].enumerated()), id: \.offset) { i, h in
            Capsule().fill(i < 10 ? P.accent : P.muted).frame(width: 3, height: CGFloat(h))
          }
        }.frame(height: 26)
        Spacer()
        VStack(alignment: .trailing, spacing: 1) { Text("הודעה קולית").font(.system(size: 12)).foregroundStyle(P.text); Text("0:09 / 0:23").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(P.sub) }
      }
      HStack { Spacer(); OutlineBtn(text: "אשר תצוגה", icon: "checkmark"); TextBtn(text: "בקש שינוי") }
    }
  }
}
// 8 date/time picker
struct DateCard: View {
  let days = ["א", "ב", "ג", "ד", "ה", "ו", "ש"]
  var body: some View {
    ICard(icon: "calendar", title: "בחירת מועד") {
      Text("מתי לתזמן את הפרסום?").font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text)
      HStack {
        Image(systemName: "chevron.right").foregroundStyle(P.sub)
        Spacer(); Text("דצמבר 2026").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(P.text); Spacer()
        Image(systemName: "chevron.left").foregroundStyle(P.sub)
      }.font(.system(size: 11))
      VStack(spacing: 4) {
        HStack { ForEach(days, id: \.self) { d in Text(d).font(.system(size: 10.5)).foregroundStyle(P.muted).frame(maxWidth: .infinity) } }
        ForEach(0..<3) { w in
          HStack {
            ForEach(0..<7) { d in
              let n = 13 + w * 7 + d
              let sel = n == 17, off = n == 19
              Text("\(n)").font(.system(size: 12, weight: sel ? .semibold : .regular))
                .foregroundStyle(off ? P.muted : (sel ? .white : P.text))
                .frame(width: 26, height: 26)
                .background(Circle().fill(sel ? P.accent : Color.clear))
                .overlay(Circle().stroke(n == 15 ? P.borderStrong : Color.clear, lineWidth: 1))
                .frame(maxWidth: .infinity)
            }
          }
        }
      }
      HStack(spacing: 6) {
        ForEach(["17:00", "18:30", "19:30", "20:00"], id: \.self) { t in Chip(text: t, selected: t == "19:30") }
      }
      HStack { Text("חמישי, 17 בדצמבר · 19:30").font(.system(size: 11.5)).foregroundStyle(P.sub); Spacer(); PrimaryBtn(text: "קבע") }
    }
  }
}
// 9 slider
struct SliderCard: View {
  var body: some View {
    ICard(icon: "slider.horizontal.3", title: "כוונון") {
      Text("כמה זמן להציג כל שקופית?").font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text)
      HStack(spacing: 10) {
        Text("1 שנ׳").font(.system(size: 11)).foregroundStyle(P.muted)
        GeometryReader { g in
          ZStack(alignment: .trailing) {
            Capsule().fill(P.surface2).frame(height: 4)
            Capsule().fill(P.accent).frame(width: g.size.width * 0.45, height: 4)
            Circle().fill(.white).frame(width: 16, height: 16).overlay(Circle().stroke(P.borderStrong)).offset(x: -g.size.width * 0.45 + 8)
          }.frame(height: 16)
        }.frame(height: 16)
        Text("8 שנ׳").font(.system(size: 11)).foregroundStyle(P.muted)
        Text("4.2 שנ׳").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(P.text).frame(width: 54).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 6).fill(P.surface2))
      }
      HStack { Spacer(); PrimaryBtn(text: "אישור") }
    }
  }
}
// 10 short form
struct FormCard: View {
  var body: some View {
    ICard(icon: "square.and.pencil", title: "טופס קצר", meta: "2/3 שדות") {
      FormField(label: "כותרת העלון", value: "מעיין השבוע – פרשת ויגש", state: 1)
      FormField(label: "תאריך", value: "18.12", state: 1)
      FormField(label: "הערה (לא חובה)", value: "הוסף הערה…", state: 0)
      HStack { Spacer(); TextBtn(text: "ביטול"); PrimaryBtn(text: "שלח למוח", icon: "arrow.up") }
    }
  }
}
struct FormField: View {
  var label: String; var value: String; var state: Int
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.system(size: 11.5)).foregroundStyle(P.sub)
      HStack { Text(value).font(.system(size: 13)).foregroundStyle(state == 0 ? P.muted : P.text); Spacer(); if state == 1 { Image(systemName: "checkmark").font(.system(size: 10)).foregroundStyle(St.delivered.color) } }
        .padding(.horizontal, 10).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 7).fill(P.island))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(P.border, lineWidth: 1))
    }
  }
}
// 11 checklist
struct ChecklistCard: View {
  let items: [(String, Bool)] = [("עלון מעיין השבוע", true), ("סרטון זמני שבת", true), ("חידה שבועית", false), ("פוסט סיכום טיול", false)]
  var body: some View {
    ICard(icon: "checklist", title: "רשימת משימות", badge: "2/4") {
      VStack(spacing: 0) {
        ForEach(Array(items.enumerated()), id: \.offset) { i, it in
          HStack(spacing: 9) {
            ZStack {
              RoundedRectangle(cornerRadius: 5).stroke(it.1 ? P.accent : P.borderStrong, lineWidth: 1.2)
              if it.1 { RoundedRectangle(cornerRadius: 5).fill(P.accent); Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
            }.frame(width: 17, height: 17)
            Text(it.0).font(.system(size: 13)).foregroundStyle(it.1 ? P.sub : P.text).strikethrough(it.1, color: P.muted)
            Spacer()
            if it.1 { Text("דווח למוח").font(.system(size: 10.5)).foregroundStyle(P.muted) }
          }.padding(.vertical, 7)
          if i < items.count - 1 { Divider().overlay(P.border) }
        }
      }
      Text("כל סימון נשלח למוח מיד").font(.system(size: 11)).foregroundStyle(P.muted)
    }
  }
}
// 12 link card
struct LinkCard: View {
  var body: some View {
    ICard(icon: "link", title: "קישור") {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          Text("טיול שנתי שכבה י׳ – עדכון מסלול").font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text).lineLimit(2)
          Text("המסלול עודכן: יציאה 7:30, חזרה משוערת 18:00").font(.system(size: 11.5)).foregroundStyle(P.sub).lineLimit(2)
          HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(P.surface2).frame(width: 14, height: 14).overlay(Text("M").font(.system(size: 8, weight: .bold)).foregroundStyle(P.sub))
            Text("maayan.org.il").font(.system(size: 11)).foregroundStyle(P.sub)
          }
        }
        Spacer(minLength: 4)
        Thumb(a: 0x8FA3C8, b: 0x5E74A0).frame(width: 72, height: 64).clipShape(RoundedRectangle(cornerRadius: 7))
      }
      HStack { TextBtn(text: "פתח בדפדפן", icon: "safari"); TextBtn(text: "העתק קישור", icon: "doc.on.doc"); Spacer() }
    }
  }
}
// 13 copyable code/text
struct CodeCard: View {
  var body: some View {
    ICard(icon: "text.alignleft", title: "טקסט לפוסט") {
      ZStack(alignment: .topLeading) {
        VStack(alignment: .leading, spacing: 4) {
          Text("שבת שלום לקהילת מעיין 🌿").font(.system(size: 12.5)).foregroundStyle(P.text)
          Text("זמני כניסת ויציאת השבת בפרשת ויגש:").font(.system(size: 12.5)).foregroundStyle(P.text)
          Text("כניסה: 16:12 · יציאה: 17:24").font(.system(size: 12.5)).foregroundStyle(P.text)
        }.padding(10)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 8).fill(P.island))
      .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border, lineWidth: 1))
      HStack { Text("3 שורות · 74 תווים").font(.system(size: 11)).foregroundStyle(P.muted); Spacer(); OutlineBtn(text: "העתק", icon: "doc.on.doc") }
    }
  }
}
// 14 rating
struct RatingCard: View {
  var body: some View {
    ICard(icon: "star", title: "דירוג") {
      Text("איך יצאה התצוגה המקדימה?").font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text)
      HStack(spacing: 6) {
        ForEach(1...5, id: \.self) { i in
          Image(systemName: i <= 4 ? "star.fill" : "star").font(.system(size: 20)).foregroundStyle(i <= 4 ? Color(hex: 0xD9B26A) : P.muted)
        }
        Text("4 מתוך 5").font(.system(size: 11.5)).foregroundStyle(P.sub).padding(.leading, 6)
      }
      HStack(spacing: 8) {
        ForEach(Array(["🙁", "😐", "🙂", "😀", "🤩"].enumerated()), id: \.offset) { i, e in
          Text(e).font(.system(size: 20)).frame(width: 38, height: 38)
            .background(Circle().fill(i == 3 ? P.accentSoft : P.surface2))
            .overlay(Circle().stroke(i == 3 ? P.accent : P.border, lineWidth: 1))
        }
      }
      HStack { Spacer(); PrimaryBtn(text: "שלח דירוג") }
    }
  }
}
// 15 stat card
struct StatCard: View {
  var body: some View {
    ICard(icon: "chart.bar", title: "סיכום שבועי", meta: "7 ימים") {
      HStack(alignment: .top, spacing: 8) {
        StatTile(label: "צפיות", value: "12,480", trend: "+18%", up: true)
        StatTile(label: "לייקים", value: "934", trend: "+6%", up: true)
        StatTile(label: "שיתופים", value: "57", trend: "−3%", up: false)
      }
      HStack(alignment: .bottom, spacing: 5) {
        ForEach(Array([0.4, 0.55, 0.35, 0.7, 0.6, 0.85, 1.0].enumerated()), id: \.offset) { i, v in
          RoundedRectangle(cornerRadius: 3).fill(i == 6 ? P.accent : P.muted.opacity(0.55)).frame(height: 44 * v).frame(maxWidth: .infinity)
        }
      }.frame(height: 44)
    }
  }
}
struct StatTile: View {
  var label: String; var value: String; var trend: String; var up: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.system(size: 11)).foregroundStyle(P.sub)
      Text(value).font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(P.text)
      Text(trend).font(.system(size: 11, weight: .medium)).foregroundStyle(up ? St.delivered.color : St.failed.color)
    }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 8).fill(P.island.opacity(0.6)))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border, lineWidth: 1))
  }
}
// 16 mini map
struct MapCard: View {
  var body: some View {
    ICard(icon: "mappin.and.ellipse", title: "מיקום") {
      ZStack {
        Color(hex: 0x262A2E)
        Path { p in p.move(to: CGPoint(x: 0, y: 50)); p.addCurve(to: CGPoint(x: 360, y: 80), control1: CGPoint(x: 120, y: 20), control2: CGPoint(x: 220, y: 110)) }
          .stroke(Color(hex: 0x3A4046), lineWidth: 10)
        Path { p in p.move(to: CGPoint(x: 90, y: 0)); p.addLine(to: CGPoint(x: 140, y: 120)) }.stroke(Color(hex: 0x343A40), lineWidth: 6)
        Path { p in p.move(to: CGPoint(x: 0, y: 100)); p.addLine(to: CGPoint(x: 360, y: 30)) }.stroke(Color(hex: 0x343A40), lineWidth: 5)
        RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x2E3A31)).frame(width: 70, height: 40).offset(x: 90, y: -25)
        Image(systemName: "mappin").font(.system(size: 24)).foregroundStyle(St.failed.color).offset(y: -8)
      }.frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 8))
      HStack {
        VStack(alignment: .leading, spacing: 1) {
          Text("תיכון מעיין").font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
          Text("נקודת מפגש לטיול · 7:30").font(.system(size: 11.5)).foregroundStyle(P.sub)
        }
        Spacer()
        OutlineBtn(text: "פתח במפות", icon: "arrow.up.forward.app")
      }
    }
  }
}
// 17 file picker
struct FilePickCard: View {
  var body: some View {
    ICard(icon: "folder", title: "המוח מבקש קובץ") {
      Text("בחר את הלוגו האנכי של מעיין").font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text)
      VStack(spacing: 0) {
        FileRow(icon: "photo", name: "לוגו מעיין אנכי.png", meta: "1.2MB · היום", selected: true)
        Divider().overlay(P.border)
        FileRow(icon: "photo", name: "לוגו מעיין ריבועי.png", meta: "980KB · אתמול", selected: false)
        Divider().overlay(P.border)
        FileRow(icon: "doc", name: "הנחיות מיתוג.pdf", meta: "3.4MB · 2 בדצמ׳", selected: false)
      }
      .background(RoundedRectangle(cornerRadius: 8).fill(P.island.opacity(0.6)))
      .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border, lineWidth: 1))
      HStack {
        Text("סוג: PNG, PDF").font(.system(size: 11)).foregroundStyle(P.muted)
        Spacer()
        OutlineBtn(text: "בחר מהמק…", icon: "folder")
        PrimaryBtn(text: "שלח")
      }
    }
  }
}
struct FileRow: View {
  var icon: String; var name: String; var meta: String; var selected: Bool
  var body: some View {
    HStack(spacing: 9) {
      Image(systemName: icon).font(.system(size: 13)).foregroundStyle(P.sub).frame(width: 18)
      Text(name).font(.system(size: 12.5)).foregroundStyle(P.text)
      Spacer()
      Text(meta).font(.system(size: 11)).foregroundStyle(P.muted)
      Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.system(size: 14)).foregroundStyle(selected ? P.accent : P.muted)
    }.padding(.horizontal, 10).padding(.vertical, 7)
    .background(selected ? P.accentSoft : Color.clear)
  }
}
// 18 confirm (rare)
struct ConfirmCard: View {
  var body: some View {
    ICard(icon: "exclamationmark.shield", title: "דרוש אישור", badge: "נדיר") {
      Text("למחוק את הטיוטה הישנה מהכונן?").font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text)
      Text("הפעולה לא ניתנת לביטול. המוח ישאל רק בפעולות רגישות.").font(.system(size: 11.5)).foregroundStyle(P.sub)
      HStack { Spacer(); TextBtn(text: "בטל"); PrimaryBtn(text: "מחק", icon: nil) }
    }
  }
}
// done state example
struct DoneCard: View {
  var body: some View {
    ICard(icon: "checkmark.circle", title: "בחירה", badge: "הושלם") {
      Flow { Chip(text: "פתיח חנוכה", selected: true, disabled: false); Chip(text: "פתיח רגיל", disabled: true); Chip(text: "בלי פתיח", disabled: true) }
      Text("התשובה נשלחה למוח · 01:38").font(.system(size: 11)).foregroundStyle(P.muted)
    }.opacity(0.85)
  }
}

struct TypingReply: View {
  var body: some View {
    HStack(spacing: 8) {
      BrainGlyph(size: 20)
      HStack(spacing: 4) { ForEach(0..<3) { i in Circle().fill(P.muted).frame(width: 5, height: 5).opacity([1, 0.6, 0.35][i]) } }
        .padding(.horizontal, 10).padding(.vertical, 8).background(Capsule().fill(P.surface))
      Spacer()
    }
  }
}

// MARK: island chrome
struct IslandHeader: View {
  var tasks: String? = nil
  var body: some View {
    HStack(spacing: 10) {
      BrainGlyph(size: 28)
      VStack(alignment: .leading, spacing: 1) {
        Text("המוח").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(P.text)
        HStack(spacing: 5) { Dot(s: .delivered); Text("מחובר · iMessage").font(.system(size: 11)).foregroundStyle(P.sub) }
      }
      Spacer()
      if let t = tasks {
        Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(P.sub)
          .padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(P.surface2))
      }
      Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold)).foregroundStyle(P.sub)
        .frame(width: 24, height: 24).background(Circle().fill(P.surface2))
    }
  }
}
struct Composer: View {
  var text: String = ""
  var attach: Bool = false
  var body: some View {
    VStack(spacing: 8) {
      if attach {
        HStack {
          HStack(spacing: 6) {
            Thumb(a: 0xC9A58C, b: 0x9A7460).frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 5))
            Text("IMG_2041.jpg").font(.system(size: 11.5)).foregroundStyle(P.text)
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(P.sub)
          }.padding(5).background(RoundedRectangle(cornerRadius: 7).fill(P.surface2))
          Spacer()
        }
      }
      HStack(spacing: 8) {
        Image(systemName: "paperclip").font(.system(size: 14)).foregroundStyle(P.sub).frame(width: 30, height: 30)
        HStack {
          Text(text.isEmpty ? "כתוב למוח…" : text).font(.system(size: 13.5)).foregroundStyle(text.isEmpty ? P.muted : P.text)
          Spacer()
        }.padding(.horizontal, 12).frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(P.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(text.isEmpty ? P.border : P.accent.opacity(0.6), lineWidth: 1))
        Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
          .frame(width: 30, height: 30).background(Circle().fill(P.accent))
      }
    }
  }
}
struct IslandShell<Content: View>: View {
  var width: CGFloat = 440
  @ViewBuilder var content: Content
  var body: some View {
    content
      .frame(width: width)
      .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(P.island))
      .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(P.border, lineWidth: 1))
      .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
      .environment(\.layoutDirection, .rightToLeft)
  }
}
struct Board<Content: View>: View {
  var w: CGFloat; var h: CGFloat
  @ViewBuilder var content: Content
  var body: some View { ZStack { LinearGradient(colors: [P.wallpaper, P.wallpaper2], startPoint: .top, endPoint: .bottom); content }.frame(width: w, height: h) }
}
struct MenuBar: View {
  var body: some View {
    HStack(spacing: 18) {
      Image(systemName: "apple.logo").font(.system(size: 13))
      Text("Finder").font(.system(size: 12.5, weight: .semibold))
      Text("File").font(.system(size: 12.5)); Text("Edit").font(.system(size: 12.5))
      Spacer()
      Image(systemName: "brain").font(.system(size: 12))
      Image(systemName: "wifi"); Image(systemName: "battery.75percent")
      Text("Thu 1:40").font(.system(size: 12.5))
    }.foregroundStyle(Color.black.opacity(0.75)).padding(.horizontal, 16).frame(height: 28)
    .background(Color.white.opacity(0.55)).environment(\.layoutDirection, .leftToRight)
  }
}
struct Caption: View {
  var t: String
  var body: some View { Text(t).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.black.opacity(0.55)) }
}
struct SheetTitle: View {
  var t: String
  var body: some View { Text(t).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.black.opacity(0.7)).environment(\.layoutDirection, .rightToLeft) }
}

// collapsed
struct PillIdle: View {
  var body: some View {
    HStack(spacing: 8) {
      BrainGlyph(size: 22)
      Text("המוח").font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
      Text("⌥ Space").font(.system(size: 10.5)).foregroundStyle(P.sub).padding(.horizontal, 6).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 5).fill(P.surface2))
    }.padding(.horizontal, 8).frame(height: 34)
    .background(Capsule().fill(P.island)).overlay(Capsule().stroke(P.border, lineWidth: 1))
    .shadow(color: .black.opacity(0.15), radius: 8, y: 3).environment(\.layoutDirection, .rightToLeft)
  }
}
struct PillThinking: View {
  var body: some View {
    HStack(spacing: 8) {
      BrainGlyph(size: 22, tint: St.waiting.color)
      Text("מחכה לתשובה…").font(.system(size: 12.5, weight: .medium)).foregroundStyle(P.text)
      HStack(spacing: 4) { Dot(s: .waiting); Dot(s: .waiting); Dot(s: .delivered) }
      Text("3").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(P.text).frame(width: 18, height: 18).background(Circle().fill(P.surface2))
    }.padding(.horizontal, 9).frame(height: 36)
    .background(Capsule().fill(P.island)).overlay(Capsule().stroke(P.border, lineWidth: 1))
    .shadow(color: .black.opacity(0.15), radius: 8, y: 3).environment(\.layoutDirection, .rightToLeft)
  }
}
struct PillPeek: View {
  var body: some View {
    HStack(spacing: 10) {
      BrainGlyph(size: 26)
      VStack(alignment: .leading, spacing: 1) {
        Text("המוח ענה").font(.system(size: 10.5, weight: .medium)).foregroundStyle(P.sub)
        Text("הסרטון של זמני שבת מוכן לצפייה").font(.system(size: 12.5, weight: .medium)).foregroundStyle(P.text)
      }
      Spacer(minLength: 6)
      Circle().fill(P.accent).frame(width: 8, height: 8)
    }.padding(.horizontal, 10).frame(width: 310, height: 46)
    .background(Capsule().fill(P.island)).overlay(Capsule().stroke(P.border, lineWidth: 1))
    .shadow(color: .black.opacity(0.15), radius: 8, y: 3).environment(\.layoutDirection, .rightToLeft)
  }
}
struct CollapsedSheet: View {
  var body: some View {
    VStack(spacing: 0) {
      ForEach(0..<3) { i in
        ZStack(alignment: .top) {
          LinearGradient(colors: [P.wallpaper, P.wallpaper2], startPoint: .top, endPoint: .bottom)
          VStack(spacing: 0) {
            MenuBar()
            Group { if i == 0 { PillIdle() } else if i == 1 { PillThinking() } else { PillPeek() } }.padding(.top, 10)
            Spacer()
            Caption(t: ["מצב מנוחה", "3 הודעות ממתינות לתשובה – נקודה לכל אחת", "הצצה לתשובה שהגיעה, ואז חוזר למנוחה"][i]).padding(.bottom, 10)
          }
        }.frame(width: 860, height: 140).clipped()
      }
    }
  }
}

// expanded conversation
struct ExpandedMain: View {
  var body: some View {
    IslandShell {
      VStack(spacing: 12) {
        IslandHeader(tasks: "2 שיחות פעילות")
        Divider().overlay(P.border)
        VStack(spacing: 12) {
          UserMsg(text: "תכין לי את סרטון זמני שבת לשבוע הזה", status: .delivered)
          PlainReply(text: "בשמחה. לפני שמתחיל, שאלה קטנה:")
          ChoiceSingle()
          UserFile(name: "לוגו מעיין אנכי.png", meta: "1.2MB · תמונה", status: .sent, icon: "photo")
          UserMsg(text: "ותבדוק מה עם הטיול השנתי", status: .waiting)
          TypingReply()
          UserMsg(text: "שלח לי את קובץ המצגת", status: .failed)
          UserMsg(text: "תודה", status: .sending)
        }
        Composer()
      }.padding(16)
    }
  }
}
struct StatusLegend: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("סטטוס הודעה").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(P.text)
      ForEach(St.allCases, id: \.self) { s in
        HStack(spacing: 9) {
          RoundedRectangle(cornerRadius: 5).fill(P.surface2).frame(width: 34, height: 20)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(s == .failed ? s.color.opacity(0.5) : P.border, lineWidth: 1))
            .overlay(alignment: .bottomTrailing) { Dot(s: s).offset(x: 2, y: 3) }
          Text(s.label).font(.system(size: 12.5)).foregroundStyle(s.color)
        }
      }
      Divider().overlay(P.border)
      Text("צבע הדגשה יחיד: כחול-אינדיגו שקט. בלי זוהר").font(.system(size: 11)).foregroundStyle(P.muted)
    }.padding(16).frame(width: 220, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 14).fill(P.island))
    .overlay(RoundedRectangle(cornerRadius: 14).stroke(P.border, lineWidth: 1))
    .environment(\.layoutDirection, .rightToLeft)
  }
}

struct WidgetColumn<Content: View>: View {
  var title: String
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .trailing, spacing: 14) { SheetTitle(t: title); content }
      .padding(18).frame(width: 456)
      .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(P.island))
      .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(P.border, lineWidth: 1))
      .environment(\.layoutDirection, .rightToLeft)
  }
}

struct WidgetsA: View {
  var body: some View {
    HStack(alignment: .top, spacing: 20) {
      WidgetColumn(title: "בחירה וסקרים") { ChoiceSingle(); ChoiceMulti(); PollCard(); DoneCard() }
      WidgetColumn(title: "השוואה, גלריות ומדיה") { CompareCard(); SwipeCard(); MediaGallery() }
    }
  }
}
struct WidgetsB: View {
  var body: some View {
    HStack(alignment: .top, spacing: 20) {
      WidgetColumn(title: "נגן, מועד, כוונון וטופס") { PlayerCard(); DateCard(); SliderCard(); FormCard() }
      WidgetColumn(title: "רשימה, קישורים וטקסט") { ChecklistCard(); LinkCard(); CodeCard(); ConfirmCard() }
    }
  }
}
struct WidgetsC: View {
  var body: some View {
    HStack(alignment: .top, spacing: 20) {
      WidgetColumn(title: "דירוג ונתונים") { RatingCard(); StatCard() }
      WidgetColumn(title: "מיקום ובקשת קובץ") { MapCard(); FilePickCard() }
    }
  }
}

struct DropState: View {
  var body: some View {
    IslandShell {
      VStack(spacing: 12) {
        IslandHeader()
        ZStack {
          RoundedRectangle(cornerRadius: 14, style: .continuous).fill(P.accentSoft)
          RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])).foregroundStyle(P.accent.opacity(0.7))
          VStack(spacing: 10) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 26, weight: .light)).foregroundStyle(P.accent)
            Text("שחרר כאן כדי לשלוח למוח").font(.system(size: 14, weight: .semibold)).foregroundStyle(P.text)
            Text("2 תמונות · מסמך אחד").font(.system(size: 11.5)).foregroundStyle(P.sub)
          }
        }.frame(height: 180)
        Composer()
      }.padding(16)
    }
  }
}

// settings
struct SettingsMock: View {
  let tabs: [(String, String)] = [("gearshape", "כללי"), ("brain", "צ׳אט המוח"), ("keyboard", "קיצור ומיקום"), ("lock.shield", "הרשאות"), ("square.grid.2x2", "ווידג׳טים ופרוטוקול")]
  let chats: [(String, String, Bool)] = [("המוח השני", "+1 (650) 665-4890", true), ("איש קשר א׳", "+972 5•-•••-••10", false), ("צוות מעיין", "קבוצה · 14 משתתפים", false), ("סטודיו אפי", "studio@…", false)]
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 8) { BrainGlyph(size: 24); Text("המוח").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.black.opacity(0.85)) }.padding(.bottom, 14).padding(.top, 34)
        ForEach(Array(tabs.enumerated()), id: \.offset) { i, t in
          HStack(spacing: 9) {
            Image(systemName: t.0).frame(width: 18)
            Text(t.1).font(.system(size: 13, weight: i == 1 ? .medium : .regular))
            Spacer()
          }.padding(.horizontal, 10).padding(.vertical, 6)
          .foregroundStyle(Color.black.opacity(i == 1 ? 0.9 : 0.7))
          .background(RoundedRectangle(cornerRadius: 7).fill(i == 1 ? Color.black.opacity(0.07) : Color.clear))
        }
        Spacer()
        Text("גרסה 0.1 · סקיצה").font(.system(size: 11)).foregroundStyle(.secondary)
      }.padding(12).frame(width: 200).background(Color(hex: 0xF0F0F2))
      .overlay(alignment: .leading) { Rectangle().fill(Color.black.opacity(0.08)).frame(width: 1) }

      VStack(alignment: .leading, spacing: 16) {
        Text("צ׳אט המוח").font(.system(size: 20, weight: .semibold)).padding(.top, 30)
        Text("בחר לאיזו שיחה ב-iMessage האי ישלח ויקרא תשובות. אפשר לשנות בכל רגע").font(.system(size: 12.5)).foregroundStyle(.secondary)
        VStack(spacing: 0) {
          ForEach(Array(chats.enumerated()), id: \.offset) { i, c in
            HStack(spacing: 10) {
              Circle().fill(Color(hex: 0xE4E4E8)).frame(width: 30, height: 30).overlay(Text(String(c.0.prefix(1))).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.black.opacity(0.6)))
              VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                  Text(c.0).font(.system(size: 13, weight: .medium))
                  if c.2 { Text("מומלץ").font(.system(size: 10, weight: .medium)).foregroundStyle(P.accent).padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(P.accentSoft)) }
                }
                Text(c.1).font(.system(size: 11.5)).foregroundStyle(.secondary).environment(\.layoutDirection, .leftToRight)
              }
              Spacer()
              Image(systemName: c.2 ? "checkmark.circle.fill" : "circle").font(.system(size: 16)).foregroundStyle(c.2 ? P.accent : Color.black.opacity(0.2))
            }.padding(.horizontal, 12).padding(.vertical, 8)
            .background(c.2 ? P.accent.opacity(0.05) : Color.clear)
            if i < chats.count - 1 { Divider().padding(.leading, 52) }
          }
        }.background(RoundedRectangle(cornerRadius: 10).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.09)))

        HStack(spacing: 8) {
          HStack { Text("או הזן טלפון / אימייל ידנית…").foregroundStyle(.secondary).font(.system(size: 12.5)); Spacer() }
            .padding(.horizontal, 10).frame(height: 28).background(RoundedRectangle(cornerRadius: 7).fill(.white)).overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.black.opacity(0.12)))
          Text("שמור").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 28).background(RoundedRectangle(cornerRadius: 7).fill(P.accent))
        }

        VStack(alignment: .leading, spacing: 8) {
          Text("חיבור ראשוני").font(.system(size: 13, weight: .semibold))
          HStack(spacing: 10) {
            Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 18)).foregroundStyle(P.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
              Text("שיחת הגדרה אינטראקטיבית עם המוח").font(.system(size: 12.5, weight: .medium))
              Text("הודעת הגדרה אחת, והמשך בבחירות בתוך האי עד שהחיבור מושלם").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer()
            Text("הושלם").font(.system(size: 12, weight: .medium)).foregroundStyle(St.delivered.color)
          }.padding(11).background(RoundedRectangle(cornerRadius: 10).fill(.white)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.09)))
        }

        VStack(alignment: .leading, spacing: 8) {
          Text("הרשאות").font(.system(size: 13, weight: .semibold))
          PermRow(name: "גישה מלאה לדיסק", desc: "לקריאת התשובות מ-Messages", ok: true)
          PermRow(name: "אוטומציה ← Messages", desc: "לשליחת הודעות ברקע", ok: false)
        }
        Spacer()
      }.padding(.horizontal, 26).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: 0xF8F8F9))
    }
    .frame(width: 820, height: 720)
    .overlay(alignment: .topTrailing) {
      HStack(spacing: 8) { Circle().fill(Color(hex: 0xFF5F57)); Circle().fill(Color(hex: 0xFEBC2E)); Circle().fill(Color(hex: 0x28C840)) }
        .frame(width: 52, height: 12).padding(14).environment(\.layoutDirection, .leftToRight)
    }
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.1)))
    .environment(\.layoutDirection, .rightToLeft)
    .foregroundStyle(Color.black.opacity(0.85))
  }
}
struct PermRow: View {
  var name: String; var desc: String; var ok: Bool
  var body: some View {
    HStack(spacing: 10) {
      Circle().fill(ok ? St.delivered.color : St.sending.color).frame(width: 8, height: 8)
      VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 12.5, weight: .medium)); Text(desc).font(.system(size: 11.5)).foregroundStyle(.secondary) }
      Spacer()
      if ok { Text("מאושר").font(.system(size: 12, weight: .medium)).foregroundStyle(St.delivered.color) }
      else { Text("פתח הגדרות").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.black.opacity(0.8)).padding(.horizontal, 10).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xEDEDF0))).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black.opacity(0.1))) }
    }.padding(10).background(RoundedRectangle(cornerRadius: 9).fill(.white)).overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.black.opacity(0.09)))
  }
}


// compact island: interactive reply usable without opening the full island
struct CompactInteractive: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        BrainGlyph(size: 24)
        Text("המוח").font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
        Spacer()
        Text("תשובה חדשה").font(.system(size: 11)).foregroundStyle(P.sub)
        Circle().fill(P.accent).frame(width: 7, height: 7)
      }
      ChoiceSingle()
      Composer()
    }
    .padding(12).frame(width: 420)
    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(P.island))
    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(P.border, lineWidth: 1))
    .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
    .environment(\.layoutDirection, .rightToLeft)
  }
}
struct HoverExpanded: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      IslandHeader(tasks: "2 שיחות פעילות")
      Divider().overlay(P.border)
      VStack(spacing: 12) {
        UserMsg(text: "תכין לי את סרטון זמני שבת לשבוע הזה", status: .delivered)
        ChoiceSingle()
        PollCard()
        PlayerCard()
      }
      Composer()
    }
    .padding(16).frame(width: 460)
    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(P.island))
    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(P.borderStrong, lineWidth: 1))
    .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
    .environment(\.layoutDirection, .rightToLeft)
  }
}
struct Cursor: View {
  var body: some View {
    Image(systemName: "cursorarrow.fill").font(.system(size: 20)).foregroundStyle(.black)
      .overlay(Image(systemName: "cursorarrow").font(.system(size: 20)).foregroundStyle(.white))
  }
}
struct Stage<Content: View>: View {
  var caption: String
  @ViewBuilder var content: Content
  var body: some View {
    ZStack(alignment: .top) {
      LinearGradient(colors: [P.wallpaper, P.wallpaper2], startPoint: .top, endPoint: .bottom)
      VStack(spacing: 0) { MenuBar(); content.padding(.top, 10); Spacer(); Caption(t: caption).padding(.bottom, 12) }
    }.frame(width: 560, height: 960).clipped()
  }
}
struct HoverSheet: View {
  var body: some View {
    HStack(spacing: 2) {
      Stage(caption: "1 · האי פתוח בגודל רגיל, בלי עכבר מעליו") {
        VStack { CompactInteractive(); Spacer() }
      }
      Stage(caption: "2 · מעבר עכבר מעל האי – מתרחב חלקית ומציג עוד תוכן") {
        ZStack(alignment: .topTrailing) { HoverExpanded(); Cursor().offset(x: -150, y: 120) }
      }
      Stage(caption: "3 · העכבר יוצא – חוזר לגודל הרגיל") {
        VStack { CompactInteractive(); Spacer() }
      }
    }
  }
}

@MainActor func save<V: View>(_ v: V, _ name: String, scale: CGFloat = 2) {
  let r = ImageRenderer(content: v)
  r.scale = scale
  guard let img = r.cgImage else { print("fail", name); return }
  let rep = NSBitmapImageRep(cgImage: img)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/" + name))
  print("ok", name, img.width, img.height)
}

@main struct Mock {
  @MainActor static func main() {
    save(CollapsedSheet(), "01-collapsed-pill.png")
    save(Board(w: 760, h: 1080) { HStack(alignment: .top, spacing: 24) { ExpandedMain(); StatusLegend().padding(.top, 40) }.padding(24) }, "02-expanded-conversation.png")
    save(Board(w: 1060, h: 1300) { WidgetsA().padding(22) }, "03-widgets-choice-poll-compare-gallery.png")
    save(Board(w: 1060, h: 1560) { WidgetsB().padding(22) }, "04-widgets-player-date-slider-form-list.png")
    save(Board(w: 1060, h: 760) { WidgetsC().padding(22) }, "05-widgets-rating-stat-map-file.png")
    save(Board(w: 500, h: 330) { DropState() }, "06-drag-and-drop.png")
    save(Board(w: 900, h: 800) { SettingsMock() }, "07-settings.png")
    save(Board(w: 520, h: 420) { CompactInteractive() }, "09-compact-interactive-in-island.png")
    save(HoverSheet(), "10-hover-expand.png")
  }
}
