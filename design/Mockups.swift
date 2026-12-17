
import SwiftUI
import AppKit

extension Color {
  init(hex: UInt32, a: Double = 1) {
    self.init(.sRGB, red: Double((hex >> 16) & 0xff)/255, green: Double((hex >> 8) & 0xff)/255, blue: Double(hex & 0xff)/255, opacity: a)
  }
}

enum Pal {
  static let violet = Color(hex: 0x7C4DFF)
  static let pink = Color(hex: 0xFF4FA3)
  static let orange = Color(hex: 0xFFB13B)
  static let cyan = Color(hex: 0x38D6FF)
  static let grad = LinearGradient(colors: [violet, pink, orange], startPoint: .topLeading, endPoint: .bottomTrailing)
  static let island = Color(hex: 0x0D0D14)
  static let card = Color(hex: 0x1B1B27)
  static let card2 = Color(hex: 0x252535)
  static let text2 = Color.white.opacity(0.62)
}

enum MsgStatus: CaseIterable {
  case sending, sent, delivered, waiting, failed
  var color: Color {
    switch self {
    case .sending: return Color(hex: 0x8E93A8)
    case .sent: return Color(hex: 0x3D8BFF)
    case .delivered: return Color(hex: 0x22C993)
    case .waiting: return Color(hex: 0xB06CFF)
    case .failed: return Color(hex: 0xFF4D5E)
    }
  }
  var label: String {
    switch self {
    case .sending: return "שולח…"
    case .sent: return "נשלח"
    case .delivered: return "נמסר"
    case .waiting: return "המוח חושב…"
    case .failed: return "נכשל · נסה שוב"
    }
  }
  var icon: String {
    switch self {
    case .sending: return "arrow.up.circle"
    case .sent: return "checkmark"
    case .delivered: return "checkmark.circle.fill"
    case .waiting: return "sparkles"
    case .failed: return "exclamationmark.circle.fill"
    }
  }
}

struct BrainGlyph: View {
  var size: CGFloat
  var glow: Double = 0.7
  var body: some View {
    ZStack {
      Circle().fill(Pal.grad)
        .shadow(color: Pal.pink.opacity(glow), radius: size * 0.35)
      Circle().fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
      Image(systemName: "brain").font(.system(size: size * 0.52, weight: .semibold)).foregroundStyle(.white)
    }.frame(width: size, height: size)
  }
}

struct StatusDot: View {
  var s: MsgStatus
  var body: some View {
    Circle().fill(s.color).frame(width: 8, height: 8)
      .shadow(color: s.color.opacity(0.9), radius: 4)
  }
}

// MARK: bubbles & widgets
struct UserBubble: View {
  var text: String
  var status: MsgStatus
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(status.color.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.15), lineWidth: 1))
        .shadow(color: status.color.opacity(0.45), radius: 8, y: 2)
      HStack(spacing: 4) {
        Image(systemName: status.icon).font(.system(size: 10, weight: .bold))
        Text(status.label).font(.system(size: 10.5, weight: .semibold))
      }.foregroundStyle(status.color)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct FileBubble: View {
  var name: String; var size: String; var status: MsgStatus; var icon: String = "doc.fill"
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 10) {
        ZStack { RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.2)); Image(systemName: icon).foregroundStyle(.white) }
          .frame(width: 34, height: 34)
        VStack(alignment: .leading, spacing: 1) {
          Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
          Text(size).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
        }
      }
      .padding(10)
      .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(status.color.opacity(0.9)))
      .shadow(color: status.color.opacity(0.4), radius: 8, y: 2)
      HStack(spacing: 4) { Image(systemName: status.icon).font(.system(size: 10, weight: .bold)); Text(status.label).font(.system(size: 10.5, weight: .semibold)) }
        .foregroundStyle(status.color)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct BrainRow<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Spacer(minLength: 30)
      content
      BrainGlyph(size: 22, glow: 0.4)
    }.environment(\.layoutDirection, .leftToRight)
    .frame(maxWidth: .infinity, alignment: .trailing)
  }
}

