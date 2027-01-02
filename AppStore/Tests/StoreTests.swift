import AppKit
import StoreKitTest
import XCTest
@testable import ClipsApp

/// The App Store version's own parts, run inside the real sandboxed app.
/// Purchases go to Xcode's local stand-in for the App Store: nothing is charged.
@MainActor
final class StoreTests: XCTestCase {
    /// macOS attaches the payment sheet to a window, so there has to be one.
    private lazy var window: NSWindow = {
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 120, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        return window
    }()

    private func session() throws -> SKTestSession {
        let session = try SKTestSession(configurationFileNamed: "Clipurr")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        return session
    }

    func testTrialThenPayOnce() async throws {
        let session = try session()
        let shop = Shop()
        await shop.start()
        XCTAssertEqual(shop.access, .new)
        let trial = await shop.startTrial(in: window)
        XCTAssertTrue(trial)
        guard case .trial(let end) = shop.access else { return XCTFail("no trial") }
        XCTAssertEqual(end.timeIntervalSinceNow, 7 * 86_400, accuracy: 60)
        XCTAssertEqual(shop.price, "$1.99")
        // A new launch finds the running trial, without storing anything itself.
        let again = Shop()
        await again.start()
        XCTAssertEqual(again.access, shop.access)
        let paid = await shop.payOnce(in: window)
        XCTAssertTrue(paid)
        XCTAssertEqual(shop.access, .owned)
        // Refunded: back to the trial.
        for transaction in session.allTransactions() where transaction.productIdentifier == Shop.unlockID {
            try session.refundTransaction(identifier: transaction.identifier)
        }
        try await Task.sleep(nanoseconds: 1_500_000_000)
        await shop.refresh()
        guard case .trial = shop.access else { return XCTFail("refund kept the app open") }
    }

    func testFailedPurchase() async throws {
        let session = try session()
        let shop = Shop()
        await shop.start()
        session.failTransactionsEnabled = true
        let paid = await shop.payOnce(in: window)
        XCTAssertFalse(paid)
        XCTAssertEqual(shop.activity, .message("The purchase didn’t go through. Try again."))
        session.failTransactionsEnabled = false
        let second = await shop.payOnce(in: window)
        XCTAssertTrue(second)
        XCTAssertEqual(shop.activity, .idle)
    }

