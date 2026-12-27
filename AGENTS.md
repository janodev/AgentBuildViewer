# Development

- Start with `Docs/design.md`.
- The viewer observes and can launch only `agentlease pause`, `agentlease resume`
  and `agentlease promote <wait-id>` for control. Run Next uses the exact registry
  and UUID of the observed live wait. Never look up a replacement by PID, row,
  label or run. The pause must survive quitting the viewer. Never take a lock,
  signal a process or write to a registry from the app, even briefly. A build
  started with `--wait-seconds 0` fails if its lease is taken at that moment.
- Decide whether a task is alive from the kernel, never from a run record or
  lock metadata. Both outlive the tasks they describe.
- Use AgentLease's live order of pause, Run Next, high, normal, then the
  original ticket. Preserve holder relationships where compatible. Never
  promote stopped tasks, pauses or tasks without a live, actionable wait.
- Design for someone who uses the app every day. Leave out explanations and
  anything the table already shows, and do not let rows or columns move when only
  the time changes.
- Pin the same AgentLease revision as AgentBuild, so both agree on the registry
  format.
- Use `make build`, `make test`, `make app`, and `make run`. They run under
  the AgentLease kinds `compile` and `parallel-test`, so that they take turns with
  other work on this Mac. `make test TEST_FILTER=name` narrows the run.
- Test the observer against real leases. `Tests/LeaseFixture` takes them in a
  separate process and a temporary registry.
- Target macOS 27 or later, use Swift tools 6.4 and Swift 6 language mode, and
  sort imports alphabetically. Use Apple Testing. Do not run SwiftFormat or
  SwiftLint.
- Use OKF metadata for documentation in `Docs`. Keep README.md free of
  frontmatter.
