import Foundation
import UniformTypeIdentifiers

enum MsgStatus: String, Codable, CaseIterable {
  case queued, sending, sent, delivered, waiting, replied, failed, timeout, cancelled
}

enum MsgKind: Equatable { case user, brain, system, other }

struct Attachment: Hashable, Identifiable {
  var id: String { path }
  var path: String
  var name: String
  var mime: String?
  var bytes: Int64
  var url: URL { URL(fileURLWithPath: path) }
  var ext: String { (name as NSString).pathExtension.lowercased() }
  var isImage: Bool { (mime ?? "").hasPrefix("image/") || ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff"].contains(ext) }
  var isVideo: Bool { (mime ?? "").hasPrefix("video/") || ["mov", "mp4", "m4v"].contains(ext) }
  var isAudio: Bool { (mime ?? "").hasPrefix("audio/") || ["m4a", "mp3", "wav", "caf", "aac", "aiff", "ogg", "opus"].contains(ext) }

  init(path: String, name: String, mime: String?, bytes: Int64) {
    self.path = path; self.name = name; self.mime = mime; self.bytes = bytes
  }
  init(local u: URL) {
    path = u.path
    name = u.lastPathComponent
    mime = UTType(filenameExtension: u.pathExtension)?.preferredMIMEType
    bytes = ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? NSNumber)?.int64Value ?? 0
  }
}

struct IslandMessage: Identifiable, Equatable {
  var id: String
  var protoId: String
  var kind: MsgKind
  var fromMe: Bool
  var type: String
  var text: String
  var payload: JSON? = nil
  var attachments: [Attachment] = []
  var status: MsgStatus = .sent
  var statusNote: String? = nil
  var date: Date = Date()
  var rowid: Int64? = nil
  var demo: Bool = false
  var malformed: Bool = false
  var sentAt: Date? = nil
  var replyTo: String? = nil
  /// Build 21: task context (task orb click) this message was written about.
  var taskContextId: String? = nil
  var taskContextTitle: String? = nil
  /// Build 24: iMessage guid of this message's chat.db row (to match tapbacks).
  var guid: String? = nil
  /// Build 24: tapback emoji MOACH put on this (user) message.
  var reaction: String? = nil
  var category: String? = nil
  var edited: Bool = false
  var service: String = ""
  var urgent: Bool = false
  var closed: Bool = false
}

struct OutItem {
  var key: String
  var msgId: String?
  var fullText: String
  var files: [URL]
  var attempts = 0
  var notBefore: Date
  var label: String
}

struct AppSettings: Codable, Equatable {
  var chatIdentifier: String = ""
  var chatGuid: String = ""
  var chatLabel: String = ""
  var hotkey: String = "opt-space"
  var position: String = "center"
  var showOther: Bool = false
  var sendDelay: Double = 1.5
  var replyTimeoutMin: Double = 8
  var peek: Bool = true
  var verbose: Bool = true
  var connected: Bool = false
  var protoVersion: Int = 0
  var connectedAt: Date? = nil
  var pendingSetupId: String = ""
  var ackCode: String = ""

  static let key = "brainisland.settings.v1"
  static func load(_ d: UserDefaults) -> AppSettings {
    guard let data = d.data(forKey: key), let s = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
    return s
  }
  func save(_ d: UserDefaults) {
    if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
  }
}

struct ChatInfo: Identifiable, Hashable {
  var id: Int64
  var guid: String
  var identifier: String
  var displayName: String
  var service: String
  var lastDate: Date?
  var count: Int
  var participants: Int
  var label: String {
    if !displayName.isEmpty { return displayName }
    if participants > 1 { return "קבוצה · \(participants) משתתפים" }
    return identifier
  }
  var recommended: Bool { identifier.contains("6506654890") }
}

enum ThreadStatus: String, Codable { case open, waiting, done }

/// A task thread. "g" (כללי) and "s" (מערכת) are permanent; others are opened/closed by the brain.
struct BrainThread: Codable, Equatable, Identifiable {
  var id: String
  var name: String
  var status: ThreadStatus = .open
  var archived: Bool = false
  var lastActivity: Date = Date()
  var unread: Int = 0
  var permanent: Bool { id == BIProtocol.generalThread || id == BIProtocol.systemThread }
  static let general = BrainThread(id: BIProtocol.generalThread, name: "כללי")
  static let system = BrainThread(id: BIProtocol.systemThread, name: "מערכת")
}

struct DBMessage {
  var rowid: Int64
  var guid: String
  var text: String
  var rawTextWasNull: Bool
  var fromMe: Bool
  var date: Date
  var delivered: Bool
  var sent: Bool
  var error: Int
  var hasAttachments: Bool
  var assocType: Int
  var itemType: Int
  var service: String = ""
  /// Build 24: tapback target ("p:0/<guid>" or "bp:<guid>") and custom emoji.
  var assocGuid: String = ""
  var assocEmoji: String = ""
}

/// Build 22: task states that mean the task is over and must not show as an active orb.
enum TaskStates {
  static let terminal: Set<String> = ["done", "failed", "canceled", "cancelled", "closed", "cancelled_by_user"]
  static let canceled: Set<String> = ["canceled", "cancelled", "closed", "cancelled_by_user"]
  static func norm(_ s: String?) -> String { (s ?? "active").lowercased().trimmingCharacters(in: .whitespaces) }
  static func isTerminal(_ s: String?) -> Bool { terminal.contains(norm(s)) }
  static func isCanceled(_ s: String?) -> Bool { canceled.contains(norm(s)) }
}
