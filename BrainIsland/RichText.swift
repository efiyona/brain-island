import SwiftUI
import AppKit
import LinkPresentation

// MARK: block parsing
enum MDBlock: Equatable {
  case para(String)
  case code(String, String?)
  case table([[String]])
  case heading(String, Int)
  case bullet(String)
}

enum MDParser {
  static let fence = "```"
  static func parse(_ s: String) -> [MDBlock] {
    var out: [MDBlock] = []
    let lines = s.components(separatedBy: "\n")
    var i = 0
    var para: [String] = []
    func flush() { if !para.isEmpty { out.append(.para(para.joined(separator: "\n"))); para = [] } }
    while i < lines.count {
      let l = lines[i]
      let t = l.trimmingCharacters(in: .whitespaces)
      if t.hasPrefix(fence) {
        flush()
        let lang = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        var code: [String] = []
        i += 1
        while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) { code.append(lines[i]); i += 1 }
        out.append(.code(code.joined(separator: "\n"), lang.isEmpty ? nil : lang))
        i += 1
        continue
      }
      if t.hasPrefix("|"), t.hasSuffix("|"), i + 1 < lines.count, lines[i + 1].contains("---") {
        flush()
        var rows: [[String]] = []
        rows.append(cells(t))
        i += 2
        while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") { rows.append(cells(lines[i].trimmingCharacters(in: .whitespaces))); i += 1 }
        out.append(.table(rows))
        continue
      }
      if t.hasPrefix("#") {
        let n = t.prefix(while: { $0 == "#" }).count
        if n <= 4, t.dropFirst(n).hasPrefix(" ") { flush(); out.append(.heading(String(t.dropFirst(n + 1)), n)); i += 1; continue }
      }
      if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("• ") { flush(); out.append(.bullet(String(t.dropFirst(2)))); i += 1; continue }
      para.append(l)
      i += 1
    }
    flush()
    return out
  }
  static func cells(_ l: String) -> [String] {
    var s = l
    if s.hasPrefix("|") { s.removeFirst() }
    if s.hasSuffix("|") { s.removeLast() }
    return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
  }
  static func firstURL(_ s: String) -> URL? {
    guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
    for m in det.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
      if let u = m.url, let sc = u.scheme?.lowercased(), sc == "http" || sc == "https" { return u }
    }
    return nil
  }
}

struct RichText: View {
  let text: String
  var body: some View {
    let blocks = MDParser.parse(text)
    VStack(alignment: .leading, spacing: 6) {
      ForEach(blocks.indices, id: \.self) { i in
        switch blocks[i] {
        case .para(let p):
          if !p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { InlineText(s: p) }
        case .heading(let h, let n):
          Text(h).font(.system(size: n <= 1 ? 16 : (n == 2 ? 15 : 14), weight: .semibold)).foregroundStyle(P.text).fixedSize(horizontal: false, vertical: true)
        case .bullet(let b):
          HStack(alignment: .top, spacing: 6) {
            Text("•").foregroundStyle(P.sub)
            InlineText(s: b)
          }
        case .code(let c, let lang): CodeBlock(code: c, lang: lang)
        case .table(let rows): MDTable(rows: rows)
        }
      }
      if let u = MDParser.firstURL(text) { LinkPreviewCard(url: u) }
    }
  }
}

struct InlineText: View {
  let s: String
  var body: some View {
    Text(BrainText.render(s)).font(.system(size: 13.5)).foregroundStyle(P.text).lineSpacing(2)
      .tint(P.accent).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
  }
}

