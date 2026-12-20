import SwiftUI
import AppKit

extension Color {
  init(hex: UInt32, a: Double = 1) {
    self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: a)
  }
}

/// Flat, calm palette (MockupsV2)
/// Adaptive palette: dark values keep the island look; light values are used by the full app window in Light Mode.
/// The island forces the dark color scheme, so it always gets the dark values.
private func dyn(_ dark: NSColor, _ light: NSColor) -> Color {
  Color(nsColor: NSColor(name: nil) { ap in
    ap.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
  })
}
private func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
  NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

enum P {
  static let island = dyn(rgb(0x18181B), rgb(0xF5F5F7))
  static let surface = dyn(rgb(0x212124), rgb(0xFFFFFF))
  static let surface2 = dyn(rgb(0x2A2A2E), rgb(0xE9E9EE))
  static let border = dyn(NSColor.white.withAlphaComponent(0.09), NSColor.black.withAlphaComponent(0.10))
  static let borderStrong = dyn(NSColor.white.withAlphaComponent(0.16), NSColor.black.withAlphaComponent(0.18))
  static let text = dyn(rgb(0xECECEF), rgb(0x1C1C1E))
  static let sub = dyn(rgb(0x9C9CA6), rgb(0x5F5F68))
  static let muted = dyn(rgb(0x6E6E78), rgb(0x86868F))
  static let accent = dyn(rgb(0x5B7CFA), rgb(0x3F63E0))
  static let accentSoft = dyn(rgb(0x5B7CFA, 0.14), rgb(0x3F63E0, 0.12))
  /// Faint fill that lifts a surface (was Color.white.opacity(...)).
  static func fill(_ darkAlpha: Double) -> Color {
    dyn(NSColor.white.withAlphaComponent(darkAlpha), NSColor.black.withAlphaComponent(darkAlpha * 0.9))
  }
  static let codeFill = dyn(NSColor.black.withAlphaComponent(0.28), NSColor.black.withAlphaComponent(0.05))
  static let windowBG = dyn(rgb(0x141417), rgb(0xF7F7F9))
  static let brainBubble = dyn(rgb(0x2A2A2E), rgb(0xE9E9EE))
}

enum St {
  static let sending = Color(hex: 0x8A8A94)
  static let sent = Color(hex: 0x6E93D6)
  static let delivered = Color(hex: 0x5FAF84)
  static let waiting = Color(hex: 0xA08AD0)
  static let failed = Color(hex: 0xD8737B)
  static let timeout = Color(hex: 0xD9A25B)
  static let star = Color(hex: 0xD9B26A)
}

extension MsgStatus {
  var color: Color {
    switch self {
    case .queued, .sending: return St.sending
    case .sent: return St.sent
    case .delivered: return St.delivered
    case .waiting: return St.waiting
    case .replied: return St.delivered.opacity(0.7)
    case .failed: return St.failed
    case .timeout: return St.timeout
    case .cancelled: return P.muted
    }
  }
  var label: String {
    switch self {
    case .queued: return "בתור…"
    case .sending: return "שולח…"
    case .sent: return "נשלח"
    case .delivered: return "נמסר"
    case .waiting: return (UserDefaults.standard.string(forKey: "bi.brainName").flatMap { $0.isEmpty ? nil : $0 } ?? "המוח") + " חושב…"
    case .replied: return "נענה"
    case .failed: return "לא נשלח"
    case .timeout: return "אין תשובה עדיין"
    case .cancelled: return "בוטל"
    }
  }
  var pulses: Bool { self == .sending || self == .waiting || self == .queued }
}

extension Health {
  var color: Color {
    switch level {
    case .ok: return St.delivered
    case .partial: return St.timeout
    case .bad: return St.failed
    }
  }
}

enum BrainMood: Equatable { case idle, sending, thinking, reply, error }

/// Brain icon whose animation reflects the message state. Idle = completely static (no animation running).
struct BrainGlyph: View {
  enum Style { case still, breathing, thinking }
  var size: CGFloat
  var style: Style = .still
  var model: AppModel? = nil

  @State private var breathe = false
  @State private var pulse = false
  @State private var bounce = false
  @State private var shake: CGFloat = 0
  @State private var flash = false
  @State private var glow = false
  @State private var lastUnread = 0

