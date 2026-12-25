import Flutter
import UIKit
import Vision
import XCTest
@testable import Runner

/// iPhone'a özgü parçalar: anahtarlık alışverişi, vardiya akışı, yüzen kartın görüntüsü ve metin tanıma.
/// Yayın uzantısının kendisi simülatörde çalışmaz; burada aynı kod, uzantının yolladığı biçimdeki mesajlarla denenir.
final class RunnerTests: XCTestCase {
    private let config = """
    {"unit":"mi","lang":"en","costs":{"perDist":0.3},"activeProfile":"b","profiles":[{"id":"b","name":"Balanced","rules":{"hourGood":25,"hourOk":18,"distGood":1.5,"distOk":1,"minFare":5}}],
     "hud":{"metrics":["netHour","netDist","total"]},"voice":{"mode":"off"},"mileage":false,"liveActivity":false,
     "strings":{"v.good":"Good","v.fair":"So-so","v.bad":"Bad","v.unsure":"Check it","r.lowFare":"Fare is too low","r.lowHour":"Low pay per hour","watching":"Watching for offers","stoppedTitle":"GreenFare stopped reading"}}
    """
    private let good = ["UberX", "$24.60", "★ 4.92", "5 min (1.8 mi) away", "SW 8th St, Miami", "22 min (9.4 mi) trip", "Biscayne Blvd, Miami", "Accept"]
    private let bad = ["UberX", "$6.10", "★ 4.92", "9 min (4.2 mi) away", "NW 9th Ave, Miami", "18 min (8.1 mi) trip", "Ocean Dr, Miami Beach", "Accept"]
    private var patterns: Data { try! Data(contentsOf: Bundle.main.url(forResource: "patterns", withExtension: "json")!) }

    /// Testin içinde çalıştığı uygulama kayıt kutusunu kendi veritabanına alıp boşaltır; burada yalnız yerel taraf denenir.
    override class func setUp() {
        super.setUp()
        (ShiftManager.shared.window?.rootViewController as? FlutterViewController)?.engine.destroyContext()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }
    override func setUp() { ShiftManager.shared.onChange = nil; _ = SharedStore.takeMessages(); ShiftManager.shared.stop(); _ = ShiftManager.shared.drain(); ShiftManager.shared.ack(); ShiftManager.shared.saveConfig(config) }
    override func tearDown() { ShiftManager.shared.stop(); _ = ShiftManager.shared.drain(); ShiftManager.shared.ack() }

    private func inbox() -> [[String: Any]] {
        ShiftManager.shared.drain().split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }
    private func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    func testQueueKeepsOrderAndEmpties() {
        for i in 0..<30 { SharedStore.post(["type": "x", "n": i]) }
        XCTAssertEqual(SharedStore.takeMessages().compactMap { $0["n"] as? Int }, Array(0..<30))
        XCTAssertTrue(SharedStore.takeMessages().isEmpty)
        XCTAssertNotNil(SharedStore.get("config"), "uzantı ayarı buradan okur")
    }

    /// Uygulama ile uzantı aynı ortak alanı kullanmalı. Ad ekip koduyla başlamazsa gerçek telefonda teklif okunur ama uygulamaya hiç ulaşmaz.
    func testSharedStoreNameHasTeam() throws {
        let cast = try XCTUnwrap(Bundle(url: Bundle.main.builtInPlugInsURL!.appendingPathComponent("Broadcast.appex")))
        for b in [Bundle.main, cast] { XCTAssertEqual(b.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String, "54AZVKBQQ5.com.onaysoft.greenfare.shared") }
    }

    /// Kısa sesler uygulamanın içinde olmalı, çalmalı ve bitince müziğe yer açmalı.
    func testChimesPlayAndFinish() {
        for n in ["good", "bad", "fair", "stop", "silence"] { XCTAssertNotNil(Bundle.main.url(forResource: n, withExtension: "wav"), n) }
        ShiftManager.shared.chime("good"); wait(0.4)
        XCTAssertEqual(ShiftManager.shared.player?.url?.lastPathComponent, "good.wav"); XCTAssertEqual(ShiftManager.shared.player?.isPlaying, true)
        ShiftManager.shared.chime("bad"); wait(1.6)
        XCTAssertNil(ShiftManager.shared.player, "ses bitince oynatıcı bırakılır")
    }

    func testExtensionMessagesReachInbox() {
        ShiftManager.shared.start()
        let p = OfferPipeline(patterns: patterns, config: Config(json: Data(config.utf8))!)!
        SharedStore.post(p.feed(good.map { TextLine($0) }, source: "cast")!)
        wait(1)
        XCTAssertEqual(ShiftManager.shared.drain().isEmpty, false)
        let o = inbox().first { $0["type"] as? String == "offer" }
        XCTAssertEqual(o?["verdict"] as? String, "good"); XCTAssertEqual(o?["fare"] as? Double, 24.6); XCTAssertNil(o?["card"], "kart verisi kayda yazılmaz")
        ShiftManager.shared.stop()
        XCTAssertEqual(inbox().filter { $0["type"] as? String == "shift" }.count, 1)
        ShiftManager.shared.ack()
        XCTAssertTrue(ShiftManager.shared.drain().isEmpty)
    }

