import XCTest
@testable import ClipyKit

/// Logic introduced with the version 2 interface: the cat clock, panel
/// geometry, ages, pin order and the new settings.
@MainActor
final class RedesignTests: XCTestCase {

    // MARK: Cat clock

    func testCatFollowsDefaultClock() {
        func pose(_ h: Int, _ m: Int = 0) -> CatPose? {
            CatClock.current(in: CatClock.defaultSlots, at: h * 60 + m)?.pose
        }
        XCTAssertEqual(pose(0), .sleep)
        XCTAssertEqual(pose(7, 59), .sleep)
        XCTAssertEqual(pose(8), .stretch)
        XCTAssertEqual(pose(12), .play)
        XCTAssertEqual(pose(15), .wash)
        XCTAssertEqual(pose(18), .loaf)
        XCTAssertEqual(pose(23, 59), .drowsy)
    }

    func testCatClockWrapsPastMidnight() {
        let slots = [CatSlot(id: 0, at: 600, pose: .play), CatSlot(id: 1, at: 1200, pose: .sleep)]
        XCTAssertEqual(CatClock.current(in: slots, at: 30)?.pose, .sleep)
        XCTAssertNil(CatClock.current(in: [], at: 30))
        let segments = CatClock.segments(for: slots)
        XCTAssertEqual(segments.map(\.start), [0, 600, 1200])
        XCTAssertEqual(segments.last?.end, CatClock.minutesPerDay)
    }

    func testAddedSlotNeverLandsOnAnother() {
        var slots = CatClock.defaultSlots
        for _ in 0..<8 { slots = CatClock.adding(to: slots).slots }
        XCTAssertEqual(slots.count, 14)
        XCTAssertEqual(Set(slots.map(\.at)).count, 14)
        XCTAssertEqual(Set(slots.map(\.id)).count, 14)
    }

    func testEveryCatPoseHasArtwork() {
        for pose in CatPose.allCases {
            XCTAssertFalse((CatArtwork.markup[pose] ?? "").isEmpty, "\(pose)")
        }
    }

    // MARK: Panel geometry

    func testPanelHugsContentAndStopsGrowing() {
        func h(_ n: Int, banner: Bool = false) -> CGFloat {
            PanelLayout.height(itemCount: n, columns: 4, showsBanner: banner)
        }
        XCTAssertEqual(h(1), h(4))
        XCTAssertGreaterThan(h(5), h(4))
        XCTAssertEqual(h(40), h(4000))
        XCTAssertEqual(h(4, banner: true) - h(4), PanelLayout.bannerHeight + 10)
    }

    // MARK: Tiles

    func testShortAges() {
        let now = Date()
        func age(_ s: TimeInterval) -> String { Formatters.shortAge(from: now.addingTimeInterval(-s), reference: now) }
        XCTAssertEqual(age(5), "now")
        XCTAssertEqual(age(-5), "now", "clock moved back")
        XCTAssertEqual(age(120), "2 min")
        XCTAssertEqual(age(7200), "2 hr")
    }

    func testTabsListTheTypesTheyCover() {
        XCTAssertTrue(ClipboardContentType.image.includes(.screenshot))
        XCTAssertTrue(ClipboardContentType.image.includes(.image))
        XCTAssertFalse(ClipboardContentType.image.includes(.files))
        XCTAssertTrue(ClipboardContentType.text.includes(.richText))
        XCTAssertFalse(ClipboardContentType.screenshot.includes(.image))
    }

    // MARK: Pins & settings