struct Card<Content: View>: View {
  var accent: Color = Pal.violet
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 9) { content }
      .padding(12)
      .frame(maxWidth: 330, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Pal.card))
      .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(LinearGradient(colors: [accent.opacity(0.7), accent.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
      .environment(\.layoutDirection, .rightToLeft)
  }
}

struct WidgetTag: View {
  var icon: String; var title: String; var color: Color
  var body: some View {
    HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 10, weight: .bold)); Text(title).font(.system(size: 10.5, weight: .bold)) }
      .foregroundStyle(color)
      .padding(.horizontal, 7).padding(.vertical, 3)
      .background(Capsule().fill(color.opacity(0.15)))
  }
}

struct PlainReply: View {
  var text: String
  var body: some View {
    BrainRow {
      Text(text).font(.system(size: 14)).foregroundStyle(.white).multilineTextAlignment(.leading)
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Pal.card2))
        .environment(\.layoutDirection, .rightToLeft)
    }
  }
}

struct ChoiceWidget: View {
  var q: String; var options: [String]; var selected: Int? = nil
  var body: some View {
    BrainRow {
      Card(accent: Pal.cyan) {
        WidgetTag(icon: "hand.tap.fill", title: "בחירה", color: Pal.cyan)
        Text(q).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
        FlowButtons(options: options, selected: selected)
      }
    }
  }
}
struct FlowButtons: View {
  var options: [String]; var selected: Int?
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(Array(options.enumerated()), id: \.offset) { i, o in
        HStack {
          Text(o).font(.system(size: 13, weight: .semibold))
          Spacer()
          if selected == i { Image(systemName: "checkmark.circle.fill") }
        }
        .foregroundStyle(selected == i ? Color.black : .white)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected == i ? AnyShapeStyle(Pal.cyan) : AnyShapeStyle(Color.white.opacity(0.08))))
      }
    }
  }
}

struct ConfirmCard: View {
  var title: String; var detail: String
  var body: some View {
    BrainRow {
      Card(accent: Pal.orange) {
        WidgetTag(icon: "checkmark.shield.fill", title: "דרוש אישור", color: Pal.orange)
        Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
        Text(detail).font(.system(size: 12.5)).foregroundStyle(Pal.text2)
        HStack(spacing: 8) {
          Text("אשר").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(MsgStatus.delivered.color))
          Text("בטל").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.9))
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.1)))
        }
      }
    }
  }
}

struct TaskCard: View {
  var title: String; var progress: Double; var steps: [(String, Int)] // 0 done 1 running 2 pending
  var body: some View {
    BrainRow {
      Card(accent: Pal.violet) {
        HStack {
          WidgetTag(icon: "bolt.fill", title: "משימה · בקרוב v2", color: Pal.violet)
          Spacer()
          Text("\(Int(progress * 100))%").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(Pal.grad)
        }
        Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
        GeometryReader { g in
          ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.08))
            Capsule().fill(Pal.grad).frame(width: g.size.width * progress)
              .shadow(color: Pal.pink.opacity(0.6), radius: 6)
          }
        }.frame(height: 7)
        VStack(alignment: .leading, spacing: 5) {
          ForEach(Array(steps.enumerated()), id: \.offset) { _, s in
            HStack(spacing: 7) {
              Image(systemName: s.1 == 0 ? "checkmark.circle.fill" : (s.1 == 1 ? "circle.dotted.circle" : "circle"))
                .foregroundStyle(s.1 == 0 ? MsgStatus.delivered.color : (s.1 == 1 ? Pal.pink : Color.white.opacity(0.3)))
                .font(.system(size: 12, weight: .bold))
              Text(s.0).font(.system(size: 12.5, weight: s.1 == 1 ? .semibold : .regular)).foregroundStyle(s.1 == 2 ? Pal.text2 : .white)
            }
          }
        }
      }
    }
  }
}

struct LinkCard: View {
  var title: String; var domain: String; var desc: String
  var body: some View {
    BrainRow {
      Card(accent: Color(hex: 0x3D8BFF)) {
        ZStack {
          LinearGradient(colors: [Color(hex: 0x3D8BFF), Color(hex: 0x38D6FF)], startPoint: .topLeading, endPoint: .bottomTrailing)
          Image(systemName: "globe").font(.system(size: 34, weight: .light)).foregroundStyle(.white.opacity(0.85))
        }.frame(height: 90).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
        Text(desc).font(.system(size: 12)).foregroundStyle(Pal.text2).lineLimit(2)
        HStack(spacing: 4) { Image(systemName: "link"); Text(domain) }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(hex: 0x6FB0FF))
      }
    }
  }
}

