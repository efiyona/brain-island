import SwiftUI
import AppKit
import AVKit
import MapKit
import LinkPresentation

// MARK: choice
struct ChoiceWidget: View {
  let c: WidgetContext
  var options: [String] { optionLabels(c.payload["options"]) }
  var sel: Int? { c.value?["index"]?.int }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      Flow {
        ForEach(options.indices, id: \.self) { i in
          Button {
            guard !c.done else { return }
            c.submit(.object(["index": .num(i), "label": .string(options[i])]))
          } label: {
            Chip(text: options[i], selected: sel == i, disabled: c.done && sel != i, chosenMark: true)
          }
          .buttonStyle(.plain)
        }
      }
      if c.done { DoneFooter(c: c) }
    }
  }
}

// MARK: multi
struct MultiWidget: View {
  let c: WidgetContext
  var options: [String] { optionLabels(c.payload["options"]) }
  var selected: Set<Int> { Set(((c.done ? c.value?["indices"] : c.get("sel"))?.array ?? []).compactMap { $0.int }) }
  var minSel: Int { c.payload["min"]?.int ?? 1 }
  var maxSel: Int { c.payload["max"]?.int ?? Int.max }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      Flow {
        ForEach(options.indices, id: \.self) { i in
          Button { toggle(i) } label: {
            Chip(text: options[i], selected: selected.contains(i), disabled: c.done && !selected.contains(i), multi: true)
          }
          .buttonStyle(.plain)
        }
      }
      if c.done {
        DoneFooter(c: c)
      } else {
        HStack {
          Spacer()
          PrimaryButton(title: selected.isEmpty ? "שלח בחירה" : "שלח בחירה (\(selected.count))", disabled: selected.count < minSel) { submit() }
        }
      }
    }
  }
  func toggle(_ i: Int) {
    guard !c.done else { return }
    var s = selected
    if s.contains(i) { s.remove(i) } else if s.count < maxSel { s.insert(i) }
    c.set("sel", .array(s.sorted().map { .num($0) }))
  }
  func submit() {
    let idx = selected.sorted()
    c.submit(.object(["indices": .array(idx.map { .num($0) }), "labels": .array(idx.map { .string(options[$0]) })]))
  }
}

// MARK: poll
struct PollWidget: View {
  let c: WidgetContext
  var opts: [JSON] { c.payload["options"]?.array ?? [] }
  var sel: Int? { c.value?["index"]?.int }
  var total: Double { opts.compactMap { $0["votes"]?.double }.reduce(0, +) }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(3, max(1, opts.count))), spacing: 8) {
        ForEach(opts.indices, id: \.self) { i in cell(i) }
      }
      if c.done { DoneFooter(c: c) }
    }
  }
  func label(_ i: Int) -> String { opts[i].string ?? opts[i]["label"]?.string ?? "אפשרות \(i + 1)" }
  func pct(_ o: JSON) -> Int? {
    guard total > 0, let v = o["votes"]?.double else { return nil }
    return Int((v / total * 100).rounded())
  }
  @ViewBuilder func cell(_ i: Int) -> some View {
    let o = opts[i]
    let chosen = sel == i
    Button {
      if !c.done { c.submit(.object(["index": .num(i), "label": .string(label(i))])) }
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        if o["image"] != nil {
          MediaImage(ref: c.media(o["image"])).frame(height: 64).frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { if let r = c.media(o["image"]) { MediaLightbox.shared.open([r]) } }
            .overlay(alignment: .topLeading) {
              if chosen {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                  .frame(width: 18, height: 18).background(Circle().fill(P.accent)).padding(5)
              }
            }
        }
        HStack {
          Text(label(i)).font(.system(size: 12, weight: .medium)).foregroundStyle(P.text).lineLimit(2)
          Spacer(minLength: 2)
          if let p = pct(o), c.done || sel != nil { Text("\(p)%").font(.system(size: 11)).foregroundStyle(P.sub) }
        }
        if let p = pct(o), c.done { ProgressBar(fraction: Double(p) / 100, color: chosen ? P.accent : P.muted) }
      }
      .padding(6)
      .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(chosen ? P.accentSoft : Color.clear))
      .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(chosen ? P.accent.opacity(0.6) : P.border, lineWidth: 1))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

