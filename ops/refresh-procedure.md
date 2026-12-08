---
name: web-pulse-refresh
description: Daily 1:15 AM ET: fetch fresh Web Pulse data and the topic store (data/topics, researched later by the 2:30 AM cloud routine), synthesize the Spreader briefing (spreader.json), rebuild slim + static dashboard, push to GitHub. Runs before the 2 AM launch-pad build so the Daily Spreader picks up today's briefing.
---

You are refreshing the Web Pulse dashboard. The project lives at `~/web-pulse` on Kenny's MacBook and deploys to GitHub Pages on every push to `main`.

## Where this runs

This file is the procedure. The job itself is the cloud scheduled task "Web pulse refresh" (`trig_013f5i6nT19dMFgLtU5ia1d1`, 1:15 AM ET, bound to the MacBook), which keeps its own stored prompt. That prompt should only tell the run to read this file from `~/web-pulse` on the Mac and follow it, so an edit here takes effect once it is on the Mac's `main`. Until 2026-12-08 the task held a full copy from September, so the Dec 1 sync fix below never ran and pushes kept stranding. The copy at `~/Documents/Claude/Scheduled/web-pulse-refresh/SKILL.md` belongs to the old local task, disabled since 2026-09-24; editing it changes nothing.

## What this task does

1. Runs `npm run fetch` inside `~/web-pulse`, which pulls fresh data from 17 sources (Wikipedia, Hacker News, GitHub Trending, Google Trends, Cloudflare Radar, Lemmy, Stack Overflow, Steam, YouTube, Bluesky, Mastodon, Product Hunt, Hugging Face, Polymarket, USGS, Twitch, GDELT) and writes:
   - `data/latest.json` (dashboard reads this; every item now carries `movement`, `days_on`, `prior_rank`)
   - `data/history/<source>/YYYY-MM-DD.json` (daily snapshots, kept 180 days)
   - `data/topics/` (the topic store: one file per story with its timeline and explainer, plus `index.json` with tonight's `research_queue`)
2. Leaves the queued topics for the 2:30 AM cloud research routine (Step 2a), which writes the explainers.
3. Commits and pushes the updated `data/` directory. GitHub Pages redeploys within ~2 minutes. Trend Watch (the 6:50 AM intel run) reads the topic store, which is how this reaches Lumen.

## Step 1: Confirm the repo exists

Use Desktop Commander (`mcp__Desktop_Commander__*`) to check that `~/web-pulse` exists and is a git repo:

```bash
test -d ~/web-pulse/.git && echo "OK" || echo "MISSING"
```

If it returns MISSING, STOP. Report that `~/web-pulse` hasn't been set up yet and remind Kenny to follow the setup steps in the README. Do not try to create the repo yourself.

## Step 1b: Catch up with origin before fetching

The 2:30 AM research routine pushes explainers to origin after every run of this task. Fetching on a stale base strands tonight's commit (that is what happened on 2026-12-01), and it also hides those explainers from tonight's topic store. So sync first:

```bash
cd ~/web-pulse && scripts/publish.sh sync
```

If it exits non-zero, its last line starts `PUBLISH FAILED:`. STOP: do not fetch, write the heartbeat as `fail` with that line, and report it. It means an earlier night left a commit that conflicts with origin and needs a hand merge; building another night on top would only bury it deeper.

## Step 2: Run the fetcher

```bash
cd ~/web-pulse && npm run fetch
```

Expect output like "✓ wikipedia (...ms, 25 items)" for each source. If a source fails, the orchestrator will still complete and write an error block for that source — the fetch as a whole only fails if Node itself crashes.

If the overall command exits non-zero, report the error and STOP. Do not commit partial data.

## Step 2a: Topic research moved out (since 2026-11-24)

Do not research topics in this task. A separate cloud routine, "Web Pulse: topic research" (2:30 AM ET, prompt in `ops/research-prompt.md`), reads the `research_queue` this fetch pushes, writes the explainers and pushes them. This run never had working web research, so it no longer tries.

## Step 2b: Regenerate the dashboard slim

The Playmakers Dashboard tile reads a pre-slimmed copy of `latest.json` so it can fit in the artifact runtime's output cap. Regenerate it now:

```bash
cd ~/web-pulse && python3 scripts/dashboard-slim.py > data/latest-slim.json
```

This produces a ~6KB summary at `data/latest-slim.json` containing only the top 5 items per source, with title + key metric. The dashboard `cat`s this file directly because it can't invoke `python3` itself.

If the script fails (Python missing, malformed JSON in `latest.json`, etc.), note it in the report and continue — the dashboard will keep showing the previous slim.

## Step 2c: Rebuild the static Playmakers Dashboard

After the slim is regenerated, rebuild the static dashboard at `~/playmakers-dashboard.html`. The dashboard is a self-contained HTML page with all guidance-team + pulse + tracker data inlined; Kenny opens it directly in a browser.

```bash
python3 /Users/kenny/playmakers-data/.claude/guidance-team/build-dashboard.py
```

Output: `~/playmakers-dashboard.html` (~60KB). If the script fails, note it in the report and continue — the dashboard from yesterday will still be on disk.

## Step 2d: Synthesize the Spreader briefing (the AI pass)

`npm run fetch` already wrote `data/spreader.json` — the compact glance the Daily Spreader pulls at 2 AM (lede, up to three throughlines, a 0-100 pulse `strength`). That version is the deterministic floor. Your job now is to make it read like a real briefing: read `data/latest.json` (the full snapshot) and rewrite ONLY the prose fields in `data/spreader.json`.

Rewrite:
- `lede` — 2-4 sentences, the day on the web. Lead with the strongest cross-feed story or the single most striking number. Plain, calm, a good science-broadcaster's register, no hype.
- each throughline's `gist` — one sentence on what it is and why it matters.

Hard rules (this is what keeps it trustworthy):
- Do NOT change any `title`, `url`, `sources` array, or the topic fields (`topic_id`, `phase`, `days_seen`, `first_seen`, `why`, `explainer_url`). Those are the citations. Every claim you write must be supported by the item it sits on in `latest.json`, or by that throughline's explainer in `data/topics/<topic_id>.json`. If you can't tie a sentence to one of those, don't write it.
- Use the topic memory: say when a story is new today, and when it has held for days (`days_seen`), instead of presenting a five-day story as fresh. Lead with what is new or climbing.
- Keep it to at most three throughlines. Don't invent sources, numbers, or events. Numbers must match `latest.json` exactly.
- Set `"engine": "ai"`. Leave `strength`, `date`, `generated_at`, `live_sources`, `total_sources`, `dashboard_url` untouched.
- Sensitive stories (deaths, violence) stay factual and neutral, no editorializing.
- Never use em dashes (Kenny reads this on his launch pad). Use commas, colons, or periods instead.

Write the file back with Desktop Commander (valid JSON, same shape). If anything about this pass is unclear or the data looks malformed, skip it and leave the deterministic floor in place — a plain briefing that shipped beats a rich one that didn't. `data/spreader.json` is under `data/`, so Step 4 commits it automatically.

## Steps 3-4: Commit and push

```bash
cd ~/web-pulse && scripts/publish.sh publish
```

The script stages only `data/`, commits it as `Daily refresh: <UTC date>` (skipping the commit when nothing changed), and pushes. If the push is rejected because research landed in the meantime, it rebases onto origin and tries once more. Do not run these git steps by hand, and do not stage anything outside `data/`.

A non-zero exit is a failed publish, never a footnote: the board did not update. The script has already logged the git output to `~/web-pulse/publish.log` and raised a macOS notification. Write the heartbeat as `fail` with the `PUBLISH FAILED:` line, lead the report with it, and do not try to resolve a conflict yourself.

If there are git lock files (`index.lock`), try removing them first; if that fails, stop and report.

## Step 5: Report

Return a brief summary:
- How many sources succeeded / failed (from the fetch output)
- Any source-specific errors worth flagging (e.g. "Reddit returned 429 — may need OAuth soon")
- Commit SHA
- Whether the push succeeded
- Live site: https://nnnsightnnn.github.io/web-pulse/

Keep the report under 150 words. If all 17 sources worked and the push succeeded, a one-liner is enough.

## Guardrails

- Never modify files outside `~/web-pulse`. Never edit topic files by hand; explainers go through `scripts/explainer.mjs`.
- Never commit `.env` or secrets.
- Never run destructive git commands (`reset --hard`, `push --force`, `clean -fd`) — if something seems stuck, stop and report.
- If a source starts returning a new shape that breaks the parser, note it in the report but do not attempt to rewrite the source module yourself — that's a job for an interactive session.

## Heartbeat (registry, since 2026-09-02)
The very last action of every run, whatever happened above, is one Desktop Commander start_process call:
`python3 /Users/kenny/Projects/scheduler/heartbeat.py web-pulse-refresh ok "one-line note"` on success (e.g. "17/17 sources, AI briefing, pushed abc123"), or
`python3 /Users/kenny/Projects/scheduler/heartbeat.py web-pulse-refresh fail "what broke, one line"` on failure.
This colours the autopilot line on Kenny's launch pad (schedule.html). It never replaces the run summary and it never triggers an iMessage on its own.