    func testPracticeRunsWithoutShift() {
        XCTAssertTrue(ShiftManager.shared.runPractice(good))
        wait(0.4)
        XCTAssertNil(ShiftManager.shared.shift, "deneme vardiya açmaz")
        ShiftManager.shared.start()
        let id = ShiftManager.shared.shift?["id"] as? String
        XCTAssertTrue(ShiftManager.shared.runPractice(bad))
        wait(1)
        let o = inbox().last { $0["type"] as? String == "offer" }
        XCTAssertEqual(ShiftManager.shared.shift?["id"] as? String, id, "deneme gerçek vardiyayı kapatmaz")
        XCTAssertEqual(o?["verdict"] as? String, "bad"); XCTAssertEqual(o?["source"] as? String, "practice")
    }

    func testReaderStopIsNoticed() {
        ShiftManager.shared.start()
        Signal.readerBeat.beat(); Signal.post(.readerStarted); wait(0.5)
        XCTAssertTrue(ShiftManager.shared.readerRunning)
        Signal.readerBeat.clear(); Signal.post(.readerFinished); wait(0.5)
        XCTAssertFalse(ShiftManager.shared.readerRunning)
    }

    // Metin tanıma

    private func screen(_ lines: [String], card: UIImage? = nil, dark: Bool = false) -> UIImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 886, height: 1920), format: f).image { c in
            UIColor(white: dark ? 0.15 : 0.9, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 886, height: 1920))
            (dark ? UIColor.black : .white).setFill(); c.fill(CGRect(x: 0, y: 900, width: 886, height: 1020))
            var y: CGFloat = 940
            for l in lines {
                let size: CGFloat = l.hasPrefix("$") ? 96 : 42
                (l as NSString).draw(at: CGPoint(x: 50, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: l.hasPrefix("$") ? .bold : .regular), .foregroundColor: dark ? UIColor.white : UIColor.black])
                y += size * 1.45
            }
            card?.draw(in: CGRect(x: 430, y: 120, width: 420, height: 210))
        }
    }
    private func read(_ i: UIImage) -> [TextLine] { TextReader.read(VNImageRequestHandler(cgImage: i.cgImage!, orientation: .up)) ?? [] }

    func testOfferIsReadFromPicture() throws {
        for dark in [false, true] {
            let lines = read(screen(good, dark: dark))
            try XCTSkipIf(lines.isEmpty, "Metin tanıma bu simülatörde yok; Mac testinde denenir")
            let p = OfferPipeline(patterns: patterns, config: Config(json: Data(config.utf8))!)!
            let m = p.feed(lines, source: "cast")
            XCTAssertEqual(m?["fare"] as? Double, 24.6); XCTAssertEqual(m?["totalMin"] as? Double, 27); XCTAssertEqual(m?["verdict"] as? String, "good")
            XCTAssertEqual(m?["pickup"] as? String, "SW 8th St, Miami")
        }
    }

    func testOwnCardIsNotAnOffer() throws {
        let c = Config(json: Data(config.utf8))!, p = OfferPipeline(patterns: patterns, config: c)!
        let m = p.feed(good.map { TextLine($0) }, source: "cast")!
        HudWindow.shared.show(m["card"] as? [String: Any])
        let card = HudWindow.shared.image()
        HudWindow.shared.show(nil)
        HudWindow.shared.setNotice("GreenFare stopped"); let stopped = HudWindow.shared.image()
        HudWindow.shared.setNotice(""); let waiting = HudWindow.shared.image()
        XCTAssertEqual(Set([card.size.width / card.size.height, stopped.size.width / stopped.size.height, waiting.size.width / waiting.size.height]).count, 1, "biçim değişirse iPhone pencereyi yeniden boyutlandırır")
        for i in [card, stopped, waiting] { let a = XCTAttachment(image: i); a.lifetime = .keepAlways; add(a) }
        let idle = read(screen(["You're online", "Finding trips"], card: card))
        try XCTSkipIf(idle.isEmpty, "Metin tanıma bu simülatörde yok")
        XCTAssertNil(OfferPipeline(patterns: patterns, config: c)!.feed(idle, source: "cast"), "yüzen kart teklif sanıldı: \(idle.map(\.text))")
        // Eski kart ekrandayken yeni teklif doğru okunur.
        let n = OfferPipeline(patterns: patterns, config: c)!.feed(read(screen(bad, card: card)), source: "cast")
        XCTAssertEqual(n?["fare"] as? Double, 6.1); XCTAssertEqual(n?["verdict"] as? String, "bad")
    }

    func testChangedDigitsTriggerReading() {
        func buffer(_ i: UIImage) -> CVPixelBuffer {
            let cg = i.cgImage!; var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, cg.width, cg.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &pb)
            CVPixelBufferLockBaseAddress(pb!, []); defer { CVPixelBufferUnlockBaseAddress(pb!, []) }
            CGContext(data: CVPixelBufferGetBaseAddress(pb!), width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb!), space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            return pb!
        }
        var g = FrameGate(); let a = buffer(screen(good)), b = buffer(screen(bad)), empty = buffer(screen(["You're online", "Finding trips"]))
        XCTAssertEqual(g.decide(empty, now: 1, watching: false), .read)
        XCTAssertEqual(g.decide(a, now: 3, watching: false), .read, "teklif kartı görüldü")
        XCTAssertEqual(g.decide(a, now: 4, watching: true), .same)
        XCTAssertEqual(g.decide(b, now: 5, watching: true), .read, "yalnız rakamlar değişti")
        let t = CACurrentMediaTime(); for _ in 0..<20 { _ = FrameGate.sample(a) }
        XCTAssertLessThan((CACurrentMediaTime() - t) / 20, 0.03, "örnekleme ucuz olmalı")
    }
}
