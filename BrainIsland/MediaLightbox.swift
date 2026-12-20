import SwiftUI
import AppKit
import AVKit

// MARK: Build 15 – Quick Preview Lightbox (images / videos / galleries, full quality, centered)

struct LightboxItem: Identifiable, Equatable {
  let ref: MediaRef
  var caption: String? = nil
  var id: String { ref.url.absoluteString }
  var isVideo: Bool { ref.isVideo }
  var name: String { caption ?? ref.url.lastPathComponent.removingPercentEncoding ?? ref.url.lastPathComponent }
}

extension MediaRef {
  var isImage: Bool { ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp"].contains(ext) || (!isVideo && !isAudio && isRemoteURL) }
  var isRemoteURL: Bool { if case .remote = self { return true }; return false }
  var isMedia: Bool { isVideo || isImage }
}

final class LightboxPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func cancelOperation(_ sender: Any?) { MediaLightbox.shared.close() }
}

final class LightboxModel: ObservableObject {
  @Published var items: [LightboxItem] = []
  @Published var index = 0
  @Published var zoomed = false
  var current: LightboxItem? { items.indices.contains(index) ? items[index] : nil }
  func go(_ d: Int) {
    guard items.count > 1 else { return }
    zoomed = false
    index = (index + d + items.count) % items.count
  }
}

@MainActor
final class MediaLightbox {
  static let shared = MediaLightbox()
  private var panel: LightboxPanel?
  private let model = LightboxModel()
  private var keyMonitor: Any?
  private var player: AVPlayer?
  weak var model_app: AppModel?
  var isOpen: Bool { panel != nil }

  /// Opens the lightbox with the given media items (non-media items are dropped).
  func open(_ refs: [MediaRef], at: Int = 0, captions: [String?]? = nil, app: AppModel? = nil) {
    let all = refs.enumerated().compactMap { i, r -> LightboxItem? in
      r.isMedia ? LightboxItem(ref: r, caption: captions?[safe: i] ?? nil) : nil
    }
    guard !all.isEmpty else { if let r = refs[safe: at] { NSWorkspace.shared.open(r.url) }; return }
    let target = refs[safe: at]
    let start = all.firstIndex(where: { $0.ref == target }) ?? 0
    if let app { model_app = app }
    close(restore: false)
    model.items = all
    model.index = start
    model.zoomed = false
    model_app?.modalOpen = true

    let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main ?? NSScreen.screens[0]
    let vf = screen.visibleFrame
    let size = NSSize(width: (vf.width * 0.82).rounded(), height: (vf.height * 0.82).rounded())
    let rect = NSRect(x: (vf.midX - size.width / 2).rounded(), y: (vf.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    let p = LightboxPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    p.level = .floating + 2
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    p.isReleasedWhenClosed = false
    p.hidesOnDeactivate = false
    let host = NSHostingView(rootView: LightboxView(model: model, controller: self))
    host.frame = NSRect(origin: .zero, size: size)
    p.contentView = host
    panel = p

    p.alphaValue = 0
    let small = rect.insetBy(dx: rect.width * 0.03, dy: rect.height * 0.03)
    p.setFrame(small, display: false)
    p.makeKeyAndOrderFront(nil)
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.2
      ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
      p.animator().alphaValue = 1
      p.animator().setFrame(rect, display: true)
    }
    installKeys()
    Log.info("lightbox open items=\(all.count) start=\(start)")
  }

  func registerPlayer(_ p: AVPlayer?) { player = p }

  func close(restore: Bool = true) {
    guard let p = panel else { return }
    panel = nil
    // release video fully: stop decoding + drop the item
    player?.pause()
    player?.replaceCurrentItem(with: nil)
    player = nil
    if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
    p.orderOut(nil)
    p.contentView = nil
    model.items = []
    model_app?.modalOpen = false
    if restore {
      if let m = model_app, m.mode == .hover, !m.fullWindowOpen { IslandController.current.map { _ in m.focusTick += 1 } }
    }
    Log.info("lightbox closed")
  }

  private func installKeys() {
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, let p = self.panel, e.window === p else { return e }
      switch e.keyCode {
      case 53: self.close(); return nil                       // Esc
      case 123: self.model.go(-1); return nil                 // ← (previous)
      case 124: self.model.go(1); return nil                  // → (next)
      case 49 where !(self.model.current?.isVideo ?? false): self.close(); return nil   // Space closes images
      case 24, 69: self.model.zoomed = true; return nil       // +
      case 27, 78: self.model.zoomed = false; return nil      // -
      default: return e
      }
    }
  }
}

