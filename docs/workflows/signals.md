# User signals

`tools/signals` turns what users report into a short, weighted view, in **shadow mode**: it triages, weighs and digests, but creates no tickets and posts no comments. The store (`signals/`) is local only; user text never goes into public artifacts.

## Paths

- **Fast path: GitHub issues.** `tools/signals tick` runs every 15 minutes from cron. It pulls new issues, and the `pocketpal-triager` role judges each one: kind, severity, area, taxonomy category, duplicates, known cause, missing details, and a draft reply. The tool applies the proposed labels (allowlist only, and only to issues nobody has labelled yet), and sends a P0 to `operator` over agistry. The draft reply is stored, not posted.
- **Aggregation path: reviews, in-app feedback, vitals.** These come read-only from the advisory pipeline (`founder-advisory-board/shared-context/metrics`), which already sorts reviews and feedback into the taxonomy. `tools/signals digest --notify` runs weekly after it.

## Weighing

Each item adds its source weight (GitHub 3 plus 0.5 per 👍, in-app feedback 1.5, review 1), halving every 10 days for pain points (cut at 30) and every 30 days for feature requests (cut at 90). An old need fades unless users keep raising it. A need is a **candidate** at weight 5 and 3 items, excluding `other_*`. These numbers are a guess to calibrate against.

## Calibration

Mark each digest line `useful`, `noise` or `known` (`tools/signals mark`); `tools/signals calibration` shows the split per source. Leave shadow mode per source only when its marks show the signal: then candidates become Plane tickets in the area's module.
