---
okf_version: "0.1"
type: Architecture
title: AgentBuild Viewer design
description: How the viewer observes live tasks and delegates pause, resume and promotion to AgentLease.
tags: [architecture, agentlease, macos, swiftui]
---

# AgentBuild Viewer design

`LeaseActivity` observes tasks and has no user interface. `AgentBuildViewer` is
the app that shows them.

## Queue evidence

AgentLease coordinates tasks with kernel flocks. Waiters publish locked
schema 2 records until acquisition, cancellation or timeout. Match a process
with an open resource descriptor to a live record by registry, PID and
resource digest. Probe the record with F_GETLK on the same inode on every
observation, since a kill leaves directory timestamps unchanged. A ticket
orders pause before Run Next before high before normal, then oldest first.
Rebuild all participants at the same revision. An unlocked record cannot
confer a rank or enable an action.

The order describes admission precedence. Unrelated requests and shared
readers can proceed together, and a partial acquisition must finish. A
stopped waiter keeps its ticket. The viewer reads SSTOP from the same
kernel process snapshot, marks the task Stopped and puts it after runnable
waiters until continued. A stopped holder still owns its leases. A stream of
higher-ranked requests can keep lower ranks waiting indefinitely. A run
record, lock label or process ID alone cannot establish ownership.
A queued pause has a live pause request. Once quiet, match the exclusive
owner's run ID to the published pause session.
Both views mark Run Next and high waiters and distinguish Pausing from Paused.

## The kernel knows

A process that holds or awaits a lease has the lock file open, so the viewer
looks at the open files of the user's processes.

1. **Find lock files** by path: `<registry>/locks/<digest>.lock`, where the
   registry also has a `.registry.lock` and a `runs` folder. This covers registries
   chosen with `--lease-home` without any configuration. The app leaves out the ones
   in temporary folders, which belong to test suites.
2. **Tell holders from waiters** by a flag the kernel sets on a descriptor once
   `flock` succeeds. AgentLease closes a descriptor to release its lock, so the
   flag means that the lease is held now.
3. **Ask how the lock is held** with `fcntl(F_GETLK)`, which reports a conflicting
   lock without taking one. AgentLease's own `status` command takes each lock for
   an instant, which could fail a build that asked not to wait.
4. **Find the task.** Every compiler inherits the leases of the build that started
   it. The task is the topmost process that holds the lease, or, for a waiting
   descriptor, the process that has it open.

A task with anything left to wait for is queued, even if it already holds other
leases. Otherwise it is executing. If the process that took the leases is gone and
something it started still holds them five seconds later, the task has ended. An
interrupted build needs a moment to stop everything, so it does not count before
that.

A task may give way before taking its first lease even when that lease is
free. The wait record identifies the current request. A partial set can
still be in the way of other tasks through the leases it already has.

## Names and times

Once the kernel says that a task is alive, the registry describes it. The title is
the label of its run record or of its first exclusive lease, and otherwise its
command. Resource names come from the same files and from wait records. A resource
that only adapters have shared, and nobody waited for, has no recorded name, and shows
the start of its digest.

A queued task has been waiting since its wait record says so. Without one, a task that
holds nothing yet has been waiting since its run record says it started. An executing
one has been running since it got its last exclusive lease or started its command,
whichever came later. Without such evidence the viewer uses the moment it first saw the
task. If the task was there before the viewer, the time has a
`≥`, and a shared lease counts from the last change of its lock file.

## Cost

The kernel does not announce new waiters, so the viewer polls: every second while
there are tasks, and every two seconds otherwise. Skipping the processes of macOS
itself, which own over 80% of the open files, keeps this below 0.5% of one core
when idle.

## What to check after a macOS update

The flag in step 2 is `FWASLOCKED`, `0x4000`. Only the SDK's kernel headers define it,
and an app cannot import those. `ActivityObserverTests` checks it against real leases.
If those tests fail after a system update, look there first.

## The app

The window and the menu bar panel show the same table, `Activity.lines`. A queued
task hangs from the one that holds its lease. If several share that lease, it hangs
from the one that has been running longest, and says how many more there are.
When grouping by holder would invert queue order, show the queue together
and name the blocker on each affected row.

Rows can move when a task starts, ends, gets a lease or changes its place in the queue.

- The width of the columns depends only on that of the window. A time has one unit and
  at most three digits, and a lease name that does not fit is cut in the middle.
- Project and worktree follow the title, and get a column of their own once the window
  has room for it. **View > Show Worktrees** hides them.
- Lines divide the columns once every text can keep to its own. In a narrower window a
  title goes on where a row has no lease.
- Every task takes one line.
- The table has no scroll bar, which would take room from the columns.
- Rows are not animated. When one task followed another, the whole list slid.
- The window grows and shrinks with the details, and the table keeps its width.

The app is a regular app while its window is open, and lives only in the menu bar
otherwise. It needs no permissions, and is not sandboxed because the sandbox hides
other processes.

## Run Next

Right-click a queued row in the window or menu bar panel, or use the button
in the task details. Both views share one command launcher and disable
repeat requests for the same wait while its command is running. A pause,
stopped task, departed task or already promoted wait has no such action.

Capture the wait UUID with the registry that supplied the live record.
A process can hold a slot in one registry and wait on the same name in
another. Do not select a registry by the first descriptor or use the
pause registry by default. Check the locked record again on click. Launch
`agentlease promote <wait-id>` with that registry as `AGENTLEASE_HOME`.
Keep row selection tied to the process, but include the wait UUID in the
identity of the view that owns the context menu. SwiftUI can otherwise
retarget an open menu when a second wait replaces the first between polls.
A new wait starts a new timer. A stale action may fail or do nothing.
Scroll the selected task back into view if promotion moves it offscreen.

The observer displays the new rank only after the waiter publishes it.
Keep the original start time and ticket. The badge lasts for the queued
phase, even if a later phase has the same label, process and run ID.
A promoted partial acquisition still waits for existing owners.

## Pause controls

The window and menu panel share one control. All commands launch the
AgentLease executable directly with literal arguments, disconnected
standard streams and a working directory of `/`. Closing the app leaves the
pause process running. The app probes the control and readiness files
read-only through `PauseSession.activeID`. Only the pause owner can publish
a ready session. A command in progress disables both buttons through
acknowledgement and the double-click interval. A stale action for another
session is ignored.

Keep the two controls below the table in the window so they remain visible
at its minimum width. The information icon beside Pause in both views
says that it prevents new tasks from starting while running ones finish.
Pause is disabled while there are no tasks. Resume never is for that reason.

The pause control targets `AGENTLEASE_COMPILE_HOME`, then `AGENTLEASE_HOME`, then
the account's default registry. An explicitly selected temporary registry
is observable for integration testing. The executable comes from an absolute
`PATH` entry or `~/Developer/tools`, since Finder can supply a minimal `PATH`.

Both pause buttons target the same registry. A pause elsewhere
is labelled as belonging to another registry. A resume carries the observed
session UUID in `AGENTLEASE_RESUME_SESSION` so even a delayed child cannot
resume a newer pause. A continuously repeated action can issue a new command
once the button becomes active again.