struct FakePhoto: View {
  var a: Color; var b: Color
  var body: some View {
    ZStack {
      LinearGradient(colors: [a, b], startPoint: .top, endPoint: .bottom)
      Circle().fill(Color.white.opacity(0.85)).frame(width: 34).offset(x: 40, y: -22)
      Ellipse().fill(Color.black.opacity(0.25)).frame(width: 220, height: 90).offset(x: -30, y: 55)
      Ellipse().fill(Color.black.opacity(0.18)).frame(width: 200, height: 80).offset(x: 70, y: 62)
    }.clipped()
  }
}

struct MediaCard: View {
  var body: some View {
    BrainRow {
      Card(accent: Pal.pink) {
        WidgetTag(icon: "photo.on.rectangle.angled", title: "מדיה · 3", color: Pal.pink)
        HStack(spacing: 6) {
          FakePhoto(a: Pal.orange, b: Pal.pink).frame(width: 150, height: 120).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
          VStack(spacing: 6) {
            FakePhoto(a: Pal.cyan, b: Pal.violet).frame(width: 150, height: 57).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            ZStack {
              FakePhoto(a: Color(hex: 0x22C993), b: Color(hex: 0x3D8BFF))
              Image(systemName: "play.circle.fill").font(.system(size: 26)).foregroundStyle(.white)
            }.frame(width: 150, height: 57).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
          }
        }
        Text("התמונות מהטיול – מוכנות לרילס").font(.system(size: 12.5)).foregroundStyle(Pal.text2)
      }
    }
  }
}

struct ListWidget: View {
  var title: String; var items: [(String, Bool)]
  var body: some View {
    BrainRow {
      Card(accent: Color(hex: 0x22C993)) {
        WidgetTag(icon: "list.bullet", title: "רשימה", color: Color(hex: 0x22C993))
        Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
        ForEach(Array(items.enumerated()), id: \.offset) { i, it in
          HStack(spacing: 8) {
            Text("\(i + 1)").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(.black)
              .frame(width: 18, height: 18).background(Circle().fill(it.1 ? Color(hex: 0x22C993) : Color.white.opacity(0.5)))
            Text(it.0).font(.system(size: 12.5)).foregroundStyle(it.1 ? Pal.text2 : .white).strikethrough(it.1)
          }
        }
      }
    }
  }
}

struct TypingReply: View {
  var body: some View {
    BrainRow {
      HStack(spacing: 5) {
        ForEach(0..<3) { i in Circle().fill(Pal.grad).frame(width: 7, height: 7).opacity([1, 0.65, 0.35][i]) }
      }.padding(.horizontal, 14).padding(.vertical, 11)
      .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Pal.card2))
    }
  }
}

// MARK: island chrome
struct IslandHeader: View {
  var tasks: Int
  var body: some View {
    HStack(spacing: 10) {
      BrainGlyph(size: 34)
      VStack(alignment: .leading, spacing: 1) {
        Text("המוח").font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(.white)
        HStack(spacing: 5) { StatusDot(s: .delivered); Text("מחובר · iMessage").font(.system(size: 11)).foregroundStyle(Pal.text2) }
      }
      Spacer()
      if tasks > 0 {
        HStack(spacing: 4) { Image(systemName: "bolt.fill"); Text("\(tasks) משימות") }
          .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
          .padding(.horizontal, 9).padding(.vertical, 5).background(Capsule().fill(Pal.grad))
      }
      Image(systemName: "chevron.up").font(.system(size: 12, weight: .bold)).foregroundStyle(Pal.text2)
        .frame(width: 26, height: 26).background(Circle().fill(Color.white.opacity(0.08)))
    }
  }
}

