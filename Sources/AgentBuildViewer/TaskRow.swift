import LeaseActivity
import SwiftUI

/// The rows of the table.
struct TaskRows<Row: View>: View {
    let activity: Activity
    let width: CGFloat
    let showsOrigin: Bool
    let control: LeaseControl
    /// Turns a row into something to select or to click.
    @ViewBuilder let row: (AgentTask, TaskRow) -> Row

    var body: some View {
        let columns = TaskColumns(rowWidth: width, showsOrigin: showsOrigin)
        ForEach(activity.lines) { line in
            let target = line.task.promotionTarget
            row(line.task, TaskRow(line: line, activity: activity, columns: columns, showsOrigin: showsOrigin))
                .contentShape(.rect)
                .contextMenu {
                    if let target { RunNextButton(target: target, control: control) }
                }
                .accessibilityActions {
                    if let target { RunNextButton(target: target, control: control) }
                }
                .id(line.menuID)
        }
    }
}

/// One task: what it is, where it runs, the lease it uses or waits for, and for how long.
struct TaskRow: View {
    let line: TaskLine
    let activity: Activity
    let columns: TaskColumns
    let showsOrigin: Bool

    private var task: AgentTask { line.task }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: columns.spacing) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if line.nesting.isEmpty { PhaseMark(phase: task.phase) }
                if task.isPromoted || task.isHighPriority { PriorityBadge(isPromoted: task.isPromoted) }
                name
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Fixed widths, so that neither a long lease nor the time going by moves a column.
            if let width = columns.origin {
                Text(task.origin ?? "")
                    .foregroundStyle(.supporting)
                    .frame(width: width, alignment: .leading)
            }
            if let lease = line.lease ?? (columns.isDivided ? "" : nil) {
                Text(lease)
                    .truncationMode(.middle)
                    .foregroundStyle(.supporting)
                    .frame(width: columns.lease, alignment: .leading)
            }
            ElapsedTime(start: task.phaseStart)
                .frame(width: TaskColumns.time, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.leading, CGFloat(line.nesting.count) * Connector.step)
        .padding(.vertical, Connector.padding)
        .background {
            Connector(nesting: line.nesting, isBlocking: line.isBlocking)
                .stroke(Color.primary.opacity(0.35), lineWidth: 1)
            ColumnDividers(columns: columns)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(activity.spokenDescription(of: task))
        .accessibilityValue(ElapsedTime(start: task.phaseStart, isSpelledOut: true).text)
    }

    /// One text, so that the title is the last part to be cut.
    private var name: Text {
        let title = Text(task.isStopped ? "Stopped · \(task.title)" : task.title)
            .fontWeight(task.phase == .queued ? .regular : .semibold)
        let rest = [showsOrigin && columns.origin == nil ? task.origin : nil, line.note].compactMap(\.self)
        return rest.isEmpty ? title : Text("\(title)  \(Text(rest.joined(separator: "  ")).foregroundStyle(.supporting))")
    }
}

/// Selection uses the user's accent color, which could be the badge's own color.
private struct PriorityBadge: View {
    let isPromoted: Bool
    @Environment(\.backgroundProminence) private var prominence
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color: Color = isPromoted ? .blue : .orange
        let text = scheme == .light ? color.mix(with: .black, by: 0.4) : color
        Text(isPromoted ? "Run Next" : "High")
            .font(.caption.weight(.semibold))
            .foregroundStyle(prominence == .increased ? .white : text)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(prominence == .increased ? Color.black.opacity(0.25) : color.opacity(0.13), in: Capsule())
            .fixedSize()
    }
}

/// Only a problem has a symbol of its own.
struct PhaseMark: View {
    let phase: AgentTask.Phase

    var body: some View {
        Group {
            switch phase {
            case .ended: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            case .executing: Image(systemName: "circle.fill").foregroundStyle(.green).scaleEffect(0.65)
            case .queued: Image(systemName: "circle").foregroundStyle(.supporting).scaleEffect(0.65)
            }
        }
        .frame(width: 16)
        .accessibilityHidden(true)
    }
}

/// The lines between columns. Each row draws its part, over its whole height.
struct ColumnDividers: Shape {
    let columns: TaskColumns

    func path(in rect: CGRect) -> Path {
        Path { path in
            for distance in columns.dividers {
                // Half points put a line of one point exactly on the pixels.
                let x = (rect.maxX - distance).rounded(.down) + 0.5
                path.move(to: CGPoint(x: x, y: rect.minY))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
        }
    }
}

/// The lines that tie waiting tasks to the one in their way.
struct Connector: Shape {
    /// How far each level is indented.
    static let step: CGFloat = 36
    /// Room above and below a row. The connector crosses it, so that it goes on from row to row.
    static let padding: CGFloat = 4

    let nesting: [Bool]
    let isBlocking: Bool

    func path(in rect: CGRect) -> Path {
        // Half points put a line of one point exactly on the pixels.
        let middle = Self.padding + 8.5
        func x(_ level: Int) -> CGFloat { CGFloat(level) * Self.step + 8.5 }
        return Path { path in
            for (level, goesOn) in nesting.enumerated() where goesOn {
                path.move(to: CGPoint(x: x(level), y: rect.minY))
                path.addLine(to: CGPoint(x: x(level), y: rect.maxY))
            }
            if let level = nesting.indices.last {
                let corner = CGPoint(x: x(level), y: middle), end = CGPoint(x: corner.x + Self.step - 14.5, y: middle)
                if nesting[level] {
                    path.move(to: corner)
                } else {
                    path.move(to: CGPoint(x: corner.x, y: rect.minY))
                    path.addArc(tangent1End: corner, tangent2End: end, radius: 5)
                }
                path.addLine(to: end)
            }
            if isBlocking {
                path.move(to: CGPoint(x: x(nesting.count), y: middle + 7.5))
                path.addLine(to: CGPoint(x: x(nesting.count), y: rect.maxY))
            }
        }
    }
}

extension ShapeStyle where Self == Color {
    /// For text that explains the rest and still has to be read. The system's secondary color falls
    /// to a contrast of 3:1 on the panel.
    static var supporting: Color { .primary.opacity(0.7) }
}
