import WidgetKit
import SwiftUI
import AppIntents

@available(iOS 17.0, *)
struct CompleteCurrentStepIntent: AppIntent {
    static var title: LocalizedStringResource = "完成当前小步"
    static var description = IntentDescription("在桌面小组件直接完成眼前这一步，并同步更新今日足迹。")

    @Parameter(title: "任务 ID")
    var taskId: String

    @Parameter(title: "步骤序号")
    var stepIndex: Int

    @Parameter(title: "缩小层级")
    var stepLevel: Int

    init() {
        self.taskId = ""
        self.stepIndex = 0
        self.stepLevel = 0
    }

    init(taskId: String, stepIndex: Int, stepLevel: Int) {
        self.taskId = taskId
        self.stepIndex = stepIndex
        self.stepLevel = stepLevel
    }

    func perform() async throws -> some IntentResult {
        _ = LocalStore.shared.completeWidgetStepSync(
            expectedId: taskId,
            expectedStepIndex: stepIndex,
            expectedStepLevel: stepLevel
        )
        return .result()
    }
}

struct StepEntry: TimelineEntry {
    let date: Date
    let card: WidgetCard
}

struct StepWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> StepEntry {
        StepEntry(date: Date(), card: .placeholder())
    }

    func getSnapshot(in context: Context, completion: @escaping (StepEntry) -> Void) {
        let snap = LocalStore.shared.readSync()
        completion(StepEntry(date: Date(), card: snap.card))
    }

    func getTimeline(in context: Context, completion: @escaping (WidgetKit.Timeline<StepEntry>) -> Void) {
        let snap = LocalStore.shared.readSync()
        let entry = StepEntry(date: Date(), card: snap.card)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(WidgetKit.Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

private struct ClearWidgetPalette {
    let bgTop: Color
    let bgBottom: Color
    let accent: Color
    let inkPrimary: Color
    let inkSecondary: Color
    let pillBg: Color
    let pillInk: Color
    let stroke: Color

    static func forSkin(_ skin: String) -> ClearWidgetPalette {
        switch skin {
        case "dark":
            return ClearWidgetPalette(
                bgTop: Color(red: 0.118, green: 0.153, blue: 0.204),
                bgBottom: Color(red: 0.067, green: 0.090, blue: 0.125),
                accent: Color(red: 0.337, green: 0.682, blue: 1.0),
                inkPrimary: Color(red: 0.949, green: 0.961, blue: 0.976),
                inkSecondary: Color(red: 0.690, green: 0.737, blue: 0.788),
                pillBg: Color(red: 0.220, green: 0.824, blue: 0.608).opacity(0.18),
                pillInk: Color(red: 0.867, green: 0.992, blue: 0.945),
                stroke: Color.white.opacity(0.14)
            )
        case "warm":
            return ClearWidgetPalette(
                bgTop: Color(red: 0.980, green: 0.969, blue: 0.949),
                bgBottom: Color(red: 0.925, green: 0.902, blue: 0.863),
                accent: Color(red: 0.051, green: 0.420, blue: 0.808),
                inkPrimary: Color(red: 0.078, green: 0.106, blue: 0.141),
                inkSecondary: Color(red: 0.263, green: 0.314, blue: 0.376),
                pillBg: Color(red: 0.051, green: 0.420, blue: 0.808).opacity(0.11),
                pillInk: Color(red: 0.043, green: 0.294, blue: 0.573),
                stroke: Color(red: 0.063, green: 0.157, blue: 0.267).opacity(0.08)
            )
        case "seaglass":
            return ClearWidgetPalette(
                bgTop: Color(red: 0.945, green: 0.973, blue: 0.969),
                bgBottom: Color(red: 0.878, green: 0.925, blue: 0.922),
                accent: Color(red: 0.043, green: 0.478, blue: 0.447),
                inkPrimary: Color(red: 0.078, green: 0.106, blue: 0.141),
                inkSecondary: Color(red: 0.263, green: 0.314, blue: 0.376),
                pillBg: Color(red: 0.043, green: 0.478, blue: 0.447).opacity(0.12),
                pillInk: Color(red: 0.031, green: 0.337, blue: 0.314),
                stroke: Color(red: 0.043, green: 0.478, blue: 0.447).opacity(0.14)
            )
        default:
            return ClearWidgetPalette(
                bgTop: Color(red: 0.957, green: 0.973, blue: 0.992),
                bgBottom: Color(red: 0.894, green: 0.929, blue: 0.965),
                accent: Color(red: 0.051, green: 0.420, blue: 0.808),
                inkPrimary: Color(red: 0.078, green: 0.106, blue: 0.141),
                inkSecondary: Color(red: 0.263, green: 0.314, blue: 0.376),
                pillBg: Color(red: 0.051, green: 0.420, blue: 0.808).opacity(0.11),
                pillInk: Color(red: 0.043, green: 0.294, blue: 0.573),
                stroke: Color(red: 0.063, green: 0.157, blue: 0.267).opacity(0.08)
            )
        }
    }
}

struct StepWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StepEntry

    private var widgetURL: URL? {
        let slug = entry.card.id.isEmpty ? "_" : entry.card.id
        return URL(string: "xiaobu://widget/\(slug)")
    }

    var body: some View {
        let palette = ClearWidgetPalette.forSkin(entry.card.skin)
        let content = VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 7, height: 7)
                Text(entry.card.label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(palette.accent)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("今日 \(entry.card.count) 步")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(palette.inkSecondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 2)

            Text(entry.card.title)
                .font(.system(size: family == .systemSmall ? 15.5 : 17.5, weight: .bold))
                .foregroundColor(palette.inkPrimary)
                .lineLimit(1)

            Text(entry.card.step)
                .font(.system(size: family == .systemSmall ? 12.5 : 13.5, weight: .regular))
                .foregroundColor(palette.inkSecondary)
                .lineLimit(2)

            if family != .systemSmall {
                Spacer(minLength: 4)
                HStack {
                    Text(interactiveHint)
                        .font(.system(size: 11))
                        .foregroundColor(palette.inkSecondary.opacity(0.85))
                        .lineLimit(1)
                    Spacer()
                    if entry.card.canDone {
                        completeButton(palette: palette)
                    }
                }
            } else if entry.card.canDone {
                Spacer(minLength: 2)
                HStack {
                    Spacer()
                    completeButton(palette: palette)
                }
            }
        }
        .padding(14)
        .widgetURL(widgetURL)

        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) {
                LinearGradient(
                    colors: [palette.bgTop, palette.bgBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        } else {
            ZStack {
                LinearGradient(
                    colors: [palette.bgTop, palette.bgBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                content
            }
        }
    }

    private var interactiveHint: String {
        if #available(iOS 17.0, *), entry.card.canDone {
            return "轻点右侧直接完成当前步"
        }
        return "轻点打开小步"
    }

    @ViewBuilder
    private func completeButton(palette: ClearWidgetPalette) -> some View {
        if #available(iOS 17.0, *) {
            Button(intent: CompleteCurrentStepIntent(
                taskId: entry.card.id,
                stepIndex: entry.card.stepIndex,
                stepLevel: entry.card.stepLevel
            )) {
                Text("完成这步")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.pillInk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(palette.pillBg)
                            .overlay(Capsule().stroke(palette.stroke, lineWidth: 1))
                    )
            }
            .buttonStyle(.plain)
        }
    }
}

@main
struct XiaobuClearWidget: Widget {
    let kind: String = "XiaobuClearStepWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StepWidgetProvider()) { entry in
            StepWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("小步 · 眼前一步")
        .description("展示今天眼前这一步与今日步数，iOS 17+ 支持桌面一键完成当前步。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