struct Composer: View {
  var text: String = ""
  var attach: Bool = false
  var body: some View {
    VStack(spacing: 8) {
      if attach {
        HStack(spacing: 6) {
          HStack(spacing: 6) {
            FakePhoto(a: Pal.orange, b: Pal.pink).frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 6))
            Text("IMG_2041.jpg").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
            Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Pal.text2)
          }.padding(5).padding(.trailing, 3).background(Capsule().fill(Color.white.opacity(0.1)))
          Spacer()
        }
      }
      HStack(spacing: 8) {
        Image(systemName: "paperclip").font(.system(size: 15, weight: .semibold)).foregroundStyle(Pal.text2)
          .frame(width: 32, height: 32).background(Circle().fill(Color.white.opacity(0.08)))
        HStack {
          Text(text.isEmpty ? "כתוב למוח…" : text).font(.system(size: 14)).foregroundStyle(text.isEmpty ? Pal.text2 : .white)
          Spacer()
        }.padding(.horizontal, 12).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(text.isEmpty ? Color.white.opacity(0.08) : Pal.violet.opacity(0.8), lineWidth: 1))
        ZStack { Circle().fill(Pal.grad); Image(systemName: "arrow.up").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white) }
          .frame(width: 34, height: 34).shadow(color: Pal.pink.opacity(0.6), radius: 8)
      }
    }
  }
}

struct IslandShell<Content: View>: View {
  var width: CGFloat = 460
  @ViewBuilder var content: Content
  var body: some View {
    content
      .frame(width: width)
      .background(
        ZStack {
          RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Pal.island)
          RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(RadialGradient(colors: [Pal.violet.opacity(0.28), .clear], center: .topTrailing, startRadius: 0, endRadius: 320))
          RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(RadialGradient(colors: [Pal.pink.opacity(0.16), .clear], center: .bottomLeading, startRadius: 0, endRadius: 300))
        }
      )
      .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
      .shadow(color: .black.opacity(0.45), radius: 30, y: 14)
      .environment(\.layoutDirection, .rightToLeft)
  }
}

struct Wallpaper: View {
  var body: some View {
    ZStack {
      LinearGradient(colors: [Color(hex: 0xC9D6FF), Color(hex: 0xF3C6E8), Color(hex: 0xFFE3C2)], startPoint: .topLeading, endPoint: .bottomTrailing)
      Circle().fill(Color(hex: 0xA78BFA).opacity(0.45)).frame(width: 600).blur(radius: 80).offset(x: -300, y: -150)
      Circle().fill(Color(hex: 0xFF8FB8).opacity(0.4)).frame(width: 500).blur(radius: 90).offset(x: 320, y: 200)
    }
  }
}

struct MenuBar: View {
  var body: some View {
    HStack(spacing: 18) {
      Image(systemName: "apple.logo").font(.system(size: 14))
      Text("Finder").font(.system(size: 13, weight: .bold))
      Text("File").font(.system(size: 13)); Text("Edit").font(.system(size: 13)); Text("View").font(.system(size: 13))
      Spacer()
      ZStack { Circle().fill(Pal.grad).frame(width: 18, height: 18); Image(systemName: "brain").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) }
      Image(systemName: "wifi"); Image(systemName: "battery.75percent")
      Text("Thu 1:40").font(.system(size: 13))
    }.foregroundStyle(Color.black.opacity(0.8)).padding(.horizontal, 16).frame(height: 30)
    .background(Color.white.opacity(0.45))
    .environment(\.layoutDirection, .leftToRight)
  }
}

