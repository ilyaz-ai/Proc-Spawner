# parts.mk: the corpus runs of doc/corpus.mk in parts of the samples, one part per make target, for several machines
# (cloud sessions) at once.  From the distribution's directory, after perl Makefile.PL && make, as root:
#   make -f PATH/parts.mk prep                 corpus-parse, corpus-provenance, and the parts (PARTS=40)
#   make -j4 -f PATH/parts.mk part-p07         one part: every per-sample run of corpus-all for its samples
#   make -f PATH/parts.mk job-endmodes         corpus-endmodes whole (44 samples; not worth cutting)
#   make -f PATH/parts.mk job-env-variants     corpus-env-variants whole (below)
# A part runs corpus-run, corpus-qrun, corpus-calls, corpus-step2, corpus-step3 and corpus-match
# with CORPUS=PW/pNN and CRUN=part-run.pl (the part's samples only, each in the worker the unsplit run gives it, one
# runner at a time), in that order and one at a time (make -j1 inside: corpus-all's own order matters, see below);
# its log is PW/pNN.log.  Parts are run one at a time too (a lock), so make -j4 over several parts is safe and the
# same as -j1: the parallelism is the runner's own 4 workers.  Why not more at once in one container: two runners
# share BASE and the users rc0..rc3 (part-run.pl); corpus-calls rewrites large-subset-provenance.tsv, which
# corpus-env-variants, -step3 and -match read through -calls; corpus-env-variants removes rc0..rc3's files from
# /tmp, /var/tmp and /dev/shm between its runs; threeway (inside corpus-step3 and corpus-match) uses rc9 and
# /var/tmp/runcompare/three alone.
# Left for the central step after the merge (merge.pl): corpus-runreport, corpus-threeway, corpus-builtins, the
# reports, corpus-races (its samples come from step 3's match over every sample).
PD := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
PERL = perl
CORPUS = corpus-work
PARTS = 40
PDIR = $(CORPUS)/parts
PW = corpus-parts-work
PSTEPS = corpus-run corpus-qrun corpus-calls corpus-step2 corpus-step3 corpus-match
PUSERS = rc0 rc1 rc2 rc3 rc9
PINPUTS = corpora samples.jsonl large-scan.jsonl samples.tsv drops.tsv parse.txt

prep :
	$(MAKE) -f Makefile CORPUS=$(CORPUS) corpus-parse corpus-provenance
	$(PERL) $(PD)make-parts.pl $(CORPUS)/samples.jsonl $(CORPUS)/samples.tsv $(PARTS) $(PDIR)

part-% : $(PW)/%/.part-done
	@echo "$*: done"

$(PW)/%/.part-done :
	@test -f $(PDIR)/$*.ids || { echo "$*: no $(PDIR)/$*.ids (make -f parts.mk prep)"; exit 2; }
	mkdir -p $(PW)/$*
	@# the runs' users, made in one order before any run, so that every part in every container sees the same /etc/passwd
	@# (a sample that reads it, sort -t : -k 3n /etc/passwd, showed rc9 where an earlier part's threeway had made it)
	for u in $(PUSERS); do id $$u > /dev/null 2>&1 || useradd -M -s /usr/sbin/nologin -d /nonexistent $$u || exit 1; done
	for f in $(PINPUTS); do test -e $(CORPUS)/$$f && ln -sfn $(abspath $(CORPUS))/$$f $(PW)/$*/$$f; done; true
	s=`date +%s`; echo "$* start `date -u +%FT%TZ`" >> $(PW)/$*.log; \
	flock /var/lock/corpus-part.lock $(MAKE) -j1 -f Makefile CORPUS=$(PW)/$* \
	  CRUN='$(PERL) $(PD)part-run.pl $(abspath $(PDIR))/$*.ids' $(PSTEPS) >> $(PW)/$*.log 2>&1; rc=$$?; \
	echo "$* end `date -u +%FT%TZ` rc=$$rc secs=$$((`date +%s` - s))" >> $(PW)/$*.log; test $$rc = 0
	touch $@

# corpus-env-variants whole (its selections, 8,300 samples, are small: cut 40 ways most are empty, and its reports die on
# an empty run): a part of its own, the samples of its codes, whose base run marks their CALLS for its -calls
$(PDIR)/envvar.ids : $(CORPUS)/samples.tsv
	{ $(PERL) doc/large-subset/tools/large-subset-ids.pl doc/large-subset/large-subset-provenance.tsv echo locale pipeline devfd \
	    path-tmp path-random path-home path-mnt path-var path-dev; $(PERL) doc/large-subset/tools/large-subset-ids.pl \
	    doc/large-subset/large-subset-provenance.tsv prog-status prog-output time; } | sort -u > $@
job-env-variants : $(PDIR)/envvar.ids
	$(MAKE) -f $(firstword $(MAKEFILE_LIST)) PSTEPS='corpus-run corpus-calls corpus-env-variants' part-envvar

job-endmodes : $(PW)/endmodes/.part-done
$(PW)/endmodes/.part-done :
	mkdir -p $(PW)/endmodes
	for u in $(PUSERS); do id $$u > /dev/null 2>&1 || useradd -M -s /usr/sbin/nologin -d /nonexistent $$u || exit 1; done
	for f in $(PINPUTS); do test -e $(CORPUS)/$$f && ln -sfn $(abspath $(CORPUS))/$$f $(PW)/endmodes/$$f; done; true
	flock /var/lock/corpus-part.lock $(MAKE) -j1 -f Makefile CORPUS=$(PW)/endmodes corpus-endmodes > $(PW)/endmodes.log 2>&1
	touch $@

.PHONY : prep job-endmodes job-env-variants
.PRECIOUS : $(PW)/%/.part-done
