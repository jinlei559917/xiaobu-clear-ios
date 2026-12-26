import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Shared serialized store for both main app and WidgetKit extension (App Group with fallback).
final class LocalStore {
    static let shared = LocalStore()
    static let appGroupId = "group.app.xiaobu.clear"
    private let rootOverride: URL?
    init(root: URL? = nil) { rootOverride = root }
    private let queue = DispatchQueue(label: "app.xiaobu.clear.storage", qos: .userInitiated)
    private enum Failure: Error { case invalid }

    struct Snapshot {
        let seed: String
        let skin: String
        let alerts: [StepAlert]
        let card: WidgetCard
        let modifiedAt: Date?
    }

    static func todayString(_ date: Date = Date()) -> String {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    static func resolveSkin(_ prefs: [String: Any]?) -> String {
        guard let prefs else { return "skylight" }
        if (prefs["theme"] as? String) == "dark" { return "dark" }
        if let tone = prefs["tone"] as? String, ["skylight", "warm", "seaglass"].contains(tone) {
            return tone
        }
        let skin = prefs["skin"] as? String ?? "skylight"
        if ["dark", "night", "magic"].contains(skin) { return "dark" }
        if ["warm", "gold", "blossom"].contains(skin) { return "warm" }
        if ["seaglass", "coast", "pine"].contains(skin) { return "seaglass" }
        return "skylight"
    }

    private func recordURL() throws -> URL {
        let manager = FileManager.default
        let baseRoot: URL
        if let rootOverride {
            baseRoot = rootOverride
        } else if let groupURL = manager.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupId) {
            baseRoot = groupURL
        } else {
            baseRoot = try manager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        }
        var storage = baseRoot.appendingPathComponent("Daybook", isDirectory: true)
        try manager.createDirectory(at: storage, withIntermediateDirectories: true)
        #if os(iOS)
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try? storage.setResourceValues(options)
        #endif
        return storage.appendingPathComponent("record.json")
    }

    private func parseCard(_ rawCard: [String: Any]?, skin: String, alerts: [StepAlert]) -> WidgetCard {
        let today = Self.todayString()
        if let c = rawCard, (c["date"] as? String) == today {
            let queueItems: [WidgetStepItem] = (c["queue"] as? [[String: Any]] ?? []).compactMap { item in
                guard let idx = item["i"] as? Int, let name = item["name"] as? String else { return nil }
                return WidgetStepItem(i: idx, name: name, tiny: item["tiny"] as? String)
            }
            return WidgetCard(
                date: today,
                count: c["count"] as? Int ?? 0,
                id: c["id"] as? String ?? "",
                title: c["title"] as? String ?? "从一件小事开始",
                step: c["step"] as? String ?? "打开小步，挑一个想做的动作。",
                label: c["label"] as? String ?? "小步 · 清透",
                stepIndex: c["stepIndex"] as? Int ?? 0,
                stepLevel: c["stepLevel"] as? Int ?? 0,
                totalSteps: c["totalSteps"] as? Int ?? 0,
                canDone: (c["canDone"] as? Bool ?? false) && !(c["id"] as? String ?? "").isEmpty,
                skin: skin,
                queue: queueItems
            )
        }
        if let first = alerts.first(where: { $0.date == today }), let minute = first.minute {
            return WidgetCard(
                date: today,
                count: 0,
                id: first.id,
                title: first.title,
                step: first.step,
                label: String(format: "今天 %02d:%02d", minute / 60, minute % 60),
                stepIndex: 0,
                stepLevel: 0,
                totalSteps: 1,
                canDone: false,
                skin: skin,
                queue: []
            )
        }
        return WidgetCard.placeholder(skin: skin)
    }

    private func unpack(_ data: Data) throws -> (Data, String, [StepAlert], WidgetCard) {
        guard data.count <= 32_000_000,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let state = object["state"] as? [String: Any],
              let prefs = state["prefs"] as? [String: Any],
              state["v"] as? Int == 1, state["mine"] is [Any],
              let alertsObj = object["alerts"] as? [Any] else { throw Failure.invalid }
        let raw = try JSONSerialization.data(withJSONObject: state, options: [.withoutEscapingSlashes])
        let schedule = try JSONSerialization.data(withJSONObject: alertsObj)
        let skin = Self.resolveSkin(prefs)
        let alerts = try JSONDecoder().decode([StepAlert].self, from: schedule)
        let card = parseCard(object["card"] as? [String: Any], skin: skin, alerts: alerts)
        return (raw, skin, alerts, card)
    }

