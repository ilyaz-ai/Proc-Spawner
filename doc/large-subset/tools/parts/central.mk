# central.mk: what corpus-all does with all samples at once, on the jobs (parts.mk) joined into C by merge.pl, each
# report a target of its own, so that they run at once (make -j N) and each as soon as its runs are there.  As root,
# from the distribution's directory (the path the jobs ran in: the runs record it):
#   make -j4 -f PATH/central.mk C=DIR rep-env      the comparisons of corpus-env-variants (its 15 jobs joined)
#   make -j4 -f PATH/central.mk C=DIR rep-end      the report of corpus-endmodes (its 15 jobs joined)
#   make -j4 -f PATH/central.mk C=DIR all          everything, once every job is joined
# The commands are those of large-subset-rereport.sh (the reports from stored runs) and of corpus.mk (the three-way
# calls databases), every call's answers reused from the parts (-reuse: none run again), and (LOAD, below) what the
# parts' reports saved added up in place of reading the joined runs.  The provenance: C/provenance-prep.tsv (prep's,
# dispatch.sh keeps it) with the CALLS marks of the parts' runs.  Each target leaves C/.c-NAME.
PERL = perl
C = corpus-work
CT = doc/large-subset/tools
CPROV = doc/large-subset/large-subset-provenance.tsv
KNOWN = $(CT)/large-subset-match-known.tsv
CAI = $(CT)/large-subset-ai-classes.tsv
TH = sh $(CT)/large-subset-isolated.sh - $(PERL) $(CT)/large-subset-threeway.pl
PD := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
S = $(C)/.c-

all : $(S)env $(S)end $(S)run $(S)builtins $(S)threeway $(S)step3 $(S)step3c $(S)races $(S)match $(S)matchraw
rep-env : $(S)env
rep-end : $(S)end

# --- needing only their own jobs
# one comparison per variant, at once; their rows put together in the order of the variants (as one appended them;
# the first file's head and column line, the others' rows)
EVB = posix utf8 sigpipe noproc tmp random private dev
EVS = fail output mtime
$(EVB:%=$(S)env-%) : $(S)env-% :
	D=$(C)/env; rm -f $$D/variants-$*.tsv && $(PERL) $(CT)/large-subset-runreport.pl -b $$D/base -bl $$D/variants-$*.tsv -tag $* -noise $$D/base2 $$D/v-$* > $$D/cmp-$*.txt && touch $@
$(EVS:%=$(S)env-%) : $(S)env-% :
	D=$(C)/env; rm -f $$D/variants-$*.tsv && $(PERL) $(CT)/large-subset-runreport.pl -b $$D/sbase -bl $$D/variants-$*.tsv -tag $* -noise $$D/sbase2 $$D/v-$* > $$D/cmp-$*.txt && touch $@
$(S)env : $(EVB:%=$(S)env-%) $(EVS:%=$(S)env-%)
	D=$(C)/env; f=; for n in $(EVB) $(EVS); do if test -z "$$f"; then cat $$D/variants-$$n.tsv; f=1; else awk 'h { print } !h && !/^#/ { h = 1 }' $$D/variants-$$n.tsv; fi; done > $$D/variants.tsv && \
	mv $$D/variants.tsv $(CT)/large-subset-env-variants.tsv && touch $@
$(S)end :
	D=$(C)/endmodes; A=; for m in shell all none; do r=1; while test -d $$D/$$m/r$$r; do A="$$A $$m=$$D/$$m/r$$r"; r=`expr $$r + 1`; done; done; \
	$(PERL) $(CT)/large-subset-repeat.pl -v -o $(CT)/large-subset-endmodes.tsv $$A > $$D/repeat.txt && touch $@

