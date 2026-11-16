# User signals

`tools/signals` turns what users report into work: bugs from GitHub, email and TestFlight, and from the feedback and reviews a filter marks as leads, become Plane items as they arrive, and everything feeds a weekly judgment. It never posts on GitHub. The store (`signals/`) and the dashboard are local only, because they hold user text; user text never goes into public artifacts.

It works with four things outside this repo: Plane, the maintainer's tracker (POC is the PocketPal project; see `context/issue-tracking.md`); agistry, the local registry that relays agent messages to the maintainer (the `operator`) on Slack; the maintainer's private metrics repo, which fetches store reviews, in-app feedback and Play vitals and runs a weekly product review; and the maintainer's local mail reader, which syncs their inbox into a read-only store every morning.

## Paths

- **Fast path: GitHub issues.** `tools/signals tick` runs every 15 minutes from cron. It pulls new issues, and the `pocketpal-triager` role judges each one: kind, severity, area, taxonomy category, duplicates, known cause, missing details, and a draft reply. For a bug it also reads the code and its recent history, names a suspect change, and gives a fixability verdict. The tool then:
  - applies the GitHub type labels (allowlist only, and only to issues nobody has labelled yet);
  - for a bug, comments on the Plane item that already tracks it, or creates one in POC (Backlog, priority from severity, labels `Bug`, `signals`, and the fixability: `clear-fix`, `needs-review` or `lacking-context`);
  - sends a P0 to the maintainer through agistry;
  - tells the PM (`pocketpal:pm` on agistry) about a P0 or P1 with its Plane item, once per item and severity. P2 and P3 wait on the board.

  Fixability lives in Plane, never on GitHub: it routes our work, and `clear-fix` items are what the PM (`skills/pm`) dispatches first. The draft reply is stored, not posted.
