#!/usr/bin/env bash
# worker.sh: one child session's share of a corpus run cut into parts (parts.mk), as root.  From the session's clone of
# Proc-Spawner, piped from the branch, so that every worker runs the same version (a child's clone is on a detached
# HEAD: no git pull):
#   git fetch -q origin corpus-parts && git show FETCH_HEAD:doc/large-subset/tools/parts/worker.sh | bash -s RUN PART...
# RUN: the run's name; PART: p01 .. p40, env-variants or endmodes.  Builds the branch corpus-parts (its newest commit;
# the same commit for a whole run: pass COMMIT=... in the environment to pin it) in /home/user/ps-work, outside the
# session's clone (so that its stop hook sees a clean tree, and every container uses the same path, which the runs
# record), unpacks the prepared inputs (prep.tar.xz beside this script, checked by prep.sha256), then for each part, in
# order: make -j4 -f parts.mk part-PART; pushes RUN/PART.tar.xz (the part's directory without its links to the shared
# inputs), RUN/PART.log and RUN/PART.result ("PART ok rc=0 secs=N" or "PART fail rc=N secs=N") in one commit to branch
# corpus-parts-results (plumbing only; retried when another worker pushed first).  Prints one line per part.
set -u
run=$1; shift
B=corpus-parts R=corpus-parts-results P=doc/large-subset/tools/parts W=/home/user/ps-work
repo=$(git rev-parse --show-toplevel) || exit 1
git -C "$repo" fetch -q origin "$B" || { echo "fetch $B failed"; exit 1; }
commit=${COMMIT:-$(git -C "$repo" rev-parse FETCH_HEAD)}
if [ "$(git -C "$W" rev-parse HEAD 2>/dev/null)" != "$commit" ]; then
  rm -rf "$W" && git clone -q --depth 1 -b "$B" https://github.com/ilyaz-ai/proc-spawner "$W" && git -C "$W" checkout -q "$commit" \
    || { echo "clone of $B at $commit failed"; exit 1; }
fi
cd "$W" || exit 1
command -v shellcheck > /dev/null || pip install -q shellcheck-py==0.11.0.1 > /dev/null 2>&1   # (not needed by the parts; prep has the scan)
[ -f blib/arch/auto/Proc/Spawner/Spawner.so ] || { perl Makefile.PL > build.log 2>&1 && make >> build.log 2>&1; } || { echo "build failed: $W/build.log"; exit 1; }
if [ ! -f corpus-work/parts/.prep-ok ]; then
  ( cd $P && sha256sum -c --quiet prep.sha256 ) || { echo "prep: checksum failed"; exit 1; }
  tar -xJf $P/prep.tar.xz && touch corpus-work/parts/.prep-ok || { echo "prep: unpack failed"; exit 1; }
fi
push() {   # push PART LINE FILE...: the FILEs as RUN/<name>, LINE as RUN/PART.result, one commit on branch R
  local p=$1 line=$2; shift 2; local idx f i parent tree c rb blobs=()
  for f in "$@"; do blobs+=("$(git -C "$repo" hash-object -w "$f"),$(basename "$f")"); done
  rb=$(printf '%s\n' "$line" | git -C "$repo" hash-object -w --stdin); idx=$(mktemp -u)
  for i in 1 2 3 4 5 6; do
    parent=; git -C "$repo" fetch -q origin "$R" 2>/dev/null && parent=$(git -C "$repo" rev-parse FETCH_HEAD)
    if [ -n "$parent" ]; then GIT_INDEX_FILE=$idx git -C "$repo" read-tree "$parent"; else GIT_INDEX_FILE=$idx git -C "$repo" read-tree --empty; fi
    GIT_INDEX_FILE=$idx git -C "$repo" update-index --add --cacheinfo "100644,$rb,$run/$p.result"
    for f in "${blobs[@]}"; do GIT_INDEX_FILE=$idx git -C "$repo" update-index --add --cacheinfo "100644,${f%%,*},$run/${f#*,}"; done
    tree=$(GIT_INDEX_FILE=$idx git -C "$repo" write-tree); rm -f "$idx"
    c=$(git -C "$repo" -c user.name=ilyaz-ai -c user.email=352449320+ilyaz-ai@users.noreply.github.com \
          commit-tree "$tree" ${parent:+-p "$parent"} -m "corpus parts $run/$p: $line") || return 1
    git -C "$repo" push -q origin "$c:refs/heads/$R" 2>/dev/null && return 0
    sleep $((i * 2))
  done; return 1
}
for p in "$@"; do
  s=$(date +%s)
  case $p in
    endmodes) make -f $P/parts.mk job-endmodes > /dev/null 2>&1;;
    env-variants) make -f $P/parts.mk job-env-variants > /dev/null 2>&1; p=envvar;;
    *) make -j4 -f $P/parts.mk "part-$p" > /dev/null 2>&1;;
  esac
  rc=$? secs=$(( $(date +%s) - s ))
  [ "$rc" = 0 ] && line="$p ok rc=0 secs=$secs commit=$commit" || line="$p fail rc=$rc secs=$secs commit=$commit"
  x=; for f in corpora samples.jsonl large-scan.jsonl samples.tsv drops.tsv parse.txt; do x="$x --exclude=$p/$f"; done
  tar -cJf "/home/user/$p.tar.xz" $x -C corpus-parts-work "$p" 2>/dev/null   # without the links to the shared inputs
  cp "corpus-parts-work/$p.log" "/home/user/$p.log" 2>/dev/null || echo "(no log)" > "/home/user/$p.log"
  if push "$p" "$line" "/home/user/$p.tar.xz" "/home/user/$p.log"; then echo "reported: $line"; else echo "push failed: $line"; fi
done