  var mood: BrainMood {
    guard let m = model else { return style == .thinking ? .thinking : .idle }
    if m.health.level == .bad { return .error }
    let p = m.pending
    if p.contains(where: { $0.status == .queued || $0.status == .sending }) { return .sending }
    if !p.isEmpty { return .thinking }
    if m.messages.suffix(3).contains(where: { $0.kind == .user && ($0.status == .failed || $0.status == .timeout) }) { return .error }
    if m.unread > 0 || m.peek != nil { return .reply }
    return .idle
  }

  var tint: Color {
    switch mood {
    case .thinking: return flash ? P.text : St.waiting
    case .sending: return flash ? P.accent : P.text
    case .reply: return flash ? P.accent : P.text
    case .error: return St.timeout
    case .idle: return P.text
    }
  }

  var scale: CGFloat {
    var s: CGFloat = 1
    if mood == .thinking { s *= breathe ? 1.10 : 0.96 }
    if pulse { s *= 1.18 }
    if bounce { s *= 1.22 }
    return s
  }

  var body: some View {
    ZStack {
      Circle().fill(P.surface2)
      Circle().stroke(mood == .thinking ? St.waiting.opacity(glow ? 0.9 : 0.25) : P.borderStrong, lineWidth: mood == .thinking ? 1.6 : 1)
      Image(systemName: "brain")
        .font(.system(size: size * 0.52, weight: .medium))
        .foregroundStyle(tint)
        .scaleEffect(scale)
        .offset(x: shake, y: pulse ? -size * 0.06 : 0)
        .shadow(color: mood == .thinking ? St.waiting.opacity(glow ? 0.85 : 0.15) : (flash ? P.accent.opacity(0.8) : .clear),
                radius: mood == .thinking ? (glow ? 6 : 1) : (flash ? 5 : 0))
        .opacity(mood == .thinking && !breathe ? 0.82 : 1)
    }
    .frame(width: size, height: size)
    .onAppear { lastUnread = model?.unread ?? 0; syncBreathing() }
    .onChange(of: mood) { old, new in
      syncBreathing()
      if new == .sending { sendPulse() }
      if new == .error && old != .error { doShake() }
      if new == .reply && old != .reply { doBounce() }
    }
    .onChange(of: model?.unread ?? 0) { _, u in
      if u > lastUnread { doBounce() }
      lastUnread = u
    }
  }

  private func syncBreathing() {
    if mood == .thinking {
      breathe = false; glow = false
      withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { breathe = true; glow = true }
    } else {
      // stop repeating animations completely
      var t = Transaction(); t.disablesAnimations = true
      withTransaction(t) { breathe = false; glow = false }
      withAnimation(.easeOut(duration: 0.2)) { breathe = false; glow = false }
    }
  }

  private func sendPulse() {
    withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) { pulse = true; flash = true }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
      withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { pulse = false }
      withAnimation(.easeOut(duration: 0.5)) { flash = false }
    }
  }

  private func doBounce() {
    withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) { bounce = true; flash = true }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
      withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { bounce = false }
      withAnimation(.easeOut(duration: 0.6)) { flash = false }
    }
  }

  private func doShake() {
    let seq: [CGFloat] = [-3, 3, -2, 2, 0]
    for (i, v) in seq.enumerated() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 * Double(i)) {
        withAnimation(.easeInOut(duration: 0.06)) { shake = v }
      }
    }
  }
}

struct PulseDot: View {
  var color: Color
  var pulse: Bool = false
  var size: CGFloat = 7
  @State private var on = false
  var body: some View {
    Circle().fill(color).frame(width: size, height: size)
      .opacity(pulse ? (on ? 1 : 0.35) : 1)
      .onAppear { if pulse { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { on = true } } }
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
      x += s.width + spacing
      rowH = max(rowH, s.height)
      w = max(w, x - spacing)
    }
    return CGSize(width: min(w, maxW), height: y + rowH)
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
    for v in subviews {
      let s = v.sizeThatFits(.unspecified)
      if x > 0 && x + s.width > bounds.width { y += rowH + spacing; x = 0; rowH = 0 }
      v.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(s))
      x += s.width + spacing
      rowH = max(rowH, s.height)
    }
  }
}

