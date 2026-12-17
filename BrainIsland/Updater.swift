import SwiftUI
import AppKit

/// In-app updater: future builds are staged (signed .app + version.json) in ~/Library/Application Support/BrainIsland/Updates/.
struct StagedUpdate: Equatable {
  var version: String
  var build: String
  var changelog: String
  var appURL: URL
}

@MainActor
final class UpdateChecker: ObservableObject {
  static let shared = UpdateChecker()
  @Published var available: StagedUpdate? = nil
  let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/BrainIsland/Updates", isDirectory: true)
  private var source: DispatchSourceFileSystemObject?
  private var debounce: DispatchWorkItem?

  static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
  static var currentBuild: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?" }

  func start() {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let fd = open(dir.path, O_EVTONLY)
    guard fd >= 0 else { Log.warn("updates folder not watchable"); return }
    let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend], queue: .main)
    s.setEventHandler { [weak self] in
      guard let self else { return }
      self.debounce?.cancel()
      let w = DispatchWorkItem { [weak self] in self?.scan() }
      self.debounce = w
      DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }
    s.setCancelHandler { close(fd) }
    s.resume()
    source = s
    scan()
  }

  func scan() {
    guard let data = try? Data(contentsOf: dir.appendingPathComponent("version.json")),
          let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { available = nil; return }
    let v = (j["version"] as? String) ?? String(describing: j["version"] ?? "")
    let b = (j["build"] as? String) ?? String(describing: j["build"] ?? "")
    let log = (j["changelog"] as? String) ?? ""
    let apps = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "app" }
    guard let app = apps.first else { available = nil; return }
    let newer = ProtoInfo.newer(v, than: Self.currentVersion) || (v == Self.currentVersion && (Int(b) ?? 0) > (Int(Self.currentBuild) ?? 0))
    available = newer ? StagedUpdate(version: v, build: b, changelog: log, appURL: app) : nil
    Log.info("updates scan: staged v\(v) (\(b)) newer=\(newer)")
  }

  /// Swap via helper script: wait for quit, replace with ditto, relaunch. Same signing → permissions persist.
  func installNow() {
    guard let u = available else { return }
    let dest = Bundle.main.bundlePath
    let pid = ProcessInfo.processInfo.processIdentifier
    let script = """
    #!/bin/bash
    while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done
    rm -rf "\(dest).old"
    mv "\(dest)" "\(dest).old" && ditto "\(u.appURL.path)" "\(dest)" && rm -rf "\(dest).old" || mv "\(dest).old" "\(dest)"
    open "\(dest)"
    """
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("brainisland-update.sh")
    do {
      try script.write(to: url, atomically: true, encoding: .utf8)
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/bin/bash")
      p.arguments = [url.path]
      try p.run()
      Log.info("update helper started → v\(u.version)")
      NSApp.terminate(nil)
    } catch { Log.error("update helper failed: \(error.localizedDescription)") }
  }
}

struct UpdateSection: View {
  @ObservedObject var checker = UpdateChecker.shared
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("גרסת האפליקציה: \(UpdateChecker.currentVersion) (\(UpdateChecker.currentBuild))").font(.system(size: 12.5))
      if let u = checker.available {
        HStack(spacing: 8) {
          Circle().fill(Color.orange).frame(width: 8, height: 8)
          Text("עדכון חדש זמין – \(u.version) (\(u.build))").font(.system(size: 13, weight: .medium))
          Spacer()
          Button("עדכן עכשיו") { checker.installNow() }
        }
        if !u.changelog.isEmpty { Text(u.changelog).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
      }
    }
  }
}
