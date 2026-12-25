import LeaseActivity
import SwiftUI

/// How long a task has been in its phase: "40 sec", "4 min", "72 min".
struct ElapsedTime: View {
    let start: PhaseStart
    var isSpelledOut = false

    var text: Text {
        // This source draws again only when the text changes, so mostly once a minute.
        let elapsed = Text(TimeDataSource<Duration>.durationOffset(to: start.date), format: ElapsedFormat())
        return Text(start.isExact ? "\(elapsed)" : isSpelledOut ? "at least \(elapsed)" : "≥ \(elapsed)")
    }

    var body: some View {
        text.monospacedDigit()
            .help("Since \(start.isExact ? "" : "before ")\(start.description)")
    }
}

/// One unit and at most three digits, so that every time fits a narrow column. Seconds matter only in
/// the first minute, and minutes in the first ten hours.
struct ElapsedFormat: DiscreteFormatStyle {
    func format(_ elapsed: Duration) -> String {
        // Rounding down keeps "at least" true.
        let (count, unit) = split(elapsed)
        return "\(max(0, count)) \(unit == 1 ? "sec" : unit == 60 ? "min" : "hr")"
    }

    func discreteInput(before elapsed: Duration) -> Duration? {
        let (count, unit) = split(elapsed)
        return .seconds(count * unit) - .nanoseconds(1)
    }

    func discreteInput(after elapsed: Duration) -> Duration? {
        let (count, unit) = split(elapsed)
        return .seconds((count + 1) * unit)
    }

    /// In whole seconds, because dividing two durations turns 159 minutes into 158.99.
    private func split(_ elapsed: Duration) -> (count: Int64, unit: Int64) {
        let (seconds, fraction) = elapsed.components
        let unit: Int64 = seconds < 60 ? 1 : seconds < 36_000 ? 60 : 3_600
        return (seconds / unit - (fraction < 0 ? 1 : 0), unit)
    }
}

extension PhaseStart {
    var description: String {
        let isToday = Calendar.current.isDateInToday(date)
        return date.formatted(date: isToday ? .omitted : .abbreviated, time: .standard)
    }
}
