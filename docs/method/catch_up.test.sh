#!/bin/bash
# bash docs/method/catch_up.test.sh: a small hub and project, made for the test.
src=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; fails=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
save() { git -C "$1" add -A && git -C "$1" commit -qm x; }
entry() { sed -i "0,/^- /s//- **$2** $3\n- /" "$1/docs/method/CHANGES.md"; }
hub=$t/hub; app=$t/app; M=docs/method
git init -qb main "$hub"; git -C "$hub" config uploadpack.allowFilter true; mkdir -p "$hub/$M/one"
cp "$src/catch_up.sh" "$hub/$M/"; echo "Hub file://$hub main" > "$hub/$M/PEERS"
printf '# Changes\n\n- **1, Hub, 1** First.\n' > "$hub/$M/CHANGES.md"; echo base > "$hub/$M/BRIEF.md"; echo one > "$hub/$M/one/SKILL.md"; save "$hub"
git init -qb main "$app"; mkdir -p "$app/docs"; cp -R "$hub/$M" "$app/docs/"; save "$app"
run() { out=$(bash "$app/$M/catch_up.sh" 2>&1); save "$app"; }
run; ok "nothing new says so" '[[ $out == *"In step with the hub."* ]]'; ok "commands are linked" '[ -e "$app/.claude/skills/one/SKILL.md" ]'
mkdir "$hub/$M/two"; echo two > "$hub/$M/two/SKILL.md"; echo newer > "$hub/$M/LESSONS.md"; entry "$hub" "2, Hub, 1" "Second."; save "$hub"
run; ok "prints the new entry only" '[[ $out == *Second.* && $out != *First.* ]]'; ok "a new command is linked at once" '[ -e "$app/.claude/skills/two/SKILL.md" ]'; ok "new files arrive" '[ "$(cat "$app/$M/LESSONS.md")" = newer ]'
echo "mine, no entry" >> "$app/$M/BRIEF.md"; save "$app"; run
ok "own words without an entry are shown" '[[ $out == *"< mine, no entry"* ]]'
echo "my lesson" >> "$app/$M/BRIEF.md"; entry "$app" "3, App, 1" "Ours."; save "$app"; echo newest > "$hub/$M/LESSONS.md"; save "$hub"; run
ok "a waiting lesson stays" 'grep -q "my lesson" "$app/$M/BRIEF.md" && grep -q Ours. "$app/$M/CHANGES.md"'; ok "the rest still comes in" '[ "$(cat "$app/$M/LESSONS.md")" = newest ]'
run; ok "twice doesn't double it" '[ "$(grep -c "3, App, 1" "$app/$M/CHANGES.md")" = 1 ]'
echo "reshaped" >> "$hub/$M/BRIEF.md"; entry "$hub" "3, App, 1" "Taken in."; save "$hub"; run
ok "once weighed, the hub's text wins" 'grep -q reshaped "$app/$M/BRIEF.md" && ! grep -q "my lesson" "$app/$M/BRIEF.md" && [[ $out == *"< my lesson"* ]]'
echo x > "$app/$M/loose"; out=$(bash "$app/$M/catch_up.sh"); ok "refuses when not committed" '[[ $out == Commit* ]]'; rm "$app/$M/loose"
mkdir -p "$app/.github/workflows"; printf 'on:\n  push:\n    paths-ignore:\n      - docs/**\n' > "$app/.github/workflows/b.yml"; save "$app"; mkdir "$hub/$M/three"; echo 3 > "$hub/$M/three/SKILL.md"; save "$hub"; run
ok "a link that could start a build isn't committed" '[ -e "$app/.claude/skills/three" ] && ! git -C "$app" ls-files | grep -q skills/three && [[ $out == *paths-ignore* ]]'
echo "$fails failed"; exit $fails
