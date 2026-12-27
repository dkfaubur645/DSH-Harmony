# Sidebar current tasks device E2E

Date opened: 2026-12-27

Device: HBN-AL80 (`33Z0224801015621`), Runtime API 26

Fixture: Mock `sidebar-attention`, Release HAP SHA-256
`B0199570D27497E4E364775BFDC40719EEC9248A57817C7D3FF23ADE7B031DF6`

Status: Passed on the API 26 device in dark and light themes. The interaction
driver ran on 2026-12-27 and finished with process `49401` alive.

| ID | Scenario | Expected | Result |
| --- | --- | --- | --- |
| SIDEBAR-ATTN-01 | Open the sidebar with one running and one unseen completed task | `当前任务` appears above pinned and workspace groups with both rows and distinct status copy | Passed, both themes; initial.jpeg and initial.json |
| SIDEBAR-ATTN-02 | Collapse and expand `当前任务` | Both rows disappear and return without changing the remaining workspace inventory | Passed; collapsed.json and expanded.json |
| SIDEBAR-ATTN-03 | Open the unseen completed conversation, close it, and reopen the sidebar | The chat opens, the completed row leaves the group with the count reduced from 2 to 1, and the session returns to its ordinary pinned/workspace position without a stale badge or duplicate | Passed; completion-opened and after-open evidence |
| SIDEBAR-ATTN-04 | Inspect the running task and application process after acknowledgement | The running task remains at the top and the Mock process stays alive | Passed; after-open.jpeg and manifest.json |

Automated driver: `scripts/device-ui-sidebar-attention-e2e.ps1`.

Evidence was captured under
`work/sidebar-attention-e2e/sidebar-attention/` in the UIUX review workspace,
with the light-theme capture under `work/sidebar-attention-light/`. The
first interaction run exposed stale ArkUI render keys after acknowledgement:
the moved row kept its old badge and the header kept count `2`. The projection
key now includes the attention state and header count; the fresh device run
and model test both pass.
