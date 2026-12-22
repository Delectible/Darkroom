#!/bin/bash
# What do the other projects know that this copy doesn't? Reads each peer's
# docs/method (nothing is changed here) and prints the CHANGES entries missing
# from ours, then which files differ. Usage: docs/method/catch_up.sh [Name]
here=$(cd "$(dirname "$0")" && pwd); tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mine=$(git -C "$here" remote get-url origin 2>/dev/null | sed 's/\.git$//;s#.*/##' | tr A-Z a-z)
grep -v '^#' "$here/PEERS" | while read -r name url branch; do
  [ -n "$name" ] || continue
  [ -n "$1" ] && [ "$1" != "$name" ] && continue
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