# --- needing every part.  LOAD (the default when the joined parts left them): each report adds up what the parts saved
# (-load PW/pNN/*.save), and every three-way and builtin call takes the answers a part's run already has (-reuse);
# LOAD= (empty): each report reads the joined runs instead, as before (to check that both give the same).
J = $(C).jobs
PJ = $(sort $(patsubst %/,%,$(wildcard $(J)/p*/)))   # (the parts' directories; dispatch.sh also leaves pNN.merge there)
LOAD = $(if $(wildcard $(J)/p*/match/match-raw.save),1)
ld = $(foreach p,$(PJ),-load $(p)/$(1))
ru = $(foreach p,$(PJ),-reuse $(p)/records/$(1))
ORD = -order $(C)/samples.jsonl
$(S)calls :
	$(if $(LOAD),$(PERL) $(PD)join-prov.pl $(C)/provenance-prep.tsv $(CPROV) $(foreach p,$(PJ),$(p)/records/large-subset-provenance.tsv),\
	  cp $(C)/provenance-prep.tsv $(CPROV) && $(PERL) $(CT)/large-subset-calls.pl $(CPROV) $(C)/run) && touch $@
$(S)run :
	$(PERL) $(CT)/large-subset-runreport.pl -q $(C)/q -known $(KNOWN) -l $(CT)/large-subset-run-differences.tsv $(if $(LOAD),$(call ld,runreport.save),$(C)/run) > $(C)/runreport.txt
	$(PERL) $(CT)/large-subset-runreport.pl -x -q $(C)/q -known $(KNOWN) $(if $(LOAD),$(call ld,runreport-x.save),$(C)/run) > $(C)/runreport-x.txt && touch $@
$(S)builtins :
	test -f $(C)/builtins-run.jsonl || cp $(C)/builtins.jsonl $(C)/builtins-run.jsonl
	sh $(CT)/large-subset-isolated.sh - $(PERL) $(CT)/large-subset-builtins.pl $(ORD) -l $(CT)/large-subset-builtins-differences.tsv -reuse $(C)/builtins-run.jsonl \
	  -db $(C)/builtins.jsonl $(if $(LOAD),$(call ld,builtins.save)) $(C)/q > $(C)/builtins.txt && touch $@
$(S)threeway :
	$(TH) $(ORD) -l $(CT)/large-subset-threeway-differences.tsv -db $(CT)/large-subset-threeway-db.jsonl $(call ru,large-subset-threeway-db.jsonl) \
	  $(if $(LOAD),$(call ld,threeway.save),$(C)/q) > $(C)/threeway.txt && touch $@
$(S)db-step3 :
	$(TH) -shellspawn . $(ORD) -db $(CT)/large-subset-env-control-calls.jsonl $(call ru,large-subset-env-control-calls.jsonl) \
	  $(if $(LOAD),$(call ld,step3/threeway.save),$(C)/step3/qbase $(C)/step3/qs*) > $(C)/step3/threeway.txt && touch $@
$(S)db-step3c :
	D=$(C)/step3-affects-shell; rm -f $(CT)/large-subset-env-affects-shell-calls.jsonl; \
	$(TH) -shellspawn . $(ORD) -db $(CT)/large-subset-env-affects-shell-calls.jsonl $(call ru,large-subset-env-affects-shell-calls.jsonl) \
	  $(if $(LOAD),$(call ld,step3-affects-shell/threeway.save),$$D/qbase $$D/qs*) > $$D/threeway.txt && touch $@
$(S)db-match :
	T3=; for D in $(C)/step3 $(C)/step3-affects-shell; do T3="$$T3 $$D/qbase $$D/qs*"; done; \
	$(TH) -shellspawn . $(ORD) -db $(CT)/large-subset-match-calls.jsonl $(call ru,large-subset-match-calls.jsonl) \
	  $(if $(LOAD),$(call ld,match/threeway.save),$(C)/match/qbase $(C)/match/qs* $$T3) > $(C)/match/threeway.txt && touch $@
