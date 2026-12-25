---
okf_version: "0.1"
type: Architecture
title: AgentBuild Viewer design
description: How the viewer finds executing and queued tasks without taking part in the queue.
tags: [architecture, agentlease, macos, swiftui]
---

# AgentBuild Viewer design

`LeaseActivity` observes tasks and has no user interface. `AgentBuildViewer` is
the app that shows them.

## There is no queue to read

AgentLease coordinates tasks with `flock` on files in a registry, by default
`~/.agentlease`. A waiting task tries its lock again every 25 milliseconds. No
list of waiting tasks exists, and none of the files in the registry can stand in
for one:

- `agentlease`, `agentbuild run`, and `agentbuild performance-test` publish run
  records. Adapters take their leases through `AgentBuildCore`, which does not.
- Records outlive their tasks. `agentlease exec` leaves its record at
  `handoffPrepared` forever, and a killed run stays at `acquiring`.
- A lock file describes its last exclusive owner, who may be long gone. Shared
  owners do not write to it.

## The kernel knows

A process that holds or awaits a lease has the lock file open, so the viewer
looks at the open files of the user's processes.

1. **Find lock files** by path: `<registry>/locks/<digest>.lock`, where the
   registry also has a `.registry.lock` and a `runs` folder. This covers registries
   chosen with `--lease-home` without any configuration.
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
leases. Otherwise it is executing.

## Names and times

Once the kernel says that a task is alive, the registry describes it. The title is
the label of its run record or of its first exclusive lease, and otherwise its
command. Resource names come from the same files. A resource that only adapters
have shared has no recorded name, and shows the start of its digest.

A queued task has been waiting since its run record says it started. An executing
one has been running since it got its last exclusive lease or started its command,
whichever came later. Without such evidence the viewer uses the moment it first
saw the task, and marks the time with a `+` if the task was there before it.

## Cost

The kernel does not announce new waiters, so the viewer polls: every second while
there are tasks, and every two seconds otherwise. Skipping the processes of macOS
itself, which own over 80% of the open files, keeps this below 0.5% of one core
when idle.

## What to check after a macOS update

The flag in step 2 is `FWASLOCKED` in the XNU sources, `0x4000`, and is not in the
public headers. `ActivityObserverTests` checks it against real leases. If those
tests fail after a system update, look there first.

## The app

The app is a regular app while its window is open, and lives only in the menu bar
otherwise. It needs no permissions, and is not sandboxed because the sandbox hides
other processes.
