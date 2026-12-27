# Sidebar current tasks and unseen completions

Date: 2026-12-27

## User outcome

The workspace drawer must surface the conversations that still need the user's
attention without requiring them to search every workspace or remember which
conversation was running.

## Required behavior

- `SIDEBAR-ATTN-01` A top `当前任务` group appears before pinned and workspace
  groups whenever a root conversation is running or has completed unseen.
- `SIDEBAR-ATTN-02` Running and waiting sessions come from the live session
  projection and the Host overview signal, including background work while the
  app is open.
- `SIDEBAR-ATTN-03` A completed or failed task remains in the group until the
  user opens that conversation. Opening it acknowledges every older completion
  for that session. A later completion for a new run can appear again.
- `SIDEBAR-ATTN-04` Unseen completions are scoped to the authenticated account,
  survive process restart, and are cleared with navigation metadata on logout
  or storage eviction.
- `SIDEBAR-ATTN-05` The group does not duplicate rows in pinned or workspace
  groups. Archived and subagent rows remain excluded.
- `SIDEBAR-ATTN-06` Active rows sort before unseen completed rows. Within each
  state, newer activity sorts first.
- `SIDEBAR-ATTN-07` The group can be collapsed and expands again without losing
  its pending items. Search continues to use the dedicated search surface.
- `SIDEBAR-ATTN-08` The status uses compact text and semantic color. The group
  keeps the existing sidebar row rhythm and 44 vp minimum touch height.

## Acceptance

- Model tests cover ordering, de-duplication, active/completed/failed states,
  collapse behavior and acknowledgement.
- Cache tests cover account-scoped persistence, removal after opening, usage
  accounting and logout cleanup.
- A deterministic Mock state renders one running row and one unseen completed
  row in both dark and light themes.
- A device interaction driver opens an unseen row, confirms that the chat opens
  and confirms that reopening the drawer no longer shows the acknowledged row.