$(S)step3 : $(S)db-step3 $(S)calls
	R="-run base=$(C)/step3/base -run base2=$(C)/step3/base2"; Q="-q base=$(C)/step3/qbase -q base2=$(C)/step3/qbase"; \
	k=1; while test -d $(C)/step3/s$$k; do R="$$R -run s$$k=$(C)/step3/s$$k"; Q="$$Q -q s$$k=$(C)/step3/qs$$k"; k=`expr $$k + 1`; done; \
	$(PERL) $(CT)/large-subset-matchreport.pl -step3 -prov $(CPROV) -setups $(C)/step3/setup-samples.tsv -known $(KNOWN) \
	  -record $(CT)/large-subset-env-control.tsv -calls $(CT)/large-subset-env-control-calls.jsonl $(if $(LOAD),$(call ld,step3/match.save),$$Q $$R) > $(C)/step3/match.txt && touch $@
$(S)step3c : $(S)db-step3c $(S)calls
	D=$(C)/step3-affects-shell; R="-run base=$$D/base -run base2=$$D/base2"; Q="-q base=$$D/qbase -q base2=$$D/qbase"; \
	k=1; while test -d $$D/s$$k; do R="$$R -run s$$k=$$D/s$$k"; Q="$$Q -q s$$k=$$D/qs$$k"; k=`expr $$k + 1`; done; \
	$(PERL) $(CT)/large-subset-matchreport.pl -step3 -class affects-shell -prov $(CPROV) -setups $$D/setup-samples.tsv -known $(KNOWN) \
	  -o $$D/match.tsv -record $(CT)/large-subset-env-affects-shell.tsv -calls $(CT)/large-subset-env-affects-shell-calls.jsonl \
	  $(if $(LOAD),$(call ld,step3-affects-shell/match.save),$$Q $$R) > $$D/match.txt && touch $@
$(S)races :
	D=$(C)/races; mkdir -p $$D; A=; for d in $$D/r*/*; do test -d "$$d" || continue; A="$$A $${d##*/}=$$d"; done; \
	$(PERL) $(CT)/large-subset-repeat.pl -v -o $(CT)/large-subset-env-races.tsv $$A > $$D/repeat.txt && touch $@
# the arguments of the match reports (a shell snippet: sets P, Q, R)
MARGS = R="-run base=$(C)/run -run base=$(C)/step2/base -run base2=$(C)/step2/base2"; \
	Q="-q base=$(C)/match/qbase -q base2=$(C)/match/qbase"; k=1; \
	while test -d $(C)/step2/s$$k; do R="$$R -run s$$k=$(C)/step2/s$$k"; Q="$$Q -q s$$k=$(C)/match/qs$$k"; k=`expr $$k + 1`; done; \
	S=; for f in control:step3 affects-shell:step3-affects-shell; do F=$${f%%:*}; D=$(C)/$${f\#*:}; \
	  S="$$S -setups $$F=$$D/setup-samples.tsv"; \
	  R="$$R -run $$F/base=$$D/base -run $$F/base2=$$D/base2"; Q="$$Q -q $$F/base=$$D/qbase -q $$F/base2=$$D/qbase"; k=1; \
	  while test -d $$D/s$$k; do R="$$R -run $$F/s$$k=$$D/s$$k"; test -d $$D/qs$$k && Q="$$Q -q $$F/s$$k=$$D/qs$$k"; k=`expr $$k + 1`; done; done; \
	P="-prov $(CPROV) -setups $(C)/step2/setup-samples.tsv $$S -known $(KNOWN) -ai $(CAI)"
$(S)match : $(S)db-match $(S)calls
	$(MARGS); $(PERL) $(CT)/large-subset-matchreport.pl $$P -posix $(CT)/large-subset-match-posix.tsv -o $(CT)/large-subset-match.tsv -calls $(CT)/large-subset-match-calls.jsonl $(if $(LOAD),$(call ld,match/match.save),$$Q $$R) > $(C)/match.txt && touch $@
$(S)matchraw : $(S)db-match $(S)calls
	$(MARGS); $(PERL) $(CT)/large-subset-matchreport.pl $$P -raw -record $(CT)/large-subset-env-setups.tsv -calls $(CT)/large-subset-match-calls.jsonl $(if $(LOAD),$(call ld,match/match-raw.save),$$Q $$R) > $(C)/match-raw.txt && touch $@

.PHONY : all rep-env rep-end
