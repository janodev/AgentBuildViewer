# AgentBuild Viewer

Shows which [AgentBuild](https://github.com/janodev/agentbuild) and
[AgentLease](https://github.com/janodev/agentlease) tasks are executing on this
Mac, and which ones wait for them.

![Window showing a high-priority performance test waiting for compilation](Docs/window.png)

Queued work follows AgentLease precedence, with pause first, then high
priority, then normal, oldest first among equals. A High badge marks
important waiters. Pausing means work is draining. Paused means every
policy resource is held. Older tools can jump the queue. Tasks indent under
their holder when that preserves queue order.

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

See the [design](Docs/design.md) for how it finds tasks, and
[AGENTS.md](AGENTS.md) before changing it.

## Pause and resume

Use **Pause** in the window or menu bar panel to let current work finish
and block new policy work. **Resume** cancels a pending pause or ends a
completed one. Quitting the viewer leaves the pause in place. You can also
run `agentlease resume` in the same registry from Terminal.

Install a version of AgentLease with pause and resume support before running
the viewer. It looks on PATH and in ~/Developer/tools. The buttons target
AGENTLEASE_COMPILE_HOME, then AGENTLEASE_HOME, then the default ~/.agentlease.