// MARK: compare
struct CompareWidget: View {
  let c: WidgetContext
  var sel: String? { c.value?["choice"]?.string }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      HStack(alignment: .top, spacing: 8) {
        col("a", "א׳")
        col("b", "ב׳")
      }
      if c.done { DoneFooter(c: c) }
    }
  }
  @ViewBuilder func col(_ key: String, _ tag: String) -> some View {
    let o = c.payload[key] ?? .null
    let title = o["title"]?.string ?? "גרסה \(tag)"
    let points = (o["points"]?.array ?? []).compactMap { $0.string }
    let chosen = sel == key
    VStack(alignment: .leading, spacing: 7) {
      if o["image"] != nil {
        MediaImage(ref: c.media(o["image"])).frame(height: 84).frame(maxWidth: .infinity)
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
          .contentShape(Rectangle())
          .onTapGesture { if let r = c.media(o["image"]) { MediaLightbox.shared.open([r]) } }
          .overlay(alignment: .topLeading) {
            Text(tag).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
              .frame(width: 22, height: 22).background(Circle().fill(.black.opacity(0.4))).padding(6)
          }
      }
      Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
      ForEach(points.indices, id: \.self) { i in
        HStack(spacing: 5) {
          Circle().fill(P.muted).frame(width: 3, height: 3)
          Text(points[i]).font(.system(size: 11.5)).foregroundStyle(P.sub)
        }
      }
      Spacer(minLength: 0)
      Button {
        if !c.done { c.submit(.object(["choice": .string(key), "title": .string(title)])) }
      } label: {
        HStack(spacing: 4) {
          if chosen { Image(systemName: "checkmark") }
          Text(chosen ? "נבחרה" : "בחר \(tag)")
        }
        .font(.system(size: 12, weight: chosen ? .semibold : .medium))
        .foregroundStyle(chosen ? .white : (c.done ? P.muted : P.text))
        .frame(maxWidth: .infinity).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 7).fill(chosen ? P.accent : P.surface2))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(chosen ? P.accent : P.borderStrong, lineWidth: 1))
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(c.done)
    }
    .padding(7)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(chosen ? P.accentSoft : Color.clear))
    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(chosen ? P.accent.opacity(0.5) : P.border, lineWidth: 1))
  }
}

// MARK: swipe
struct SwipeWidget: View {
  let c: WidgetContext
  @State private var drag: CGSize = .zero
  var items: [JSON] { c.payload["items"]?.array ?? [] }
  var index: Int { c.get("i")?.int ?? 0 }
  var liked: [Int] { (c.get("liked")?.array ?? []).compactMap { $0.int } }
  var skipped: [Int] { (c.get("skipped")?.array ?? []).compactMap { $0.int } }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      if c.done || index >= items.count {
        summary
      } else {
        deck
        controls
      }
    }
  }
  var deck: some View {
    let it = items[index]
    return ZStack {
      if index + 1 < items.count {
        MediaImage(ref: c.media(items[index + 1])).frame(width: 230, height: 150)
          .clipShape(RoundedRectangle(cornerRadius: 10)).rotationEffect(.degrees(3)).offset(y: 6).opacity(0.45)
      }
      MediaImage(ref: c.media(it)).frame(width: 240, height: 160)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .bottomLeading) {
          if let cap = it["caption"]?.string {
            Text(cap).font(.system(size: 11)).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 3)
              .background(Capsule().fill(.black.opacity(0.4))).padding(8)
          }
        }
        .overlay {
          if abs(drag.width) > 30 {
            Image(systemName: drag.width > 0 ? "heart.fill" : "xmark").font(.system(size: 34, weight: .bold))
              .foregroundStyle(drag.width > 0 ? Color(hex: 0xD98A9A) : St.failed).opacity(min(1, abs(drag.width) / 100))
          }
        }
        .rotationEffect(.degrees(Double(drag.width) / 18))
        .offset(x: drag.width, y: drag.height * 0.15)
        .gesture(DragGesture()
          .onChanged { drag = $0.translation }
          .onEnded { v in
            if v.translation.width > 90 { decide(true) }
            else if v.translation.width < -90 { decide(false) }
            else { withAnimation(.spring()) { drag = .zero } }
          })
    }
    .frame(height: 176).frame(maxWidth: .infinity)
    .environment(\.layoutDirection, .leftToRight)
  }
  var controls: some View {
    HStack(spacing: 14) {
      Spacer()
      Button { decide(true) } label: {
        Image(systemName: "heart.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(hex: 0xD98A9A))
          .frame(width: 40, height: 40).background(Circle().fill(P.surface2)).overlay(Circle().stroke(P.borderStrong))
      }.buttonStyle(.plain)
      HStack(spacing: 4) {
        ForEach(items.indices, id: \.self) { i in
          Capsule().fill(i == index ? P.text : P.surface2).frame(width: i == index ? 14 : 5, height: 5)
        }
      }
      Button { decide(false) } label: {
        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(St.failed)
          .frame(width: 40, height: 40).background(Circle().fill(P.surface2)).overlay(Circle().stroke(P.borderStrong))
      }.buttonStyle(.plain)
      Spacer()
    }
  }
  var summary: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("נבחרו \(liked.count) מתוך \(items.count)").font(.system(size: 13, weight: .medium)).foregroundStyle(P.text)
      HStack(spacing: 6) {
        ForEach(liked.prefix(6), id: \.self) { i in
          if i < items.count {
            MediaImage(ref: c.media(items[i]), showPlay: false).frame(width: 52, height: 40).clipShape(RoundedRectangle(cornerRadius: 6))
          }
        }
      }
      if c.done { DoneFooter(c: c) }
    }
  }
  func decide(_ like: Bool) {
    guard !c.done, index < items.count else { return }
    let cur = index
    var l = liked, s = skipped
    if like { l.append(cur) } else { s.append(cur) }
    c.set("liked", .array(l.map { .num($0) }))
    c.set("skipped", .array(s.map { .num($0) }))
    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
      drag = .zero
      c.set("i", .num(cur + 1))
    }
    if cur + 1 >= items.count {
      c.submit(.object(["liked": .array(l.map { .num($0) }), "skipped": .array(s.map { .num($0) })]))
    }
  }
}

