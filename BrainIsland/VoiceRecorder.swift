import AVFoundation
import Foundation

/// Records voice notes as compact .m4a (AAC 44.1kHz mono). Metering timer runs ONLY while recording (0% idle CPU).
@MainActor
final class VoiceRecorder: NSObject, ObservableObject {
  @Published var isRecording = false
  @Published var elapsed: TimeInterval = 0
  @Published var levels: [CGFloat] = Array(repeating: 0.14, count: 24)

  private var recorder: AVAudioRecorder?
  private var meterTimer: Timer?
  private var currentURL: URL?
  private var startedAt: Date?

  func start(onError: @escaping (String) -> Void) {
    guard !isRecording else { return }
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
      beginRecording(onError: onError)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
        Task { @MainActor in
          guard let self else { return }
          if granted { self.beginRecording(onError: onError) }
          else { onError("נדרשת הרשאת מיקרופון להקלטה קולית") }
        }
      }
    default:
      onError("אין הרשאת מיקרופון — אפשר בהגדרות המערכת ← פרטיות ← מיקרופון")
    }
  }

  private func beginRecording(onError: @escaping (String) -> Void) {
    let df = DateFormatter(); df.dateFormat = "yyyyMMdd-HHmmss"
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(df.string(from: Date())).m4a")
    let settings: [String: Any] = [
      AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
      AVSampleRateKey: 44100.0,
      AVNumberOfChannelsKey: 1,
      AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
      AVEncoderBitRateKey: 64000,
    ]
    do {
      let r = try AVAudioRecorder(url: url, settings: settings)
      r.isMeteringEnabled = true
      guard r.record() else {
        onError("לא הצלחתי להתחיל הקלטה מהמיקרופון")
        return
      }
      recorder = r
      currentURL = url
      startedAt = Date()
      elapsed = 0
      levels = Array(repeating: 0.14, count: 24)
      isRecording = true
      meterTimer?.invalidate()
      meterTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
        Task { @MainActor in self?.sampleMeters() }
      }
      Log.info("voice recording started file=\(url.lastPathComponent)")
    } catch {
      onError("שגיאה בהקלטה: \(error.localizedDescription)")
    }
  }

  private func sampleMeters() {
    guard isRecording, let r = recorder else { stopTimer(); return }
    r.updateMeters()
    let db = r.averagePower(forChannel: 0) // typically -60..0
    let norm = max(0.12, min(1.0, CGFloat((db + 52) / 52)))
    var arr = levels
    if arr.count >= 24 { arr.removeFirst() }
    arr.append(norm)
    levels = arr
    if let s = startedAt { elapsed = Date().timeIntervalSince(s) }
  }

  private func stopTimer() {
    meterTimer?.invalidate()
    meterTimer = nil
  }

  func cancel() {
    stopTimer()
    recorder?.stop()
    recorder = nil
    isRecording = false
    elapsed = 0
    if let u = currentURL { try? FileManager.default.removeItem(at: u) }
    currentURL = nil
    startedAt = nil
    Log.info("voice recording cancelled")
  }

  func stopAndFinish() -> URL? {
    stopTimer()
    recorder?.stop()
    recorder = nil
    isRecording = false
    let u = currentURL
    currentURL = nil
    startedAt = nil
    elapsed = 0
    guard let u, let attr = try? FileManager.default.attributesOfItem(atPath: u.path),
          let sz = attr[.size] as? Int, sz > 0 else {
      if let u { try? FileManager.default.removeItem(at: u) }
      return nil
    }
    Log.info("voice recording finished file=\(u.lastPathComponent) bytes=\(sz)")
    return u
  }

  var formattedElapsed: String {
    let s = Int(elapsed)
    return String(format: "%d:%02d", s / 60, s % 60)
  }
}
