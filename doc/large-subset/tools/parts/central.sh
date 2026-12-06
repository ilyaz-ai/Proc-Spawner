#!/bin/sh
# central.sh: what is left of corpus-all once every part (parts.mk) is run and joined: the steps that work on all samples
# at once.  As root, from the distribution's directory (the same path the parts ran in: /home/user/ps-work), after
#   perl doc/large-subset/tools/parts/merge.pl CORPUS/samples.jsonl CORPUS PW/p01 ... PW/p40 PW/envvar=env PW/endmodes=endmodes
# into a CORPUS that holds prep's inputs (prep.tar.xz).  In corpus.mk's order and with its commands:
#   corpus-calls (CALLS marked from the joined base run), corpus-runreport, corpus-threeway, corpus-builtins; the
#   three calls databases that corpus-step3 and corpus-match make with large-subset-threeway.pl from their q runs; step
#   3's match of the class affects-shell (its races' samples); corpus-races (runs, about 20 minutes); then every report
#   and record again from the joined runs (large-subset-rereport.sh).
# Usage: sh doc/large-subset/tools/parts/central.sh [CORPUS]
set -e
C=${1:-corpus-work}; PERL=${PERL:-perl}; CT=doc/large-subset/tools; CPROV=doc/large-subset/large-subset-provenance.tsv
KNOWN=$CT/large-subset-match-known.tsv
test "`id -u`" = 0 || { echo "$0: run as root"; exit 1; }
for d in run q step2 step3 step3-affects-shell match; do test -d $C/$d || { echo "$0: no $C/$d (merge first)"; exit 2; }; done
t() { echo "== `date -u +%T` $*"; }
# corpus.mk's commands themselves, not its targets: those depend on run/.done, which depends on MakeMaker's phony
# pure_all, so make would run the whole corpus-run again (it did: "36417 samples to run, 4048 done before").
t corpus-calls; $PERL $CT/large-subset-calls.pl $CPROV $C/run
t corpus-runreport
$PERL $CT/large-subset-runreport.pl -q $C/q -known $KNOWN -l $CT/large-subset-run-differences.tsv $C/run > $C/runreport.txt
$PERL $CT/large-subset-runreport.pl -x -q $C/q -known $KNOWN $C/run > $C/runreport-x.txt
t corpus-threeway
unshare -n $PERL $CT/large-subset-threeway.pl -l $CT/large-subset-threeway-differences.tsv -db $CT/large-subset-threeway-db.jsonl $C/q > $C/threeway.txt
t corpus-builtins
unshare -n $PERL $CT/large-subset-builtins.pl -l $CT/large-subset-builtins-differences.tsv -db $C/builtins.jsonl $C/q > $C/builtins.txt

t "step 3, control: the calls database"
unshare -n $PERL $CT/large-subset-threeway.pl -shellspawn . -db $CT/large-subset-env-control-calls.jsonl \
  $C/step3/qbase $C/step3/qs* > $C/step3/threeway.txt
t "step 3, affects-shell: the calls database and the match (the races' samples)"
D=$C/step3-affects-shell; rm -f $CT/large-subset-env-affects-shell-calls.jsonl
unshare -n $PERL $CT/large-subset-threeway.pl -shellspawn . -db $CT/large-subset-env-affects-shell-calls.jsonl $D/qbase $D/qs* > $D/threeway.txt
R="-run base=$D/base -run base2=$D/base2"; Q="-q base=$D/qbase -q base2=$D/qbase"
k=1; while test -d $D/s$k; do R="$R -run s$k=$D/s$k"; Q="$Q -q s$k=$D/qs$k"; k=$((k+1)); done
$PERL $CT/large-subset-matchreport.pl -step3 -class affects-shell -prov $CPROV -setups $D/setup-samples.tsv -known $KNOWN \
  -o $D/match.tsv -record $CT/large-subset-env-affects-shell.tsv -calls $CT/large-subset-env-affects-shell-calls.jsonl $Q $R > $D/match.txt
t "match: the calls database"
T3=; for D in $C/step3 $C/step3-affects-shell; do T3="$T3 $D/qbase $D/qs*"; done
unshare -n $PERL $CT/large-subset-threeway.pl -shellspawn . -db $CT/large-subset-match-calls.jsonl \
  $C/match/qbase $C/match/qs* $T3 > $C/match/threeway.txt
t corpus-races; make -f Makefile CORPUS=$C corpus-races
t "the reports (large-subset-rereport.sh)"; PERL=$PERL sh $CT/large-subset-rereport.sh $C
t done
