#!/bin/bash
# Gets this project's copy of the method in step with the hub's, and prints what's new.
# Nothing of yours is lost: what you changed and the hub hasn't weighed yet stays; what
# the hub has weighed is replaced, and any words of yours that go are shown.
# Usage: docs/method/catch_up.sh                  in step (at the hub: what the projects know)
#        docs/method/catch_up.sh look [Name|all]  only look, change nothing
here=$(cd "$(dirname "$0")" && pwd); tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mine=$(git -C "$here" remote get-url origin 2>/dev/null | sed 's/\.git$//;s#.*/##' | tr A-Z a-z)
ids() { grep -oE '^- \*\*[^*]+\*\*' "$1"; }
missing() { ids "$1" | while read -r id; do grep -qF -- "$id" "$2" || echo "$id"; done; } # in $1, not in $2
entries() { while read -r id; do awk -v id="$id" 'index($0,id)==1{on=1;print;next} /^- /{on=0} on' "$1"; done; }

link() { # every folder with a SKILL.md works as a command here
  local top skill d; top=$(git -C "$here" rev-parse --show-toplevel) || return 0
  for d in "$here"/*/SKILL.md; do
    skill=$(basename "$(dirname "$d")"); [ ! -e "$top/.claude/skills/$skill" ] || continue
    mkdir -p "$top/.claude/skills" && ln -sfn "../../docs/method/$skill" "$top/.claude/skills/$skill" || continue
    echo "New command: /$skill (until the next start, read docs/method/$skill/SKILL.md)"
    # Where a push of .claude/ would start an app build, the link stays on this machine.
    if grep -lE '^ *paths-ignore:' "$top"/.github/workflows/*.y*ml 2>/dev/null | xargs -r grep -LF '.claude/**' | grep -q .; then
      echo "/.claude/skills/$skill" >> "$(git -C "$top" rev-parse --git-path info/exclude | sed "s#^\([^/]\)#$top/\1#")"; local=1
    else git -C "$top" add ".claude/skills/$skill"; fi
  done
  [ -z "$local" ] || echo "These commands go with this container: put '.claude/**' under paths-ignore in the build workflow, with your next push."
}

fetch() { # url branch folder
  timeout 90 git clone -q --filter=blob:none --single-branch --sparse -b "$2" "$1" "$3" 2>"$tmp/err" && git -C "$3" sparse-checkout set docs/method 2>/dev/null
}

take() {
  local url branch p f waiting
  [ -z "$(git -C "$here" status --porcelain -- .)" ] || { echo "Commit docs/method first."; return 1; }
  read -r _ url branch < <(grep '^Hub ' "$here/PEERS")
  fetch "${METHOD_HUB:-$url}" "$branch" "$tmp/hub" || { echo "The hub can't be read: $(tail -1 "$tmp/err")"; return 1; }
  p="$tmp/hub/docs/method"; [ -s "$p/CHANGES.md" ] || { echo "The hub's copy looks empty. Nothing changed."; return 1; }
  missing "$p/CHANGES.md" "$here/CHANGES.md" | entries "$p/CHANGES.md"
  # A file is yours when the hub never had it like this.
  git -C "$tmp/hub" log --raw --no-abbrev --no-renames --format= -- docs/method | awk '{print $4}' | sort -u > "$tmp/known"
  missing "$here/CHANGES.md" "$p/CHANGES.md" > "$tmp/waiting"; waiting=$(cat "$tmp/waiting")
  cp -R "$p" "$tmp/new"
  while read -r f; do
    grep -qx "$(git hash-object "$here/$f")" "$tmp/known" && continue
    [ "$f" = CHANGES.md ] && continue
    if [ -n "$waiting" ]; then mkdir -p "$(dirname "$tmp/new/$f")"; cp -P "$here/$f" "$tmp/new/$f"; echo "Kept yours, until the hub has weighed it: $f"
    else echo "Yours, and not in the hub's $f. Still true for every project? Write it there again, with a CHANGES entry:"
      diff "$here/$f" "$p/$f" 2>/dev/null | grep '^<' || echo "  (the whole file)"; fi
  done < <(cd "$here" && git ls-files)
  if [ -n "$waiting" ]; then
    entries "$here/CHANGES.md" < "$tmp/waiting" > "$tmp/own"
    awk -v own="$tmp/own" '/^- \*\*/&&!done{while((getline l < own)>0)print l;done=1} 1' "$p/CHANGES.md" > "$tmp/new/CHANGES.md"
    printf 'The hub finds these by itself once they are on main:\n%s\n' "$waiting"
  fi
  find "$here" -mindepth 1 -delete && cp -R "$tmp/new/." "$here/"
  git -C "$here" add -A -- .
  bash "$here/catch_up.sh" link # the new one knows the new commands
  if git -C "$here" diff --cached --quiet; then echo "In step with the hub."
  else git -C "$here" diff --cached --stat | tail -1; echo "In step with the hub. Commit it (docs only, no build)."; fi
}

look() {
  grep -v '^#' "$here/PEERS" | while read -r name url branch; do
    [ -n "$name" ] && { [ "$1" = all ] || [ "$1" = "$name" ]; } || continue
    [ "$(basename "$url" | tr A-Z a-z)" = "$mine" ] && continue
    echo "== $name"
    fetch "$url" "$branch" "$tmp/$name" || { echo "   can't be read: $(tail -1 "$tmp/err")"; continue; }
    p="$tmp/$name/docs/method"; [ -d "$p" ] || { echo "   has no copy of the method yet"; continue; }
    new=$(missing "$p/CHANGES.md" "$here/CHANGES.md" | entries "$p/CHANGES.md"); echo "${new:-   nothing new there}"
    # Files changed there that we never had like that (older copies of ours aren't news).
    git -C "$here" log --all --raw --no-abbrev --no-renames --format= -- . | awk '{print $4}' | sort -u > "$tmp/ours"
    (cd "$p" && find . -type f | while read -r f; do grep -qx "$(git hash-object "$f")" "$tmp/ours" || echo "   changed there: ${f#./}"; done)
  done
}

case "$1" in
  link) link ;;
  look) look "${2:-Hub}" ;;
  ''|take) if [ "$mine" = dingodigital-site ]; then link; look all; else take; fi ;;
  *) look "$1" ;;
esac
