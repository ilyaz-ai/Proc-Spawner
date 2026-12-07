# parts.mk: corpus-all (doc/corpus.mk) as jobs for several machines at once, several jobs at once on each (make -j N).
# From the distribution's directory, after perl Makefile.PL && make, as root:
#   make -f PATH/parts.mk prep                   corpus-parse, corpus-provenance, the parts (PARTS=40, in PDIR)
#   make -f PATH/parts.mk jobs                   the jobs' names, one a line
#   make -j4 -f PATH/parts.mk job-p01 job-env-base job-end-shell-r1 ...   these jobs, at once
# The jobs (70 with PARTS=40); none waits for another, each writes only its own directory PW/JOB (and log PW/JOB.log):
#   pNN        a part of the samples: corpus-run, -qrun, -calls, -step2, -step3, -match, -builtins (its distinct calls)
#              and the races' runs, with CPART=PDIR/pNN.ids (only the part's samples, each in the worker the whole run
#              gives it) and CREC=PW/pNN/records (its records, of its samples only);
#   env-RUN    one run of corpus-env-variants (RUN: base, base2, sbase, sbase2, v-NAME; samples of every part): its
#              sample selection cut in 40 would leave most parts nothing, and its runs are independent of each other;
#              the runs of the group sbase read the CALLS marks of their samples (-calls), so those jobs first run
#              corpus-run and corpus-calls for those samples (1,266) alone;
#   end-M-rN   one run of corpus-endmodes (mode M, repetition N; its 44 samples).
# PDONE, if given, is run with the job's name when the job is done (worker.sh pushes it).  Then merge.pl joins them all,
# and central.mk makes what needs all samples at once (dispatch.sh: each job joined as it arrives, each report as soon as its runs are in).
PD := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
PERL = perl
CORPUS = corpus-work
PARTS = 40
PDIR = $(CORPUS)/parts
PW = corpus-parts-work
PDONE =
PSTEPS = corpus-run corpus-qrun corpus-calls corpus-step2 corpus-step3 corpus-match corpus-builtins corpus-race-runs corpus-runreport corpus-threeway
PINPUTS = corpora samples.jsonl large-scan.jsonl samples.tsv drops.tsv parse.txt provenance.done
CT = doc/large-subset/tools
CPROVF = doc/large-subset/large-subset-provenance.tsv
PIDS = $(sort $(basename $(notdir $(wildcard $(PDIR)/p*.ids))))
PENV = base base2 sbase sbase2 v-posix v-utf8 v-sigpipe v-noproc v-tmp v-random v-private v-dev v-fail v-output v-mtime
PEND = $(foreach m,shell all none,$(foreach r,1 2 3 4 5,$(m)-r$(r)))
# a job's directory with links to the shared inputs, then make's targets $(2) there; $(1): the job, $(3): more variables
define job
	mkdir -p $(PW)/$(1) && for f in $(PINPUTS); do ln -sfn $(abspath $(CORPUS))/$$f $(PW)/$(1)/$$f; done
	s=`date +%s`; echo "$(1) start `date -u +%FT%TZ`" >> $(PW)/$(1).log; \
	$(MAKE) -f Makefile CORPUS=$(PW)/$(1) CREC=$(PW)/$(1)/records $(3) $(2) >> $(PW)/$(1).log 2>&1; rc=$$?; \
	echo "$(1) end `date -u +%FT%TZ` rc=$$rc secs=$$((`date +%s` - s))" >> $(PW)/$(1).log; test $$rc = 0
	touch $(PW)/$(1)/.job-done
	$(if $(PDONE),$(PDONE) $(1))
endef

prep :
	$(MAKE) -f Makefile CORPUS=$(CORPUS) corpus-parse corpus-provenance
	$(PERL) $(PD)make-parts.pl $(CORPUS)/samples.jsonl $(CORPUS)/samples.tsv $(PARTS) $(PDIR)
	$(PERL) $(CT)/large-subset-ids.pl $(CPROVF) prog-status prog-output time | sort -u > $(PDIR)/env-sbase.ids

jobs :
	@for j in $(PIDS) $(addprefix env-,$(PENV)) $(addprefix end-,$(PEND)); do echo $$j; done

job-p% : $(PW)/p%/.job-done ;
$(PW)/p%/.job-done :
	@test -f $(PDIR)/p$*.ids || { echo "p$*: no $(PDIR)/p$*.ids (make -f parts.mk prep)"; exit 2; }
	$(call job,p$*,$(PSTEPS),CPART=$(abspath $(PDIR))/p$*.ids)

job-env-% : $(PW)/env-%/.job-done ;
$(PW)/env-%/.job-done :
	$(call job,env-$*,$(if $(filter sbase sbase2 v-fail v-output v-mtime,$*),corpus-calls )$(PW)/env-$*/env/$*/.done,$(if $(filter sbase sbase2 v-fail v-output v-mtime,$*),CPART=$(abspath $(PDIR))/env-sbase.ids))

job-end-% : $(PW)/end-%/.job-done ;
$(PW)/end-%/.job-done :
	$(call job,end-$*,$(PW)/end-$*/endmodes/$(firstword $(subst -, ,$*))/$(lastword $(subst -, ,$*))/.done)

.PHONY : prep jobs
.SECONDARY :   # (never remove a job's .job-done: make took them for intermediate files, .PRECIOUS with a pattern did not keep them)
