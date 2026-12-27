import Foundation

/// The cat's moods. Each has its own artwork and motion.
enum CatPose: String, CaseIterable, Codable, Identifiable, Sendable {
    case stretch, play, wash, loaf, drowsy, sleep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stretch: return "Stretching"
        case .play: return "Playful"
        case .wash: return "Washing"
        case .loaf: return "Relaxing"
        case .drowsy: return "Drowsy"
        case .sleep: return "Sleeping"
        }
    }
}

/// What decides the cat's mood.
enum CatMode: String, CaseIterable, Sendable {
    /// A new mood each time the panel opens.
    case random
    /// The cat clock.
    case clock
    /// Always the same one.
    case fixed
}

/// The weighted draw behind `CatMode.random`: sleepy about half the time.
enum CatMoods {
    static let sleepy: Set<CatPose> = [.sleep, .drowsy, .loaf]

    static func weight(_ pose: CatPose) -> Int {
        switch pose {
        case .sleep, .drowsy, .loaf: return 26
        case .wash: return 13
        case .stretch: return 12
        case .play: return 8
        }
    }

    /// Never the same mood twice in a row, nor more than two sleepy ones, so
    /// a livelier mood turns up at least every third time.
    /// `recent` is oldest first.
    static func next<R: RandomNumberGenerator>(after recent: [CatPose], using rng: inout R) -> CatPose {
        let lastTwo = recent.suffix(2)
        let wakeUp = lastTwo.count == 2 && lastTwo.allSatisfy(sleepy.contains)
        let poses = CatPose.allCases.filter { $0 != recent.last && !(wakeUp && sleepy.contains($0)) }
        var ticket = Int.random(in: 0..<poses.map(weight).reduce(0, +), using: &rng)
        for pose in poses {
            ticket -= weight(pose)
            if ticket < 0 { return pose }
        }
        return .sleep
    }
}

/// A mood and the minute after midnight it starts; it lasts until the next one.
struct CatSlot: Codable, Identifiable, Equatable, Sendable {
    var id: Int
    var at: Int
    var pose: CatPose
}

/// Pure time-of-day logic behind the cat clock.
enum CatClock {
    static let minutesPerDay = 1440

    static let defaultSlots: [CatSlot] = [
        CatSlot(id: 0, at: 8 * 60, pose: .stretch),
        CatSlot(id: 1, at: 12 * 60, pose: .play),
        CatSlot(id: 2, at: 15 * 60, pose: .wash),
        CatSlot(id: 3, at: 18 * 60, pose: .loaf),
        CatSlot(id: 4, at: 21 * 60, pose: .drowsy),
        CatSlot(id: 5, at: 0, pose: .sleep)
    ]

    static func minute(of date: Date = Date(), calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// The slot that is on at `minute`: the last one that has started, or —
    /// before the day's first slot — yesterday's last.
    static func current(in slots: [CatSlot], at minute: Int) -> CatSlot? {
        let ordered = slots.sorted { $0.at < $1.at }
        return ordered.last { $0.at <= minute } ?? ordered.last
    }

    struct Segment: Equatable {
        var start: Int
        var end: Int
        var slot: CatSlot
    }

    /// The day split into consecutive segments covering 0..<1440.
    static func segments(for slots: [CatSlot]) -> [Segment] {
        let ordered = slots.sorted { $0.at < $1.at }
        guard let first = ordered.first, let last = ordered.last else { return [] }
        var result: [Segment] = []
        if first.at > 0 { result.append(Segment(start: 0, end: first.at, slot: last)) }
        for (i, slot) in ordered.enumerated() {
            let end = i + 1 < ordered.count ? ordered[i + 1].at : minutesPerDay
            if end > slot.at { result.append(Segment(start: slot.at, end: end, slot: slot)) }
        }
        return result
    }

    /// Display order: the day starts at 5 AM, so late-night slots come last.
    static func displayOrder(_ slots: [CatSlot]) -> [CatSlot] {
        slots.sorted { ($0.at - 300 + minutesPerDay) % minutesPerDay < ($1.at - 300 + minutesPerDay) % minutesPerDay }
    }

    /// Adds a slot in the middle of the day's longest stretch, so it never
    /// lands on top of an existing one.
    static func adding(to slots: [CatSlot]) -> (slots: [CatSlot], added: CatSlot) {
        let ordered = slots.sorted { $0.at < $1.at }
        var start = 0, length = 0
        for (i, slot) in ordered.enumerated() {
            let next = i + 1 < ordered.count ? ordered[i + 1].at : ordered[0].at + minutesPerDay
            if next - slot.at > length { (start, length) = (slot.at, next - slot.at) }
        }
        let at = (start + length / 2) % minutesPerDay
        let added = CatSlot(id: (slots.map(\.id).max() ?? -1) + 1, at: at, pose: .play)
        return (displayOrder(slots + [added]), added)
    }
}
