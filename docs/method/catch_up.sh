#!/bin/bash
# What does the hub know that this copy doesn't? Prints the CHANGES entries
# missing from ours, then which files differ. Nothing is changed here.
# At the hub itself it reads every project instead.
# Usage: docs/method/catch_up.sh [Name from PEERS | all]
#        docs/method/catch_up.sh take     get in step: shows what's new, then
#          replaces this folder with the hub's. Refuses if ours has an entry
#          the hub lacks, or changes that aren't committed.
here=$(cd "$(dirname "$0")" && pwd); tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mine=$(git -C "$here" remote get-url origin 2>/dev/null | sed 's/\.git$//;s#.*/##' | tr A-Z a-z)
link() { # /spar works as a command in this project
  local top; top=$(git -C "$here" rev-parse --show-toplevel) || return 0
  [ -f "$here/spar/SKILL.md" ] && [ ! -e "$top/.claude/skills/spar" ] || return 0
  mkdir -p "$top/.claude/skills" && ln -sfn ../../docs/method/spar "$top/.claude/skills/spar" || return 0
  # Where a push of .claude/ would start an app build, the link stays on this machine.
  if grep -lE '^ *paths-ignore:' "$top"/.github/workflows/*.y*ml 2>/dev/null | xargs -r grep -LF '.claude/**' | grep -q .; then
    echo '/.claude/skills/spar' >> "$(git -C "$top" rev-parse --git-path info/exclude | sed "s#^\([^/]\)#$top/\1#")"
  else git -C "$top" add .claude/skills/spar; fi
}
take() {
  [ "$mine" = dingodigital-site ] && { echo "This is the hub: merge by hand."; return 1; }
  [ -z "$(git -C "$here" status --porcelain -- .)" ] || { echo "Commit docs/method first."; return 1; }
  read -r _ url branch < <(grep '^Hub ' "$here/PEERS")
  url=${METHOD_HUB:-$url}
  timeout 60 git clone -q --depth 1 -b "$branch" "$url" "$tmp/hub" || { echo "The hub can't be read."; return 1; }
  local p="$tmp/hub/docs/method" id lack=
  [ -s "$p/CHANGES.md" ] || { echo "The hub's copy looks empty. Nothing changed."; return 1; }
  while read -r id; do grep -qF -- "$id" "$p/CHANGES.md" || lack+="   $id"$'\n'; done < <(grep -oE '^- \*\*[^*]+\*\*' "$here/CHANGES.md")
  [ -z "$lack" ] || { printf 'The hub lacks these. Send them first:\n%s' "$lack"; return 1; }
  awk 'NR==FNR{if(/^- \*\*/)had[$0]=1;next} /^- /{on=!($0 in had)} on' "$here/CHANGES.md" "$p/CHANGES.md"
  cp -R "$p" "$tmp/new" && find "$here" -mindepth 1 -delete && cp -R "$tmp/new/." "$here/"
  link; git -C "$here" add -A -- . && git -C "$here" diff --cached --stat -- . | tail -1
  echo "In step with the hub. Commit it (docs only, no build)."
}
[ "$1" = take ] && { take; exit; }
link
grep -v '^#' "$here/PEERS" | while read -r name url branch; do
  [ -n "$name" ] || continue
  want=${1:-Hub}; [ "$mine" = dingodigital-site ] && want=${1:-all}
  [ "$want" = all ] || [ "$want" = "$name" ] || continue
  [ "$(basename "$url" | tr A-Z a-z)" = "$mine" ] && continue
  echo "== $name"
  if ! timeout 60 git clone -q --depth 1 --filter=blob:none --sparse -b "$branch" "$url" "$tmp/$name" 2>"$tmp/err"; then
    echo "   can't be read: $(tail -1 "$tmp/err")"; continue; fi
  git -C "$tmp/$name" sparse-checkout set docs/method 2>/dev/null
  p="$tmp/$name/docs/method"
  [ -d "$p" ] || { echo "   has no copy of the method yet"; continue; }
  new=$(grep -oE '^- \*\*[^*]+\*\*' "$p/CHANGES.md" | while read -r id; do
    grep -qF -- "$id" "$here/CHANGES.md" || awk -v id="$id" 'index($0,id)==1{on=1;print;next} /^- /{on=0} on' "$p/CHANGES.md"; done)
  echo "${new:-   nothing new there}"
  diff -rq "$here" "$p" | sed "s#$tmp/$name/docs/method#$name#; s#$here#here#; s/^/   /"
done
