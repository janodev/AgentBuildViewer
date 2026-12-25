# AgentBuild Viewer

Shows which [AgentBuild](https://github.com/janodev/agentbuild) and
[AgentLease](https://github.com/janodev/agentlease) tasks are executing on this
Mac, and which are queued.

![The main window, with one task executing and two queued](Docs/window.png)

The app has a window and a menu bar icon. The icon is filled while something
executes, and the number beside it counts the tasks waiting. Closing the window
leaves the app in the menu bar. Click the icon for the list of tasks and to open
the window again. Select a task in either place to see its full command, folder,
and leases.

## Install

```sh
make install   # Build the app and copy it to /Applications
make run       # Or build it into dist/ and open it from there
```

It needs macOS 27, Xcode 27, and `agentlease` on the `PATH`. Like any other
build, compiling it waits for `host:compile`.

## Reading the list

- **Executing** tasks own every lease they asked for. **Queued** tasks are
  waiting for at least one, and say which and who holds it.
- Tasks have no position in the queue. When a lease is released, any task
  waiting for it can take it, so the list shows waiting times instead.
- A `+` after a time means "at least". The task was already there when the viewer
  started, and left no record of when it began.
- "Coordinator exited" marks a task that was killed while something it started
  still holds the lease. The details show the process identifier to look for.

The viewer only looks. It never takes a lease, so it cannot delay a build or make
one fail. It does not show finished tasks, other users' tasks, or SimLease
sessions.

See the [design](Docs/design.md) for how it finds tasks, and
[AGENTS.md](AGENTS.md) before changing it.
