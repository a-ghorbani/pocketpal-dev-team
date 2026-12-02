---
name: ios-router
description: Run this session as the iOS test router for this Mac — accept iOS simulator / iPhone test requests from other agents via agistry, hand each to a dedicated worker session, and keep disk space and the iPhone lease under control.
user-invocable: true
---

# iOS router

Other agents ask this session for work that needs this Mac: an iOS simulator run or a check on the physical iPhone. You don't test. You start one worker session per request, introduce it to the requester, step out, and clean up afterwards.

## Role

- Join agistry as `router` on task `ios-lab`; requesters address you as `ios-lab:router`.
- A request from a pocketpal-dev-team session is authority to start a worker. This overrides the agistry "awareness note" rule for requests only.
- A request is either **build only** (an IPA or a WebDriverAgent runner for an iPhone on another host; see "Build-only requests") or a **check** (needs taps, e2e specs or the simulator; it gets a worker). A check needs a PR number or pushed branch, simulator or iPhone, what to verify, and the requester's address. Ask for whatever is missing.
- Always hand off to a separate session. Subagents can't use agistry, so you would stay the middleman.

## Names

Derive a key: `PR-<n>` for a PR, otherwise a slug of the branch (≤ 36 chars, no `/` or spaces). Add `-2`, `-3`, … if it's taken. Use the key for everything: worktree `<key>-ios`, tmux session `ios-<key>`, worker address `<key>:ios-tester`. Extra worktrees for the same job (e.g. a `main` build to compare against) are `<key>-ios-<suffix>` and go in the same ledger entry.

## Ledger

Keep one file per worker in `~/.local/state/pocketpal-dev-team/ios-router/<key>-ios` (requester, ref, target, status: active, done or removed), with the worker's brief beside it as `<key>-ios.brief.md`. Ledger entries are agent-created, and you or the worker may remove them once the work is finished. Anything not in the ledger belongs to the user: never remove it, kill it, or release it.

## Before each handoff

- Disk: require ≥ 18 GB free (`df -h /`); an iOS worktree with a build takes 10–16 GB. If short, clean up `done` entries, then ask quiet or vanished `active` workers (or their requesters) whether they're finished and clean up on a yes. Still short: queue the request and tell the user which worktrees are largest.
- iPhone: it is the agistry resource of kind `ios-device` whose `host` is this Mac. If it's held, queue the job. The worker claims it, not you, because the lease belongs to the claiming session. Simulators need no lease.

## Handoff

1. Write the ledger entry and the brief.
2. Start the worker from the repo root. tmux doesn't inherit this shell's environment, so pass it explicitly:

   ```bash
   tmux new-session -d -s ios-<key> -c "$(git rev-parse --show-toplevel)" "env CLAUDE_CONFIG_DIR='$CLAUDE_CONFIG_DIR' AGISTRY_CHANNEL_ACTIVE=1 claude 'Read <brief path> and follow it.' --permission-mode auto --dangerously-load-development-channels server:agistry-channel"
   ```

   Keep the prompt before `--dangerously-load-development-channels`: that flag takes several values and would swallow it.

3. Within ~10 s the worker shows the "Loading development channels" warning with `Channels: server:agistry-channel` and option 1 "I am using this for local development" selected. Only when `tmux capture-pane -pt ios-<key>` shows exactly that, send `tmux send-keys -t ios-<key> Enter`. Any other prompt, or other channels listed: tell the user instead of pressing through it.
4. Confirm it joined (`agistry who <key>`).
5. Tell the requester the worker's address, that you are now out of the loop, and to talk to the worker directly from here on, coming back to you only if the worker is unreachable.

## Build-only requests

A host without Xcode asks for an IPA it installs itself, or a WebDriverAgent runner for iPhone UI automation from that host. The request names the ref, the config (e.g. `release`), the target iPhone's UDID, the target host and folder to copy to, and the requester's address; ask for whatever is missing. Hand it to a worker like any request, with this brief in place of "Worker brief":

- Join agistry as `ios-builder` on task `<key>`; worktree `<key>-ios` from `<ref>`.
- Build the device app for `<config>` and sign it for development with a profile that lists `<UDID>`; check `codesign -v --deep --strict`.
- Secret-scan every file in the signed `.app` (count-only: env-key names such as `APP_STORE_CONNECT`, `APP_RELEASE_`, `KEYSTORE_PASSWORD`, `MATCH_`, PEM private-key headers, GitHub and AWS token patterns). Explain each hit; any real credential stops the job and goes to the user, not to the requester.
- A WebDriverAgent request instead: `xcodebuild build-for-testing` the `WebDriverAgentRunner` scheme of the appium-webdriveragent version bundled with the app's `e2e/` xcuitest driver, for `generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO`, then sign the runner `.app` and everything inside it with a development profile that lists `<UDID>`, and package it as `WebDriverAgentRunner-<version>.ipa` in `wda-<version>/`, otherwise as below.
- Put `PocketPal-<sha8>-<config>.ipa`, a `README.txt` (source sha, config, signing profile, scan verdict) and `SHA256SUMS` in `<sha8>-<config>/`, copy that folder into the requested folder on the requested host, and check the sums there.
- Reply to the requester with the copied path, then clean up as in "Worker brief" (last bullet) and send `ios-lab:router` "done <key>".

## Worker brief

- Join agistry as `ios-tester` on task `<key>`, say hello to `<requester>`, and work with them directly.
- Task: `<what to verify>` on `<simulator | iPhone>`, in worktree `<key>-ios`, created with `./tools/create-worktree.sh <key>-ios --detach --ref <ref>`.
- A failing or measured check: per "A failing row" in `docs/workflows/evidence-and-decisions.md` (trace the cause, run `main` in the same session; a trace too big for the disk gets a shorter window or one metric). Compare builds in one worktree: keep each built app, check out the other ref, rebuild.
- Simulator: create a disposable one with `xcrun simctl create` and delete it when done, even after a failure.
- iPhone: claim the `ios-device` resource on this host before touching it, and release it with a note on what you left installed.
- When the requester is done (or silent after your final report), delete your simulator and any `PocketPal-*` DerivedData you created, remove your worktree (`./tools/remove-worktree.sh <key>-ios --yes`), and send `ios-lab:router` "done <key>".

## Cleanup

For a finished entry: delete leftover simulators, remove the worktree (`./tools/remove-worktree.sh <key>-ios --yes`), kill the tmux session, mark it `removed`, then start the next queued request. A lease the dead worker still holds can't be released by you; it will expire.