struct CodeBlock: View {
  let code: String
  let lang: String?
  @State private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(lang ?? "קוד").font(.system(size: 10.5)).foregroundStyle(P.sub)
        Spacer()
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(code, forType: .string)
          copied = true
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
        } label: {
          Label(copied ? "הועתק" : "העתק", systemImage: copied ? "checkmark" : "doc.on.doc").font(.system(size: 10.5)).foregroundStyle(P.sub)
        }.buttonStyle(.plain)
      }
      .padding(.horizontal, 10).padding(.vertical, 5)
      Divider().overlay(P.border)
      ScrollView(.horizontal, showsIndicators: false) {
        Text(code).font(.system(size: 12, design: .monospaced)).foregroundStyle(P.text).textSelection(.enabled)
          .padding(10)
      }
      .environment(\.layoutDirection, .leftToRight)
    }
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.28)))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border))
  }
}

struct MDTable: View {
  let rows: [[String]]
  var body: some View {
    Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
      ForEach(rows.indices, id: \.self) { r in
        GridRow {
          ForEach(rows[r].indices, id: \.self) { c in
            Text(BrainText.render(rows[r][c])).font(.system(size: 12, weight: r == 0 ? .semibold : .regular)).foregroundStyle(P.text)
              .padding(.horizontal, 8).padding(.vertical, 5)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .background(r == 0 ? Color.white.opacity(0.06) : (r % 2 == 0 ? Color.white.opacity(0.025) : Color.clear))
      }
    }
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(P.border))
    .clipShape(RoundedRectangle(cornerRadius: 8))
  }
}

// MARK: link previews (cached, lazy)
@MainActor
final class LinkPreviewCache {
  static let shared = LinkPreviewCache()
  struct Entry { var title: String?; var icon: NSImage?; var image: NSImage? }
  private var cache: [URL: Entry] = [:]
  private var inflight: [URL: [(Entry) -> Void]] = [:]

  func get(_ url: URL, done: @escaping (Entry) -> Void) {
    if let e = cache[url] { done(e); return }
    if inflight[url] != nil { inflight[url]?.append(done); return }
    inflight[url] = [done]
    let p = LPMetadataProvider()
    p.timeout = 8
    p.startFetchingMetadata(for: url) { meta, _ in
      let title = meta?.title
      func img(_ provider: NSItemProvider?, _ cb: @escaping (NSImage?) -> Void) {
        guard let provider, provider.canLoadObject(ofClass: NSImage.self) else { cb(nil); return }
        provider.loadObject(ofClass: NSImage.self) { o, _ in cb(o as? NSImage) }
      }
      img(meta?.iconProvider) { icon in
        img(meta?.imageProvider) { image in
          Task { @MainActor in
            let e = Entry(title: title, icon: icon, image: image)
            let cbs = self.inflight.removeValue(forKey: url) ?? []
            if meta != nil { self.cache[url] = e }
            cbs.forEach { $0(e) }
          }
        }
      }
    }
  }
}

struct LinkPreviewCard: View {
  let url: URL
  @State private var entry: LinkPreviewCache.Entry? = nil
  var body: some View {
    Button { NSWorkspace.shared.open(url) } label: {
      HStack(spacing: 10) {
        if let im = entry?.image {
          Image(nsImage: im).resizable().scaledToFill().frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 7))
        }
        VStack(alignment: .leading, spacing: 3) {
          Text(entry?.title ?? url.absoluteString).font(.system(size: 12.5, weight: .medium)).foregroundStyle(P.text).lineLimit(2)
          HStack(spacing: 5) {
            if let ic = entry?.icon { Image(nsImage: ic).resizable().frame(width: 12, height: 12) }
            else { Image(systemName: "link").font(.system(size: 10)).foregroundStyle(P.sub) }
            Text(url.host ?? "").font(.system(size: 11)).foregroundStyle(P.sub)
          }
        }
        Spacer(minLength: 0)
      }
      .padding(8)
      .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.04)))
      .overlay(RoundedRectangle(cornerRadius: 10).stroke(P.border))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .environment(\.layoutDirection, .leftToRight)
    .onAppear { LinkPreviewCache.shared.get(url) { e in withAnimation(.easeOut(duration: 0.2)) { entry = e } } }
  }
}
