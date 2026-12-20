import SwiftUI
import AppKit

/// v2.2 task progress card (type "task").
struct TaskCardView: View {
  let c: WidgetContext
  var p: JSON { c.payload }
  var state: String { (p["state"]?.string ?? "active").lowercased() }
  var steps: [JSON] { p["steps"]?.array ?? [] }
  func stepStatus(_ s: JSON) -> String { (s["status"]?.string ?? s["s"]?.string ?? "pending").lowercased() }
  func stepLabel(_ s: JSON) -> String { s.string ?? s["label"]?.string ?? s["title"]?.string ?? "" }
  var color: Color {
    switch state {
    case "waiting-for-efi", "waiting_for_efi", "waiting": return St.timeout
    case "stuck", "failed": return St.failed
    case "canceled", "cancelled", "closed", "cancelled_by_user": return P.sub
    case "done": return St.delivered
    case "waiting-on-third-party", "waiting_on_third_party": return P.sub
    default: return P.accent
    }
  }
  var stateLabel: String {
    switch state {
    case "waiting-for-efi", "waiting_for_efi", "waiting": return "מחכה לך"
    case "stuck": return "תקוע"
    case "failed": return "נכשל"
    case "done": return "הושלם"
    case "canceled", "cancelled", "closed", "cancelled_by_user": return "בוטל"
    case "waiting-on-third-party", "waiting_on_third_party": return "מחכה לגורם שלישי"
    default: return "בעבודה"
    }
  }
  var pct: Double? {
    if let v = p["pct"]?.double ?? p["progress"]?.double { return v > 1 ? v / 100 : v }
    guard !steps.isEmpty else { return nil }
    let done = steps.filter { stepStatus($0) == "done" }.count
    return Double(done) / Double(steps.count)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 8) {
        Text(p["title"]?.string ?? p["name"]?.string ?? "משימה").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(P.text)
        Spacer()
        Text(stateLabel).font(.system(size: 11, weight: .medium)).foregroundStyle(color)
          .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(color.opacity(0.14)))
      }
      if let f = pct { ProgressBar(fraction: f, color: color).animation(.spring(response: 0.4, dampingFraction: 0.85), value: f) }
      if !steps.isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          ForEach(steps.indices, id: \.self) { i in
            let st = stepStatus(steps[i])
            HStack(spacing: 7) {
              Image(systemName: st == "done" ? "checkmark.circle.fill" : (st == "active" || st == "current" ? "circle.inset.filled" : "circle"))
                .font(.system(size: 11)).foregroundStyle(st == "done" ? St.delivered : (st == "pending" || st == "future" ? P.muted : color))
              Text(stepLabel(steps[i])).font(.system(size: 12.5, weight: st == "active" || st == "current" ? .medium : .regular))
                .foregroundStyle(st == "pending" || st == "future" ? P.sub : P.text)
                .strikethrough(st == "done", color: P.muted)
            }
          }
        }
      }
      if let cur = p["current"]?.string ?? p["currentStep"]?.string { MetaText(text: "עכשיו: " + cur) }
      if let q = p["waitingForEfi"]?["q"]?.string ?? p["question"]?.string, state.hasPrefix("waiting") {
        Text(q).font(.system(size: 12.5)).foregroundStyle(P.text).padding(8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 8).fill(St.timeout.opacity(0.1)))
        let opts = optionLabels(p["waitingForEfi"]?["options"] ?? p["options"])
        let picked = c.value?["label"]?.string ?? c.value?["answer"]?.string
        if !opts.isEmpty {
          Flow {
            ForEach(opts.indices, id: \.self) { i in
              Button { if !c.done { c.submit(.object(["answer": .string(opts[i]), "label": .string(opts[i])])) } } label: {
                Chip(text: opts[i], selected: c.done && picked == opts[i], disabled: c.done && picked != opts[i], chosenMark: true)
              }.buttonStyle(.plain)
            }
          }
        }
      }
      if let r = p["reason"]?.string, state == "stuck" || state == "failed" {
        Text(r).font(.system(size: 12.5)).foregroundStyle(St.failed).fixedSize(horizontal: false, vertical: true)
      }
      if state == "stuck" && !c.done {
        HStack(spacing: 8) {
          Spacer()
          OutlineButton(title: "בטל משימה") { c.submit(.object(["action": .string("cancel")])) }
          PrimaryButton(title: "נסה שוב", icon: "arrow.clockwise") { c.submit(.object(["action": .string("retry")])) }
        }
      }
      let outs = p["outputs"]?.array ?? []
      if !outs.isEmpty {
        VStack(alignment: .leading, spacing: 3) {
          ForEach(outs.indices, id: \.self) { i in
            let o = outs[i]
            let s = o.string ?? o["url"]?.string ?? o["path"]?.string ?? o["title"]?.string ?? ""
            Button {
              if let u = URL(string: s), u.scheme?.hasPrefix("http") == true { NSWorkspace.shared.open(u) }
              else if let a = c.media(o), case .file(let f) = a { NSWorkspace.shared.activateFileViewerSelecting([f]) }
              else if s.hasPrefix("/") || s.hasPrefix("~") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: (s as NSString).expandingTildeInPath)]) }
            } label: {
              Label(o["title"]?.string ?? (s as NSString).lastPathComponent, systemImage: s.hasPrefix("http") ? "link" : "doc")
                .font(.system(size: 12)).foregroundStyle(P.accent).lineLimit(1)
            }.buttonStyle(.plain)
          }
        }
      }
      HStack(spacing: 8) {
        if let eta = p["eta"]?.string { MetaText(text: "צפוי: " + eta) }
        Spacer()
        MetaText(text: "עודכן " + timeString(c.msg.date))
      }
      if c.done { DoneFooter(c: c) }
    }
  }
}

extension BuiltinWidgets {
  static func taskSpec() -> WidgetSpec {
    WidgetSpec(type: "task", title: "התקדמות משימה", icon: "chart.bar.doc.horizontal", validate: { j in j["title"] != nil || j["name"] != nil || j["steps"] != nil },
               sample: j(["title": "סרטון זמני שבת", "state": "active", "steps": [["label": "איסוף זמנים", "status": "done"], ["label": "עיצוב", "status": "active"], ["label": "רינדור", "status": "pending"], ["label": "תזמון", "status": "pending"]], "eta": "18:30"]),
               build: { AnyView(TaskCardView(c: $0)) })
  }
}