// MARK: collapsed pill variants
struct PillIdle: View {
  var body: some View {
    HStack(spacing: 9) {
      BrainGlyph(size: 26, glow: 0.8)
      Text("המוח").font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(.white)
      Text("⌥ Space").font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(Pal.text2)
        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Color.white.opacity(0.1)))
    }.padding(.horizontal, 10).frame(height: 38)
    .background(Capsule().fill(Pal.island)).overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
    .shadow(color: Pal.violet.opacity(0.5), radius: 14).environment(\.layoutDirection, .rightToLeft)
  }
}
struct PillThinking: View {
  var body: some View {
    HStack(spacing: 9) {
      ZStack {
        Circle().stroke(AngularGradient(colors: [Pal.violet, Pal.pink, Pal.orange, Pal.violet], center: .center), lineWidth: 2.5).frame(width: 32, height: 32)
        BrainGlyph(size: 24, glow: 1)
      }
      Text("חושב…").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(.white)
      HStack(spacing: 4) {
        ForEach([MsgStatus.waiting, .waiting, .delivered], id: \.self) { s in StatusDot(s: s) }
      }
      Text("3").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(.white)
        .frame(width: 20, height: 20).background(Circle().fill(Pal.grad))
    }.padding(.horizontal, 10).frame(height: 42)
    .background(Capsule().fill(Pal.island)).overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
    .shadow(color: Pal.pink.opacity(0.6), radius: 18).environment(\.layoutDirection, .rightToLeft)
  }
}
struct PillPeek: View {
  var body: some View {
    HStack(spacing: 10) {
      BrainGlyph(size: 30, glow: 0.9)
      VStack(alignment: .leading, spacing: 1) {
        Text("המוח ענה").font(.system(size: 11, weight: .bold)).foregroundStyle(Pal.orange)
        Text("הסרטון של זמני שבת מוכן לצפייה ✨").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
      }
      Spacer(minLength: 6)
      Text("1").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(.white)
        .frame(width: 20, height: 20).background(Circle().fill(Color(hex: 0xFF4D5E)))
    }.padding(.horizontal, 12).frame(width: 330, height: 54)
    .background(Capsule().fill(Pal.island)).overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
    .shadow(color: Pal.orange.opacity(0.45), radius: 18).environment(\.layoutDirection, .rightToLeft)
  }
}

struct Caption: View {
  var t: String
  var body: some View { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.black.opacity(0.65)).padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(.white.opacity(0.7))) }
}

struct CollapsedSheet: View {
  var body: some View {
    VStack(spacing: 0) {
      ForEach(0..<3) { i in
        ZStack(alignment: .top) {
          Wallpaper()
          VStack(spacing: 0) {
            MenuBar()
            Group {
              if i == 0 { PillIdle() } else if i == 1 { PillThinking() } else { PillPeek() }
            }.padding(.top, 10)
            Spacer()
            Caption(t: ["מצב מנוחה – המוח \"נושם\" בעדינות", "חושב – 3 הודעות במקביל, נקודה צבעונית לכל אחת", "תשובה הגיעה – הצצה + תג"][i]).padding(.bottom, 12)
          }
        }.frame(width: 900, height: 160).clipped()
      }
    }
  }
}

// MARK: expanded
struct Expanded1: View {
  var body: some View {
    IslandShell {
      VStack(spacing: 14) {
        IslandHeader(tasks: 2)
        Divider().overlay(Color.white.opacity(0.08))
        VStack(spacing: 12) {
          UserBubble(text: "תכין לי את סרטון זמני שבת לשבוע הזה", status: .delivered)
          TaskCard(title: "סרטון זמני שבת – פרשת ויגש", progress: 0.62, steps: [("איסוף זמנים מהלוח", 0), ("עיצוב גרפיקה", 0), ("רינדור תצוגה מקדימה", 1), ("שליחה לאישור", 2)])
          FileBubble(name: "לוגו מעיין אנכי.png", size: "1.2MB · תמונה", status: .sent, icon: "photo.fill")
          UserBubble(text: "ותבדוק מה עם הטיול השנתי", status: .waiting)
          TypingReply()
          ChoiceWidget(q: "איזה פתיח לשים בסרטון?", options: ["פתיח רגיל של מעיין", "פתיח חנוכה ✨", "בלי פתיח"], selected: 0)
          UserBubble(text: "שלח לי את הקובץ של המצגת", status: .failed)
        }
        Composer(text: "")
      }.padding(18)
    }
  }
}
struct Expanded2: View {
  var body: some View {
    IslandShell {
      VStack(spacing: 14) {
        IslandHeader(tasks: 1)
        Divider().overlay(Color.white.opacity(0.08))
        VStack(spacing: 12) {
          PlainReply(text: "סיימתי! הנה מה שמצאתי על הטיול 👇")
          LinkCard(title: "טיול שנתי שכבה י׳ – עדכון מסלול", domain: "maayan.org.il", desc: "המסלול עודכן: יציאה ב-7:30, חזרה משוערת 18:00, ציוד חובה ורשימת אחראים")
          MediaCard()
          ConfirmCard(title: "לתזמן את הרילס ב-Buffer?", detail: "חמישי 19:30 · אינסטגרם + טיקטוק")
          ListWidget(title: "מה נשאר לשבוע", items: [("עלון מעיין השבוע", true), ("חידה שבועית", false), ("סרטון זמני שבת", false)])
          UserBubble(text: "מעולה, תמשיך", status: .sending)
        }
        Composer(text: "אשר את הרילס", attach: true)
      }.padding(18)
    }
  }
}

