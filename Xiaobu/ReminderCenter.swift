import Foundation
import UserNotifications

/// Notification preferences stay device-local and support quick actions (Start / +10 min / Skip).
@MainActor
final class ReminderCenter {
    static let shared = ReminderCenter()
    typealias Message = [String: Any]
    static let categoryId = "STEP_REMINDER"
    static let actionStart = "STEP_START"
    static let actionSnooze = "STEP_SNOOZE"
    static let actionSkip = "STEP_SKIP"

    private let center = UNUserNotificationCenter.current()
    private var work: Task<Void, Never>?
    private var needsUpdate = false
    private var alerts: [StepAlert]?
    private var allowed = false
    private var limited = false
    var emit: ((Message) -> Void)?

    private var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "phoneReminders") }
        set { UserDefaults.standard.set(newValue, forKey: "phoneReminders") }
    }

    init() {
        registerCategories()
    }

    private func registerCategories() {
        let start = UNNotificationAction(identifier: Self.actionStart, title: "去做", options: [.foreground])
        let snooze = UNNotificationAction(identifier: Self.actionSnooze, title: "10 分钟后", options: [])
        let skip = UNNotificationAction(identifier: Self.actionSkip, title: "跳过", options: [.destructive])
        let category = UNNotificationCategory(
            identifier: Self.categoryId,
            actions: [start, snooze, skip],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    func load(_ value: [StepAlert]) {
        if alerts != value {
            alerts = value
            refresh()
        }
    }

    func applyAndReconcile(_ value: [StepAlert]) async {
        alerts = value
        await reconcile()
    }

    func enable() {
        enabled = true
        Task {
            do {
                let answer = try await center.requestAuthorization(options: [.alert, .sound])
                announce(answer ? "手机提醒已开启。" : "系统通知未开启，仍可以在小步里查看日程。")
            } catch {
                announce("请在系统设置里检查小步的通知权限。")
            }
            refresh()
        }
    }

    func disable() {
        enabled = false
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        report()
        refresh()
    }

    private func announce(_ text: String) { emit?(["kind": "message", "text": text]) }

    func report() {
        emit?([
            "kind": "permissions",
            "on": enabled,
            "allowed": allowed,
            "limited": limited,
            "canExact": false,
            "exact": false
        ])
    }

    func test() {
        guard enabled, allowed else { refresh(); return }
        let content = UNMutableNotificationContent()
        content.title = "小步清透提醒"
        content.body = "能收到啦。准备好时，先做眼前这一小步。"
        content.userInfo = ["id": "test", "stamp": "test"]
        content.sound = .default
        let item = UNNotificationRequest(identifier: "test", content: content, trigger: nil)
        Task {
            do { try await center.add(item) }
            catch { announce("未发送测试通知，请检查通知权限。") }
        }
    }

    func refresh() {
        needsUpdate = true
        guard work == nil else { return }
        work = Task { [weak self] in
            guard let self else { return }
            while self.needsUpdate {
                self.needsUpdate = false
                await self.reconcile()
            }
            self.work = nil
        }
    }

    private func reconcile() async {
        let settings = await center.notificationSettings()
        allowed = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
        limited = false
        guard enabled, allowed else {
            center.removeAllPendingNotificationRequests()
            center.removeAllDeliveredNotifications()
            report()
            return
        }
        guard let alerts else { report(); return }
        let timeline = Timeline(alerts)
        limited = timeline.limited
        report()
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        if needsUpdate { return }
        let wanted = Set(timeline.pending.map { $0.identifier })
        let stale = pending.map { $0.identifier }.filter { $0.hasPrefix("step/") && !wanted.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        let obsolete = delivered.map { $0.request.identifier }.filter {
            $0.hasPrefix("step/") && !timeline.active.contains($0)
        }
        if !obsolete.isEmpty { center.removeDeliveredNotifications(withIdentifiers: obsolete) }

        var failed = false
        for item in timeline.pending {
            if needsUpdate || !enabled { return }
            guard let when = item.fireDate(), when.timeIntervalSinceNow > 0 else { continue }
            if let previous = pending.first(where: { $0.identifier == item.identifier }),
               previous.content.title == item.title,
               previous.content.body == item.step,
               let next = previous.trigger?.nextPlannedDate,
               abs(next.timeIntervalSince(when)) < 2 { continue }

            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.step
            content.userInfo = ["id": item.id, "stamp": item.stamp]
            content.sound = .default
            content.threadIdentifier = item.date == nil ? "timer" : "day"
            if item.date != nil {
                content.categoryIdentifier = Self.categoryId
            }
            let trigger: UNNotificationTrigger
            if let parts = item.localTime {
                trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            } else {
                trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, when.timeIntervalSinceNow), repeats: false)
            }
            let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
            do { try await center.add(request) }
            catch { failed = true }
        }
        if failed { announce("部分提醒未能加入系统，请稍后重新打开小步。") }
    }
}

private extension UNNotificationTrigger {
    var nextPlannedDate: Date? {
        if let calendar = self as? UNCalendarNotificationTrigger { return calendar.nextTriggerDate() }
        if let interval = self as? UNTimeIntervalNotificationTrigger { return interval.nextTriggerDate() }
        return nil
    }
}
