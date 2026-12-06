#!/bin/sh
# central.sh: what needs all samples at once, after the jobs (parts.mk) are joined, as root, from the distribution's
# directory (the path the jobs ran in: the runs record it).  First
#   perl doc/large-subset/tools/parts/merge.pl CORPUS/samples.jsonl CORPUS PW/p?? PW/env-*=env PW/end-*=endmodes
# into a CORPUS holding prep's inputs (with provenance.done), then
#   sh doc/large-subset/tools/parts/central.sh [CORPUS]
# 1. corpus-calls: CALLS marked from the joined base run;
# 2. at once: corpus-threeway, and the calls databases that corpus-step3 and corpus-match make from their q runs
#    (large-subset-threeway.pl: each distinct call of all samples, three ways; minutes);
# 3. every report and record from the joined runs (large-subset-rereport.sh), builtins' from the answers the parts
#    stored (-reuse: no call run again).
set -e
C=${1:-corpus-work}; PERL=${PERL:-perl}; CT=doc/large-subset/tools; CPROV=doc/large-subset/large-subset-provenance.tsv
KNOWN=$CT/large-subset-match-known.tsv; TH="sh $CT/large-subset-isolated.sh - $PERL $CT/large-subset-threeway.pl"
test "`id -u`" = 0 || { echo "$0: run as root"; exit 1; }
mkdir -p $C/races   # (none: no part had a race)
for d in run q step2 step3 step3-affects-shell match env endmodes; do test -d $C/$d || { echo "$0: no $C/$d (merge first)"; exit 2; }; done
test -f $C/provenance.done || { echo "$0: no $C/provenance.done (prep's)"; exit 2; }
t() { echo "== `date -u +%T` $*"; }

t "corpus-calls"; touch $C/run/.done $C/q/.done
make -f Makefile CORPUS=$C corpus-calls
touch $C/step2/.done $C/step3/.done   # (after calls.done, which step 3 depends on: else make would run it again)
t "three-way, at once: corpus-threeway; the calls databases of step 3 (control, affects-shell) and of match"
make -f Makefile CORPUS=$C corpus-threeway > $C/threeway.log 2>&1 & p1=$!
$TH -shellspawn . -db $CT/large-subset-env-control-calls.jsonl $C/step3/qbase $C/step3/qs* > $C/step3/threeway.txt & p2=$!
D=$C/step3-affects-shell; rm -f $CT/large-subset-env-affects-shell-calls.jsonl
$TH -shellspawn . -db $CT/large-subset-env-affects-shell-calls.jsonl $D/qbase $D/qs* > $D/threeway.txt & p3=$!
T3=; for D in $C/step3 $C/step3-affects-shell; do T3="$T3 $D/qbase $D/qs*"; done
$TH -shellspawn . -db $CT/large-subset-match-calls.jsonl $C/match/qbase $C/match/qs* $T3 > $C/match/threeway.txt & p4=$!
rc=0; for p in $p1 $p2 $p3 $p4; do wait $p || rc=1; done; test $rc = 0 || { echo "$0: a three-way run failed ($C/threeway.log)"; exit 1; }
t "the reports (large-subset-rereport.sh)"; PERL=$PERL sh $CT/large-subset-rereport.sh $C
t done