struct DropState: View {
  var body: some View {
    IslandShell(width: 460) {
      VStack(spacing: 14) {
        IslandHeader(tasks: 0)
        ZStack {
          RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Pal.violet.opacity(0.12))
          RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(style: StrokeStyle(lineWidth: 2, dash: [8, 6])).foregroundStyle(Pal.grad)
          VStack(spacing: 10) {
            ZStack {
              FakePhoto(a: Pal.cyan, b: Pal.violet).frame(width: 70, height: 56).clipShape(RoundedRectangle(cornerRadius: 8)).rotationEffect(.degrees(-10)).offset(x: -22)
              FakePhoto(a: Pal.orange, b: Pal.pink).frame(width: 70, height: 56).clipShape(RoundedRectangle(cornerRadius: 8)).rotationEffect(.degrees(8)).offset(x: 22)
              Image(systemName: "doc.fill").font(.system(size: 30)).foregroundStyle(.white).shadow(radius: 6).offset(y: 18)
            }.frame(height: 80)
            Text("שחרר כאן כדי לשלוח למוח").font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(.white)
            Text("2 תמונות · מסמך אחד").font(.system(size: 12)).foregroundStyle(Pal.text2)
          }
        }.frame(height: 220)
        Composer()
      }.padding(18)
    }
  }
}

struct StatusLegend: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("צבעי סטטוס הודעה").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.white)
      ForEach(MsgStatus.allCases, id: \.self) { s in
        HStack(spacing: 10) {
          RoundedRectangle(cornerRadius: 8, style: .continuous).fill(s.color).frame(width: 46, height: 24).shadow(color: s.color.opacity(0.6), radius: 6)
          Image(systemName: s.icon).foregroundStyle(s.color).font(.system(size: 13, weight: .bold))
          Text(s.label).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
        }
      }
    }.padding(20).frame(width: 300, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Pal.island))
    .environment(\.layoutDirection, .rightToLeft)
  }
}

struct Board<Content: View>: View {
  var w: CGFloat; var h: CGFloat
  @ViewBuilder var content: Content
  var body: some View {
    ZStack { Wallpaper(); content }.frame(width: w, height: h)
  }
}

