import Foundation

/// Tasks follow local calendar time. Countdown timers keep the original instant.
struct StepAlert: Codable, Equatable {
    let id: String
    let stamp: String
    let title: String
    let step: String
    let date: String?
    let minute: Int?
    let at: Double

    var identifier: String { "step/\(id)/\(stamp)" }
    var localTime: DateComponents? {
        guard let date, let minute, (0..<1440).contains(minute),
              stamp == "\(date)@\(minute)" else { return nil }
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]),
              (1...31).contains(parts[2]) else { return nil }
        var partsDate = DateComponents()
        partsDate.calendar = Calendar(identifier: .gregorian)
        partsDate.year = parts[0]
        partsDate.month = parts[1]
        partsDate.day = parts[2]
        partsDate.hour = minute / 60
        partsDate.minute = minute % 60
        partsDate.second = 0
        return partsDate
    }

    func fireDate() -> Date? {
        if date != nil { return localTime?.date }
        guard stamp.hasPrefix("timer@"), at > 0, at.isFinite else { return nil }
        return Date(timeIntervalSince1970: at / 1000)
    }
}

struct WidgetStepItem: Codable, Equatable {
    let i: Int
    let name: String
    let tiny: String?
}

struct WidgetCard: Codable, Equatable {
    let date: String
    let count: Int
    let id: String
    let title: String
    let step: String
    let label: String
    let stepIndex: Int
    let stepLevel: Int
    let totalSteps: Int
    let canDone: Bool
    let skin: String
    let queue: [WidgetStepItem]

    static func placeholder(skin: String = "skylight") -> WidgetCard {
        WidgetCard(
            date: LocalStore.todayString(),
            count: 0,
            id: "",
            title: "从一件小事开始",
            step: "打开小步，挑一个想做的动作。",
            label: "小步 · 清透",
            stepIndex: 0,
            stepLevel: 0,
            totalSteps: 0,
            canDone: false,
            skin: skin,
            queue: []
        )
    }
}

struct Timeline {
    static let capacity = 60
    let pending: [StepAlert]
    let limited: Bool
    let active: Set<String>

    init(_ alerts: [StepAlert], now: Date = Date()) {
        var distinct = Set<String>()
        var upcoming: [(StepAlert, Date)] = []
        let startOfDay = Calendar.current.startOfDay(for: now)
        for item in alerts {
            guard let time = item.fireDate(), !item.id.isEmpty, !item.stamp.isEmpty,
                  time >= startOfDay || (item.date == nil && time > now.addingTimeInterval(-3600)),
                  distinct.insert(item.identifier).inserted else { continue }
            if time > now { upcoming.append((item, time)) }
        }
        upcoming.sort { $0.1 == $1.1 ? $0.0.identifier < $1.0.identifier : $0.1 < $1.1 }
        pending = upcoming.prefix(Self.capacity).map { $0.0 }
        active = distinct
        limited = upcoming.count > Self.capacity
    }
}
