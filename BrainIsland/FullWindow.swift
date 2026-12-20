import AppKit
import SwiftUI

/// Native Liquid Glass (macOS 26+) behind the island content, clipped to the island shape.
struct GlassBackground: NSViewRepresentable {
  var radius: CGFloat
  func makeNSView(context: Context) -> NSView {
    if #available(macOS 26.0, *) {
      let g = NSGlassEffectView()
      g.cornerRadius = radius
      g.style = .regular
      g.tintColor = NSColor.black.withAlphaComponent(0.35)
      return g
    }
    let v = NSVisualEffectView()
    v.material = .hudWindow
    v.blendingMode = .behindWindow
    v.state = .active
    v.wantsLayer = true
    v.layer?.cornerRadius = radius
    v.layer?.masksToBounds = true
    return v
  }
  func updateNSView(_ v: NSView, context: Context) {
    if #available(macOS 26.0, *), let g = v as? NSGlassEffectView { g.cornerRadius = radius }
    else { v.layer?.cornerRadius = radius }
  }
}

/// The real full app window: chat, threads and settings in ONE window. Follows the system appearance.
@MainActor
final class FullChatWindow: NSObject, NSWindowDelegate {
  static let shared = FullChatWindow()
  var window: NSWindow?
  var isOpen: Bool { window?.isVisible ?? false }

  func show(settings: Bool = false) {
    let m = AppModel.shared
    if window == nil {
      let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
                       styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
      w.title = m.brainName
      w.titlebarAppearsTransparent = true
      w.toolbarStyle = .unified
      w.minSize = NSSize(width: 720, height: 460)
      w.isReleasedWhenClosed = false
      w.delegate = self
      w.appearance = nil
      let host = NSHostingView(rootView: FullChatRoot(model: m))
      w.contentView = host
      if !w.setFrameUsingName("BrainIslandFullWindow2") { w.center() }
      w.setFrameAutosaveName("BrainIslandFullWindow2")
      window = w
    }
    m.fullWindowSettings = settings
    m.fullWindowOpen = true
    m.collapse()
    IslandController.current?.setIslandHidden(true)
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
    if settings { m.refreshChats() } else { m.focusTick += 1; m.refreshClipboard() }
    Log.info("full window opened settings=\(settings)")
  }

  func windowDidBecomeKey(_ notification: Notification) {
    AppModel.shared.refreshClipboard()
  }

  func windowWillClose(_ notification: Notification) {
    let m = AppModel.shared
    m.fullWindowOpen = false
    m.fullWindowSettings = false
    IslandController.current?.setIslandHidden(false)
    NSApp.setActivationPolicy(.accessory)
    Log.info("full window closed")
  }
}

struct FullChatRoot: View {
  @ObservedObject var model: AppModel
  var body: some View {
    NavigationSplitView {
      FullSidebar(model: model)
        .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
    } detail: {
      if model.fullWindowSettings {
        SettingsDetail(model: model, log: Log.shared)
      } else {
        ExpandedIsland(model: model, inWindow: true)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      }
    }
    .navigationSplitViewStyle(.balanced)
    .environment(\.layoutDirection, .rightToLeft)
    .onExitCommand { model.handleEscape() }
  }
}