// MARK: gallery
struct GalleryWidget: View {
  let c: WidgetContext
  @State private var saved: String? = nil
  var refs: [MediaRef] {
    let list = (c.payload["items"]?.array ?? []).compactMap { c.media($0) }
    return list.isEmpty ? c.msg.attachments.map { .file($0.url) } : list
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let t = c.str("title") { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text) }
      grid
      HStack(spacing: 2) {
        TextButton(title: "פתח", icon: "arrow.up.left.and.arrow.down.right") { MediaLightbox.shared.open(refs, at: 0) }
        TextButton(title: "שמור להורדות", icon: "square.and.arrow.down") { saveAll() }
        Spacer()
        MetaText(text: saved ?? "\(refs.count) פריטים")
      }
    }
  }
  @ViewBuilder var grid: some View {
    let r = refs
    if r.isEmpty {
      MetaText(text: "אין מדיה להצגה")
    } else if r.count == 1 {
      tile(r[0]).frame(height: 190)
    } else if r.count == 2 {
      HStack(spacing: 4) { tile(r[0]); tile(r[1]) }.frame(height: 140)
    } else {
      HStack(spacing: 4) {
        tile(r[0])
        VStack(spacing: 4) {
          tile(r[1])
          ZStack {
            tile(r[2])
            if r.count > 3 {
              Color.black.opacity(0.45).allowsHitTesting(false)
              Text("+\(r.count - 3)").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).allowsHitTesting(false)
            }
          }
        }
      }.frame(height: 150)
    }
  }
  func tile(_ ref: MediaRef) -> some View {
    MediaImage(ref: ref).frame(maxWidth: .infinity, maxHeight: .infinity)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
      .contentShape(Rectangle())
      .onTapGesture { MediaLightbox.shared.open(refs, at: refs.firstIndex(of: ref) ?? 0) }
      .help("תצוגה מהירה")
  }
  func saveAll() {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/המוח")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var n = 0
    for r in refs {
      if case .file(let u) = r {
        let dest = dir.appendingPathComponent(u.lastPathComponent)
        if !FileManager.default.fileExists(atPath: dest.path), (try? FileManager.default.copyItem(at: u, to: dest)) != nil { n += 1 }
      }
    }
    saved = "נשמרו \(n) קבצים"
    Log.info("gallery saved \(n) file(s) to Downloads/המוח")
  }
}

