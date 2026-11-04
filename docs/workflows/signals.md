# User signals

`tools/signals` turns what users report into work: GitHub bugs become Plane items as they arrive, and everything else feeds a weekly judgment. It never posts on GitHub. The store (`signals/`) is local only; user text never goes into public artifacts.

## Paths

- **Fast path: GitHub issues.** `tools/signals tick` runs every 15 minutes from cron. It pulls new issues, and the `pocketpal-triager` role judges each one: kind, severity, area, taxonomy category, duplicates, known cause, missing details, and a draft reply. For a bug it also reads the code and its recent history, names a suspect change, and gives a fixability verdict. The tool then:
  - applies the GitHub type labels (allowlist only, and only to issues nobody has labelled yet);
  - for a bug, comments on the Plane item that already tracks it, or creates one in POC (Backlog, priority from severity, labels `Bug`, `signals`, and the fixability: `clear-fix`, `needs-review` or `lacking-context`);
  - sends a P0 to `operator` over agistry.

  Fixability lives in Plane, never on GitHub: it routes our work, and `clear-fix` items are what the PM dispatches first. The draft reply is stored, not posted.
- **Aggregation path: reviews, in-app feedback, vitals.** These come read-only from the advisory pipeline (`founder-advisory-board/shared-context/metrics`), which already sorts reviews and feedback into the taxonomy. `tools/signals digest --notify` runs weekly after it.

## Weighing

Each item adds its source weight (GitHub 3 plus 0.5 per 👍, in-app feedback 1.5, review 1), halving every 10 days for pain points (cut at 30) and every 30 days for feature requests (cut at 90). An old need fades unless users keep raising it. The weight orders the data; it decides nothing.

## Judgment

The digest ends in a judgment written by an LLM, which reads the data and decides what is signal. The judge:

- Names the few things worth acting on this week. For each: what users hit or want, the evidence across sources (counts, versions, dates), whether a lesson, Plane item, GitHub issue or recent PR already covers it (check with `tools/context search`, `tools/plane issues POC`, `gh issue list`, `gh pr list --state all --search`), and a call: **ticket** (with its area), **check** (a cheap repro or code read decides it), **watch**, or **known** (including fixed in a merged PR not yet released).
- Reads the verbatim user text (`>` lines), not only the summary above it; summaries drop the detail that matters.
- Weighs a bug by its specificity, not its count. One report with an exact error message, a named server, model or device, or steps is a lead: **check** it against the code and recent PRs. Count matters for vague complaints and for feature requests.
- Merges what the taxonomy split: the same problem filed under different categories, or hiding in `other_*`, is one need.
- Calls out noise in one line each: a vague complaint nobody can act on, a spike that is just release-day volume, a request that conflicts with what the product is.
- Flags stale or missing sources, because a quiet week from a dead feed is not good news.
- Stays short: a headline sentence, then at most a screen. No restating the data.

Judgment calls stay in the digest; the operator or the PM files the **ticket** calls. The advisory PM review reads the newest digest for its user-signal section instead of judging the reviews again.

## Dashboard

`tools/dashboard` writes `dashboard/index.html` (local, holds user text): triaged issues with their reasoning, release health, sessions and devices from agistry, open PRs, Plane POC in flight, the latest judgment, and the weighted needs with their verbatim text. A strip on top lists what needs a look, including stale sources. Business metrics stay on the advisory founder dashboard, linked from the header.