// MARK: settings
struct SettingsMock: View {
  let tabs: [(String, String)] = [("gearshape.fill", "כללי"), ("brain", "צ׳אט המוח"), ("keyboard", "קיצור ומיקום"), ("lock.shield.fill", "הרשאות"), ("square.grid.2x2.fill", "ווידג׳טים ופרוטוקול")]
  let chats: [(String, String, Bool)] = [("המוח השני", "+1 (650) 665-4890", true), ("איש קשר א׳", "+972 5•-•••-••12", false), ("צוות מעיין", "קבוצה · 14 משתתפים", false), ("סטודיו אפי", "studio@…", false)]
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) { BrainGlyph(size: 30, glow: 0.3); Text("המוח").font(.system(size: 17, weight: .bold, design: .rounded)) }.padding(.bottom, 14).padding(.top, 34)
        ForEach(Array(tabs.enumerated()), id: \.offset) { i, t in
          HStack(spacing: 9) {
            Image(systemName: t.0).frame(width: 18)
            Text(t.1).font(.system(size: 13, weight: i == 1 ? .semibold : .regular))
            Spacer()
          }.padding(.horizontal, 10).padding(.vertical, 7)
          .foregroundStyle(i == 1 ? Color.white : Color.black.opacity(0.75))
          .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(i == 1 ? AnyShapeStyle(Pal.grad) : AnyShapeStyle(Color.clear)))
        }
        Spacer()
        Text("גרסה 0.1 · סקיצה").font(.system(size: 11)).foregroundStyle(.secondary)
      }.padding(14).frame(width: 210).background(Color(hex: 0xEEEAF6))

      VStack(alignment: .leading, spacing: 18) {
        Text("צ׳אט המוח").font(.system(size: 22, weight: .bold, design: .rounded)).padding(.top, 30)
        Text("בחר לאיזו שיחה ב-iMessage האי ישלח ויקרא תשובות. אפשר לשנות בכל רגע").font(.system(size: 13)).foregroundStyle(.secondary)
        VStack(spacing: 0) {
          ForEach(Array(chats.enumerated()), id: \.offset) { i, c in
            HStack(spacing: 10) {
              ZStack {
                Circle().fill(c.2 ? AnyShapeStyle(Pal.grad) : AnyShapeStyle(Color(hex: 0xD9D5E6)))
                Text(String(c.0.prefix(1))).font(.system(size: 14, weight: .bold)).foregroundStyle(c.2 ? .white : .black.opacity(0.6))
              }.frame(width: 34, height: 34)
              VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                  Text(c.0).font(.system(size: 13.5, weight: .semibold))
                  if c.2 { Text("מומלץ").font(.system(size: 10, weight: .bold)).foregroundStyle(Pal.violet).padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Pal.violet.opacity(0.12))) }
                }
                Text(c.1).font(.system(size: 11.5)).foregroundStyle(.secondary).environment(\.layoutDirection, .leftToRight)
              }
              Spacer()
              Image(systemName: c.2 ? "checkmark.circle.fill" : "circle").font(.system(size: 18)).foregroundStyle(c.2 ? Pal.violet : Color.black.opacity(0.2))
            }.padding(.horizontal, 12).padding(.vertical, 9)
            .background(c.2 ? Pal.violet.opacity(0.07) : Color.clear)
            if i < chats.count - 1 { Divider().padding(.leading, 56) }
          }
        }.background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.08)))

        HStack(spacing: 8) {
          HStack { Text("או הזן טלפון / אימייל ידנית…").foregroundStyle(.secondary).font(.system(size: 13)); Spacer() }
            .padding(.horizontal, 10).frame(height: 30).background(RoundedRectangle(cornerRadius: 8).fill(.white)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.12)))
          Text("שמור").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 30).background(RoundedRectangle(cornerRadius: 8).fill(Pal.violet))
        }

        VStack(alignment: .leading, spacing: 10) {
          Text("חיבור ראשוני").font(.system(size: 14, weight: .bold))
          HStack(spacing: 10) {
            Image(systemName: "paperplane.circle.fill").font(.system(size: 26)).foregroundStyle(Pal.grad)
            VStack(alignment: .leading, spacing: 2) {
              Text("הודעת הגדרה למוח").font(.system(size: 13, weight: .semibold))
              Text("נשלחת פעם אחת: מסבירה למוח איך לענות כך שהתשובות יופיעו כווידג׳טים באי").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer()
            Text("נשלחה ✓").font(.system(size: 12, weight: .bold)).foregroundStyle(MsgStatus.delivered.color)
          }.padding(12).background(RoundedRectangle(cornerRadius: 12).fill(.white))
        }

        VStack(alignment: .leading, spacing: 8) {
          Text("הרשאות").font(.system(size: 14, weight: .bold))
          PermRow(name: "גישה מלאה לדיסק", desc: "לקריאת התשובות מ-Messages", ok: true)
          PermRow(name: "אוטומציה ← Messages", desc: "לשליחת הודעות ברקע", ok: false)
        }
        Spacer()
      }.padding(.horizontal, 26).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: 0xF7F6FB))
    }
    .frame(width: 820, height: 760)
    .overlay(alignment: .topTrailing) {
      HStack(spacing: 8) { Circle().fill(Color(hex: 0xFF5F57)); Circle().fill(Color(hex: 0xFEBC2E)); Circle().fill(Color(hex: 0x28C840)) }
        .frame(width: 52, height: 12).padding(14).environment(\.layoutDirection, .leftToRight)
    }
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .environment(\.layoutDirection, .rightToLeft)
    .foregroundStyle(Color.black.opacity(0.85))
  }
}
struct PermRow: View {
  var name: String; var desc: String; var ok: Bool
  var body: some View {
    HStack(spacing: 10) {
      Circle().fill(ok ? MsgStatus.delivered.color : Pal.orange).frame(width: 10, height: 10)
      VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 13, weight: .semibold)); Text(desc).font(.system(size: 11.5)).foregroundStyle(.secondary) }
      Spacer()
      Text(ok ? "מאושר" : "פתח הגדרות").font(.system(size: 12, weight: .semibold)).foregroundStyle(ok ? MsgStatus.delivered.color : .white)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(ok ? MsgStatus.delivered.color.opacity(0.12) : Pal.orange))
    }.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(.white))
  }
}