// MARK: player
struct PlayerWidget: View {
  let c: WidgetContext
  var ref: MediaRef? {
    c.media(c.payload["video"]) ?? c.media(c.payload["audio"]) ?? c.media(c.payload["url"]) ?? c.msg.attachments.first.map { .file($0.url) }
  }
  var isAudio: Bool { c.payload["audio"] != nil || (ref?.isAudio ?? false) }
  var actions: [String] { (c.payload["actions"]?.array ?? []).compactMap { $0.string } }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let t = c.str("title") { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text) }
      if let ref {
        if isAudio {
          if ref.url.isFileURL { VoiceMessagePlayer(url: ref.url) } else { AudioPlayerView(url: ref.url) }
        } else { VideoBox(url: ref.url) }
      } else if c.payload["video"] == nil {
        VoiceLoadingBubble()
      } else {
        MetaText(text: "הקובץ עוד לא הגיע")
      }
      if !actions.isEmpty {
        if c.done {
          DoneFooter(c: c, text: "בחרת: \(c.value?["action"]?.string ?? "")" + (c.msg.demo ? " · דמו" : ""))
        } else {
          HStack(spacing: 6) {
            Spacer()
            ForEach(actions.indices, id: \.self) { i in
              if i == 0 {
                OutlineButton(title: actions[i], icon: "checkmark") { c.submit(.object(["action": .string(actions[i])])) }
              } else {
                TextButton(title: actions[i]) { c.submit(.object(["action": .string(actions[i])])) }
              }
            }
          }
        }
      }
    }
  }
}

struct VideoBox: View {
  let url: URL
  @State private var player: AVPlayer? = nil
  var body: some View {
    ZStack {
      if let player {
        VideoPlayer(player: player)
      } else {
        MediaImage(ref: .file(url))
          .contentShape(Rectangle())
          .onTapGesture {
            let p = AVPlayer(url: url)
            player = p
            p.play()
          }
      }
    }
    .frame(height: 180)
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .onDisappear { player?.pause() }
  }
}

final class AudioModel: ObservableObject {
  @Published var playing = false
  @Published var progress: Double = 0
  @Published var timeLabel = "0:00"
  private var player: AVPlayer?
  private var obs: Any?
  private var endObs: NSObjectProtocol?

  func toggle(_ url: URL) {
    if player == nil {
      let p = AVPlayer(url: url)
      player = p
      obs = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] t in self?.update(t) }
      endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak self] _ in
        self?.playing = false
        self?.player?.seek(to: .zero)
      }
    }
    if playing { player?.pause() } else { player?.play() }
    playing.toggle()
  }
  private func update(_ t: CMTime) {
    guard let d = player?.currentItem?.duration.seconds, d.isFinite, d > 0 else { return }
    progress = t.seconds / d
    timeLabel = fmt(t.seconds) + " / " + fmt(d)
  }
  private func fmt(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
  deinit {
    if let obs { player?.removeTimeObserver(obs) }
    if let endObs { NotificationCenter.default.removeObserver(endObs) }
  }
}

struct AudioPlayerView: View {
  let url: URL
  @StateObject private var m = AudioModel()
  private let bars: [CGFloat] = [6, 12, 18, 10, 22, 16, 8, 20, 14, 24, 12, 18, 9, 15, 21, 11, 7, 17, 13, 19, 8, 14, 10, 6, 12, 9, 16, 11]
  var body: some View {
    HStack(spacing: 10) {
      Button { m.toggle(url) } label: {
        Image(systemName: m.playing ? "pause.fill" : "play.fill").font(.system(size: 11)).foregroundStyle(P.text)
          .frame(width: 30, height: 30).background(Circle().fill(P.surface2))
      }.buttonStyle(.plain)
      HStack(alignment: .center, spacing: 2) {
        ForEach(bars.indices, id: \.self) { i in
          Capsule().fill(Double(i) / Double(bars.count) < m.progress ? P.accent : P.muted).frame(width: 3, height: bars[i])
        }
      }.frame(height: 26)
      Spacer(minLength: 4)
      Text(m.timeLabel).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(P.sub)
    }
  }
}