struct FullSidebar: View {
  @ObservedObject var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 9) {
        BrainGlyph(size: 26, model: model)
        Text(model.brainName).font(.system(size: 15, weight: .semibold)).foregroundStyle(P.text).lineLimit(1)
        Circle().fill(model.health.color).frame(width: 8, height: 8)
        Spacer()
      }
      .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 12)

      if model.fullWindowSettings {
        settingsList
      } else {
        threadsList
      }

      Divider().padding(.horizontal, 10)
      Button {
        withAnimation(.easeInOut(duration: 0.18)) { model.fullWindowSettings.toggle() }
        if model.fullWindowSettings { model.refreshChats() } else { model.focusTick += 1 }
      } label: {
        HStack(spacing: 9) {
          Image(systemName: model.fullWindowSettings ? "bubble.left.and.bubble.right" : "gearshape").frame(width: 18)
          Text(model.fullWindowSettings ? "חזרה לצ׳אט" : "הגדרות").font(.system(size: 13, weight: .medium))
          if !model.fullWindowSettings, model.updateAvailable { Circle().fill(P.accent).frame(width: 7, height: 7) }
          Spacer()
        }
        .foregroundStyle(P.text)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(model.fullWindowSettings ? P.accentSoft : Color.clear))
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .padding(10)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  var threadsList: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(model.showArchive ? "ארכיון" : "שרשורים").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(P.sub)
        if !model.showArchive, model.waitingCount > 0 {
          Text("\(model.waitingCount) מחכים לך").font(.system(size: 10.5, weight: .medium)).foregroundStyle(St.timeout)
        }
        Spacer()
        Button { model.showArchive.toggle() } label: {
          Label(model.showArchive ? "חזרה" : "ארכיון (\(model.archivedThreads.count))", systemImage: model.showArchive ? "chevron.forward" : "archivebox")
            .font(.system(size: 11)).foregroundStyle(P.sub)
        }.buttonStyle(.plain)
      }
      .padding(.horizontal, 14).padding(.bottom, 4)
      let list = model.showArchive ? model.archivedThreads : model.sortedThreads
      ScrollView {
        LazyVStack(spacing: 2) {
          ForEach(list) { t in SidebarThreadRow(model: model, t: t) }
          if list.isEmpty {
            Text(model.showArchive ? "אין שרשורים בארכיון" : "אין שרשורים").font(.system(size: 12)).foregroundStyle(P.sub).padding(.vertical, 12)
          }
        }
        .padding(.horizontal, 8)
      }
    }
    .frame(maxHeight: .infinity, alignment: .top)
  }

  var settingsList: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("הגדרות").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(P.sub)
        .padding(.horizontal, 14).padding(.bottom, 4)
      ForEach(SettingsPage.allCases) { p in
        Button { model.settingsPage = p } label: {
          HStack(spacing: 9) {
            Image(systemName: p.icon).frame(width: 18)
            Text(p.title).font(.system(size: 13, weight: model.settingsPage == p ? .semibold : .regular))
            Spacer()
          }
          .foregroundStyle(model.settingsPage == p ? P.accent : P.text)
          .padding(.horizontal, 10).padding(.vertical, 7)
          .background(RoundedRectangle(cornerRadius: 8).fill(model.settingsPage == p ? P.accentSoft : Color.clear))
          .contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      Spacer()
      Text("גרסה \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") · פרוטוקול v\(BIProtocol.version)")
        .font(.system(size: 11)).foregroundStyle(P.sub).padding(.horizontal, 14).padding(.bottom, 6)
    }
    .padding(.horizontal, 8)
    .frame(maxHeight: .infinity, alignment: .top)
  }
}

struct SidebarThreadRow: View {
  @ObservedObject var model: AppModel
  let t: BrainThread
  @State private var hover = false
  var selected: Bool { !model.fullWindowSettings && (model.mainChat ? t.id == BIProtocol.generalThread : model.activeThread == t.id) }
  var pinned: Bool { model.pinnedThreads.contains(t.id) }
  var icon: String {
    if t.id == BIProtocol.systemThread { return "gearshape" }
    if t.id == BIProtocol.generalThread { return "bubble.left.and.bubble.right" }
    return t.archived ? "archivebox" : "number"
  }
  var body: some View {
    HStack(spacing: 9) {
      Image(systemName: icon).font(.system(size: 12)).foregroundStyle(selected ? P.accent : P.sub).frame(width: 18)
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 4) {
          if pinned { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(P.sub) }
          Text(t.name).font(.system(size: 13, weight: t.unread > 0 ? .semibold : .medium)).lineLimit(1)
          if t.status == .waiting && !t.archived { Text("מחכה לך").font(.system(size: 10, weight: .medium)).foregroundStyle(St.timeout) }
        }
        let p = model.threadPreview(t.id)
        if !p.isEmpty { Text(p).font(.system(size: 11)).foregroundStyle(P.sub).lineLimit(1) }
      }
      Spacer(minLength: 4)
      if t.unread > 0 {
        Text("\(t.unread)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white)
          .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18).background(Capsule().fill(P.accent))
      }
    }
    .foregroundStyle(P.text)
    .padding(.horizontal, 8).padding(.vertical, 6)
    .background(RoundedRectangle(cornerRadius: 8).fill(selected ? P.accentSoft : (hover ? P.fill(0.05) : Color.clear)))
    .contentShape(Rectangle())
    .onHover { hover = $0 }
    .onTapGesture { model.fullWindowSettings = false; model.openThread(t.id); model.focusTick += 1 }
    .contextMenu {
      if t.archived { Button("פתח מחדש") { model.reopenThread(t.id) } }
      else if !t.permanent {
        Button(pinned ? "בטל נעיצה" : "נעץ") { model.togglePin(t.id) }
        Button("העבר לארכיון") { model.archiveThread(t.id) }
      }
    }
  }
}

struct SettingsDetail: View {
  @ObservedObject var model: AppModel
  @ObservedObject var log: Log
  var body: some View {
    ScrollView {
      Group {
        switch model.settingsPage {
        case .general: GeneralPage(model: model)
        case .chat: ChatPage(model: model)
        case .hotkey: HotkeyPage(model: model)
        case .notifications: NotificationsPage(model: model)
        case .permissions: PermissionsPage(model: model)
        case .proto: ProtocolPage(model: model)
        case .log: LogPage(model: model, log: log)
        }
      }
      .padding(28)
      .frame(maxWidth: 760, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .top)
    }
    .background(P.windowBG)
    .foregroundStyle(P.text)
    .tint(P.accent)
  }
}