    func testAskToBuyWaitsForApproval() async throws {
        let session = try session()
        session.askToBuyEnabled = true
        let shop = Shop()
        await shop.start()
        let paid = await shop.payOnce(in: window)
        XCTAssertFalse(paid)
        XCTAssertFalse(shop.access.isOpen)
        let waiting = try XCTUnwrap(session.allTransactions().first)
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        for _ in 0..<50 where shop.access != .owned { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertEqual(shop.access, .owned)
    }

    func testAccessOverTime() {
        let start = Date(timeIntervalSince1970: 0), day = 86_400.0
        func at(_ days: Double, owned: Bool = false) -> Shop.Access { Shop.access(trialStart: start, owned: owned, now: start.addingTimeInterval(days * day)) }
        XCTAssertEqual(at(0), .trial(until: start.addingTimeInterval(7 * day)))
        XCTAssertTrue(at(6.99).isOpen)
        XCTAssertEqual(at(7), .ended)
        XCTAssertEqual(at(100, owned: true), .owned)
        XCTAssertEqual(Shop.access(trialStart: nil, owned: false, now: start), .new)
        let end = start.addingTimeInterval(7 * day)
        XCTAssertNil(Shop.reminder(until: end, now: start.addingTimeInterval(4.9 * day)))
        XCTAssertEqual(Shop.reminder(until: end, now: start.addingTimeInterval(5.1 * day)), "1 day left")
        XCTAssertEqual(Shop.reminder(until: end, now: start.addingTimeInterval(6.1 * day)), "Last day")
        XCTAssertNil(Shop.reminder(until: end, now: end))
    }

    // MARK: Backup

    private func store() throws -> (ClipboardStore, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return (ClipboardStore(directory: folder, limit: nil, retentionDays: nil), folder)
    }

    private func copy(_ text: String, to store: ClipboardStore) async throws {
        let board = NSPasteboard(name: .init("clipurr.tests.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString(text, forType: .string)
        let capture = try XCTUnwrap(ClipboardCapture.capture(from: board))
        _ = await store.record(capture, sourceApp: ("com.apple.Notes", "Notes"))
    }

    func testBackupMovesEverythingToANewMac() async throws {
        let (old, folder) = try store()
        for text in ["one", "two", "three"] { try await copy(text, to: old) }
        old.togglePin(try XCTUnwrap(old.items.last).id)
        let file = folder.appendingPathComponent("b.clipurr")
        try await old.writeBackup(to: file)
        let (new, _) = try store()
        try await copy("two", to: new)
        try await new.addBackup(from: file)
        XCTAssertEqual(Set(new.items.compactMap(\.textPreview)), ["one", "two", "three"])
        XCTAssertEqual(new.items.count, 3, "a clip that is there already isn't doubled")
        XCTAssertEqual(new.items.filter(\.isPinned).map(\.textPreview), ["one"])
        for item in new.items {
            let payload = await new.payload(for: item)
            XCTAssertEqual(payload?.entries.contains { $0.data == Data((item.textPreview ?? "").utf8) }, true)
        }
        try await new.addBackup(from: file)
        XCTAssertEqual(new.items.count, 3)
    }

    func testDamagedBackupChangesNothing() async throws {
        let (old, folder) = try store()
        for text in ["one", "two"] { try await copy(text, to: old) }
        let file = folder.appendingPathComponent("b.clipurr")
        try await old.writeBackup(to: file)
        let whole = try Data(contentsOf: file)
        let (new, _) = try store()
        let center = BackupCenter(store: new, settings: .shared)
        var huge = whole
        huge.replaceSubrange(17..<25, with: [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
        for bad in [Data("not a backup".utf8), Data(), whole.dropLast(5), huge] {
            try Data(bad).write(to: file)
            await center.restore(from: file)
            XCTAssertEqual(center.state, .cannotOpen)
            XCTAssertTrue(new.items.isEmpty)
        }
        try whole.write(to: file)
        await center.restore(from: file)
        XCTAssertEqual(center.state, .done)
        XCTAssertEqual(new.items.count, 2)
    }

    // MARK: Words in pictures

    /// A picture with lettering, like a screenshot would have.
    private func picture(_ lines: [String]) -> Data {
        let image = NSImage(size: NSSize(width: 900, height: 420), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            for (row, line) in lines.enumerated() {
                line.draw(at: NSPoint(x: 40, y: 320 - row * 80), withAttributes: [.font: NSFont.systemFont(ofSize: 36), .foregroundColor: NSColor.black])
            }
            return true
        }
        return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    }

    private func record(picture data: Data, in store: ClipboardStore) async throws -> ClipboardItem {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setData(data, forType: .png)
        let capture = try XCTUnwrap(ClipboardCapture.capture(from: board))
        let item = await store.record(capture, sourceApp: ("com.apple.Preview", "Preview"))
        return try XCTUnwrap(item)
    }

    func testWordsInPicturesCanBeSearched() async throws {
        let (store, folder) = try store()
        var allowed = false
        let reader = PictureText(store: store) { allowed }
        let words = try await record(picture: picture(["Invoice number 48213", "Blue Harbour Cafe"]), in: store)
        let blank = try await record(picture: picture([]), in: store)
        try await copy("plain text", to: store)
        try await Task.sleep(nanoseconds: 900_000_000)
        XCTAssertNil(store.items.first { $0.id == words.id }?.pictureText, "turned off, nothing is read")
        allowed = true
        reader.readNext()
        for _ in 0..<200 where store.items.contains(where: { $0.pictureText == nil && $0.type == .image }) { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertEqual(store.searchItems(query: "harbour", category: nil).map(\.id), [words.id])
        XCTAssertEqual(store.searchItems(query: "48213", category: .image).map(\.id), [words.id])
        XCTAssertEqual(store.items.first { $0.id == blank.id }?.pictureText, "")
        XCTAssertNil(store.items.first { $0.type == .text }?.pictureText)
        // Kept after a restart, and in a backup.
        await store.flushAsync()
        let again = ClipboardStore(directory: folder, limit: nil, retentionDays: nil)
        await again.load()
        XCTAssertEqual(again.searchItems(query: "harbour", category: nil).count, 1)
        let file = folder.appendingPathComponent("b.clipurr")
        try await store.writeBackup(to: file)
        let (other, _) = try self.store()
        try await other.addBackup(from: file)
        XCTAssertEqual(other.searchItems(query: "harbour", category: nil).count, 1)
    }

    func testPictureFilesAreRead() async throws {
        let (_, folder) = try store()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Screenshot.png")
        try picture(["Platform nine"]).write(to: file)
        XCTAssertEqual(PictureText.text(in: PasteboardPayload(fileUrls: [file], entries: [])), "Platform nine")
        let gone = folder.appendingPathComponent("gone.png")
        XCTAssertNil(PictureText.text(in: PasteboardPayload(fileUrls: [gone], entries: [])))
    }

    /// Saved straight to Pictures › Clipurr, or moved there from the chosen
    /// folder: either way it's kept, and shows up once.
    func testScreenshotsGoToTheDefaultFolder() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CLIPS_BOARD"] == nil, "would use the real clipboard")
        let pictures = try XCTUnwrap(ScreenshotFolder.pictures)
        let shots = ScreenshotFolder.shared
        let before = (shots.url, shots.keep)
        let (store, folder) = try store()
        let desktop = folder.appendingPathComponent("desktop")
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
        let monitor = ClipboardMonitor()
        defer { withExtendedLifetime(monitor) {} }
        let service = CaptureService(store: store, monitor: monitor)
        let names = ["Screenshot clipurr-test-\(UUID().uuidString).png", "Screenshot clipurr-test-\(UUID().uuidString).png"]
        defer {
            service.stop()
            shots.url = before.0
            for name in names { try? FileManager.default.removeItem(at: pictures.appendingPathComponent(name)) }
        }
        try XCTSkipUnless(before.1 == pictures, "another folder was chosen")

        shots.url = nil
        service.start()
        XCTAssertTrue(FileManager.default.fileExists(atPath: pictures.path))
        try picture(["One"]).write(to: pictures.appendingPathComponent(names[0]))
        try await Task.sleep(nanoseconds: 4_000_000_000)
        XCTAssertEqual(store.items.count, 1)

        shots.url = desktop
        service.rescan()
        try picture(["Two"]).write(to: desktop.appendingPathComponent(names[1]))
        try await Task.sleep(nanoseconds: 5_000_000_000)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pictures.appendingPathComponent(names[1]).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: desktop.appendingPathComponent(names[1]).path))
    }

    func testFolderGetsTheAppIcon() throws {
        let (_, folder) = try store()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertTrue(ScreenshotFolder.isEmpty(folder))
        XCTAssertTrue(ScreenshotFolder.addIcon(to: folder))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Icon\r").path))
        XCTAssertTrue(ScreenshotFolder.isEmpty(folder), "the hidden icon file doesn't count")
        XCTAssertFalse(ScreenshotFolder.addIcon(to: folder), "an icon that's there is kept")
        try Data([1]).write(to: folder.appendingPathComponent("note.txt"))
        XCTAssertFalse(ScreenshotFolder.isEmpty(folder))
    }

    // MARK: Guide

    private final class FakeMac { var saves = false, pastes = false, folder = false, open = false }

    private func guide(_ fake: FakeMac) -> StoreGuide {
        var mac = StoreGuide.Mac()
        mac.savesClips = { fake.saves }
        mac.mayPaste = { fake.pastes }
        mac.hasFolder = { fake.folder }
        mac.isOpen = { fake.open }
        mac.needsTrial = { !fake.open }
        mac.tick = 0.02
        return StoreGuide(mac: mac)
    }

    func testGuideFromStartToEnd() async throws {
        let chosen = Edition.wantsPasting
        defer { Edition.wantsPasting = chosen }
        let fake = FakeMac(), guide = guide(fake)
        XCTAssertEqual(guide.steps, StoreGuide.Step.allCases)
        XCTAssertNil(guide.wantsPasting, "nothing is chosen for the user")
        guide.next(); guide.next()
        XCTAssertEqual(guide.step, .clipboard)
        fake.saves = true
        guide.refresh()
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(guide.step, .paste)
        guide.choosePasting(true)
        XCTAssertTrue(guide.isSkippable)
        fake.pastes = true
        guide.refresh()
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(guide.step, .screenshots)
        guide.next()
        for move in [StoreGuide.Move.copy, .open, .pick] { guide.advance(from: move) }
        XCTAssertEqual(guide.move, .landed)
        guide.next(); guide.next()
        XCTAssertEqual(guide.step, .trial)
        var starts = 0
        guide.onStartTrial = { starts += 1 }
        guide.go(to: .end)
        XCTAssertEqual(guide.step, .trial, "the last page waits for the trial")
        guide.next()
        XCTAssertEqual(starts, 1)
        fake.open = true
        guide.next()
        XCTAssertEqual(guide.step, .end)
        var finished = false
        guide.onFinish = { finished = true }
        guide.next()
        XCTAssertTrue(finished)
    }

    /// macOS may not tell a running app about the permission, so after a while
    /// the page offers to restart. Coming back to the page starts over.
    func testGuideOffersToRestart() {
        let chosen = Edition.wantsPasting
        defer { Edition.wantsPasting = chosen }
        var late = StoreGuide.Mac()
        late.mayPaste = { false }
        late.savesClips = { true }
        late.patience = 0
        let guide = StoreGuide(mac: late)
        guide.go(to: .paste)
        guide.choosePasting(true)
        guide.refresh()
        XCTAssertFalse(guide.isTakingLong, "System Settings wasn't opened yet")
        guide.openPasting()
        guide.refresh()
        XCTAssertTrue(guide.isTakingLong)
        guide.go(to: .paste)
        guide.refresh()
        XCTAssertFalse(guide.isTakingLong)
    }

    func testOwnFolderIsNotWhereScreenshotsStart() throws {
        let own = try XCTUnwrap(ScreenshotFolder.pictures)
        XCTAssertTrue(ScreenshotFolder.isOwn(own))
        XCTAssertTrue(ScreenshotFolder.isOwn(URL(fileURLWithPath: own.path + "/")))
        XCTAssertFalse(ScreenshotFolder.isOwn(own.deletingLastPathComponent()))
    }

    func testGuideSkipsWhatIsDone() {
        let fake = FakeMac()
        fake.saves = true
        fake.open = true
        XCTAssertFalse(guide(fake).steps.contains(.clipboard))
        XCTAssertFalse(guide(fake).steps.contains(.trial))
    }

    func testPressingVIsAnExtraMove() {
        let chosen = Edition.wantsPasting
        defer { Edition.wantsPasting = chosen }
        let guide = guide(FakeMac())
        guide.choosePasting(false)
        guide.go(to: .tryIt)
        guide.advance(from: .press)
        XCTAssertEqual(guide.move, .copy, "moves can't be skipped")
        for move in [StoreGuide.Move.copy, .open, .pick] { guide.advance(from: move) }
        XCTAssertEqual(guide.move, .press)
    }

    // MARK: Private mode

    func testPrivateModeCountdown() {
        let now = Date()
        XCTAssertEqual(PrivateMode.left(now.addingTimeInterval(42 * 60 + 18), at: now), "42:18")
        XCTAssertEqual(PrivateMode.left(now.addingTimeInterval(-5), at: now), "0:00")
        XCTAssertNil(PrivateMode.left(.distantFuture, at: now))
        XCTAssertNil(PrivateMode.left(nil, at: now))
    }
}