// MARK: date
struct DateWidget: View {
  let c: WidgetContext
  @State private var date = Date()
  @State private var slot: String? = nil
  var mode: String { c.str("mode") ?? "datetime" }
  var slots: [String] { (c.payload["slots"]?.array ?? []).compactMap { $0.string } }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      if c.done {
        Chip(text: c.value?["label"]?.string ?? "", selected: true)
        DoneFooter(c: c)
      } else {
        if mode != "time" {
          DatePicker("", selection: $date, displayedComponents: .date)
            .datePickerStyle(.graphical).labelsHidden()
            .environment(\.locale, Locale(identifier: "he_IL"))
            .tint(P.accent)
            .frame(maxWidth: .infinity)
        }
        if !slots.isEmpty {
          Flow {
            ForEach(slots, id: \.self) { s in
              Button { slot = s } label: { Chip(text: s, selected: slot == s) }.buttonStyle(.plain)
            }
          }
        } else if mode != "date" {
          DatePicker("שעה", selection: $date, displayedComponents: .hourAndMinute)
            .datePickerStyle(.stepperField).tint(P.accent)
        }
        HStack {
          MetaText(text: label)
          Spacer()
          PrimaryButton(title: "קבע", disabled: !slots.isEmpty && mode != "date" && slot == nil) { submit() }
        }
      }
    }
  }
  var finalDate: Date {
    guard let slot, mode != "date" else { return date }
    let parts = slot.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2 else { return date }
    return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: date) ?? date
  }
  var label: String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "he_IL")
    f.dateFormat = mode == "date" ? "EEEE, d בMMMM" : (mode == "time" ? "HH:mm" : "EEEE, d בMMMM · HH:mm")
    return f.string(from: finalDate)
  }
  func submit() {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = mode == "date" ? "yyyy-MM-dd" : (mode == "time" ? "HH:mm" : "yyyy-MM-dd'T'HH:mm")
    c.submit(.object(["value": .string(f.string(from: finalDate)), "label": .string(label)]))
  }
}

// MARK: slider
struct SliderWidget: View {
  let c: WidgetContext
  @State private var v: Double = 0
  @State private var ready = false
  var lo: Double { c.payload["min"]?.double ?? 0 }
  var hi: Double { max(c.payload["max"]?.double ?? 10, lo + 0.0001) }
  var step: Double { c.payload["step"]?.double ?? 0 }
  var unit: String { c.str("unit") ?? "" }
  var shown: Double { c.done ? (c.value?["value"]?.double ?? v) : v }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      HStack(spacing: 10) {
        MetaText(text: fmt(lo))
        if step > 0 { Slider(value: $v, in: lo...hi, step: step).tint(P.accent).disabled(c.done) }
        else { Slider(value: $v, in: lo...hi).tint(P.accent).disabled(c.done) }
        MetaText(text: fmt(hi))
        Text(fmt(shown) + (unit.isEmpty ? "" : " " + unit)).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(P.text)
          .padding(.horizontal, 8).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 6).fill(P.surface2))
      }
      if c.done { DoneFooter(c: c) } else {
        HStack { Spacer(); PrimaryButton(title: "אישור") { c.submit(.object(["value": .number(v)])) } }
      }
    }
    .onAppear {
      if !ready { v = min(hi, max(lo, c.payload["value"]?.double ?? lo)); ready = true }
    }
  }
  func fmt(_ x: Double) -> String { x == x.rounded() ? String(Int(x)) : String(format: "%.1f", x) }
}

// MARK: form
struct FormWidget: View {
  let c: WidgetContext
  @State private var vals: [String: String] = [:]
  var fields: [JSON] { c.payload["fields"]?.array ?? [] }
  func key(_ i: Int) -> String { fields[i]["key"]?.string ?? "f\(i)" }
  var missing: Bool { fields.indices.contains { fields[$0]["required"]?.bool == true && (vals[key($0)] ?? "").trimmingCharacters(in: .whitespaces).isEmpty } }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let t = c.str("title") { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text) }
      ForEach(fields.indices, id: \.self) { i in field(i) }
      if c.done { DoneFooter(c: c) } else {
        HStack {
          Spacer()
          PrimaryButton(title: "שלח למוח", icon: "arrow.up", disabled: missing) {
            var o: [String: JSON] = [:]
            for i in fields.indices { o[key(i)] = .string(vals[key(i)] ?? "") }
            c.submit(.object(o))
          }
        }
      }
    }
  }
  @ViewBuilder func field(_ i: Int) -> some View {
    let f = fields[i]
    let k = key(i)
    let label = (f["label"]?.string ?? k) + (f["required"]?.bool == true ? " *" : "")
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.system(size: 11.5)).foregroundStyle(P.sub)
      if c.done {
        Text(c.value?[k]?.string ?? "").font(.system(size: 13)).foregroundStyle(P.text)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(minHeight: 30)
          .background(RoundedRectangle(cornerRadius: 7).fill(P.island))
      } else {
        TextField(f["placeholder"]?.string ?? "", text: Binding(get: { vals[k] ?? "" }, set: { vals[k] = $0 }), axis: f["type"]?.string == "long" ? .vertical : .horizontal)
          .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(P.text)
          .lineLimit(f["type"]?.string == "long" ? 2...5 : 1...1)
          .padding(.horizontal, 10).padding(.vertical, 7)
          .background(RoundedRectangle(cornerRadius: 7).fill(P.island))
          .overlay(RoundedRectangle(cornerRadius: 7).stroke(P.border, lineWidth: 1))
      }
    }
  }
}

