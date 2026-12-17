import Foundation

enum JSON: Equatable, Hashable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([JSON])
  case object([String: JSON])

  init(any: Any?) {
    guard let any = any else { self = .null; return }
    switch any {
    case let n as NSNumber:
      if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) } else { self = .number(n.doubleValue) }
    case let s as String: self = .string(s)
    case let a as [Any]: self = .array(a.map { JSON(any: $0) })
    case let o as [String: Any]: self = .object(o.mapValues { JSON(any: $0) })
    default: self = .null
    }
  }

  static func parse(_ text: String) -> JSON? {
    var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.hasPrefix("```") {
      var lines = t.components(separatedBy: "\n")
      lines.removeFirst()
      if let last = lines.last, last.trimmingCharacters(in: .whitespaces).hasPrefix("```") { lines.removeLast() }
      t = lines.joined(separator: "\n")
    }
    t = t.replacingOccurrences(of: "\u{201C}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"")
    guard let d = t.data(using: .utf8),
          let o = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) else { return nil }
    return JSON(any: o)
  }

  var any: Any {
    switch self {
    case .null: return NSNull()
    case .bool(let b): return b
    case .number(let n): return n
    case .string(let s): return s
    case .array(let a): return a.map { $0.any }
    case .object(let o): return o.mapValues { $0.any }
    }
  }

  func serialized() -> String {
    guard let d = try? JSONSerialization.data(withJSONObject: any, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]) else { return "null" }
    return String(data: d, encoding: .utf8) ?? "null"
  }

  subscript(key: String) -> JSON? { if case .object(let o) = self { return o[key] }; return nil }
  subscript(index: Int) -> JSON? {
    if case .array(let a) = self, index >= 0, index < a.count { return a[index] }
    return nil
  }
  var string: String? {
    switch self {
    case .string(let s): return s
    case .number(let n): return (n == n.rounded() && abs(n) < 1e15) ? String(Int64(n)) : String(n)
    case .bool(let b): return b ? "true" : "false"
    default: return nil
    }
  }
  var double: Double? {
    switch self {
    case .number(let n): return n
    case .string(let s): return Double(s)
    case .bool(let b): return b ? 1 : 0
    default: return nil
    }
  }
  var int: Int? { double.map { Int($0) } }
  var bool: Bool? {
    switch self {
    case .bool(let b): return b
    case .number(let n): return n != 0
    case .string(let s): return ["true", "yes", "1"].contains(s.lowercased())
    default: return nil
    }
  }
  var array: [JSON] { if case .array(let a) = self { return a }; return [] }
  var object: [String: JSON]? { if case .object(let o) = self { return o }; return nil }
  static func num(_ i: Int) -> JSON { .number(Double(i)) }
}