struct Chip: View {
  var text: String
  var selected: Bool = false
  var disabled: Bool = false
  var multi: Bool = false
  var chosenMark: Bool = false
  var body: some View {
    HStack(spacing: 6) {
      if selected && chosenMark && !multi { Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .bold)) }
      if multi {
        ZStack {
          RoundedRectangle(cornerRadius: 4).stroke(selected ? P.text.opacity(0.9) : P.borderStrong, lineWidth: 1.2)
          if selected { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) }
        }.frame(width: 14, height: 14)
      }
      Text(text).font(.system(size: 12.5, weight: selected ? .semibold : .regular))
      if selected && !multi && !chosenMark { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
    }
    .foregroundStyle(disabled ? P.muted : (selected ? Color.white : P.text))
    .padding(.horizontal, 11).frame(height: 30)
    .background(Capsule().fill(selected ? P.accent : (disabled ? P.fill(0.03) : P.surface2)))
    .overlay(Capsule().stroke(selected ? P.accent : P.borderStrong, lineWidth: 1))
    .contentShape(Capsule())
  }
}

struct PrimaryButton: View {
  var title: String
  var icon: String? = nil
  var disabled = false
  var destructive = false
  var action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        if let icon { Image(systemName: icon) }
        Text(title)
      }
      .font(.system(size: 12.5, weight: .semibold))
      .foregroundStyle(disabled ? P.muted : .white)
      .padding(.horizontal, 14).frame(height: 30)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(disabled ? P.surface2 : (destructive ? St.failed : P.accent)))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(disabled)
  }
}

struct TextButton: View {
  var title: String
  var icon: String? = nil
  var color: Color = P.sub
  var action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        if let icon { Image(systemName: icon) }
        Text(title)
      }
      .font(.system(size: 12.5, weight: .medium)).foregroundStyle(color)
      .padding(.horizontal, 8).frame(height: 28)
      .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

struct OutlineButton: View {
  var title: String
  var icon: String? = nil
  var disabled = false
  var action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        if let icon { Image(systemName: icon) }
        Text(title)
      }
      .font(.system(size: 12.5, weight: .medium)).foregroundStyle(disabled ? P.muted : P.text)
      .padding(.horizontal, 12).frame(height: 30)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(P.surface2))
      .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(P.borderStrong, lineWidth: 1))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(disabled)
  }
}

struct IconButton: View {
  var icon: String
  var help: String = ""
  var action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(P.sub)
        .frame(width: 26, height: 26).background(Circle().fill(P.surface2))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help(help)
  }
}

struct Badge: View {
  var text: String
  var body: some View {
    Text(text).font(.system(size: 10.5, weight: .medium)).foregroundStyle(P.sub)
      .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(P.surface2))
  }
}

struct QText: View {
  var text: String?
  var body: some View {
    if let text, !text.isEmpty {
      Text(text).font(.system(size: 13.5, weight: .medium)).foregroundStyle(P.text).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct MetaText: View {
  var text: String
  var body: some View { Text(text).font(.system(size: 11)).foregroundStyle(P.muted) }
}

struct ProgressBar: View {
  var fraction: Double
  var color: Color = P.accent
  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(P.surface2)
        Capsule().fill(color).frame(width: max(0, min(1, fraction)) * g.size.width)
      }
    }.frame(height: 4)
  }
}

func timeString(_ d: Date) -> String {
  let f = DateFormatter()
  f.locale = Locale(identifier: "he_IL")
  f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "d.M HH:mm"
  return f.string(from: d)
}

enum BITime {
  static let hm: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
}

/// WhatsApp-style delivery ticks for outgoing messages. Static (no animation), Hebrew tooltip on hover.
struct StatusTicks: View {
  let status: MsgStatus
  var note: String? = nil
  static let readGreen = Color(nsColor: NSColor(name: nil) { ap in
    ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 0.145, green: 0.827, blue: 0.400, alpha: 1) : NSColor(srgbRed: 0.10, green: 0.66, blue: 0.31, alpha: 1)
  })
  var muted: Color { P.sub }
  func tick(_ x: CGFloat) -> some View {
    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).offset(x: x)
  }
  var tip: String { status.label + ((note?.isEmpty == false) ? " · " + note! : "") }
  var body: some View {
    Group {
      switch status {
      case .queued, .sending:
        Image(systemName: "clock").font(.system(size: 10, weight: .medium)).foregroundStyle(muted)
      case .sent:
        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(muted)
      case .delivered, .waiting:
        ZStack { tick(-2.5); tick(2.5) }.frame(width: 16, height: 12).foregroundStyle(muted)
      case .replied:
        ZStack { tick(-2.5); tick(2.5) }.frame(width: 16, height: 12).foregroundStyle(Self.readGreen)
      case .failed, .timeout:
        Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11)).foregroundStyle(St.failed)
      case .cancelled:
        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(P.muted)
      }
    }
    .help(tip)
    .accessibilityLabel(tip)
  }
}
