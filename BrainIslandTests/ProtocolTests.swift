import XCTest
@testable import BrainIsland

@MainActor
final class ProtocolTests: XCTestCase {
  func testPrefixCharacters() {
    XCTAssertEqual(BIProtocol.prefix.unicodeScalars.map { $0.value }, [0x27E6, 0x05D1, 0x27E7])
  }

  func testBuildHasTimestampAndParses() {
    let s = BIProtocol.build(id: "ab3k", type: "msg", re: "zz9q", cat: "mf", body: "שלום")
    XCTAssertTrue(s.hasPrefix(BIProtocol.prefix + "ab3k|msg|@"))
    let p = BIProtocol.parse(s)!
    XCTAssertEqual(p.header.id, "ab3k")
    XCTAssertEqual(p.header.type, "msg")
    XCTAssertEqual(p.header.re, "zz9q")
    XCTAssertEqual(p.header.cat, "mf")
    XCTAssertNotNil(p.header.ts)
    XCTAssertEqual(p.body, "שלום")
  }

  func testParseBrainReplyWithTask() {
    let raw = "\u{27E6}\u{05D1}\u{27E7}ab3k|choice|t=mf\n{\"q\":\"?\",\"options\":[\"a\",\"b\"]}"
    let p = BIProtocol.parse(raw)!
    XCTAssertEqual(p.header.type, "choice")
    XCTAssertEqual(p.header.cat, "mf")
    XCTAssertNotNil(JSON.parse(p.body))
  }

  func testVersionAndVariants() {
    XCTAssertEqual(BIProtocol.parse(BIProtocol.build(id: "abcd", type: "setup", version: 2, body: "x"))?.header.version, 2)
    XCTAssertEqual(BIProtocol.parse("[\u{05D1}]abcd|plain\nhi")?.header.type, "plain")
    XCTAssertEqual(BIProtocol.parse("🧠BI|abcd|pong")?.header.type, "pong")
    XCTAssertEqual(BIProtocol.parse("\u{27E6}\u{05D1}\u{27E7}abcd|heartbeat")?.header.type, "hb")
    XCTAssertNil(BIProtocol.parse("hello"))
    XCTAssertNil(BIProtocol.parse("\u{27E6}\u{05D1}\u{27E7}nobar"))
  }

  func testIdLength() {
    for _ in 0..<20 { XCTAssertEqual(BIProtocol.newId().count, 4) }
    XCTAssertTrue(BIProtocol.newAckCode().hasPrefix("ACK-"))
  }

  func testSetupBodyMentionsEverything() {
    let b = BIProtocol.setupBody(id: "abcd", code: "ACK-XYZ123", update: false)
    XCTAssertTrue(b.contains("ACK-XYZ123"))
    XCTAssertTrue(b.contains("|pong"))
    XCTAssertTrue(b.contains(BIProtocol.prefix))
    for (t, _) in BIProtocol.widgetSchemas { XCTAssertTrue(b.contains(t), t) }
    XCTAssertTrue(b.contains("\(BIProtocol.maxCardChars)"))
  }

  func testJSONFallbacks() {
    XCTAssertNil(JSON.parse("{\"q\": \"x\", \"options\": ["))
    XCTAssertEqual(JSON.parse("\u{201C}{\"a\":1}\u{201D}".replacingOccurrences(of: "\u{201C}", with: "").replacingOccurrences(of: "\u{201D}", with: ""))?["a"]?.int, 1)
  }

  func testRegistryHasAllWidgets() {
    WidgetRegistry.shared.registerBuiltins()
    for (t, _) in BIProtocol.widgetSchemas where t != "thread" {
      XCTAssertNotNil(WidgetRegistry.shared.spec(t), t)
    }
    XCTAssertEqual(WidgetRegistry.shared.order.first, "approve")
    for t in WidgetRegistry.shared.order {
      let s = WidgetRegistry.shared.spec(t)!
      XCTAssertTrue(s.validate(s.sample), "sample invalid: \(t)")
      XCTAssertLessThanOrEqual(s.sample.serialized().count, BIProtocol.maxCardChars, t)
    }
  }

  func testAttributedBodyDecode() {
    let a = NSAttributedString(string: "שלום עולם")
    let data = try! NSKeyedArchiver.archivedData(withRootObject: a, requiringSecureCoding: false)
    // keyed archive isn't typedstream; decoder must not crash and should return nil or text
    _ = ChatDB.decodeAttributedBody(data)
  }

  func testThreadRouting() {
    let m = AppModel(defaults: UserDefaults(suiteName: "bi.test.\(UUID().uuidString)")!, sender: FakeSender())
    XCTAssertEqual(m.threadFor(type: "plain", tid: nil), "g")
    XCTAssertEqual(m.threadFor(type: "pong", tid: "mf"), "s")
    XCTAssertEqual(m.threadFor(type: "choice", tid: "mf"), "mf")
    XCTAssertEqual(m.threadName("g"), "כללי")
  }
}

final class FakeSender: MessageSending {
  var sent: [String] = []
  func send(text: String?, files: [URL], target: SendTarget, completion: @escaping (Result<Void, SendError>) -> Void) {
    sent.append(text ?? "")
    completion(.success(()))
  }
}