// MARK: icon
struct AppIconView: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 185, style: .continuous)
        .fill(LinearGradient(colors: [Color(hex: 0x5B3DF5), Color(hex: 0xC13BE0), Color(hex: 0xFF5C8A), Color(hex: 0xFFB13B)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay(
          RoundedRectangle(cornerRadius: 185, style: .continuous)
            .fill(RadialGradient(colors: [Color.white.opacity(0.35), .clear], center: UnitPoint(x: 0.3, y: 0.15), startRadius: 0, endRadius: 520))
        )
        .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).stroke(Color.white.opacity(0.25), lineWidth: 4))
      // island pill
      Capsule().fill(Color(hex: 0x0D0D14)).frame(width: 330, height: 86)
        .overlay(HStack(spacing: 14) {
          Circle().fill(LinearGradient(colors: [Color(hex: 0x38D6FF), Color(hex: 0x7C4DFF)], startPoint: .top, endPoint: .bottom)).frame(width: 30, height: 30).shadow(color: Color(hex: 0x38D6FF), radius: 10)
          Capsule().fill(Color.white.opacity(0.85)).frame(width: 120, height: 14)
          Circle().fill(Color(hex: 0x22C993)).frame(width: 16, height: 16).shadow(color: Color(hex: 0x22C993), radius: 8)
        })
        .offset(y: -260)
        .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
      Circle().fill(Color.white.opacity(0.18)).frame(width: 470).blur(radius: 40).offset(y: 50)
      Image(systemName: "brain").font(.system(size: 400, weight: .medium))
        .foregroundStyle(LinearGradient(colors: [.white, Color(hex: 0xFFE7F3)], startPoint: .top, endPoint: .bottom))
        .shadow(color: Color(hex: 0x3A0C7A).opacity(0.45), radius: 24, y: 14)
        .offset(y: 60)
      Image(systemName: "sparkle").font(.system(size: 110, weight: .bold)).foregroundStyle(.white)
        .shadow(color: Color(hex: 0xFFB13B), radius: 18).offset(x: 255, y: -110)
      Image(systemName: "sparkle").font(.system(size: 58, weight: .bold)).foregroundStyle(.white.opacity(0.9)).offset(x: -270, y: 230)
    }
    .frame(width: 824, height: 824)
    .shadow(color: .black.opacity(0.3), radius: 28, y: 18)
    .frame(width: 1024, height: 1024)
  }
}

@MainActor func save<V: View>(_ v: V, _ name: String, scale: CGFloat = 2) {
  let r = ImageRenderer(content: v)
  r.scale = scale
  guard let img = r.cgImage else { print("fail", name); return }
  let rep = NSBitmapImageRep(cgImage: img)
  let data = rep.representation(using: .png, properties: [:])!
  try! data.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/" + name))
  print("ok", name, img.width, img.height)
}

@main struct Mock {
  @MainActor static func main() {
    save(CollapsedSheet(), "01-collapsed-pill.png")
    save(Board(w: 1060, h: 1240) { HStack(alignment: .top, spacing: 40) { Expanded1() ; StatusLegend().padding(.top, 60) }.padding(30) }, "02-expanded-chat-tasks.png")
    save(Board(w: 560, h: 1300) { Expanded2().padding(30) }, "03-expanded-widgets.png")
    save(Board(w: 560, h: 480) { DropState() }, "04-drag-and-drop.png")
    save(Board(w: 900, h: 840) { SettingsMock().shadow(color: .black.opacity(0.25), radius: 30, y: 12) }, "05-settings.png")
    save(AppIconView(), "06-app-icon-1024.png", scale: 1)
    save(Board(w: 700, h: 300) { HStack(spacing: 50) { AppIconView().scaleEffect(0.25).frame(width: 256, height: 256); AppIconView().scaleEffect(0.125).frame(width: 128, height: 128); AppIconView().scaleEffect(0.0625).frame(width: 64, height: 64) } }, "07-app-icon-sizes.png")
  }
}

