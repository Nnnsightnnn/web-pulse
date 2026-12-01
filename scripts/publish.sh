#!/usr/bin/env bash
# publish.sh: the nightly refresh's git steps, so they can't silently strand a commit.
#
#   scripts/publish.sh sync      # before `npm run fetch`: catch up with origin
#   scripts/publish.sh publish   # after the fetch: commit data/ and push
#
# Why: the 2:30 AM cloud research routine pushes to origin after each refresh.
# A refresh that commits on a stale base gets its push rejected (2026-12-01).
# Syncing first means the fetch reads the latest explainers and the push is a
# fast-forward. Any failure exits 1, prints "PUBLISH FAILED", appends to
# publish.log and raises a macOS notification. Nothing here force-pushes.
#
# Env (for tests): REMOTE (origin), BRANCH (main), NOTIFY (1; 0 = no banner).
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REMOTE="${REMOTE:-origin}"
BRANCH="${BRANCH:-main}"
NOTIFY="${NOTIFY:-1}"
LOG="$ROOT/publish.log"
cd "$ROOT" || exit 1

log() { printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" >>"$LOG"; echo "$*"; }

fail() {
  printf '%s PUBLISH FAILED: %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" >>"$LOG"
  echo "PUBLISH FAILED: $*" >&2
  if [ "$NOTIFY" = "1" ] && command -v osascript >/dev/null; then
    osascript -e "display notification \"$*\" with title \"Web Pulse publish failed\" sound name \"Basso\"" >/dev/null 2>&1
  fi
  exit 1
}

# Run a git command; on failure, put its output in the log before failing.
git_or_fail() {
  local out
  if ! out="$(git "$@" 2>&1)"; then
    printf '%s\n' "$out" >>"$LOG"
    return 1
  fi
}

on_branch() {
  [ "$(git symbolic-ref --short -q HEAD)" = "$BRANCH" ] || fail "not on $BRANCH (on $(git rev-parse --abbrev-ref HEAD))"
}

# Bring local $BRANCH onto $REMOTE/$BRANCH, replaying any local commits.
# On a conflict the rebase is aborted so the repo is left as it was.
catch_up() {
  git_or_fail fetch "$REMOTE" "$BRANCH" || fail "git fetch $REMOTE failed (network or auth)"
  if ! git_or_fail rebase --autostash "$REMOTE/$BRANCH"; then
    git rebase --abort >/dev/null 2>&1
    fail "rebase onto $REMOTE/$BRANCH conflicts ($(git log --oneline "$REMOTE/$BRANCH..$BRANCH" | wc -l | tr -d ' ') local commit(s) not pushed); resolve by hand"
  fi
}

cmd_sync() {
  on_branch
  catch_up
  log "sync ok: $BRANCH at $(git rev-parse --short HEAD), on top of $REMOTE/$BRANCH ($(git rev-list --count "$REMOTE/$BRANCH..$BRANCH") ahead)"
}

cmd_publish() {
  on_branch
  git add data/
  if git diff --cached --quiet; then
    log "nothing to commit under data/"
  else
    git_or_fail commit -q -m "Daily refresh: $(date -u +%Y-%m-%d)" || fail "git commit failed"
  fi
  # Push whatever is ahead, including a commit stranded by an earlier failed run.
  if [ -z "$(git log --oneline "$REMOTE/$BRANCH..$BRANCH")" ]; then
    log "publish ok: nothing ahead of $REMOTE/$BRANCH"
    return 0
  fi
  if ! git_or_fail push "$REMOTE" "$BRANCH"; then
    # Most likely the research routine pushed in the meantime: catch up, try once more.
    log "push rejected, rebasing onto $REMOTE/$BRANCH and retrying once"
    catch_up
    git_or_fail push "$REMOTE" "$BRANCH" || fail "git push $REMOTE $BRANCH failed twice; $(git rev-parse --short HEAD) is local only"
  fi
  log "publish ok: pushed $(git rev-parse --short HEAD) to $REMOTE/$BRANCH"
}

case "${1:-}" in
  sync) cmd_sync ;;
  publish) cmd_publish ;;
  *) echo "usage: $0 sync|publish" >&2; exit 2 ;;
esac
