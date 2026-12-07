#!/usr/bin/env bash
# worker.sh: one cloud session's share of corpus-all in parts (parts.mk), as root.  From the session's clone of
# Proc-Spawner, piped from the branch, so that every worker runs the same version (a child's clone is on a detached
# HEAD: no git pull):
#   git fetch -q origin main && git show FETCH_HEAD:doc/large-subset/tools/parts/worker.sh | bash -s RUN JOB...
# (worker-prompt.txt beside it: the instructions of a cloud session that runs it.)
# RUN: the run's name; JOB: a job of parts.mk (make -f parts.mk jobs lists them: p01 .. p40, env-RUN, end-MODE-rN).
# A session may run several runs one after another: a new RUN starts from no finished job (the jobs' stamps of the
# last run would make make skip every job of the same commit).  Builds the branch BRANCH (default main: its newest commit, or
# COMMIT=... from the environment: the same commit for a whole run) in /home/user/ps-work, outside the session's clone
# (its stop hook sees a clean tree; every machine uses this path, which the runs record), unpacks the prepared inputs
# (prep.tar.xz beside this script, checked by prep.sha256), then runs all its jobs at once: make -j JOBS (default 8: the CPU slots keep the runs at once to the processors).
# Each job, when done, is pushed to branch corpus-parts-results: RUN/PART.tar.xz (its directory without the links to
# the shared inputs), RUN/PART.log, RUN/PART.result ("PART ok secs=N commit=..."), one commit (plumbing; retried when
# another worker pushed first).  Prints one line per part, then make's status.
set -u
run=$1; shift
B=${BRANCH:-main} R=corpus-parts-results P=doc/large-subset/tools/parts W=/home/user/ps-work
repo=$(git rev-parse --show-toplevel) || exit 1
git -C "$repo" fetch -q origin "$B" || { echo "fetch $B failed"; exit 1; }
commit=${COMMIT:-$(git -C "$repo" rev-parse FETCH_HEAD)}
if [ "$(git -C "$W" rev-parse HEAD 2>/dev/null)" != "$commit" ]; then
  rm -rf "$W" && git clone -q --depth 1 -b "$B" https://github.com/ilyaz-ai/proc-spawner "$W" && git -C "$W" checkout -q "$commit" \
    || { echo "clone of $B at $commit failed"; exit 1; }
fi
cd "$W" || exit 1
[ "$(cat .worker-run 2>/dev/null)" = "$run" ] || { rm -rf corpus-parts-work && echo "$run" > .worker-run; } || exit 1   # a new run: no job done yet
[ -f blib/arch/auto/Proc/Spawner/Spawner.so ] || { perl Makefile.PL > build.log 2>&1 && make >> build.log 2>&1; } || { echo "build failed: $W/build.log"; exit 1; }
if [ ! -f corpus-work/parts/.prep-ok ]; then
  ( cd $P && sha256sum -c --quiet prep.sha256 ) || { echo "prep: checksum failed"; exit 1; }
  tar -xJf $P/prep.tar.xz && touch corpus-work/parts/.prep-ok || { echo "prep: unpack failed"; exit 1; }
fi
# the push of one part (PDONE): run by make when the part is done, one at a time (flock: the clone's FETCH_HEAD)
cat > /home/user/ps-push.sh <<EOF
#!/usr/bin/env bash
p=\$1; repo=$repo; run=$run; R=$R; W=$W; commit=$commit
exec 9> /run/lock/ps-push.lock; flock 9
secs=\$(sed -n "s/^\$p end .* secs=\([0-9]*\)\$/\1/p" \$W/corpus-parts-work/\$p.log | tail -1)
line="\$p ok secs=\$secs commit=\$commit"
x=; for f in corpora samples.jsonl large-scan.jsonl samples.tsv drops.tsv parse.txt provenance.done; do x="\$x --exclude=\$p/\$f"; done
tar -cJf /home/user/\$p.tar.xz \$x -C \$W/corpus-parts-work "\$p" && cp \$W/corpus-parts-work/\$p.log /home/user/\$p.log || exit 1
tb=\$(git -C \$repo hash-object -w /home/user/\$p.tar.xz) lb=\$(git -C \$repo hash-object -w /home/user/\$p.log)
rb=\$(printf '%s\n' "\$line" | git -C \$repo hash-object -w --stdin); idx=\$(mktemp -u)
for i in 1 2 3 4 5 6; do
  parent=; git -C \$repo fetch -q origin \$R 2>/dev/null && parent=\$(git -C \$repo rev-parse FETCH_HEAD)
  if [ -n "\$parent" ]; then GIT_INDEX_FILE=\$idx git -C \$repo read-tree "\$parent"; else GIT_INDEX_FILE=\$idx git -C \$repo read-tree --empty; fi
  GIT_INDEX_FILE=\$idx git -C \$repo update-index --add --cacheinfo "100644,\$rb,\$run/\$p.result" --cacheinfo "100644,\$tb,\$run/\$p.tar.xz" --cacheinfo "100644,\$lb,\$run/\$p.log"
  tree=\$(GIT_INDEX_FILE=\$idx git -C \$repo write-tree); rm -f \$idx
  c=\$(git -C \$repo -c user.name=ilyaz-ai -c user.email=352449320+ilyaz-ai@users.noreply.github.com commit-tree \$tree \${parent:+-p \$parent} -m "corpus parts \$run/\$p: \$line") || exit 1
  if git -C \$repo push -q origin "\$c:refs/heads/\$R" 2>/dev/null; then echo "reported: \$line"; exit 0; fi
  sleep \$((i * 2))
done
echo "push failed: \$line"; exit 1
EOF
t=(); for p in "$@"; do t+=("job-$p"); done
s=$(date +%s)
make -k -j "${JOBS:-8}" -f $P/parts.mk PDONE="bash /home/user/ps-push.sh" "${t[@]}" 2>&1 | grep -E '^(reported|push failed):|\*\*\*'
echo "make: status ${PIPESTATUS[0]}, $(( $(date +%s) - s )) s for $*"
