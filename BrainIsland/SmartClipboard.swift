import AppKit
import Foundation

enum ClipboardSuggestion: Equatable {
  case image(NSImage, label: String)
  case files([URL], label: String)
  case url(String, label: String)

  var label: String {
    switch self {
    case .image(_, let l), .files(_, let l), .url(_, let l): return l
    }
  }
  var icon: String {
    switch self {
    case .image: return "photo"
    case .files: return "doc"
    case .url: return "link"
    }
  }
}

/// On-demand clipboard inspector. Zero background timers or polling — checked only on expand/window activate.
@MainActor
final class SmartClipboard {
  static let shared = SmartClipboard()
  private var consumedChangeCount: Int = -1

  func check() -> ClipboardSuggestion? {
    let pb = NSPasteboard.general
    let cc = pb.changeCount
    guard cc != consumedChangeCount else { return nil }
    if let urls = fileURLs(from: pb), !urls.isEmpty {
      let lbl = urls.count == 1 ? "הדבק קובץ: " + urls[0].lastPathComponent : "הדבק \(urls.count) קבצים"
      return .files(urls, label: lbl)
    }
    if let img = image(from: pb) {
      return .image(img, label: "הדבק צילום מסך")
    }
    if let str = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
       !str.contains("\n"), str.count < 2048,
       let u = URL(string: str), let scheme = u.scheme?.lowercased(),
       (scheme == "http" || scheme == "https"), let host = u.host, !host.isEmpty {
      return .url(str, label: "הדבק קישור: " + host)
    }
    return nil
  }

  func markConsumed() {
    consumedChangeCount = NSPasteboard.general.changeCount
  }

  func fileURLs(from pb: NSPasteboard = .general) -> [URL]? {
    guard let objs = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return nil }
    let existing = objs.filter { FileManager.default.fileExists(atPath: $0.path) }
    return existing.isEmpty ? nil : existing
  }

  func image(from pb: NSPasteboard = .general) -> NSImage? {
    let imgTypes: [NSPasteboard.PasteboardType] = [.png, .tiff]
    guard pb.availableType(from: imgTypes) != nil else { return nil }
    if let d = pb.data(forType: .png), let img = NSImage(data: d) { return img }
    if let d = pb.data(forType: .tiff), let img = NSImage(data: d) { return img }
    return nil
  }

  func saveImageToTempPNG(_ img: NSImage) -> URL? {
    guard let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { return nil }
    let df = DateFormatter(); df.dateFormat = "yyyyMMdd-HHmmss"
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard-\(df.string(from: Date())).png")
    do {
      try png.write(to: url)
      return url
    } catch {
      Log.error("clipboard png save failed: \(error.localizedDescription)")
      return nil
    }
  }
}
