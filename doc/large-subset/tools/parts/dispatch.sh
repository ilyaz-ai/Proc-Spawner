#!/bin/sh
# dispatch.sh: the session that joins a run of corpus-all's jobs (parts.mk) done by other sessions (worker.sh), as they
# arrive, and makes the reports (central.mk) as soon as their runs are joined.  As root, from the distribution's
# directory (the same path the workers use, /home/user/ps-work), with prep's inputs in corpus-work:
#   sh doc/large-subset/tools/parts/dispatch.sh RUN CORPUS REPO
# RUN: the run's name (RUN/ in branch corpus-parts-results); CORPUS: the joined directory (made); REPO: a clone of
# Proc-Spawner that can fetch the results branch.  Every POLL seconds (default 15): each job newly reported (RUN/JOB.result) is fetched
# and joined (merge.pl -a: a part whole, an env-variants job's env/, an endmodes job's endmodes/); when the 15 jobs of
# env-variants are in, their comparisons start (central.mk rep-env), when the 15 of endmodes are, their report; when
# every job is in, every other report at once (central.mk all).  One line per event, with the time.  A job reported
# failed is listed and not joined; the run then ends without the reports.
# The workers: cloud sessions made by the dispatching one (create_session: this repository, revision main, model
# haiku), each with worker-prompt.txt as its appended system prompt (DISPATCHER: the dispatching session's id) and a
# first message "Run RUN, jobs: JOB ..." (balanced by the jobs' secs= of an earlier run).  The run is in the messages,
# not in the prompt, so the same sessions take the next run: a new message to each, more sessions only if more are
# wanted.  A session's own system prompt cannot be changed, and a worker declines a task its instructions do not name.
run=$1 C=$2 repo=$3; P=doc/large-subset/tools/parts; J=$C.jobs; MK="make -j ${JOBS:-4} -f $P/central.mk C=$C"
t() { echo "`date -u +%T` $*"; }
all=`make -s -f $P/parts.mk jobs`; n=`echo "$all" | wc -l`
mkdir -p $C/corpora $J && touch $C/.joined
for f in samples.jsonl large-scan.jsonl samples.tsv drops.tsv parse.txt provenance.done; do test -e $C/$f || cp -p corpus-work/$f $C/; done
test -e $C/corpora/.done || cp -p corpus-work/corpora/.done $C/corpora/
test -e $C/provenance-prep.tsv || cp -p doc/large-subset/large-subset-provenance.tsv $C/provenance-prep.tsv   # prep's, before any marks (central.mk)
t "run $run: $n jobs, joined so far: `wc -l < $C/.joined`"
env_started= end_started= failed=
while :; do
  if git -C $repo fetch -q origin corpus-parts-results 2> /dev/null; then
    for r in `git -C $repo ls-tree --name-only FETCH_HEAD $run/ | grep '\.result$'`; do
      j=${r##*/}; j=${j%.result}; grep -qx "$j" $C/.joined && continue
      line=`git -C $repo show FETCH_HEAD:$r`
      case $line in *" ok "*) ;; *) case " $failed " in *" $j "*) ;; *) failed="$failed $j"; t "FAILED $line";; esac; continue;; esac
      git -C $repo show FETCH_HEAD:$run/$j.tar.xz | tar -xJ -C $J 2> /dev/null
      case $j in env-*) sub="=env";; end-*) sub="=endmodes";; *) sub=;; esac
      if perl $P/merge.pl -a $C/samples.jsonl $C $J/$j$sub > $J/$j.merge 2>&1; then echo $j >> $C/.joined; t "joined $j (`wc -l < $C/.joined`/$n): $line"
      else t "join of $j failed: `tail -1 $J/$j.merge`"; failed="$failed $j"; fi
    done
  fi
  k=`grep -c '^env-' $C/.joined`; if test -z "$env_started" && test $k = 15; then env_started=1; t "env-variants: all 15 in, comparisons start"
    ( s=`date +%s`; $MK rep-env > $C/rep-env.log 2>&1; t "env-variants comparisons: status $?, `expr \`date +%s\` - $s` s" ) & fi
  k=`grep -c '^end-' $C/.joined`; if test -z "$end_started" && test $k = 15; then end_started=1; t "endmodes: all 15 in, report starts"
    ( s=`date +%s`; $MK rep-end > $C/rep-end.log 2>&1; t "endmodes report: status $?, `expr \`date +%s\` - $s` s" ) & fi
  test `wc -l < $C/.joined` = $n && break
  if test -n "$failed" && test `expr \`wc -l < $C/.joined\` + \`echo $failed | wc -w\`` -ge $n; then t "every job reported; failed:$failed; no reports"; wait; exit 1; fi
  sleep ${POLL:-15}
done
t "every job joined; the reports"; s=`date +%s`
perl $P/merge.pl -check $C | sed 's/^/check: /'
$MK all > $C/central.log 2>&1; rc=$?; wait
t "central: status $rc, `expr \`date +%s\` - $s` s after the last job"
