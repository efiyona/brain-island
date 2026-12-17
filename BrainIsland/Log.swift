import Foundation
import Combine

struct LogLine: Identifiable {
  let id = UUID()
  let date: Date
  let level: String
  let text: String
}

/// Internal debug log. Never logs message contents – only ids, types, lengths, codes.
final class Log: ObservableObject {
  static let shared = Log()
  static var verbose = true
  @Published private(set) var lines: [LogLine] = []
  let fileURL: URL
  private let q = DispatchQueue(label: "brainisland.log")
  private var handle: FileHandle?
  private let fmt: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; f.locale = Locale(identifier: "en_US_POSIX"); return f
  }()

  init() {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/BrainIsland")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    fileURL = dir.appendingPathComponent("debug.log")
    if let a = try? FileManager.default.attributesOfItem(atPath: fileURL.path), let s = a[.size] as? Int, s > 2_000_000 {
      let old = dir.appendingPathComponent("debug.old.log")
      try? FileManager.default.removeItem(at: old)
      try? FileManager.default.moveItem(at: fileURL, to: old)
    }
    if !FileManager.default.fileExists(atPath: fileURL.path) { FileManager.default.createFile(atPath: fileURL.path, contents: nil) }
    handle = try? FileHandle(forWritingTo: fileURL)
    handle?.seekToEndOfFile()
  }

  static func d(_ s: String) { if verbose { shared.add("DBG", s) } }
  static func info(_ s: String) { shared.add("INF", s) }
  static func warn(_ s: String) { shared.add("WRN", s) }
  static func error(_ s: String) { shared.add("ERR", s) }

  func add(_ level: String, _ text: String) {
    let line = LogLine(date: Date(), level: level, text: text)
    let stamp = fmt.string(from: line.date)
    q.async { [weak self] in
      if let d = "\(stamp) [\(level)] \(text)\n".data(using: .utf8) { self?.handle?.write(d) }
    }
    if Thread.isMainThread { append(line) } else { DispatchQueue.main.async { self.append(line) } }
  }
  private func append(_ l: LogLine) {
    lines.append(l)
    if lines.count > 1500 { lines.removeFirst(lines.count - 1500) }
  }
  func clear() {
    lines.removeAll()
    q.async { [weak self] in try? self?.handle?.truncate(atOffset: 0) }
  }
  var allText: String {
    lines.map { "\(fmt.string(from: $0.date)) [\($0.level)] \($0.text)" }.joined(separator: "\n")
  }
  func stamp(_ d: Date) -> String { fmt.string(from: d) }
}