// MARK: checklist
struct ChecklistWidget: View {
  let c: WidgetContext
  var items: [String] { (c.payload["items"]?.array ?? []).compactMap { $0.string ?? $0["text"]?.string } }
  func isDone(_ i: Int) -> Bool { c.get("ticks")?[String(i)]?.bool ?? (c.payload["items"]?[i]?["done"]?.bool ?? false) }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        if let t = c.str("title") { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text) }
        Spacer()
        Badge(text: "\(items.indices.filter { isDone($0) }.count)/\(items.count)")
      }
      VStack(spacing: 0) {
        ForEach(items.indices, id: \.self) { i in
          Button {
            c.submit(.object(["item": .num(i), "text": .string(items[i]), "done": .bool(!isDone(i))]))
          } label: {
            HStack(spacing: 9) {
              ZStack {
                RoundedRectangle(cornerRadius: 5).stroke(isDone(i) ? P.accent : P.borderStrong, lineWidth: 1.2)
                if isDone(i) {
                  RoundedRectangle(cornerRadius: 5).fill(P.accent)
                  Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                }
              }.frame(width: 17, height: 17)
              Text(items[i]).font(.system(size: 13)).foregroundStyle(isDone(i) ? P.sub : P.text).strikethrough(isDone(i), color: P.muted)
              Spacer()
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          if i < items.count - 1 { Divider().overlay(P.border) }
        }
      }
      MetaText(text: c.msg.demo ? "דמו · הסימונים לא נשלחים" : "כל סימון נשלח למוח מיד")
    }
  }
}

// MARK: link
struct LinkWidget: View {
  let c: WidgetContext
  @State private var metaTitle: String? = nil
  @State private var metaImage: NSImage? = nil
  @State private var metaIcon: NSImage? = nil
  @State private var copied = false
  var url: URL? { c.str("url").flatMap { URL(string: $0) } }
  var host: String { url?.host?.replacingOccurrences(of: "www.", with: "") ?? "" }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          Text(c.str("title") ?? metaTitle ?? host).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text).lineLimit(2)
          if let d = c.str("desc") { Text(d).font(.system(size: 11.5)).foregroundStyle(P.sub).lineLimit(2) }
          HStack(spacing: 5) {
            if let metaIcon {
              Image(nsImage: metaIcon).resizable().frame(width: 14, height: 14).clipShape(RoundedRectangle(cornerRadius: 3))
            } else {
              RoundedRectangle(cornerRadius: 3).fill(P.surface2).frame(width: 14, height: 14)
                .overlay(Text(String(host.prefix(1)).uppercased()).font(.system(size: 8, weight: .bold)).foregroundStyle(P.sub))
            }
            Text(host).font(.system(size: 11)).foregroundStyle(P.sub)
          }.environment(\.layoutDirection, .leftToRight)
        }
        Spacer(minLength: 4)
        if c.payload["image"] != nil {
          MediaImage(ref: c.media(c.payload["image"])).frame(width: 72, height: 64).clipShape(RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
            .onTapGesture { if let r = c.media(c.payload["image"]) { MediaLightbox.shared.open([r]) } }
        } else if let metaImage {
          Image(nsImage: metaImage).resizable().scaledToFill().frame(width: 72, height: 64).clipShape(RoundedRectangle(cornerRadius: 7))
        }
      }
      HStack(spacing: 2) {
        TextButton(title: "פתח בדפדפן", icon: "safari") { if let url { NSWorkspace.shared.open(url) } }
        TextButton(title: copied ? "הועתק ✓" : "העתק קישור", icon: "doc.on.doc") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(c.str("url") ?? "", forType: .string)
          copied = true
        }
        Spacer()
      }
    }
    .task(id: c.str("url")) { await fetchMeta() }
  }
  func fetchMeta() async {
    guard let url, url.scheme?.hasPrefix("http") == true else { return }
    guard let md = try? await LPMetadataProvider().startFetchingMetadata(for: url) else { return }
    metaTitle = md.title
    metaIcon = await loadImage(md.iconProvider)
    if c.payload["image"] == nil { metaImage = await loadImage(md.imageProvider) }
  }
  func loadImage(_ p: NSItemProvider?) async -> NSImage? {
    guard let p, p.canLoadObject(ofClass: NSImage.self) else { return nil }
    return await withCheckedContinuation { cont in
      _ = p.loadObject(ofClass: NSImage.self) { obj, _ in cont.resume(returning: obj as? NSImage) }
    }
  }
}

