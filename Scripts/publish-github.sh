#!/bin/zsh
set -euo pipefail

REPO="seesaw-earth/MoveYears"                 # the site's address follows it: seesaw-earth.github.io/MoveYears
SITE="https://seesaw-earth.github.io/MoveYears"
BRANCH="main"

command -v git >/dev/null || { echo "git is required" >&2; exit 1; }
command -v gh >/dev/null || { echo "GitHub CLI (gh) is required: https://cli.github.com" >&2; exit 1; }

gh auth status

if [ ! -d .git ]; then
  git init -b "$BRANCH"
fi

git add .
if ! git diff --cached --quiet; then
  git commit -m "Open-source MoveYears 1.0 submission candidate"
fi

# MoveYears is a new app with its own repository. This tree was forked from MoveGrow, whose clone may still have
# MoveGrow's repository as `origin`: never push MoveYears there.
if git remote get-url origin >/dev/null 2>&1; then
  ORIGIN="$(git remote get-url origin)"
  case "$ORIGIN" in
    *"github.com/$REPO"|*"github.com/$REPO.git"|*"github.com:$REPO.git") git push -u origin "HEAD:$BRANCH" ;;
    *)
      echo "error: origin is $ORIGIN, not $REPO." >&2
      echo "Keep MoveGrow's remote under another name, then run this again:  git remote rename origin movegrow" >&2
      exit 1 ;;
  esac
else
  # The tree may be on another branch than main (the working branch it was delivered on): what is published is
  # this commit as `main`, which is where Pages is served from.
  gh repo create "$REPO" --public --source=. --remote=origin
  git push -u origin "HEAD:$BRANCH"
fi

# Publish /docs with GitHub Pages. POST creates Pages; PUT updates existing Pages.
if ! printf '%s' '{"source":{"branch":"main","path":"/docs"}}' | gh api -X POST "repos/$REPO/pages" --input - >/dev/null 2>&1; then
  printf '%s' '{"source":{"branch":"main","path":"/docs"}}' | gh api -X PUT "repos/$REPO/pages" --input - >/dev/null
fi

echo "Repository: https://github.com/$REPO"
echo "Privacy:   $SITE/privacy.html"
echo "Support:   $SITE/support.html"
echo "Home:      $SITE/"
echo "Tag v1.0.0 only after this source exactly matches the archived App Store build."
