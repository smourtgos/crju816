#!/usr/bin/env bash
# The ONLY way to publish the course site, from either Mac.
# Adapted from the CRJU 705 publish.sh. First run on December 12, 2026: see
# PROJECT_NOTES.md, "First publish". The script pushes the built site to the
# gh-pages branch of origin. GitHub serves that branch only if the repository
# is public or the account's plan allows Pages from a private repository.
# Run ./publish.sh --dry-run first.
#
# What goes live is always a fresh full build of what is committed and pushed
# to GitHub, never whatever is in this machine's _site/. Then anything on
# gh-pages that the build no longer produces is deleted, because
# `quarto publish` only copies files over and never removes them.
#
#   ./publish.sh --dry-run   build and check everything, publish nothing
#   ./publish.sh             build, check, publish, prune gh-pages
#
# Stops before publishing if: the voice check fails, the repo has uncommitted
# or unpushed changes, it is behind GitHub, the render changes any tracked file
# (a frozen page re-ran: commit that first), or the build fails a check.
set -euo pipefail
cd "$(dirname "$0")"

PUBLISH_ID="crju816-gh-pages"   # must match the id in _publish.yml

DRY=0
[ "${1:-}" = "--dry-run" ] && DRY=1

WT=""
STALE="$(mktemp)"
cleanup() {
  rm -f "$STALE"
  if [ -n "$WT" ] && [ -d "$WT" ]; then git worktree remove --force "$WT" 2>/dev/null || true; fi
}
trap cleanup EXIT

die() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }

QUARTO="$(command -v quarto || true)"
[ -n "$QUARTO" ] || QUARTO=/Applications/RStudio.app/Contents/Resources/app/quarto/bin/quarto
[ -x "$QUARTO" ] || die "Quarto not found (neither on PATH nor bundled with RStudio)."

# Pushes of re-rendered figures can exceed git's default buffer.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.postBuffer GIT_CONFIG_VALUE_0=524288000

step "1. Voice check on the sources"
Rscript tools/lint-voice.R --selftest || die "The voice check failed its own self-test."
Rscript tools/lint-voice.R || die "Voice check failed. Fix the lines above."

step "2. Repo matches GitHub"
git remote get-url origin >/dev/null 2>&1 || die "No GitHub remote yet. Create the repo and add it as origin first."
[ -f _publish.yml ] || die "_publish.yml is missing. It names the publish target (see PROJECT_NOTES.md, First publish)."
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "Not on main."
git fetch -q origin main
HAVE_PAGES=1
git fetch -q origin gh-pages 2>/dev/null || HAVE_PAGES=0
[ -z "$(git status --porcelain)" ] || { git status --short; die "Uncommitted or untracked files. Commit (or remove) them, push, then rerun."; }
LOCAL="$(git rev-parse HEAD)"; REMOTE="$(git rev-parse origin/main)"
if [ "$LOCAL" != "$REMOTE" ]; then
  if git merge-base --is-ancestor HEAD origin/main; then die "Behind GitHub. Run: git pull"
  elif git merge-base --is-ancestor origin/main HEAD; then die "Unpushed commits. Run: git push"
  else die "main and origin/main have diverged. Sort that out first."; fi
fi
echo "main = origin/main = $(git rev-parse --short HEAD); Quarto $("$QUARTO" --version)"

step "3. Full render from scratch"
rm -rf _site
"$QUARTO" render

step "4. Render left the repo untouched"
[ -z "$(git status --porcelain)" ] || { git status --short; die "The render changed tracked files (a frozen page re-executed, a generated file changed, or stray output). Review, commit, push, then rerun."; }
echo "clean"

step "5. Checks on _site"
[ -f _site/index.html ] || die "_site/index.html missing."
[ ! -e _site/_private ] || die "_private/ is in _site."
[ ! -e _site/.claude ] || die ".claude/ is in _site."
LEAKS="$(grep -rlE --include='*.html' -e '-key\.(html|qmd|R)|_private/' _site || [ $? -eq 1 ])" \
  || die "The answer-key check itself failed."
[ -z "$LEAKS" ] || { echo "$LEAKS" | head -5; die "A page links to an answer key or _private/."; }
KEYTEXT="$(grep -rli --exclude-dir=site_libs 'answer key' _site || [ $? -eq 1 ])"
[ -z "$KEYTEXT" ] || { echo "$KEYTEXT" | head -5; die "The phrase 'answer key' appears in the built site."; }
KEYFILES="$(find _site -name '*key*' -not -path '*site_libs*')"
[ -z "$KEYFILES" ] || { echo "$KEYFILES" | head -5; die "A file with 'key' in its name is in the built site."; }
BIG="$(find _site -type f -size +45M)"
[ -z "$BIG" ] || { echo "$BIG"; die "A file over 45 MB is in the built site (GitHub rejects files over 100 MB)."; }
Rscript tools/lint-voice.R --site || die "Voice check failed on the rendered site."
echo "ok"

step "6. Files on gh-pages that this build no longer produces"
if [ "$HAVE_PAGES" = 1 ]; then
  comm -23 <(git ls-tree -r --name-only origin/gh-pages | sort) \
           <(cd _site && find . -type f | sed 's|^\./||' | sort) \
    | grep -vxE '\.nojekyll|CNAME' > "$STALE" || true
  if [ -s "$STALE" ]; then sed 's/^/  /' "$STALE"; echo "($(wc -l < "$STALE" | tr -d ' ') files)"; else echo "none"; fi
else
  echo "no gh-pages branch yet (first publish)"
fi

if [ "$DRY" = 1 ]; then
  step "Dry run: nothing published. The build above is what ./publish.sh would ship."
  exit 0
fi

if [ "$HAVE_PAGES" = 0 ]; then
  # On a first publish Quarto asks "Publish site to ... using gh-pages? (Y/n)"
  # even with --no-prompt, and repeats the question without end when no terminal
  # is attached. It asks only when GitHub has no gh-pages branch. So make the
  # branch here: one empty commit, pushed, with the working tree left alone.
  step "First publish: create the gh-pages branch on GitHub"
  EMPTY_TREE="$(git hash-object -w -t tree /dev/null)"
  FIRST_COMMIT="$(git commit-tree "$EMPTY_TREE" -m "Initializing gh-pages branch")"
  git push -q origin "$FIRST_COMMIT:refs/heads/gh-pages"
  echo "created"
fi
git ls-remote --quiet --exit-code origin gh-pages >/dev/null \
  || die "GitHub has no gh-pages branch, so Quarto would stop to ask a question. Nothing was published."

step "7. Publish"
"$QUARTO" publish gh-pages --id "$PUBLISH_ID" --no-prompt --no-browser --no-render

if [ -s "$STALE" ]; then
  step "8. Delete stale files from gh-pages"
  WT="$(mktemp -d)"
  git fetch -q origin gh-pages
  git worktree add -q "$WT" origin/gh-pages
  (cd "$WT" && tr '\n' '\0' < "$STALE" | xargs -0 git rm -q --ignore-unmatch \
     && if git diff --cached --quiet; then
          echo "already gone: the publish step removed them itself"
        else
          git commit -q -m "Remove files the site no longer builds" \
            && git push -q origin HEAD:gh-pages
        fi)
fi

step "Done. GitHub Pages takes a minute or two to deploy; check the live site after."