// MARK: copy
struct CopyWidget: View {
  let c: WidgetContext
  @State private var copied = false
  var text: String { c.str("text") ?? "" }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let t = c.str("title") { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text) }
      Text(text).font(.system(size: 12.5, design: c.str("mono") == "true" ? .monospaced : .default)).foregroundStyle(P.text)
        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(P.island))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border, lineWidth: 1))
      HStack {
        MetaText(text: "\(text.components(separatedBy: "\n").count) שורות · \(text.count) תווים")
        Spacer()
        OutlineButton(title: copied ? "הועתק ✓" : "העתק", icon: "doc.on.doc") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(text, forType: .string)
          copied = true
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
        }
      }
    }
  }
}

// MARK: rating
struct RatingWidget: View {
  let c: WidgetContext
  @State private var sel = 0
  var maxV: Int { min(10, max(2, c.payload["max"]?.int ?? 5)) }
  var emoji: Bool { c.str("style") == "emoji" }
  var current: Int { c.done ? (c.value?["value"]?.int ?? sel) : sel }
  let faces = ["🙁", "😐", "🙂", "😀", "🤩"]
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      if emoji {
        HStack(spacing: 8) {
          ForEach(1...5, id: \.self) { i in
            Button { if !c.done { sel = i } } label: {
              Text(faces[i - 1]).font(.system(size: 20)).frame(width: 38, height: 38)
                .background(Circle().fill(current == i ? P.accentSoft : P.surface2))
                .overlay(Circle().stroke(current == i ? P.accent : P.border, lineWidth: 1))
            }.buttonStyle(.plain)
          }
        }
      } else {
        HStack(spacing: 6) {
          ForEach(1...maxV, id: \.self) { i in
            Button { if !c.done { sel = i } } label: {
              Image(systemName: i <= current ? "star.fill" : "star").font(.system(size: 20)).foregroundStyle(i <= current ? St.star : P.muted)
            }.buttonStyle(.plain)
          }
          if current > 0 { MetaText(text: "\(current) מתוך \(maxV)").padding(.leading, 6) }
        }
      }
      if c.done { DoneFooter(c: c) } else {
        HStack { Spacer(); PrimaryButton(title: "שלח דירוג", disabled: sel == 0) { c.submit(.object(["value": .num(sel), "max": .num(emoji ? 5 : maxV)])) } }
      }
    }
  }
}

// MARK: stat
struct StatWidget: View {
  let c: WidgetContext
  var items: [JSON] { c.payload["items"]?.array ?? [] }
  var series: [Double] { (c.payload["series"]?.array ?? []).compactMap { $0.double } }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let t = c.str("title") { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text) }
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(3, max(1, items.count))), spacing: 8) {
        ForEach(items.indices, id: \.self) { i in tile(items[i]) }
      }
      if !series.isEmpty {
        let mx = max(series.max() ?? 1, 0.0001)
        HStack(alignment: .bottom, spacing: 5) {
          ForEach(series.indices, id: \.self) { i in
            RoundedRectangle(cornerRadius: 3).fill(i == series.count - 1 ? P.accent : P.muted.opacity(0.55))
              .frame(height: max(3, 44 * series[i] / mx)).frame(maxWidth: .infinity)
          }
        }.frame(height: 44)
      }
    }
  }
  func tile(_ o: JSON) -> some View {
    let trend = o["trend"]?.string ?? ""
    let down = trend.hasPrefix("-") || trend.hasPrefix("−")
    return VStack(alignment: .leading, spacing: 3) {
      Text(o["label"]?.string ?? "").font(.system(size: 11)).foregroundStyle(P.sub)
      Text(o["value"]?.string ?? "").font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(P.text)
        .environment(\.layoutDirection, .leftToRight)
      if !trend.isEmpty {
        Text(trend).font(.system(size: 11, weight: .medium)).foregroundStyle(down ? St.failed : St.delivered).environment(\.layoutDirection, .leftToRight)
      }
    }
    .padding(9).frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 8).fill(P.island.opacity(0.6)))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border, lineWidth: 1))
  }
}

