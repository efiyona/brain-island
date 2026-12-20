import AppKit
import Foundation

/// Helpers for explicit ⌘V paste of files/images into the composer.
/// The smart clipboard suggestion chip was removed (build 18): nothing inspects the clipboard automatically.
@MainActor
final class SmartClipboard {
  static let shared = SmartClipboard()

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
