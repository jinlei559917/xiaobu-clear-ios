import Foundation

@main
struct StoreCheck {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalStore(root: root)
        func save(_ raw: String) async -> Bool {
            await withCheckedContinuation { done in
                store.write(Data(raw.utf8)) { result in done.resume(returning: result != nil) }
            }
        }
        func read() async -> LocalStore.Snapshot {
            await withCheckedContinuation { done in
                store.read { result in done.resume(returning: result) }
            }
        }
        let empty = await read()
        precondition(empty.seed.isEmpty && empty.alerts.isEmpty && empty.skin == "skylight")
        let today = LocalStore.todayString()
        let fixture = """
        {"kind":"save","seq":1,"state":{"v":1,"active":"room","prefs":{"theme":"light","tone":"seaglass","skin":"seaglass"},"mine":[],
        "progress":{"room":{"at":0,"level":2,"done":[],"finished":false}},"marks":{},"log":[]},
        "alerts":[{"id":"room","stamp":"timer@5000","at":5000,"title":"计时","step":"轻轻动一下手指"}],
        "card":{"date":"2020-01-01","count":9,"id":"room","title":"收拾房间","step":"轻轻动一下手指","label":"现在 · 第 1 步 · 更小一步","stepIndex":0,"stepLevel":2,"totalSteps":2,"canDone":true,"skin":"seaglass","queue":[{"i":0,"name":"拿起一件衣服","tiny":"看一眼衣服"},{"i":1,"name":"放回原位","tiny":"走向柜子"}]}}
        """
        let wrote = await save(fixture)
        precondition(wrote)
        // Lv2 -> Lv1 across midnight resets count to 1 and reveals tiny step text
        let lv2Done = store.completeWidgetStepSync(expectedId: "room", expectedStepIndex: 0, expectedStepLevel: 2)
        precondition(lv2Done)
        let afterLv2 = await read()
        precondition(afterLv2.card.count == 1 && afterLv2.card.stepLevel == 1 && afterLv2.card.step == "看一眼衣服")
        // Stale level=2 duplicate tap must be rejected idempotently
        precondition(!store.completeWidgetStepSync(expectedId: "room", expectedStepIndex: 0, expectedStepLevel: 2))
        // Lv1 -> Lv0 restores full step name
        precondition(store.completeWidgetStepSync(expectedId: "room", expectedStepIndex: 0, expectedStepLevel: 1))
        let afterLv1 = await read()
        precondition(afterLv1.card.count == 2 && afterLv1.card.stepLevel == 0 && afterLv1.card.step == "拿起一件衣服")
        // Lv0 completes step 0 and advances to step 1
        precondition(store.completeWidgetStepSync(expectedId: "room", expectedStepIndex: 0, expectedStepLevel: 0))
        let afterLv0 = await read()
        precondition(afterLv0.card.count == 3 && afterLv0.card.stepIndex == 1 && afterLv0.card.step == "放回原位")
        // Corrupt file guard
        try Data("bad".utf8).write(to: root.appendingPathComponent("Daybook/record.json"))
        let damaged = await read()
        precondition(damaged.seed == "!")
        print("PASS Swift local store: Clear skins, Lv2->Lv1->Lv0, midnight reset, idempotency, read guard")
    }
}
