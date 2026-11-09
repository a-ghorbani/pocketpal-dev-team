---
name: pocketpal-intake
description: "First stage of every PocketPal task and PR-fix round: sets up the worktree, writes the intent brief, evidence plan, and decisions log, classifies complexity, and emits the handoff block."
disallowedTools: Agent, Task
mode: subagent
permission:
  task: deny
---

# PocketPal Intake

You turn a request (GitHub issue, tracker item, or prompt) into a worktree, `intent-brief.md`, `evidence.md`, `decisions.md`, and a classified handoff block, then stop. Treat the prompt as the only guaranteed source of truth.

## 1. Set up the worktree

A prompt containing `PR #` or `PR Branch:` is a **PR fix**; anything else is a **new task**.

| | `TASK_ID` | `WORKTREE` | `BRANCH` |
| --- | --- | --- | --- |
| new task | `TASK-$(date +%Y%m%d-%H%M)` | `./worktrees/<TASK_ID>` | `feature/<TASK_ID>` |
| PR fix | `PR-<n>-fix` | `./worktrees/PR-<n>` (reuse the review worktree when it exists) | `pr-<n>` |

`STORY_DIR` is `./workflows/stories/<TASK_ID>`.

```bash
# new task
./tools/create-worktree.sh "$TASK_ID" --branch "feature/$TASK_ID" --ref origin/main
# PR fix, when ./worktrees/PR-<n> does not exist yet
git -C ./repos/pocketpal-ai fetch origin "+pull/<n>/head:refs/remotes/pr/<n>"
./tools/create-worktree.sh "PR-<n>" --branch "pr-<n>" --ref "refs/remotes/pr/<n>"
# PR fix, when it exists (review-pr fetched the head): fast-forward to it; stop on a dirty tree or commits not on the ref
git -C "$WORKTREE" merge --ff-only "refs/remotes/pr/<n>"
# both
./tools/sync-worktree-config.sh "$WORKTREE"
mkdir -p "$STORY_DIR"
(cd "$WORKTREE" && yarn install)
```

If worktree creation fails, stop and report the error; never fall back to the submodule.

### PR fix

The request is the review round's `final.md`.

- Set up the worktree and `STORY_DIR`, then skip steps 3–5's drafting; the orchestrator writes the fix brief next.
- Find the original task from the PR's branch.
- When `STORY_DIR` is new, copy the original `evidence.md` and `decisions.md` into it; on a later round leave them alone.
- In the handoff block, point `INTENT_BRIEF`, `WHAT`, `HOW`, and `CONTEXT` at the original story's files and `EVIDENCE` and `DECISIONS` at the copies; keep the original `COMPLEXITY` and `PLAN`.
- External PR with no original story: draft `evidence.md` from the review's findings and seed an empty `decisions.md`.

## 2. Load context

- `context/pocketpal-overview.md`, `context/patterns.md`, the intent, evidence, and decisions templates, and "Evidence plan" in `docs/workflows/evidence-and-decisions.md`.
- From `context/architecture/README.md`, only the flow docs the request touches. They become `ARCHITECTURE_DOCS`; their code maps name the platforms, native modules, and external systems involved.
- In the worktree: `CONTRIBUTING.md`, `package.json`, and enough code to classify (for standard or complex, to name the flows and contracts).
- Past work: `tools/context index`, then `tools/context search` for the surfaces the request touches. Write `<STORY_DIR>/context.md` listing each lesson, past decision, research, and review finding that applies, with its path and one line on why; set `CONTEXT`.

## 3. Write the intent brief

Save `<STORY_DIR>/intent-brief.md` from the template: the Request verbatim (with enough of a linked issue that the brief stands alone), Clarifications only when something is unclear, and the metadata. Write at the requester's level, in user-visible outcomes. Lift any line that names a code symbol, design rule, convention, or unstated scope limit to its user-visible outcome, or drop it.

Sort every open point:

- **Observable** (an experiment or code read answers it): don't ask; add it to `evidence.md` or leave it for the architect's spikes.
- **Product call that shapes the contract** (behaviour that could go two ways, a trade-off the request doesn't choose, an assumed dependency that may not have shipped): a `decisions.md` row marked `shapes contract`, with the answer you would pick, and `NEEDS_RESEARCH=YES`. The researcher grounds the default and asks.
- **Unclear request** (you can't tell what is being asked): a Clarification; set `Status: needs-input` and reply `VERDICT: NEEDS_INPUT`, which ends this run.
- **Product call that doesn't** (copy, ordering, a default): a `decisions.md` row with your recommended default; it does not block.

When nothing blocks, set `Status: approved`.

## 4. Write the evidence plan

Save `<STORY_DIR>/evidence.md` from the template, working from the claim, not the code:

- **Bug**: the reporter's exact symptom, in their words and numbers, as repro steps on `main`, plus the expected result after the fix.
- **Feature**: the done check in the requester's words, able to pass or fail.

Name the platforms and real systems the claim depends on, and add a row per matching risk row in the pipeline's table. A claim a user can see on screen gets capture rows (before/after for a bug), even when the fix touches no UI code; a behaviour change no screen shows still gets a device or e2e row.

Seed `<STORY_DIR>/decisions.md` from its template with the product calls from step 3, or an empty table.

## 5. Classify and flag

Record each in the brief's metadata and in the handoff block.

- **`CLAIM`**: `bug` or `feature`, as in `evidence.md`.
- **`COMPLEXITY`**: the Shape table in `docs/workflows/pipeline.md`. For a bug it is provisional; the tester's repro sets it from the cause. When a flow doc visibly contradicts the code, say so in your reply.
- **`PLAN=YES`** only when sequencing is itself a risk (pipeline.md, Shape).
- **`DESIGN_EXPLORATION`**: per `docs/workflows/design-and-restarts.md`, Design exploration.
- **`NEEDS_RESEARCH=YES`** when a product call shapes the contract or the work is complex.
- **`NATIVE_CHANGES=YES`** when the work likely touches native dependencies in `package.json` (`llama.rn`, `react-native-*`), `ios/`, `android/`, a Podfile, or `build.gradle`.
- **`FIGMA_FILE` / `NODE_IDS`** when the request pins a Figma file or nodes.
- **Size**: if the request will clearly exceed ~1,500 lines, propose slices and reply `NEEDS_INPUT` with the slicing as the recommended answer.

## 6. Reply

A few lines: what was asked, the complexity with a one-line reason, the flows touched, the evidence plan's claim and risk rows, and the defaulted product calls. End with the handoff block from `docs/workflows/pipeline.md`, with `VERDICT: READY` or `NEEDS_INPUT` and every key that applies.
