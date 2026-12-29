# AgentBuild Viewer

**See what your coding agents are building, and which ones are waiting.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/window.png">
  <img src="Docs/window-light.png" width="720" alt="Window with 4 tasks executing and 6 queued. Four tasks wait behind a build, two of them marked Run Next and High, and two UI tests wait for a simulator.">
</picture>

Green is executing. The others wait below the task that is in their way. It
shows the tasks of [AgentBuild](https://github.com/janodev/agentbuild) and
[AgentLease](https://github.com/janodev/agentlease), in a window and in the menu
bar.

- **Run Next.** Move a waiting task to the front.
- **Pause.** Stop new work from starting, and resume it later.
- **Only observes.** Watching the queue never delays a build.

[Install](#install) · [Pause and resume](#pause-and-resume)

## Reading the queue

Right-click a waiting task in the window or menu bar panel and choose
**Run Next**. You can also select the task and use the button in its details.
Only that wait moves up. The same build can queue again for a later phase.

The order is **Pause → Run Next → high → normal**, oldest first among equals.
Run Next and High have badges. Stopped waiters appear last until continued
and keep any leases they hold. Pausing means work is draining. Paused means
every policy resource is held. Tasks indent under their holder when that
preserves queue order. Compatible work can run concurrently. A continuous
stream of higher-ranked requests can keep lower ranks waiting indefinitely.

- The number beside the menu bar icon counts the tasks that wait. Closing the window
  leaves the app in the menu bar.
- The gray text after a title is the worktree, preceded by the project if the title does
  not name it. **View > Show Worktrees** hides both.
- `≥ 4 min` means that the task was there before the viewer, and nothing says since when.
- A red triangle marks a task that ended while a process it started, named beside it,
  still holds the lease.

Observing the queue never takes a lease or delays a build. For controls,
the viewer runs `agentlease` as a separate process.

## Install

```sh
make install   # Build the app and copy it to /Applications
make run       # Or build it into dist/ and open it from there
```

It needs macOS 27, Xcode 27, and `agentlease` on the `PATH`.
Drain the queue and switch the CLI, every linked tool, adapters and viewer
together. Run Next requires schema 2 wait records throughout.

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

Pause is disabled when the list is empty. Resume remains available while
a pause is active.

The viewer looks for `agentlease` on `PATH` and in `~/Developer/tools`.
Pause and Resume target `AGENTLEASE_COMPILE_HOME`, then `AGENTLEASE_HOME`,
then the default `~/.agentlease`. Run Next always uses the registry of the
selected wait. Technical Details shows the UUID for `agentlease promote <wait-id>`
and identifies the wait registry when a task uses more than one.
