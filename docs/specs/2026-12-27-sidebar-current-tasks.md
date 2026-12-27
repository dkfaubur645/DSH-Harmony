# Sidebar current tasks and unseen completions implementation

Date: 2026-12-27

Requirement:
[`2026-12-27-sidebar-current-tasks.md`](../requirements/2026-12-27-sidebar-current-tasks.md)

## Projection

`nativeWorkspaceRows` gains an optional `当前任务` group. It is projected before
the pinned group and contains visible root sessions whose effective attention
state is:

- `waiting` or `running` from either the session list or the current overview
  task map;
- `completed` or `failed` from persistent unviewed-completion metadata.

The group uses the existing collapsed-group store with id `attention`.
Attention rows are marked before pinned and workspace rows, so the drawer never
shows a duplicate. Active states sort before terminal states, then newest task
activity sorts first. Search continues to render `NativeSessionSearchPane`.

Each row receives a view-only `attention` field and uses the existing compact
status treatment. An attention row also shows its workspace title below the
conversation title. The group has stable id `sidebar-attention`.

## Completion acknowledgement

The Host overview endpoint retains running tasks and recent completed or failed
tasks. `NativeWorkspace.rememberBackgroundStates` observes those rows and:

- clears a pending completion when the same session starts another run;
- records a completed or failed task only when its `updatedAt` is newer than
  the account-scoped last-opened timestamp;
- refreshes that timestamp and clears the pending entry when the completion is
  observed while its conversation is selected.

Selecting any conversation removes its pending completion before the sidebar
is rebuilt. The persisted last-opened timestamp prevents an older overview row
from returning after acknowledgement. A newer task timestamp can surface again.

Changing from cached `running: true` to an authoritative idle session also
records an unviewed completion unless that session is selected. This preserves
completion state across a cold start.

## Persistence

`NativeMetadataCache` stores a bounded account-scoped list of pending
completions as `{ id, state, at }` under the authenticated cache key's
`:completions` suffix. The data contains identifiers, task state and timestamps
only. It participates in storage usage, eviction, backup candidates and clear
on logout alongside last-session and interaction metadata.

## Mock and verification

`NativeUiFixture` adds `sidebar-attention`. The Mock Host overview exposes one
running and one completed synthetic task for that state. The static suite
captures dark and light themes. `scripts/device-ui-sidebar-attention-e2e.ps1`
opens the completion, verifies the conversation is active, reopens the drawer
and verifies the acknowledged item no longer appears.

Stable ids:

- `sidebar-attention`
- `sidebar-session-<id>` on attention rows
