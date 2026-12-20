import SwiftUI
import AppKit
import AVFoundation

/// Build 15 – inline voice message player for audio attachments.
/// One shared AVAudioPlayer; the progress timer exists ONLY while playing (stopped on pause/finish → 0% idle CPU).
@MainActor
final class VoicePlayback: NSObject, ObservableObject, AVAudioPlayerDelegate {
  static let shared = VoicePlayback()
  @Published var currentPath: String? = nil
  @Published var playing = false
  @Published var time: TimeInterval = 0
  @Published var duration: TimeInterval = 0
  /// True while a track is loaded and not finished (playing or paused) → small pill shows controls.
  @Published var active = false
  private var player: AVAudioPlayer?
  private var timer: Timer?
  private var durations: [String: TimeInterval] = [:]

  func duration(of url: URL) -> TimeInterval {
    if let d = durations[url.path] { return d }
    let d = (try? AVAudioPlayer(contentsOf: url))?.duration ?? 0
    durations[url.path] = d
    return d
  }

  func toggle(_ url: URL) {
    if currentPath == url.path, let p = player {
      if p.isPlaying { p.pause(); playing = false; stopTimer() }
      else { if p.currentTime >= p.duration - 0.05 { p.currentTime = 0 }; p.play(); playing = true; active = true; startTimer() }
      return
    }
    stop()
    guard let p = try? AVAudioPlayer(contentsOf: url) else { NSWorkspace.shared.open(url); return }
    p.delegate = self
    player = p
    currentPath = url.path
    duration = p.duration
    durations[url.path] = p.duration
    time = 0
    p.play()
    playing = true
    active = true
    startTimer()
  }

  func seek(_ url: URL, fraction: Double) {
    if currentPath != url.path { toggle(url) }
    guard currentPath == url.path, let p = player else { return }
    p.currentTime = max(0, min(1, fraction)) * p.duration
    time = p.currentTime
  }

  func stop() {
    stopTimer()
    player?.stop()
    player = nil
    playing = false
    active = false
    currentPath = nil
    time = 0
  }

  /// Pill button: pause if playing, resume if paused.
  func toggleCurrent() {
    guard let p = currentPath else { return }
    toggle(URL(fileURLWithPath: p))
  }

  private func startTimer() {
    stopTimer()
    timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self, let p = self.player else { return }
        self.time = p.currentTime
      }
    }
  }

  private func stopTimer() { timer?.invalidate(); timer = nil }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in
      self.stopTimer()
      self.playing = false
      self.active = false
      self.time = 0
      self.player?.currentTime = 0
    }
  }
}

struct VoiceMessagePlayer: View {
  let url: URL
  var outgoing = false
  @ObservedObject private var pb = VoicePlayback.shared
  @State private var total: TimeInterval = 0

  private var isCurrent: Bool { pb.currentPath == url.path }
  private var isPlaying: Bool { isCurrent && pb.playing }
  private var progress: Double {
    guard isCurrent, pb.duration > 0 else { return 0 }
    return min(1, pb.time / pb.duration)
  }
  private var shownTime: TimeInterval { isCurrent && (pb.playing || pb.time > 0) ? pb.time : total }
  private func fmt(_ t: TimeInterval) -> String { let s = Int(t.rounded()); return String(format: "%d:%02d", s / 60, s % 60) }

  private static let bars: [CGFloat] = (0..<28).map { i in
    let x = Double(i)
    return CGFloat(0.3 + 0.7 * abs(sin(x * 1.7) * cos(x * 0.6)))
  }

  var body: some View {
    HStack(spacing: 8) {
      Button { pb.toggle(url) } label: {
        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
          .frame(width: 28, height: 28).background(Circle().fill(P.accent))
      }
      .buttonStyle(.plain)
      .help(isPlaying ? "השהה" : "נגן הודעה קולית")
      GeometryReader { g in
        HStack(alignment: .center, spacing: 0) {
          ForEach(Self.bars.indices, id: \.self) { i in
            Capsule()
              .fill(Double(i) / Double(Self.bars.count) < progress ? P.accent : P.sub.opacity(0.45))
              .frame(width: 2.5, height: max(4, Self.bars[i] * 20))
            if i < Self.bars.count - 1 { Spacer(minLength: 1) }
          }
        }
        .frame(width: g.size.width, height: g.size.height)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { p in
          // RTL: progress runs right → left
          pb.seek(url, fraction: 1 - Double(p.x / max(1, g.size.width)))
        }
      }
      .frame(width: 92, height: 22)
      Text(fmt(shownTime)).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(P.sub)
        .fixedSize()
        .frame(minWidth: 30, alignment: .trailing)
    }
    .padding(.horizontal, 8).padding(.vertical, 5)
    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(outgoing ? P.accentSoft : P.surface))
    .onAppear { total = pb.duration(of: url) }
  }
}

/// Build 17 – voice bubble shown while the audio attachment is still syncing ("טוען הקלטה…").
/// Static (no animation) so it costs nothing while waiting; replaced by VoiceMessagePlayer when the file lands.
struct VoiceLoadingBubble: View {
  private static let bars: [CGFloat] = (0..<28).map { i in
    let x = Double(i)
    return CGFloat(0.3 + 0.7 * abs(sin(x * 1.7) * cos(x * 0.6)))
  }
  var body: some View {
    HStack(spacing: 8) {
      ZStack {
        Circle().fill(P.accent.opacity(0.35))
        Image(systemName: "arrow.down").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.85))
      }
      .frame(width: 28, height: 28)
      HStack(alignment: .center, spacing: 0) {
        ForEach(Self.bars.indices, id: \.self) { i in
          Capsule().fill(P.sub.opacity(0.28)).frame(width: 2.5, height: max(4, Self.bars[i] * 20))
          if i < Self.bars.count - 1 { Spacer(minLength: 1) }
        }
      }
      .frame(width: 92, height: 22)
      .clipped()
      Text("טוען הקלטה…").font(.system(size: 10.5, weight: .medium)).foregroundStyle(P.sub).fixedSize()
    }
    .padding(.horizontal, 8).padding(.vertical, 5)
    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(P.surface))
    .help("ההקלטה עוד מסתנכרנת")
  }
}