// MARK: map
struct MapWidget: View {
  let c: WidgetContext
  @State private var coord: CLLocationCoordinate2D? = nil
  @State private var failed = false
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ZStack {
        RoundedRectangle(cornerRadius: 8).fill(P.surface2)
        if let coord {
          Map(initialPosition: .region(MKCoordinateRegion(center: coord, latitudinalMeters: 1500, longitudinalMeters: 1500))) {
            Marker(c.str("title") ?? "", coordinate: coord).tint(St.failed)
          }
          .mapStyle(.standard(elevation: .flat))
          .environment(\.layoutDirection, .leftToRight)
        } else {
          MetaText(text: failed ? "לא נמצא מיקום" : "טוען מפה…")
        }
      }
      .frame(height: 140)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
      HStack {
        VStack(alignment: .leading, spacing: 1) {
          Text(c.str("title") ?? "מיקום").font(.system(size: 13, weight: .semibold)).foregroundStyle(P.text)
          if let s = c.str("subtitle") ?? c.str("address") { Text(s).font(.system(size: 11.5)).foregroundStyle(P.sub) }
        }
        Spacer()
        OutlineButton(title: "פתח במפות", icon: "arrow.up.forward.app") { openMaps() }
      }
    }
    .task { await resolve() }
  }
  func resolve() async {
    if let la = c.payload["lat"]?.double, let lo = c.payload["lon"]?.double {
      coord = CLLocationCoordinate2D(latitude: la, longitude: lo)
    } else if let a = c.str("address") {
      if let p = try? await CLGeocoder().geocodeAddressString(a).first, let l = p.location { coord = l.coordinate } else { failed = true }
    }
  }
  func openMaps() {
    var comps = URLComponents(string: "maps://")!
    var q: [URLQueryItem] = []
    if let coord { q.append(URLQueryItem(name: "ll", value: "\(coord.latitude),\(coord.longitude)")) }
    q.append(URLQueryItem(name: "q", value: c.str("title") ?? c.str("address") ?? "מיקום"))
    comps.queryItems = q
    if let u = comps.url { NSWorkspace.shared.open(u) }
  }
}

// MARK: file request
struct FilePickWidget: View {
  let c: WidgetContext
  var picked: [String] { (c.get("picked")?.array ?? []).compactMap { $0.string } }
  var types: [String] { (c.payload["types"]?.array ?? []).compactMap { $0.string } }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      QText(text: c.str("q"))
      if !picked.isEmpty || c.done {
        VStack(spacing: 0) {
          ForEach(shownNames.indices, id: \.self) { i in
            HStack(spacing: 9) {
              Image(systemName: "doc").font(.system(size: 13)).foregroundStyle(P.sub).frame(width: 18)
              Text(shownNames[i]).font(.system(size: 12.5)).foregroundStyle(P.text).lineLimit(1)
              Spacer()
              Image(systemName: "checkmark.circle.fill").foregroundStyle(P.accent)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
          }
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(P.island.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border, lineWidth: 1))
      }
      if c.done { DoneFooter(c: c) } else {
        HStack {
          if !types.isEmpty { MetaText(text: "סוג: " + types.joined(separator: ", ").uppercased()) }
          Spacer()
          OutlineButton(title: "בחר מהמק…", icon: "folder") {
            c.model.openFilePanel(types: types, multiple: c.payload["multiple"]?.bool ?? false) { urls in
              if !urls.isEmpty { c.set("picked", .array(urls.map { .string($0.path) })) }
            }
          }
          PrimaryButton(title: "שלח", disabled: picked.isEmpty) {
            let urls = picked.map { URL(fileURLWithPath: $0) }
            c.submit(.object(["files": .array(urls.map { .string($0.lastPathComponent) })]), files: urls)
          }
        }
      }
    }
  }
  var shownNames: [String] {
    if c.done { return (c.value?["files"]?.array ?? []).compactMap { $0.string } }
    return picked.map { ($0 as NSString).lastPathComponent }
  }
}

// MARK: confirm (rare)
struct ConfirmWidget: View {
  let c: WidgetContext
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      QText(text: c.str("q"))
      if let d = c.str("detail") { Text(d).font(.system(size: 11.5)).foregroundStyle(P.sub) }
      if c.done {
        DoneFooter(c: c, text: (c.value?["confirm"]?.bool == true ? "אישרת" : "ביטלת") + (c.msg.demo ? " · דמו" : ""))
      } else {
        HStack {
          Spacer()
          TextButton(title: c.str("cancel") ?? "בטל") { c.submit(.object(["confirm": .bool(false)])) }
          PrimaryButton(title: c.str("confirm") ?? "אשר", destructive: c.payload["destructive"]?.bool ?? false) { c.submit(.object(["confirm": .bool(true)])) }
        }
      }
    }
  }
}
