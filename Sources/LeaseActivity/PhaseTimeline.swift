import Darwin
import Foundation

/// Remembers when each task entered its current phase.
///
/// Most tasks leave a timestamp that says so. The rest, such as an adapter waiting for its first
/// lease, are only as precise as the moment they were first seen.
struct PhaseTimeline {
    private var phases: [ProcessIdentity: (phase: AgentTask.Phase, waitID: String?, start: PhaseStart)] = [:]
    private var lastObservation: Date?

    /// The task that `pid` was running at the last observation.
    func task(of pid: pid_t) -> ProcessIdentity? {
        phases.keys.first { $0.pid == pid }
    }

    func knows(_ task: ProcessIdentity) -> Bool { phases[task] != nil }

    /// - Parameter evidence: What the registry says about when the phase began.
    mutating func start(
        of task: ProcessIdentity, phase: AgentTask.Phase, waitID: String? = nil, evidence: PhaseStart?, now: Date
    ) -> PhaseStart {
        // A task can finish one wait and enter another between polls.
        // Promotion keeps the UUID. Missing evidence alone cannot reset the clock.
        if let known = phases[task], known.phase == phase, waitID == nil || waitID == known.waitID {
            return known.start
        }
        let start: PhaseStart
        if let evidence, evidence.isExact || lastObservation == nil {
            // After a change of phase, anything older than the last observation describes the earlier one.
            let earliest = phases[task] == nil ? nil : lastObservation
            start = PhaseStart(date: min(now, max(evidence.date, earliest ?? .distantPast)), isExact: evidence.isExact)
        } else {
            // It began since the last observation, if there was one.
            start = PhaseStart(date: now, isExact: lastObservation != nil)
        }
        phases[task] = (phase, waitID, start)
        return start
    }

    mutating func finishObservation(of tasks: some Sequence<ProcessIdentity>, now: Date) {
        let live = Set(tasks)
        phases = phases.filter { live.contains($0.key) }
        lastObservation = now
    }
}
