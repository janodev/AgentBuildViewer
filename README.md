# AgentBuild Viewer

Shows which [AgentBuild](https://github.com/janodev/agentbuild) and
[AgentLease](https://github.com/janodev/agentlease) tasks are executing on this
Mac, and which ones wait for them.

![A build with four tasks waiting for it, and a test run](Docs/window.png)

Indented tasks wait for a lease that the task above them holds. They have no order:
when it is released, any of them can take it.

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
