import SwiftUI

/// Thread list: sorted by last activity, pinned (max 2) on top, unread badges, archive. No tabs, no filter.
struct ThreadListView: View {
  @ObservedObject var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text(model.showArchive ? "ארכיון" : "שרשורים").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(P.text)
        if !model.showArchive, model.waitingCount > 0 {
          Text("\(model.waitingCount) מחכים לך").font(.system(size: 11, weight: .medium)).foregroundStyle(St.timeout)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(St.timeout.opacity(0.14)))
        }
        Spacer()
        Button { withAnimation(islandSpring) { model.showArchive.toggle() } } label: {
          Label(model.showArchive ? "חזרה לשרשורים" : "ארכיון (\(model.archivedThreads.count))", systemImage: model.showArchive ? "chevron.right" : "archivebox")
            .font(.system(size: 11.5)).foregroundStyle(P.sub)
        }.buttonStyle(.plain)
      }
      let list = model.showArchive ? model.archivedThreads : model.sortedThreads
      if list.isEmpty {
        Text("אין שרשורים בארכיון").font(.system(size: 12.5)).foregroundStyle(P.sub).padding(.vertical, 14)
      } else {
        ScrollView(.vertical, showsIndicators: false) {
          VStack(spacing: 4) {
            ForEach(list) { t in ThreadRow(model: model, t: t) }
          }
        }
        .frame(maxHeight: 380)
      }
    }
  }
}

struct ThreadRow: View {
  @ObservedObject var model: AppModel
  let t: BrainThread
  @State private var hover = false
  var pinned: Bool { model.pinnedThreads.contains(t.id) }
  var icon: String {
    if t.id == BIProtocol.systemThread { return "gearshape" }
    if t.id == BIProtocol.generalThread { return "bubble.left.and.bubble.right" }
    return t.archived ? "archivebox" : "number"
  }
  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: icon).font(.system(size: 12)).foregroundStyle(P.sub)
        .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 8).fill(P.surface2))
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          if pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(P.sub) }
          Text(t.name).font(.system(size: 13, weight: t.unread > 0 ? .semibold : .medium)).foregroundStyle(P.text).lineLimit(1)
          if t.status == .waiting && !t.archived {
            Text("מחכה לך").font(.system(size: 10, weight: .medium)).foregroundStyle(St.timeout)
          } else if t.status == .done {
            Text("הושלם").font(.system(size: 10)).foregroundStyle(P.muted)
          }
        }
        let p = model.threadPreview(t.id)
        if !p.isEmpty { Text(p).font(.system(size: 11.5)).foregroundStyle(P.sub).lineLimit(1) }
      }
      Spacer(minLength: 6)
      if hover || t.archived {
        if t.archived {
          TextButton(title: "פתח מחדש") { model.reopenThread(t.id); model.openThread(t.id) }
        } else if !t.permanent {
          IconButton(icon: pinned ? "pin.slash" : "pin", help: pinned ? "בטל נעיצה" : "נעץ (עד 2)") { model.togglePin(t.id) }
        }
      }
      VStack(alignment: .trailing, spacing: 4) {
        MetaText(text: timeString(t.lastActivity))
        if t.unread > 0 {
          Text("\(t.unread)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18).background(Capsule().fill(P.accent))
        }
      }
    }
    .padding(.horizontal, 8).padding(.vertical, 7)
    .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Color.white.opacity(0.05) : Color.clear))
    .contentShape(Rectangle())
    .onHover { hover = $0 }
    .onTapGesture { model.openThread(t.id) }
    .contextMenu {
      if t.archived { Button("פתח מחדש") { model.reopenThread(t.id) } }
      else if !t.permanent {
        Button(pinned ? "בטל נעיצה" : "נעץ") { model.togglePin(t.id) }
        Button("העבר לארכיון") { model.archiveThread(t.id) }
      }
    }
  }
}