- **Fast path: follow-up comments.** The same tick makes one GraphQL search for issues updated since the last tick (an hour of overlap, deduped by comment id) and picks out new comments not written by the operator or a bot. It acts on an issue we track: one with a POC item (from triage, or a POC title naming `#N`), open or closed, or one where our comment just before the reply asks something or that carries `needs-info`. Each comment goes onto the open POC item, else the newest closed one, as the author's handle, link and a one-line gist (a short comment is its own gist; longer ones share one cheap-model call per tick). The PM hears once per issue per tick; a reply under a Done or Cancelled item is flagged as a reopen candidate. Nothing is written to GitHub. The first run only records its start time, so older comments are skipped; `tools/signals comments --dry-run --since 3d` shows what a pass would post.
- **Fast path: email.** The same tick reads new mail that mentions PocketPal from the mail reader's store (`SIGNALS_MAIL_DB`), never the mailbox itself, and routes each thread once with a cheap model: **user** (a bug, question, feature request, or purchase problem), **business** (partners, investors, accelerators, press), or **noise** (marketing, automated notices). A user thread goes to the triager like an issue, with the maintainer's replies in it, and a bug gets a Plane item named by its summary, never by its sender. When the sender writes again, the thread is triaged again and the update goes onto the same Plane item. Business and noise threads are only listed on the dashboard; nothing answers mail.
- **Fast path: TestFlight.** The same tick pulls new TestFlight feedback (comment, screenshots) and tester crash reports (comment, crash log) from App Store Connect, with the API key from `APPSTORE_KEY_ID`, `APPSTORE_ISSUER_ID` and `APPSTORE_KEY_PATH` in the environment. Screenshots and crash logs are saved under `signals/testflight/` (Apple's links expire). Each report goes to the triager like a user email, which reads its files; a bug's Plane item lists the build, device and files. There is no reply channel, and the tester's email is never stored. App Store crash reports are not in the API (its diagnostics cover only hangs, disk writes and launches).
- **Fast path: feedback and reviews.** When the metrics fetch (below) brings new in-app feedback and store reviews, the tick runs each one once through the same cheap model: a **lead** is a report an engineer could act on now (a specific bug with a version, device, model, error text or steps; a crash; a purchase or restore problem; something that broke after an update). A lead goes to the triager like an email, with its app version, and a bug gets a Plane item; there is no reply channel. Praise, vague complaints and feature wishes reach only the weekly judgment. The first run reached back 7 days.
- **Replies the PM waits on.** When a user report or reply (an email update, a GitHub follow-up comment, TestFlight, a feedback lead) lands on a Plane item with an open waiting-on (Dashboard, Waiting-on) older than the report, the PM hears of it whatever its severity, once per landing: the item, the source, a one-line gist and "you were waiting on this". `tools/signals replay POC-N` shows, without writing, which reports on an item would have done so.
- **Aggregation path: reviews, in-app feedback, vitals.** These come read-only from the metrics repo (`shared-context/metrics`), which already sorts reviews and feedback into a taxonomy of pain points and feature requests. `tools/signals digest --notify` runs inside that repo's weekly pipeline, after its fetch and before its product review.

## Weighing

Each item adds its source weight (GitHub 3 plus 0.5 per 👍, email 3, in-app feedback 1.5, review 1), halving every 10 days for pain points (cut at 30) and every 30 days for feature requests (cut at 90). An old need fades unless users keep raising it. The weight orders the data; it decides nothing.

## Judgment

The digest ends in a judgment written by an LLM, which reads the data and decides what is signal. The judge:

- Names the few things worth acting on this week. For each: what users hit or want, the evidence across sources (counts, versions, dates), whether a lesson, Plane item, GitHub issue or recent PR already covers it (check with `tools/context search`, `tools/plane issues POC`, `gh issue list`, `gh pr list --state all --search`), and a call: **ticket** (with its area), **check** (a cheap repro or code read decides it), **watch**, or **known** (including fixed in a merged PR not yet released).
- Reads the verbatim user text (`>` lines), not only the summary above it; summaries drop the detail that matters.
- Weighs a bug by its specificity, not its count. One report with an exact error message, a named server, model or device, or steps is a lead: **check** it against the code and recent PRs. Count matters for vague complaints and for feature requests.
- Merges what the taxonomy split: the same problem filed under different categories, or hiding in `other_*`, is one need.
- Calls out noise in one line each: a vague complaint nobody can act on, a spike that is just release-day volume, a request that conflicts with what the product is.
- Flags stale or missing sources, because a quiet week from a dead feed is not good news.
- Stays short: a headline sentence, then at most a screen. No restating the data.

Judgment calls stay in the digest; the operator or the PM files the **ticket** calls. The digest's path goes to both through agistry; for the PM it is the cue for the weekly re-rank (`context/issue-tracking.md`). The weekly product review reads the newest digest for its user-signal section instead of judging the reviews again.

## Dashboard

`tools/dashboard` writes `dashboard/index.html` (local, holds user text) every 5 minutes. It reads Plane live: one paginated list of POC items (state, priority, labels, last activity), and the comments of open items, cached in `signals/plane-comments.json` by each item's last activity and read at most 20 items a build (Plane allows about 60 calls a minute across our tools).

- **User reports.** One row per Plane item, with its live state and priority, its owner, and how many reports it carries; a bug with no item stands alone. Open rows sort by priority, then oldest first; a row opens to the latest Plane comment and each report's reasoning. Items closed in the last 30 days sit collapsed below; older ones drop off.
- **Requests.** Feature requests and questions with no Plane item, from the last 90 days, grouped by taxonomy theme with counts, so repeats show.
- **Plane · POC.** Items In Review and In Progress (and urgent or high in Todo or Backlog), with who is on each and their last activity.
- **Owner.** A live lane (an agistry session in this checkout named by the ref or by a `TASK-…` id its milestones carry, or a `pocketpal-lane-poc<N>` tmux pane), the PM's waiting-on, or a Plane assignee.
- **Waiting-on.** The PM's newest `[pm]` comment holding `waiting-on: <what> · check <time>` sets an item's waiting-on; the time is a date, a date and time, or a time on the day of the comment. A `[pm]` note without one leaves it standing; it ends only with a newer waiting-on, `[pm] waiting-on: none`, or the item closing.
- **Attention strip.** Only what needs someone now: an open urgent item, or a high one from a user report, with no lane, assignee or waiting-on; a user report newer than the PM's waiting-on with no `[pm]` comment since ("reply arrived, waiting-on is stale"); a waiting-on past its check; an item In Progress with no Plane activity for 3 days; failing CI on an active PR; crash rate over Play's bar; stale sources. Closed items never show.

Also on the page: the routed mail, release health, sessions and devices from agistry, open PRs, the latest judgment, and the weighted needs with their verbatim text. Store and usage metrics stay on the metrics repo's own dashboard, linked from the header.
