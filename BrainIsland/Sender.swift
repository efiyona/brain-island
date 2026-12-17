import Foundation

enum SendTarget: Equatable {
  case chat(guid: String)
  case handle(String)
}

struct SendError: Error {
  var code: Int
  var message: String
  var isPermission: Bool { code == -1743 }
}

protocol MessageSending {
  func send(text: String?, files: [URL], target: SendTarget, completion: @escaping (Result<Void, SendError>) -> Void)
}

/// Sends through Messages.app with AppleScript (osascript child process, off the main thread).
final class MessagesSender: MessageSending {
  private let q = DispatchQueue(label: "brainisland.sender")

  static let script = """
  on run argv
    set tMode to item 1 of argv
    set tTarget to item 2 of argv
    set tKind to item 3 of argv
    set tPayload to item 4 of argv
    set theFile to missing value
    if tKind is "file" then set theFile to (POSIX file tPayload) as alias
    tell application "Messages"
      if tMode is "chat" then
        set theTarget to chat id tTarget
      else
        set svc to 1st account whose service type = iMessage
        try
          set theTarget to participant tTarget of svc
        on error
          set theTarget to buddy tTarget of svc
        end try
      end if
      if tKind is "text" then
        send tPayload to theTarget
      else
        send theFile to theTarget
      end if
    end tell
    return "ok"
  end run
  """

  func send(text: String?, files: [URL], target: SendTarget, completion: @escaping (Result<Void, SendError>) -> Void) {
    q.async {
      do {
        if let t = text, !t.isEmpty { try self.run(kind: "text", payload: t, target: target) }
        for f in files {
          let staged = try self.stage(f)
          try self.run(kind: "file", payload: staged.path, target: target)
        }
        DispatchQueue.main.async { completion(.success(())) }
      } catch let e as SendError {
        DispatchQueue.main.async { completion(.failure(e)) }
      } catch {
        DispatchQueue.main.async { completion(.failure(SendError(code: -1, message: error.localizedDescription))) }
      }
    }
  }

  private func run(kind: String, payload: String, target: SendTarget) throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    let mode: String, tgt: String
    switch target {
    case .chat(let g): mode = "chat"; tgt = g
    case .handle(let h): mode = "handle"; tgt = h
    }
    p.arguments = ["-e", Self.script, mode, tgt, kind, payload]
    let err = Pipe()
    p.standardError = err
    p.standardOutput = Pipe()
    let g = DispatchGroup()
    g.enter()
    p.terminationHandler = { _ in g.leave() }
    try p.run()
    if g.wait(timeout: .now() + 40) == .timedOut {
      p.terminate()
      throw SendError(code: -1712, message: "osascript timeout")
    }
    if p.terminationStatus != 0 {
      let s = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
      var code = Int(p.terminationStatus)
      if let r = s.range(of: #"\((-?\d+)\)"#, options: .regularExpression) {
        code = Int(s[r].dropFirst().dropLast()) ?? code
      }
      throw SendError(code: code, message: s.trimmingCharacters(in: .whitespacesAndNewlines))
    }
  }

  /// Messages can only send files from locations it can read; stage them under ~/Pictures.
  private func stage(_ url: URL) throws -> URL {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/BrainIsland Outbox")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) {
      for i in items {
        if let d = try? i.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d < Date().addingTimeInterval(-7 * 86400) {
          try? FileManager.default.removeItem(at: i)
        }
      }
    }
    let dest = dir.appendingPathComponent(String(UUID().uuidString.prefix(6)) + "-" + url.lastPathComponent)
    try FileManager.default.copyItem(at: url, to: dest)
    return dest
  }
}
