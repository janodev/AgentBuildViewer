import LeaseActivity
import SwiftUI

struct TaskRow: View {
    let task: AgentTask

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            PhaseIcon(phase: task.phase)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(task.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    ElapsedTime(start: task.phaseStart)
                }
                Text(task.origin)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(task.status)
                    .foregroundStyle(task.coordinatorExited ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct PhaseIcon: View {
    let phase: AgentTask.Phase

    var body: some View {
        switch phase {
        case .executing:
            Image(systemName: "play.circle.fill")
                .foregroundStyle(.green)
                .accessibilityLabel("Executing")
        case .queued:
            Image(systemName: "clock.fill")
                .foregroundStyle(.orange)
                .accessibilityLabel("Queued")
        }
    }
}

/// A running stopwatch. A plus sign means the phase began before the viewer could see it.
struct ElapsedTime: View {
    let start: PhaseStart

    var body: some View {
        let elapsed = Text(
            TimeDataSource<Date>.currentDate,
            format: .stopwatch(startingAt: start.date, maxFieldCount: 3, maxPrecision: .seconds(1))
        )
        Text("\(elapsed)\(start.isExact ? "" : "+")")
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .help(start.isExact
                ? "Since \(start.date.formatted(date: .omitted, time: .standard))"
                : "At least this long: it began before AgentBuild Viewer was watching")
    }
}