extension Array {
  subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: views

struct LightboxView: View {
  @ObservedObject var model: LightboxModel
  let controller: MediaLightbox

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
    VStack(spacing: 0) {
      topBar
      ZStack {
        media
        if model.items.count > 1 {
          HStack {
            navButton("chevron.right") { model.go(-1) }   // RTL: right side = previous
            Spacer()
            navButton("chevron.left") { model.go(1) }
          }
          .padding(.horizontal, 14)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
      if model.items.count > 1 { thumbStrip }
    }
    .background(GlassBackground(radius: 18).clipShape(shape))
    .background(shape.fill(Color.black.opacity(0.72)))
    .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 1))
    .clipShape(shape)
    .environment(\.layoutDirection, .rightToLeft)
    .environment(\.colorScheme, .dark)
  }

  var topBar: some View {
    HStack(spacing: 10) {
      Text(model.current?.name ?? "").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
      if model.items.count > 1 {
        Text("\(model.index + 1) / \(model.items.count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
          .foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 7).padding(.vertical, 2)
          .background(Capsule().fill(Color.white.opacity(0.12)))
      }
      Spacer()
      if !(model.current?.isVideo ?? true) {
        barButton(model.zoomed ? "arrow.down.right.and.arrow.up.left" : "plus.magnifyingglass", help: model.zoomed ? "התאם למסך" : "גודל 100%") { model.zoomed.toggle() }
      }
      if let u = model.current?.ref.url, u.isFileURL {
        barButton("folder", help: "הצג ב-Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
      }
      barButton("arrow.up.forward.app", help: "פתח באפליקציה") { if let u = model.current?.ref.url { NSWorkspace.shared.open(u) } }
      barButton("xmark", help: "סגור (Esc)") { controller.close() }
    }
    .padding(.horizontal, 12).frame(height: 42)
  }

  @ViewBuilder var media: some View {
    if let item = model.current {
      if item.isVideo {
        LightboxVideo(url: item.ref.url, controller: controller).id(item.id)
          .padding(8)
      } else {
        LightboxImage(ref: item.ref, zoomed: $model.zoomed).id(item.id)
          .padding(8)
      }
    } else {
      Color.clear
    }
  }

  var thumbStrip: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          ForEach(Array(model.items.enumerated()), id: \.offset) { i, it in
            MediaImage(ref: it.ref).frame(width: 52, height: 52)
              .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
              .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(i == model.index ? Color.white : Color.clear, lineWidth: 2))
              .opacity(i == model.index ? 1 : 0.6)
              .contentShape(Rectangle())
              .onTapGesture { model.zoomed = false; model.index = i }
              .id(i)
          }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
      }
      .onChange(of: model.index) { _, i in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(i, anchor: .center) } }
    }
    .frame(height: 68)
  }

  func navButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
        .frame(width: 38, height: 38).background(Circle().fill(Color.black.opacity(0.45)))
    }.buttonStyle(.plain)
  }

  func barButton(_ icon: String, help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
        .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.12)))
    }.buttonStyle(.plain).help(help)
  }
}

struct LightboxImage: View {
  let ref: MediaRef
  @Binding var zoomed: Bool
  @State private var img: NSImage? = nil
  @State private var failed = false

  var body: some View {
    GeometryReader { g in
      ZStack {
        if let img {
          if zoomed {
            ScrollView([.horizontal, .vertical]) {
              Image(nsImage: img).interpolation(.high).resizable()
                .frame(width: img.size.width, height: img.size.height)
                .frame(minWidth: g.size.width, minHeight: g.size.height)
            }
          } else {
            Image(nsImage: img).interpolation(.high).resizable().scaledToFit()
              .frame(width: g.size.width, height: g.size.height)
              .contentShape(Rectangle())
              .onTapGesture(count: 2) { zoomed = true }
          }
        } else if failed {
          VStack(spacing: 8) {
            Image(systemName: "photo").font(.system(size: 28)).foregroundStyle(.white.opacity(0.6))
            Text("לא ניתן לטעון את התמונה").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
          }
        } else {
          ProgressView().controlSize(.small)
        }
      }
      .frame(width: g.size.width, height: g.size.height)
      .contentShape(Rectangle())
      .onTapGesture { if !zoomed { /* click on image: keep open */ } }
    }
    .task(id: ref.url) { await load() }
  }

  private func load() async {
    switch ref {
    case .file(let u):
      let i = await Task.detached(priority: .userInitiated) { NSImage(contentsOf: u) }.value
      img = i; failed = i == nil
    case .remote(let u):
      if let (d, _) = try? await URLSession.shared.data(from: u), let i = NSImage(data: d) { img = i } else { failed = true }
    }
  }
}

struct LightboxVideo: NSViewRepresentable {
  let url: URL
  let controller: MediaLightbox
  func makeNSView(context: Context) -> AVPlayerView {
    let v = AVPlayerView()
    v.controlsStyle = .floating
    v.videoGravity = .resizeAspect
    let p = AVPlayer(url: url)
    v.player = p
    controller.registerPlayer(p)
    p.play()
    return v
  }
  func updateNSView(_ v: AVPlayerView, context: Context) {}
  static func dismantleNSView(_ v: AVPlayerView, coordinator: ()) {
    v.player?.pause()
    v.player?.replaceCurrentItem(with: nil)
    v.player = nil
  }
}
