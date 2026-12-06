# parts.mk: the corpus runs of doc/corpus.mk in parts of the samples, one part per make target, for several machines
# (cloud sessions) at once.  From the distribution's directory, after perl Makefile.PL && make, as root:
#   make -f PATH/parts.mk prep                 corpus-parse, corpus-provenance, and the parts (PARTS=40)
#   make -j4 -f PATH/parts.mk part-p07         one part: every per-sample run of corpus-all for its samples
#   make -f PATH/parts.mk job-endmodes         corpus-endmodes whole (44 samples; not worth cutting)
#   make -f PATH/parts.mk job-env-variants     corpus-env-variants whole (below; about 7,700 samples)
# A part runs corpus-run, corpus-qrun, corpus-calls, corpus-step2, corpus-step3 and corpus-match
# with CORPUS=PW/pNN and CRUN=part-run.pl (the part's samples only, each in the worker the unsplit run gives it, one
# runner at a time), in that order and one at a time (make -j1 inside: corpus-all's own order matters, see below);
# its log is PW/pNN.log.  Parts are run one at a time too (a lock), so make -j4 over several parts is safe and the
# same as -j1: the parallelism is the runner's own 4 workers.  Why not more at once in one container: two runners
# share BASE and the users rc0..rc3 (part-run.pl); corpus-calls rewrites large-subset-provenance.tsv, which
# corpus-env-variants, -step3 and -match read through -calls; corpus-env-variants removes rc0..rc3's files from
# /tmp, /var/tmp and /dev/shm between its runs; threeway (inside corpus-step3 and corpus-match) uses rc9 and
# /var/tmp/runcompare/three alone.
# Left for the central step after the merge (merge.pl, then central.sh): corpus-calls, corpus-runreport,
# corpus-threeway, corpus-builtins, the calls databases of step 3 and match, corpus-races (its samples come from step
# 3's match over every sample), the reports (large-subset-rereport.sh).
# Several machines: worker.sh, one list of parts per cloud session (results to branch corpus-parts-results).
# Times measured on 2026-12-06 (4 processors): a part (1/40) 352 s here, 423 to 518 s in four child sessions;
# job-env-variants 41 min with its base run of all its samples (now of its 1,266 sbase samples only); job-endmodes
# 18 min; the central step on a tenth of the corpus 7.6 min, of which builtins 4.5 (45 min on the whole, 2026-11).
# So 40 parts and the two jobs make about 6 hours of machine time: with N sessions about 6 h / N, but never under
# job-env-variants' half hour; the central step after them, about 80 minutes.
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

# corpus-env-variants whole (its selections, 7,721 samples in all, are small: cut 40 ways most are empty, and its
# reports die on an empty run).  Its sbase runs read the CALLS marks of their samples (-calls): so first corpus-run and
# corpus-calls for those samples (1,266) alone, then corpus-env-variants for all of its samples, in the same directory.
CT = doc/large-subset/tools
CPROVF = doc/large-subset/large-subset-provenance.tsv
$(PDIR)/envvar.ids : $(CORPUS)/samples.tsv
	{ $(PERL) $(CT)/large-subset-ids.pl $(CPROVF) echo locale pipeline devfd path-tmp path-random path-home path-mnt path-var path-dev; \
	  $(PERL) $(CT)/large-subset-ids.pl $(CPROVF) prog-status prog-output time; } | sort -u > $@
$(PDIR)/envvar-sbase.ids : $(CORPUS)/samples.tsv
	$(PERL) $(CT)/large-subset-ids.pl $(CPROVF) prog-status prog-output time | sort -u > $@
job-env-variants : $(PW)/envvar/.part-done
$(PW)/envvar/.part-done : $(PDIR)/envvar.ids $(PDIR)/envvar-sbase.ids
	mkdir -p $(PW)/envvar
	for u in $(PUSERS); do id $$u > /dev/null 2>&1 || useradd -M -s /usr/sbin/nologin -d /nonexistent $$u || exit 1; done
	for f in $(PINPUTS); do test -e $(CORPUS)/$$f && ln -sfn $(abspath $(CORPUS))/$$f $(PW)/envvar/$$f; done; true
	s=`date +%s`; echo "envvar start `date -u +%FT%TZ`" >> $(PW)/envvar.log; \
	flock /var/lock/corpus-part.lock sh -c "$(MAKE) -j1 -f Makefile CORPUS=$(PW)/envvar \
	    CRUN='$(PERL) $(PD)part-run.pl $(abspath $(PDIR))/envvar-sbase.ids' corpus-run corpus-calls && \
	  $(MAKE) -j1 -f Makefile CORPUS=$(PW)/envvar \
	    CRUN='$(PERL) $(PD)part-run.pl $(abspath $(PDIR))/envvar.ids' corpus-env-variants" >> $(PW)/envvar.log 2>&1; rc=$$?; \
	echo "envvar end `date -u +%FT%TZ` rc=$$rc secs=$$((`date +%s` - s))" >> $(PW)/envvar.log; test $$rc = 0
	touch $@

job-endmodes : $(PW)/endmodes/.part-done
$(PW)/endmodes/.part-done :
	mkdir -p $(PW)/endmodes
	for u in $(PUSERS); do id $$u > /dev/null 2>&1 || useradd -M -s /usr/sbin/nologin -d /nonexistent $$u || exit 1; done
	for f in $(PINPUTS); do test -e $(CORPUS)/$$f && ln -sfn $(abspath $(CORPUS))/$$f $(PW)/endmodes/$$f; done; true
	flock /var/lock/corpus-part.lock $(MAKE) -j1 -f Makefile CORPUS=$(PW)/endmodes corpus-endmodes > $(PW)/endmodes.log 2>&1
	touch $@

.PHONY : prep job-endmodes job-env-variants
.PRECIOUS : $(PW)/%/.part-done
