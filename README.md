# AgentBuild Viewer

Shows which [AgentBuild](https://github.com/janodev/agentbuild) and
[AgentLease](https://github.com/janodev/agentlease) tasks are executing on this
Mac, and which ones wait for them.

![Window showing a high-priority performance test waiting for compilation](Docs/window.png)

Queued work follows AgentLease precedence, with pause first, then high
priority, then normal, oldest first among equals. Stopped waiters appear
last until continued. They keep any leases they already hold. A High badge marks
important waiters. Pausing means work is draining. Paused means every
policy resource is held. Tasks indent under their holder when that preserves
queue order. Conflicting high requests can keep normal tasks waiting indefinitely.

- The number beside the menu bar icon counts the tasks that wait. Closing the window
  leaves the app in the menu bar.
- The gray text after a title is the worktree, preceded by the project if the title does
  not name it. **View > Show Worktrees** hides both.
- `≥ 4 min` means that the task was there before the viewer, and nothing says since when.
- A red triangle marks a task that ended while a process it started, named beside it,
  still holds the lease.

The viewer never takes a lease, so it cannot delay a build or make one fail.

## Install

```sh
make install   # Build the app and copy it to /Applications
make run       # Or build it into dist/ and open it from there
```

It needs macOS 27, Xcode 27, and `agentlease` on the `PATH`.

If an adapter includes the `agentlease` digest in its build identity, wait
for affected sessions to finish before replacing that binary. Otherwise
results can become inconclusive. Allow space for cold caches, rebuild the
adapters in the same window and update the viewer last.

See the [design](Docs/design.md) for how it finds tasks, and
[AGENTS.md](AGENTS.md) before changing it.

## Pause and resume

Use **Pause** in the window or menu bar panel to let current work finish
and block new policy work. **Resume** cancels a pending pause or ends a
completed one. Quitting the viewer leaves the pause in place. You can also
run `agentlease resume` in the same registry from Terminal.

**Only rebuilt tools and adapters yield to a pause or honor priority.** Older
versions silently ignore `AGENTLEASE_PRIORITY`, even an invalid value.
A stream of older clients can keep a pause or a performance test waiting
indefinitely. All versions still respect held kernel locks. Use the information
button beside **Pause** in either view for this warning.

Install a version of AgentLease with pause and resume support before running
the viewer. It looks on PATH and in ~/Developer/tools. The buttons target
AGENTLEASE_COMPILE_HOME, then AGENTLEASE_HOME, then the default ~/.agentlease.
