# Issue Tracking & Routing

How this dev team picks up work. The team is **agnostic to the issue tracker**: you hand it a reference, it resolves the source from the reference's *shape*, fetches the issue with the matching tool, then runs the normal pipeline. The orchestrator does not care which tracker the work came from.

> If the tracker ever changes, update **this file** (and the relevant tool script). Nothing else — skills, agents, AGENTS.md — should hardcode tracker details; they all point here.

## Resolve a reference by its shape

| Reference shape | Source | Fetch with | Visibility |
|---|---|---|---|
| `#123`, `owner/repo#123` | GitHub | `gh issue view <n> --repo <repo> --json title,body,labels,assignees` | **public** |
| `FOU-123` | Linear | `./tools/linear.sh issues`, then match the identifier | internal |
| `POC-123` / `PAL-123` / `ADV-123` | Plane | `./tools/plane show <ref>` | internal |
| anything else | — | treat as a free-form description → go straight to the orchestrator | — |

When handing off to the orchestrator, include a `Source:` tag (`github` / `linear` / `plane` / `description`) and the `Tracker ID` (the identifier) so downstream stages can honor the hygiene rule below.

## Trackers

- **GitHub** — tool: `gh`. Public product issues. IDs (`#123`) are public.
- **Linear** — tool: `./tools/linear.sh` (legacy). Prefix `FOU-`. Needs `LINEAR_API_KEY` in `.env`.
- **Plane** — tool: `./tools/plane` (wraps the CLI shipped in the `plane` plugin; set `PLANE_SH` if it lives elsewhere). Work-item references look like `POC-123`. Needs `PLANE_TOKEN` in `.env` (secret); the workspace slug + project map live in `~/.config/plane/plane.config`.

## Status updates

`start-task` posts one-line milestone comments (`[pr] #1012 · head abc1234`) and moves the state on internal work items; the PM reads them back as a board.

| Tracker | Comment | State | Board | File a bug |
|---|---|---|---|---|
| Plane | `./tools/plane comment POC <ref> "<line>"` | `./tools/plane set <ref> state="In Review"` | `./tools/pm-board [project]` | `./tools/plane create "[Bug]: <title>" "<repro, log, main receipt>" POC` |
| Linear (legacy) | not supported; skip | not supported; skip | n/a | n/a |
| GitHub | never: issues are public and milestones carry task IDs | n/a | n/a | n/a (file in Plane) |

Found bugs are filed in Plane (`POC`) whatever the task's source; their IDs never reach GitHub.

## Priority and the queue

Priority says when an item should land, not how bad it felt when filed. Whoever files or re-ranks sets it by this table; the triager's severities map onto it (`P0` urgent … `P3` low).

| Priority | Means |
|---|---|
| urgent | Users hit it in the current release: a crash or failure in a core flow (chat, model download or load), lost data, broken purchases, a security or privacy hole; or a store or legal deadline. It gets a lane within a day; at most 3 open, so a fourth means one is downgraded. |
| high | Lands this release cycle: a real bug in a core flow with a workaround or on some devices, or roadmap work the operator scheduled. |
| medium | Real, not this cycle. |
| low | Nice to have. |

- **Filing.** Review follow-ups and bugs found along the way start at medium or low. Urgent or high needs a receipt: a repro on `main` or a user report.
- **Picking.** When a lane frees up, the PM takes: urgent; then `clear-fix` signals bugs; then high with user evidence (signals weight); then the operator's scheduled high work. Ties go to readiness and device availability. Product plans are the operator's to rank; the PM flags them, never reorders them.
- **Weekly re-rank.** The PM, after the signals digest (`docs/workflows/signals.md`):
  1. Checks every urgent or high item untouched for 30 days against `main` and the current release, then closes it (fixed: the PR; obsolete: why), downgrades it, or keeps it with a `[pm] checked: <receipt>` comment.
  2. Confirms every In Progress item with no milestone for 14 days has a live lane, or moves it back to Todo.
  3. Labels the next 5 items to pick `next`, removing the label from the rest.

`./tools/pm-board` prints the `next` items and the stale urgent and high items under the active ones.

## Public-artifact hygiene

Internal tracker IDs — `FOU-*`, `POC-*`, `PAL-*`, `ADV-*` — must **never** appear in public GitHub artifacts (PR title/body/comments, commit messages) or in product source/tests/configs. GitHub `#123` references are public and may be cited freely.
