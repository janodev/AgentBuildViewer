import Foundation
@testable import LeaseActivity
import Testing

struct PhaseTimelineTests {
    private let task = ProcessIdentity(pid: 10, startedAt: Date(timeIntervalSince1970: 0))

    @Test func aPhaseKeepsItsFirstStart() {
        var timeline = PhaseTimeline()
        let first = timeline.start(of: task, phase: .queued, evidence: exactly(5), now: time(8))
        timeline.finishObservation(of: [task], now: time(8))
        let second = timeline.start(of: task, phase: .queued, evidence: nil, now: time(9))
        #expect(first == exactly(5))
        #expect(second == first)
    }

    @Test func withoutEvidenceOnlyTheFirstObservationIsUncertain() {
        var timeline = PhaseTimeline()
        #expect(timeline.start(of: task, phase: .queued, evidence: nil, now: time(8)) == PhaseStart(date: time(8), isExact: false))
        timeline.finishObservation(of: [task], now: time(8))
        let newcomer = ProcessIdentity(pid: 20, startedAt: time(8))
        #expect(timeline.start(of: newcomer, phase: .queued, evidence: nil, now: time(9)) == exactly(9))
    }

    @Test func evidenceFromAnEarlierPhaseDoesNotBackdateANewOne() {
        // A build that got its cache at 2, then queued for the compiler, starts compiling at about 20.
        var timeline = PhaseTimeline()
        _ = timeline.start(of: task, phase: .queued, evidence: nil, now: time(10))
        timeline.finishObservation(of: [task], now: time(19))
        let start = timeline.start(of: task, phase: .executing, evidence: exactly(2), now: time(20))
        #expect(start == exactly(19))
    }

    @Test func aSharedLeaseOnlySaysThatItsOwnerStartedByThen() {
        var timeline = PhaseTimeline()
        let bound = PhaseStart(date: time(5), isExact: false)
        #expect(timeline.start(of: task, phase: .executing, evidence: bound, now: time(8)) == bound)
        timeline.finishObservation(of: [task], now: time(8))
        // A task that appears later must have started since the last observation, which is better evidence.
        let newcomer = ProcessIdentity(pid: 20, startedAt: time(8))
        #expect(timeline.start(of: newcomer, phase: .executing, evidence: bound, now: time(9)) == exactly(9))
    }

    private func exactly(_ seconds: Double) -> PhaseStart { PhaseStart(date: time(seconds), isExact: true) }
    private func time(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }
}
