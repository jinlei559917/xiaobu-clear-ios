import Foundation

@main
struct TimelineCheck {
    static func main() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2032, month: 4, day: 1, hour: 7))!
        let taskJSON = """
        {"id":"daily","stamp":"2032-04-01@540","date":"2032-04-01","minute":540,"at":0,"title":"收拾桌面","step":"拿起杯子"}
        """
        let task = try JSONDecoder().decode(StepAlert.self, from: Data(taskJSON.utf8))
        precondition(task.fireDate() == now.addingTimeInterval(7200))
        let timer = StepAlert(id: "timer", stamp: "timer@500", title: "计时", step: "做一步",
                              date: nil, minute: nil, at: now.timeIntervalSince1970 * 1000 + 500)
        let broken = StepAlert(id: "invalid", stamp: "wrong", title: "", step: "",
                               date: "2032-04-01", minute: -1, at: 0)
        let first = Timeline([task, timer, task, broken], now: now)
        precondition(first.pending == [timer, task] && !first.limited)
        precondition(first.active.count == 2)
        let elapsed = Timeline([task, timer], now: now.addingTimeInterval(1))
        precondition(elapsed.pending == [task])
        let followingDay = Timeline([task, timer], now: now.addingTimeInterval(86400))
        precondition(followingDay.pending.isEmpty && followingDay.active.isEmpty)
        var items: [StepAlert] = []
        for index in (1...89).reversed() {
            let minute = 420 + index
            items.append(StepAlert(id: "item-\(index)", stamp: "2032-04-01@\(minute)", title: "小步", step: "提醒",
                                   date: "2032-04-01", minute: minute, at: 0))
        }
        let full = Timeline(items, now: now)
        precondition(full.limited && full.pending.count == 60)
        precondition(full.pending.first?.id == "item-1" && full.pending.last?.id == "item-60")
        print("PASS Swift reminder model: local time, countdown, deduplication, cap and refill")
    }
}