    func testPinningKeepsTheOrderAndFillsThePinnedTab() async {
        let store = await TestSupport.makeStore()
        for text in ["one", "two", "three"] { await store.record(TestSupport.textCapture(text), sourceApp: nil) }
        let monitor = ClipboardMonitor()
        let model = ClipboardPanelViewModel(
            store: store,
            pasteService: PasteService(store: store, monitor: monitor, appTracker: ActiveApplicationTracker()))
        XCTAssertEqual(model.visibleItems.map(\.textPreview), ["three", "two", "one"])
        model.selectedIndex = 2
        model.togglePin(item: model.visibleItems[2])
        XCTAssertEqual(model.visibleItems.map(\.textPreview), ["three", "two", "one"])
        XCTAssertEqual(model.selectedItem?.textPreview, "one")
        model.togglePin(item: model.visibleItems[0])

        await store.record(TestSupport.textCapture("four"), sourceApp: nil)
        model.recompute()
        XCTAssertEqual(model.visibleItems.first?.textPreview, "four")

        model.filter = .pinned
        XCTAssertEqual(model.visibleItems.map(\.textPreview), ["three", "one"])
        model.query = "on"
        XCTAssertEqual(model.visibleItems.map(\.textPreview), ["one"])
        model.query = ""
        model.togglePin(item: model.visibleItems[0])
        XCTAssertEqual(model.visibleItems.map(\.textPreview), ["one"])
        XCTAssertEqual(model.selectedItem?.textPreview, "one")

        model.prepareForShowing()
        XCTAssertEqual(model.filter, .all)
        XCTAssertEqual(model.visibleItems.count, 4)
    }

    func testRandomCatIsVaried() {
        struct Seeded: RandomNumberGenerator { // SplitMix64
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9E3779B97F4A7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
                z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
                return z ^ (z >> 31)
            }
        }
        var rng = Seeded(state: 7)
        var counts: [CatPose: Int] = [:]
        var recent: [CatPose] = []
        for _ in 0..<20_000 {
            let pose = CatMoods.next(after: recent, using: &rng)
            XCTAssertNotEqual(pose, recent.last)
            recent = recent.suffix(2) + [pose]
            XCTAssertFalse(recent.count == 3 && recent.allSatisfy(CatMoods.sleepy.contains), "three sleepy in a row")
            counts[pose, default: 0] += 1
        }
        func share(_ pose: CatPose) -> Double { Double(counts[pose] ?? 0) / 20_000 }
        let sleepy = [share(.sleep), share(.drowsy), share(.loaf)]
        XCTAssertTrue(sleepy.min()! > share(.wash))
        XCTAssertTrue(share(.wash) > share(.stretch))
        XCTAssertTrue(share(.stretch) > share(.play))
        XCTAssertTrue((0.45...0.6).contains(sleepy.reduce(0, +)))
        XCTAssertTrue((0.07...0.14).contains(share(.play)))
        print("random cat shares:", counts.mapValues { $0 / 200 })
    }

    func testCatSettingsPersist() {
        let name = "clipy-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let a = SettingsStore(defaults: defaults)
        XCTAssertTrue(a.showCat)
        XCTAssertEqual(a.catSlots, CatClock.defaultSlots)
        a.showCat = false
        a.catCoat = .cream
        XCTAssertEqual(a.catMode, .random, "random is the default")
        a.catMode = .fixed
        a.catFixedPose = .wash
        a.catSlots = [CatSlot(id: 3, at: 90, pose: .play)]
        let b = SettingsStore(defaults: defaults)
        XCTAssertFalse(b.showCat)
        XCTAssertEqual(b.catCoat, .cream)
        XCTAssertEqual(b.catPose(), .wash)
        XCTAssertEqual(b.catSlots, a.catSlots)
    }

    static let suite = TestSuite("RedesignTests", instance: RedesignTests.self) { t in
        [
        ("testCatFollowsDefaultClock", { t.testCatFollowsDefaultClock() }),
        ("testCatClockWrapsPastMidnight", { t.testCatClockWrapsPastMidnight() }),
        ("testAddedSlotNeverLandsOnAnother", { t.testAddedSlotNeverLandsOnAnother() }),
        ("testEveryCatPoseHasArtwork", { t.testEveryCatPoseHasArtwork() }),
        ("testPanelHugsContentAndStopsGrowing", { t.testPanelHugsContentAndStopsGrowing() }),
        ("testTabsListTheTypesTheyCover", { t.testTabsListTheTypesTheyCover() }),
        ("testShortAges", { t.testShortAges() }),
        ("testPinningKeepsTheOrderAndFillsThePinnedTab", { await t.testPinningKeepsTheOrderAndFillsThePinnedTab() }),
        ("testRandomCatIsVaried", { t.testRandomCatIsVaried() }),
        ("testCatSettingsPersist", { t.testCatSettingsPersist() })
        ]
    }
}
