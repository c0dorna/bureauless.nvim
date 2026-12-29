#!/bin/sh
# Publishes the recordings in $BUILD to the `assets` branch, which is always one commit: what it
# held before, with the new files in place of the old, squashed and force-pushed. The README
# links each file by name on that branch, so a new version needs no README change.
set -e
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
BUILD="${BUILD:-/tmp/bureauless-record}"
tmp=$(mktemp -d)
trap 'git -C "$root" worktree remove --force "$tmp" 2>/dev/null; git -C "$root" branch -D assets-publish -q 2>/dev/null; rm -rf "$tmp"' EXIT
git -C "$root" worktree add -q --detach "$tmp"
cd "$tmp"
git checkout -q --orphan assets-publish
git rm -rqf . 2>/dev/null || true
if git -C "$root" fetch -q origin assets 2>/dev/null; then git checkout -q FETCH_HEAD -- . 2>/dev/null || true; fi
cp "$BUILD"/*.gif "$BUILD"/*.png . 2>/dev/null || true
git add -A
git commit -qm "docs: recordings for the README" -m "Made by .github/record/run.sh from a real Neovim and Claude Code, answered by the test suite's stand-in API."
git push -qf origin HEAD:assets
echo "published: $(ls *.gif *.png | wc -l) files"
