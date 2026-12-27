import XCTest
@testable import OfferCore

final class FixtureTests: XCTestCase {
    static let engine = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let parser = OfferParser(patterns: try! Data(contentsOf: engine.appendingPathComponent("shared/patterns.json")))!
    func load(_ n: String) throws -> [[String: Any]] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: Self.engine.appendingPathComponent("fixtures/\(n).json"))) as! [[String: Any]]
    }

    func testCards() throws {
        for c in try load("cards") {
            let name = c["name"] as! String
            let hs = c["heights"] as? [Double]
            let lines = (c["lines"] as! [String]).enumerated().map { TextLine($1, height: hs?[$0] ?? 0) }
            let o = parser.parse(lines, source: c["source"] as? String, minuteOfDay: c["minuteOfDay"] as! Int)
            guard let x = c["expect"] as? [String: Any] else { XCTAssertNil(o, name); continue }
            guard let o else { XCTFail("\(name): teklif okunamadı"); continue }
            for (k, v) in x {
                let got: Any?
                switch k {
                case "platform": got = o.platform
                case "product": got = o.product
                case "kind": got = o.kind
                case "currency": got = o.currency
                case "pickup": got = o.pickup
                case "drop": got = o.drop
                case "multiStop": got = o.multiStop
                case "tipIncluded": got = o.tipIncluded
                case "partial": got = o.partial
                case "hides": XCTAssertFalse(o.ownText.contains(v as! String), "\(name) · kart dışı yazı saklandı: \(o.ownText)"); continue
                case "fare": got = o.fare
                case "rating": got = o.rating
                case "pickupMin": got = o.pickupMin
                case "totalMin": got = o.totalMin
                case "pickupKm": got = o.pickupKm
                case "totalKm": got = o.totalKm
                case "pickupMi": got = o.pickupKm.map { $0 / 1.609344 }
                case "totalMi": got = o.totalKm.map { $0 / 1.609344 }
                default: XCTFail("bilinmeyen alan \(k)"); continue
                }
                if v is NSNull { XCTAssertNil(got, "\(name) · \(k)") }
                else if let s = v as? String { XCTAssertEqual(got as? String, s, "\(name) · \(k)") }
                else if let b = got as? Bool { XCTAssertEqual(b, (v as! NSNumber).boolValue, "\(name) · \(k)") }
                else { XCTAssertEqual(got as? Double ?? -1, (v as! NSNumber).doubleValue, accuracy: 0.01, "\(name) · \(k)") }
            }
        }
    }

    func testVerdicts() throws {
        for c in try load("verdicts") {
            let name = c["name"] as! String
            guard let o = parser.parse((c["lines"] as! [String]).map { TextLine($0) }) else { XCTFail(name); continue }
            let e = OfferEvaluator.evaluate(o, config: Config(c["config"] as! [String: Any]), weekday: c["weekday"] as! Int, minute: c["minute"] as! Int)
            XCTAssertEqual(e.verdict, c["verdict"] as! String, name)
            XCTAssertEqual(e.reasons, c["reasons"] as! [String], name)
            for (k, g) in ["net": e.net, "netHour": e.netHour, "netDist": e.netDist, "cost": e.cost, "tip": e.tip, "grossDist": e.grossDist] {
                if let v = c[k] as? NSNumber { XCTAssertEqual(g ?? -1, v.doubleValue, accuracy: 0.01, "\(name) · \(k)") }
            }
            if let p = c["profile"] as? String { XCTAssertEqual(e.profile, p, name) }
        }
    }

    func testSequences() throws {
        for c in try load("sequences") {
            let t = OfferTracker()
            for s in c["steps"] as! [[String: Any]] {
                let lines = (s["lines"] as! [String]).map { TextLine($0) }
                let ev = t.feed(parser.parse(lines), onTrip: parser.isOnTrip(lines, source: s["source"] as? String), now: (s["t"] as! NSNumber).int64Value)
                let n: String?
                switch ev { case .new: n = "new"; case .update: n = "update"; case .again: n = "again"; case .gone: n = "gone"; case .accepted: n = "accepted"; case nil: n = nil }
                XCTAssertEqual(n, s["event"] as? String, "\(c["name"]!) @\(s["t"]!)")
            }
        }
    }

    func testFrameGate() {
        var g = FrameGate(); let a = [UInt8](repeating: 100, count: 1152)
        func change(_ n: Int, _ d: UInt8) -> [UInt8] { var b = a; for i in 0..<n { b[i] = 100 + d }; return b }
        XCTAssertEqual(g.decide(a, now: 10, watching: false), .read)
        XCTAssertEqual(g.decide(a, now: 20, watching: false), .same)
        XCTAssertEqual(g.decide(change(400, 90), now: 10.3, watching: false), .read, "kart açıldı: hemen")
        XCTAssertEqual(g.decide(a, now: 10.6, watching: false), .later, "dönen harita: art arda büyük değişiklik beklenir")
        XCTAssertEqual(g.decide(a, now: 11.05, watching: false), .read)
        XCTAssertEqual(g.decide(change(100, 40), now: 11.3, watching: false), .later, "harita kaydı: saniyede bir")
        XCTAssertEqual(g.decide(change(100, 40), now: 12.1, watching: false), .read)
        XCTAssertEqual(g.decide(change(100, 48), now: 12.4, watching: true), .later)
        XCTAssertEqual(g.decide(change(100, 48), now: 12.6, watching: true), .read, "teklif açıkken yazı değişti")
        XCTAssertEqual(g.decide(change(101, 48), now: 13.1, watching: true), .read, "teklif açıkken en küçük değişiklik")
        XCTAssertEqual(g.decide(change(102, 48), now: 20, watching: false), .same, "teklif yokken küçük kıpırtı")
    }

    /// Kararı değişen teklif işaretlenir (yeniden söylensin); "Kontrol et" kartında uçuk sayı yazmaz.
    func testCardAndChange() throws {
        let raw: [String: Any] = ["unit": "mi", "activeProfile": "b", "profiles": [["id": "b", "name": "B", "rules": ["hourGood": 25, "hourOk": 18, "distGood": 1, "distOk": 0.5]]],
            "hud": ["metrics": ["netHour", "net", "total", "pickup"]], "strings": ["v.unsure": "Check", "r.doubt": "Check", "r.stopsInfo": "Several stops", "r.lowHour": "Low", "say.bad": "Skip"], "voice": ["mode": "voice"]]
        let p = OfferPipeline(patterns: try Data(contentsOf: Self.engine.appendingPathComponent("shared/patterns.json")), config: Config(raw))!
        let t0 = Date(timeIntervalSince1970: 1_790_000_000)
        let half = ["UberX", "$20.00", "4 min (1.0 mi)", "Accept"].map { TextLine($0) }
        let a = try XCTUnwrap(p.feed(half, source: "cast", date: t0))
        XCTAssertEqual(a["verdict"] as? String, "unsure"); XCTAssertNil(a["changed"])
        XCTAssertEqual((a["card"] as? [String: Any])?["values"] as? [String], [])
        let full = ["UberX", "$20.00", "4 min (1.0 mi)", "Oak Ave", "20 min (9.0 mi)", "Airport Rd", "Accept"].map { TextLine($0) }
        let b = try XCTUnwrap(p.feed(full, source: "cast", date: t0.addingTimeInterval(0.4)))
        XCTAssertEqual(b["type"] as? String, "update"); XCTAssertEqual(b["verdict"] as? String, "good"); XCTAssertEqual(b["changed"] as? Bool, true)
        XCTAssertEqual(a["id"] as? String, b["id"] as? String)
        let q = OfferPipeline(patterns: try Data(contentsOf: Self.engine.appendingPathComponent("shared/patterns.json")), config: Config(raw))!
        let stops = ["UberX", "$5.00", "4 min (1.0 mi)", "Oak Ave", "20 min (9.0 mi)", "Airport Rd", "Multiple stops", "Accept"].map { TextLine($0) }
        let c = try XCTUnwrap(q.feed(stops, source: "cast", date: t0)?["card"] as? [String: Any])
        XCTAssertEqual(c["reason"] as? String, "Low · Several stops"); XCTAssertEqual(c["speech"] as? String, "Skip, Low, Several stops"); XCTAssertEqual(c["sound"] as? String, "")
        for (voice, sound) in [([:], "bad"), (["mode": "off"], ""), (["mode": "chime", "only": "good"], "")] as [([String: Any], String)] {
            let q = OfferPipeline(patterns: try Data(contentsOf: Self.engine.appendingPathComponent("shared/patterns.json")), config: Config(raw.merging(["voice": voice]) { $1 }))!
            let c = try XCTUnwrap(q.feed(stops, source: "cast", date: t0)?["card"] as? [String: Any])
            XCTAssertEqual(c["sound"] as? String, sound); XCTAssertEqual(c["speech"] as? String, "")
        }
    }

    /// Uygulamadaki örnek teklifler (Flutter üretir) kullanıcının hedefine göre gerçekten iyi ve kötü çıkmalı.
    func testPractice() throws {
        for c in try load("practice") {
            let lines = c["lines"] as! [String]
            guard let o = parser.parse(lines.map { TextLine($0) }) else { XCTFail("\(c["name"]!)"); continue }
            let e = OfferEvaluator.evaluate(o, config: Config(c["config"] as! [String: Any]), weekday: 5, minute: 720)
            XCTAssertEqual(e.verdict, c["verdict"] as! String, "\(c["name"]!) \(lines) \(e.reasons)")
        }
    }

    /// Kart ücretin üstünü kapatsa da aynı yol ve kabul düğmesi duruyorsa teklif sürüyor sayılır.
    func testStill() throws {
        func l(_ s: String...) -> [TextLine] { s.map { TextLine($0) } }
        let o = try XCTUnwrap(parser.parse(l("UberX", "$20.00", "4 min (1.0 mi)", "Oak Ave", "20 min (9.0 mi)", "Airport Rd", "Accept")))
        XCTAssertTrue(parser.isStill(l("UberX", "4 min (1.0 mi)", "Oak Ave", "20 min (9.0 mi)", "Accept"), o))
        XCTAssertFalse(parser.isStill(l("4 min (1.0 mi)", "Oak Ave"), o), "düğme yok")
        XCTAssertFalse(parser.isStill(l("UberX", "7 min (2.0 mi)", "Elm St", "11 min (3.0 mi)", "Accept"), o), "başka teklif")
    }

    func testWords() {
        for (a, b) in [("KADIKÖY İSTASYON", "kadıköy"), ("Kadıköy istasyonu Istasyon", "İSTASYON"), ("Calle Málaga", "malaga"), ("Łódź", "łódź")] {
            XCTAssertTrue(OfferEvaluator.containsWord(OfferEvaluator.fold(a), OfferEvaluator.fold(b)), "\(a) · \(b)")
        }
        XCTAssertFalse(OfferEvaluator.containsWord(OfferEvaluator.fold("Oakland Ave"), OfferEvaluator.fold("Oak")))
    }

    func testMileage() {
        let m = MileMeter(); var lat = 40.0
        for i in 0...100 { m.feed(lat, -75, accuracy: 5, ts: Int64(i) * 1000); lat += 0.0001 }
        XCTAssertEqual(m.meters, 1112, accuracy: 25)
        let still = MileMeter()
        for i in 0...200 { still.feed(40 + Double(i % 3) * 0.00002, -75, accuracy: 12, ts: Int64(i) * 1000) }
        XCTAssertEqual(still.meters, 0, accuracy: 1)
        let jump = MileMeter(); jump.feed(40, -75, accuracy: 5, ts: 0); jump.feed(41, -75, accuracy: 5, ts: 1000)
        XCTAssertEqual(jump.meters, 0, accuracy: 1)
    }
}