    func readSync() -> Snapshot {
        do {
            let url = try recordURL()
            if FileManager.default.fileExists(atPath: url.path) {
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let modified = attrs?[.modificationDate] as? Date
                let (stateData, skin, alerts, card) = try unpack(Data(contentsOf: url))
                return Snapshot(
                    seed: stateData.base64EncodedString(),
                    skin: skin,
                    alerts: alerts,
                    card: card,
                    modifiedAt: modified
                )
            }
            return Snapshot(seed: "", skin: "skylight", alerts: [], card: .placeholder(), modifiedAt: nil)
        } catch {
            return Snapshot(seed: "!", skin: "skylight", alerts: [], card: .placeholder(), modifiedAt: nil)
        }
    }

    func read(_ result: @escaping (Snapshot) -> Void) {
        queue.async {
            let snapshot = self.readSync()
            DispatchQueue.main.async { result(snapshot) }
        }
    }

    func write(_ message: Data, completion: @escaping ((String, [StepAlert])?) -> Void) {
        queue.async {
            do {
                let (_, skin, alerts, _) = try self.unpack(message)
                let url = try self.recordURL()
                #if os(iOS)
                try message.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                #else
                try message.write(to: url, options: [.atomic])
                #endif
                #if canImport(WidgetKit)
                WidgetCenter.shared.reloadAllTimelines()
                #endif
                DispatchQueue.main.async { completion((skin, alerts)) }
            } catch {
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    /// Atomic one-tap completion from WidgetKit (or notification action) keeping strict v:1 schema.
    @discardableResult
    func completeWidgetStepSync(expectedId: String, expectedStepIndex: Int, expectedStepLevel: Int = 0) -> Bool {
        queue.sync {
            guard !expectedId.isEmpty else { return false }
            do {
                let url = try recordURL()
                guard FileManager.default.fileExists(atPath: url.path) else { return false }
                let rawData = try Data(contentsOf: url)
                guard var root = try JSONSerialization.jsonObject(with: rawData) as? [String: Any],
                      var state = root["state"] as? [String: Any],
                      var card = root["card"] as? [String: Any],
                      (card["canDone"] as? Bool) == true,
                      (card["id"] as? String) == expectedId else { return false }
                if expectedStepIndex >= 0, (card["stepIndex"] as? Int) != expectedStepIndex { return false }
                if expectedStepLevel >= 0, (card["stepLevel"] as? Int ?? 0) != expectedStepLevel { return false }

                var progressMap = state["progress"] as? [String: Any] ?? [:]
                var p = progressMap[expectedId] as? [String: Any] ?? [
                    "at": max(0, expectedStepIndex),
                    "level": max(0, expectedStepLevel),
                    "done": [Int](),
                    "finished": false
                ]
                if (p["finished"] as? Bool) == true { return false }

                if var mine = state["mine"] as? [[String: Any]] {
                    for idx in mine.indices {
                        if (mine[idx]["id"] as? String) == expectedId,
                           var plan = mine[idx]["plan"] as? [String: Any] {
                            if (plan["status"] as? String) == "skipped" {
                                card["canDone"] = false
                                root["card"] = card
                                let encoded = try JSONSerialization.data(withJSONObject: root, options: [.withoutEscapingSlashes])
                                try encoded.write(to: url, options: [.atomic])
                                #if canImport(WidgetKit)
                                WidgetCenter.shared.reloadAllTimelines()
                                #endif
                                return false
                            }
                            if (plan["status"] as? String) == "pending" {
                                plan["status"] = "started"
                                mine[idx]["plan"] = plan
                            }
                            break
                        }
                    }
                    state["mine"] = mine
                }

                let at = p["at"] as? Int ?? max(0, expectedStepIndex)
                let level = p["level"] as? Int ?? 0
                let taskName = card["title"] as? String ?? "小步"
                let stepName = card["step"] as? String ?? taskName
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                let logId = "u" + String(nowMs, radix: 36) + String(UInt32.random(in: 10000...9999999), radix: 36)
                let mem: [String: Any] = [
                    "id": logId,
                    "task": taskName,
                    "name": stepName,
                    "when": nowMs,
                    "note": "",
                    "small": level > 0
                ]
                var logList = state["log"] as? [[String: Any]] ?? []
                logList.insert(mem, at: 0)
                state["log"] = logList
                p.removeValue(forKey: "seconds")
                p.removeValue(forKey: "timer")

                let queueRaw = card["queue"] as? [[String: Any]] ?? []
                var nextQueue: [[String: Any]] = []
                var nextAt = -1
                var nextStepName = ""
                let totalSteps = max(1, card["totalSteps"] as? Int ?? 1)

                if level > 0 {
                    let nextLevel = level - 1
                    p["level"] = nextLevel
                    nextAt = at
                    nextQueue = queueRaw
                    var curName = stepName
                    var curTiny = "看一眼要用到的东西"
                    for q in queueRaw where (q["i"] as? Int) == at {
                        if let n = q["name"] as? String, !n.isEmpty { curName = n }
                        if let ty = q["tiny"] as? String, !ty.isEmpty { curTiny = ty }
                    }
                    nextStepName = nextLevel == 1 ? curTiny : curName
                } else {
                    var doneArr = p["done"] as? [Int] ?? []
                    if !doneArr.contains(at) { doneArr.append(at) }
                    p["done"] = doneArr
                    let doneSet = Set(doneArr)
                    for q in queueRaw {
                        guard let idx = q["i"] as? Int else { continue }
                        if !doneSet.contains(idx) {
                            nextQueue.append(q)
                            if nextAt < 0 && idx > at {
                                nextAt = idx
                                nextStepName = q["name"] as? String ?? ""
                            }
                        }
                    }
                    if nextAt < 0, let first = nextQueue.first, let idx = first["i"] as? Int {
                        nextAt = idx
                        nextStepName = first["name"] as? String ?? ""
                    }
                    if nextAt < 0 {
                        p["finished"] = true
                        var marks = state["marks"] as? [String: Any] ?? [:]
                        var mark = marks[expectedId] as? [String: Any] ?? [:]
                        mark["finished"] = logId
                        marks[expectedId] = mark
                        state["marks"] = marks
                    } else {
                        p["at"] = nextAt
                    }
                }
                progressMap[expectedId] = p
                state["progress"] = progressMap
                root["state"] = state

                let todayStr = Self.todayString()
                let baseCount = (card["date"] as? String) == todayStr ? (card["count"] as? Int ?? 0) : 0
                card["date"] = todayStr
                card["count"] = baseCount + 1
                card["queue"] = nextQueue
                if (p["finished"] as? Bool) == true {
                    card["canDone"] = false
                    card["stepLevel"] = 0
                    card["step"] = "本轮已完成，打开小步挑下一件小事。"
                    card["label"] = "小步 · 本轮完成"
                } else {
                    let curLv = p["level"] as? Int ?? 0
                    card["canDone"] = true
                    card["stepIndex"] = nextAt
                    card["stepLevel"] = curLv
                    card["step"] = nextStepName.isEmpty ? stepName : nextStepName
                    card["label"] = curLv > 0
                        ? "现在 · 第 \(nextAt + 1) 步 · 更小一步"
                        : "现在 · 第 \(nextAt + 1) / \(totalSteps) 步"
                }
                root["card"] = card

                if let alerts = root["alerts"] as? [[String: Any]] {
                    root["alerts"] = alerts.filter { ($0["id"] as? String) != expectedId }
                }

                let encoded = try JSONSerialization.data(withJSONObject: root, options: [.withoutEscapingSlashes])
                #if os(iOS)
                try encoded.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                #else
                try encoded.write(to: url, options: [.atomic])
                #endif
                #if canImport(WidgetKit)
                WidgetCenter.shared.reloadAllTimelines()
                #endif
                return true
            } catch {
                return false
            }
        }
    }

    /// Background notification action (snooze +10 min or skip) updating record atomically.
    @discardableResult
    func applyPlanActionSync(id: String, stamp: String, snooze: Bool) -> [StepAlert]? {
        queue.sync {
            guard !id.isEmpty else { return nil }
            do {
                let url = try recordURL()
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                let rawData = try Data(contentsOf: url)
                guard var root = try JSONSerialization.jsonObject(with: rawData) as? [String: Any],
                      var state = root["state"] as? [String: Any],
                      var mine = state["mine"] as? [[String: Any]] else { return nil }
                guard let idx = mine.firstIndex(where: { ($0["id"] as? String) == id }),
                      var plan = mine[idx]["plan"] as? [String: Any],
                      (plan["status"] as? String) == "pending" else { return nil }
                let curStamp = "\(plan["date"] as? String ?? "")@\(plan["start"] as? Int ?? -1)"
                if !stamp.isEmpty && stamp != curStamp { return nil }

                if snooze {
                    var target = Date().addingTimeInterval(600)
                    let cal = Calendar(identifier: .gregorian)
                    var c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: target)
                    if c.hour == 23 && c.minute == 59 {
                        target = target.addingTimeInterval(60)
                        c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: target)
                    }
                    let start = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                    let dur = max(1, (plan["end"] as? Int ?? (start + 15)) - (plan["start"] as? Int ?? start))
                    plan["date"] = Self.todayString(target)
                    plan["start"] = start
                    plan["end"] = min(1439, start + dur)
                    plan["status"] = "pending"
                } else {
                    plan["status"] = "skipped"
                }
                mine[idx]["plan"] = plan
                state["mine"] = mine

                if var marks = state["marks"] as? [String: Any],
                   var m = marks[id] as? [String: Any],
                   (!snooze || (plan["date"] as? String) != Self.todayString()) {
                    m.removeValue(forKey: "day")
                    marks[id] = m
                    state["marks"] = marks
                }
                root["state"] = state

                var nextAlerts: [[String: Any]] = []
                if let alerts = root["alerts"] as? [[String: Any]] {
                    for var a in alerts {
                        if (a["id"] as? String) == id, a["date"] != nil {
                            if snooze, let d = plan["date"] as? String, let s = plan["start"] as? Int {
                                a["date"] = d
                                a["minute"] = s
                                a["stamp"] = "\(d)@\(s)"
                                let parts = d.split(separator: "-").compactMap { Int($0) }
                                if parts.count == 3 {
                                    var comps = DateComponents()
                                    comps.calendar = Calendar(identifier: .gregorian)
                                    comps.year = parts[0]; comps.month = parts[1]; comps.day = parts[2]
                                    comps.hour = s / 60; comps.minute = s % 60; comps.second = 0
                                    if let fire = comps.date {
                                        a["at"] = fire.timeIntervalSince1970 * 1000
                                    }
                                }
                                nextAlerts.append(a)
                            }
                            continue
                        }
                        nextAlerts.append(a)
                    }
                }
                root["alerts"] = nextAlerts
                if var card = root["card"] as? [String: Any], (card["id"] as? String) == id {
                    card["canDone"] = false
                    if snooze, let s = plan["start"] as? Int, let d = plan["date"] as? String {
                        let prefix = d == Self.todayString() ? "今天 " : "明天 "
                        card["label"] = prefix + String(format: "%02d:%02d", s / 60, s % 60)
                    } else {
                        card["label"] = "小步 · 已跳过"
                        card["step"] = "这次先跳过，打开小步挑下一件小事。"
                    }
                    root["card"] = card
                }
                let encoded = try JSONSerialization.data(withJSONObject: root, options: [.withoutEscapingSlashes])
                #if os(iOS)
                try encoded.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                #else
                try encoded.write(to: url, options: [.atomic])
                #endif
                #if canImport(WidgetKit)
                WidgetCenter.shared.reloadAllTimelines()
                #endif
                let schedule = try JSONSerialization.data(withJSONObject: nextAlerts)
                return try JSONDecoder().decode([StepAlert].self, from: schedule)
            } catch {
                return nil
            }
        }
    }
}
