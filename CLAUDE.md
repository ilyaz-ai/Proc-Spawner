# Proc-Spawner: notes for Claude Code sessions

Read at the start of every session.  Not shipped: it is not in MANIFEST.  Keep it current: edit it, do not append diaries.

## What this is
A CPAN distribution (author ILYAZ; commits as `ilyaz-ai <352449320+ilyaz-ai@users.noreply.github.com>`, GitHub's no-reply address): `Proc::Spawner` (posix_spawn with every setting, one event
loop), `Proc::Spawner::Graph`, `Proc::ShellSpawn` (runs shell strings without /bin/sh and without fork), and the parsers
`Proc::ShellSubset` (::Small, ::Large). Start with [`README.md`](README.md), [`doc/README.md`](doc/README.md) (map of the documents, version table at the
end), `Changes` (newest first), [`doc/large-subset/large-subset-state.md`](doc/large-subset/large-subset-state.md) (rules, parse results, work list, behaviour in section 7),
[`doc/pspawn-spawner.md`](doc/pspawn-spawner.md) (section 8: Windows), [`doc/pspawn-known-issues.md`](doc/pspawn-known-issues.md).

## Branches, releases, tags
- Run, the user's module, lives in repository `ilyaz-ai/run` (0.02-0.07 as released; CPAN has 0.07, the user,
  2026-11-10).  Proc::Spawner delegates its redirections to it where there is neither posix_spawn nor fork (M2,
  `system1`; Run 0.07 recommended in `Makefile.PL`).  Test Proc-Spawner through it with a
  clone built beside this one: `PERL5LIB=$PWD/../run/blib/lib PROC_SPAWNER_MISSING="posix_spawn fork" prove -b t/` (absolute: tests change directory); with
  `RUN_AS_WIN32=1` too, Run takes its Win32 code paths (FD_CLOEXEC standing in for handle inheritance): passes as well.
  All the spawn primitive's approaches at once (the user, 2026-11-14): `PERL5LIB=$PWD/../run/blib/lib perl t/flavors.pl` (as built;
  posix_spawn with the redirections only; fork; system1; an approach the same as the one before is skipped), on every platform.
- `main`: one commit per CPAN release (0.01-0.06, 0.08-0.14; there was no 0.07), each holding exactly the files of
  that release's zip as uploaded to CPAN, then the work since.  Commit ids named in older documents and records
  (for example in `doc/large-subset/tools/large-subset-tables-used.tsv`) are those of the repository the work was
  done in before 2026-11-28, which is not public; the SHA-256 sums of the records and of the stored runs are what
  anyone can check.
- The branches `posix-first` (decision D7, POSIX.1-2024 first), `runner-x79-x86` (X79, X86: the corpus runner), `corpus-parts`
  (the corpus in parallel, in parts) and `refusals-go` (D12, 2026-12-19: the large parser's refusals that nothing supported) are
  merged into `main` and not used any more; `defer-at-run` is not needed any more (what it had is in `main`, without the option).  The records of the corpus runs and the
  documents' counts are of the runs of 2026-12-07 (collection `2026-12-07-post-0.14-parts` of Proc-Spawner-results).
- Tags: `vN` on the commit of release N, so that GitHub's release page, and anyone who checks the tag out, gets
  exactly the code uploaded to CPAN as N.  They are made by the workflow [`.github/workflows/release-tags.yml`](.github/workflows/release-tags.yml),
  which the owner runs by hand (Actions, "Release tags", Run workflow): for each line of
  [`.github/release-tags.tsv`](.github/release-tags.tsv) (version, commit, SHA-256 of the CPAN zip, its directory on
  CPAN: `modules`, except 0.14, uploaded to `etext`) whose tag is
  missing, it downloads the zip from CPAN, checks the SHA-256, makes the tag and a GitHub release with that zip.
  A session cannot push tags; it adds the line, and the owner runs the workflow.
- CPAN: `https://www.cpan.org/authors/id/I/IL/ILYAZ/modules/` (the mirror lags; ask the owner what is uploaded).
- Last release: 0.14 (2026-11-27).  The work after it is `post-0.14` in `Changes`.
- Version labels: never call an unreleased tree by the next release's number: `post-0.10`, `post2-0.10`, ... in
  `Changes` until the owner asks for a release.

### Making a release N (the owner asks "make N and give me its distribution")
1. `$VERSION = 'N'` in all 12 modules (`grep -rl "^our \$VERSION" lib`); [`README.md`](README.md)'s title (README.md names a version or a date only where a result is not of the current code); `Changes`: turn the `post-...`
   entry into `N  DATE` with a short "Since ..." summary; a row in the table at the end of [`doc/README.md`](doc/README.md).
2. The parse results' digest (below) changes with `$VERSION`: record it in `Changes` and in [`large-subset-state.md`](doc/large-subset/large-subset-state.md)
   section 3 ("differs only in `$VERSION`"); regenerate [`large-subset-state.md.html`](doc/large-subset/large-subset-state.md.html) (`<meta charset="utf-8">`, the .md,
   the last 2 lines of the old .html: Markdeep).
3. `make docs-check` (every part of the documents in line with its records: `doc/docs-sync.tsv`); `perl Makefile.PL && make && make disttest`; also with /proc hidden (FreeBSD-like):
   `unshare -m --propagation private sh -c 'mount -t tmpfs none /proc && make disttest'`;
   `perl t/flavors.pl` (the spawn primitive's approaches, ~6 min; under Wine too); optionally
   `perl t/missing-matrix.pl` (23 entries, ~30 min; under Wine 14, with the Windows files after `--`); each with
   `-o doc/test-results/PLATFORM-flavors.txt` / `PLATFORM-missing-matrix.txt` (PLATFORM linux or wine): only what did not pass.
   Per test (the user, 2026-11-18): `perl t/flavors-outcomes.pl LABEL FILE.tsv TESTS...` in each flavor (its environment as
   t/flavors.pl sets it), then `perl t/flavors-compare.pl *.tsv > doc/test-results/PLATFORM-flavors-by-test.txt` (a header
   saying how; the 2026-11-18 ones show the form): failing TODO tests and skips per flavor, apart.
4. `make zipdist` (CPAN releases are .zip). Give the owner the zip as a file: `SendUserFile` (`display: 'attach'`), with its
   size and SHA-256 in the caption.
5. After the owner has uploaded the zip to CPAN: a line `N<TAB>COMMIT<TAB>SHA-256<TAB>DIR` in `.github/release-tags.tsv`
   (the release commit, the zip's SHA-256, the directory under `authors/id/I/IL/ILYAZ/` it was uploaded to); the owner runs the workflow (Tags, above).
   Rerun only what the code's changes since the last runs can affect (the user, 2026-11-18): after changes to comments and
   `$VERSION` alone, `make disttest` (the packaging) and the flavors' record suffice; say in `Changes` what was not run again.

## The parse results (do not re-measure needlessly)
With the pinned corpora and dash 0.5.12 / bash 5.2.21 (Ubuntu 24.04 here), the parse results depend only on:
`cat lib/Proc/ShellSubset.pm lib/Proc/ShellSubset/*.pm doc/large-subset/tools/large-subset-{extract,scan,drops,features,yardsticks}.pl doc/large-subset/tools/large-subset-verdicts.txt doc/large-subset/tools/large-subset-noise.txt | sha256sum`.
Unchanged digest (apart from `$VERSION`): the parse results hold (`make corpus-digest`; every corpus step has a target: `make corpus-help`, [`doc/test-pools.md`](doc/test-pools.md) section 0). How to rebuild everything: [`doc/test-pools.md`](doc/test-pools.md) (corpora from
GitHub at pinned commits, ~1 min; `pip install shellcheck-py==0.11.0.1`; rescanning took 25 min in 2026-11, 8 min on 2026-12-04, 4 cores).
Behaviour (section 7): [`large-subset-runcompare.pl`](doc/large-subset/tools/large-subset-runcompare.pl) runs samples as users `rc0..rc3`, `rc9` (made with useradd), as root,
under `unshare -n`; a run's record is in `BASE/wK.rec`, root's, where the run cannot change it (X79), and every run has `/home`, `/root`, `/tmp` empty (X86; both post-0.14; `make probe-runner`: `t/runner.t`, root, never beside a corpus run; the stored runs of 2026-12-07 have both); `-q` logs our calls (needs [`t/try.pl`](t/try.pl) and the `$Proc::ShellSpawn::ONBUILTIN` hook). The programs the samples see: recorders for the names of
[`large-subset-programs.txt`](doc/large-subset/tools/large-subset-programs.txt) only, installed or not (A23 (b), post-0.12; `-programs system`: every name on PATH, as before; X84, D6, post-0.13: with `-calls`, as in step 3, its races and the variants fail, output, mtime, also a stand-in for each other program a sample calls that is no builtin, for that sample's runs alone); a recorder of a program only logged reads what the sample feeds it, to 64 KB, and logs its size and SHA-256 (IN1, post-0.12; not the run's own stdin; `t/recorder.t`; not for programs that never read it, A24 (b), nor for zcat naming a file: the list in the recorder). Since post-0.09 it runs
ShellSpawn from a copy of `lib/`, `blib/`, `t/try.pl` (BASE/dist), and `-env` changes the runs' environment (X27:
[`large-subset-environment.md`](doc/large-subset/large-subset-environment.md), section 9; `large-subset-runreport.pl -b` compares
with a base run). Mounting variants need `-base /runcompare`.
X27's step 3 (post-0.11; section 12 of [`large-subset-environment.md`](doc/large-subset/large-subset-environment.md)): `large-subset-blocks.pl -p` classes the undecided
(pass, split: almost strict now; control, affects-shell); `make corpus-step3` runs step 2 on both classes (`-env cowroot`, each run
in a copy-on-write root; affects-shell also `samearg0,pidns`); never `-env clock` (libfaketime leaks descriptors 3 and 4);
`make probe-values` probes the assumptions passthrough and splitglob.  Names with an expansion (`cat < "$f"`) get setups too: every value in
the name `x1` or the run's own, the file of that name made (`large-subset-setups.pl` `-step3`; 18 from variables the text
sets left out).  The runner waits up to 5 s for a run's background jobs (`-after`, A18); `make corpus-races`
runs the races 20 times (`large-subset-repeat.pl`; where ShellSpawn varies: each shell repeats + one repeats, both vary = not comparable).  ShellSpawn at exit (K5, post-0.12): `PROC_SHELLSPAWN_END` (`shell` default, `all`, `none`, `:SECONDS`); the runner's `-end MODE`; `make corpus-endmodes` (the 44 samples with a background job the runner takes, each mode 5 times).  `make corpus-match` counts every snippet over all its environments: the
base run, step 2's setups, step 3's (labels `control/s3`, `affects-shell/base`; `-setups FAMILY=FILE`); the last column of its record,
`large-subset-match.tsv`, has what POSIX.1-2024 says of each rule found (`-posix`, since post-0.16), from the list
`large-subset-match-posix.tsv`, kept by hand: a new rule, or a new kind beside A5, needs its line there with the
standard's sentence, read in the standard, else the column says "not read"; `corpus-all` runs
it all (about 4½ hours from nothing, 2026-11-13; in parts on 8 cloud sessions 25 minutes, 2026-12-07:
`doc/large-subset/tools/parts/`, repository only, `dispatch.sh`'s header says how; [`doc/test-pools.md`](doc/test-pools.md) section 0).  The per-sample run records (`corpus-work/`, lost with a container)
are kept in repository `ilyaz-ai/Proc-Spawner-results` (the user, 2026-11-19: "for such huge collections"):
`proc-spawner/DATE-LABEL/corpus-work.tar.xz` with a README each; unpack into `corpus-work/` instead of running again;
after a new `corpus-all`, add a collection there, then `make corpus-stamp LABEL=DATE-LABEL RUN=COMMIT` (which runs and code made each record: `large-subset-tables-used.tsv`, checked by `t/records.t` and `make docs-check`; the reports again from stored runs, no shell run: `make corpus-rereport`).  The levels' tables: almost strict apart from "with values passed on
unchanged / split, not in preceding rows" (LV1).  The 93 the setups leave out: classified by Claude reading them,
`large-subset-ai-classes.tsv` (AI- categories; `large-subset-blocks.pl -ai`); a new case is one more line.  Codes inside
`passthrough(…)` are a pass or split sample's undecided codes: tools that read codes must look there too.  After a change of ours or of the runner, the run results are redone with `make corpus-all` (all three shells, step 3
included; [`doc/test-pools.md`](doc/test-pools.md), section 0, "When to run again").

## Conventions
- Mark bugs found in others' code **❰BUG❱** (and ours too, with "ours"); a bug of ours goes into
  [`doc/pspawn-known-issues.md`](doc/pspawn-known-issues.md) with an X number.
- The modules' POD is their reference (since 2026-12-05): a function's arguments, options and results, a variable, an
  environment variable, a built-in command, a parser's tree are described there and only there; the comments keep what
  the code's reader needs (why, the history, the project's labels) and point to the POD.  A new function, option,
  variable or built-in command gets its POD entry in the same change; `t/pod.t` checks the lists against the code
  (start's, run's and the parsers' options, the environment variables, the executor's command tables; a new public
  function: add it to the test's `%public`) and runs four SYNOPSIS sections.  In POD a project label never stands alone
  (D7, W4, BIN1, `post-0.12`): words, the number of a released version, or a pointer that names the file ("known issue
  X32 in `doc/pspawn-known-issues.md`").  A change of comments or POD in the parsers changes the parse results' digest
  though not the results: show that the code is the same (`perl -Mblib -MO=Deparse FILE` before and after), record the
  new digest (section 3 of `large-subset-state.md`, its `.html`, `Changes`), then `make docs-synced` for that part.
- The parsers.  `Proc::ShellSubset::Small` is the one meant to be read by people: keep its code and comments simple, in
  idiomatic Perl.  `Proc::ShellSubset` has no copy of that code (since post-0.16): it loads the small parser and, for the time
  of a parse (`middle()`), adds its options to it: the hook calls `%ALSO` (five in the small parser), entries of the tables
  `%DO`, `%EX`, `%UPTO`, and three subs put in the place of the small parser's; `::Large` adds its own in the same way, inside
  `middle()`.  `Proc::ShellSubset::Large` is written to be audited by a person (since post-0.16), keep it so: its parts in
  the order that its header gives (the grammar from the top); each variable that a parse keeps on a line of its own, with
  what it holds; each replacement a sub named `l_...`, listed in `large()`; the builtins' checks one table sorted by name
  (`%CHK`), each entry under a line with the forms it takes; no line over 132 columns but the first; a comment that does
  not fit beside its statement stands before it, never beside the next one.  An option's code goes into the file of the
  parser that has the option; a new hook call in the small parser only where no table entry or replaced sub will do.  The
  POSIX marks of the shared code, and the header that says how to read them, are the small parser's.  After a change of
  the parsers' code: what each returns compared with the parsers before it on the test strings and on every sample of the
  corpus (`doc/large-subset/tools/parts/prep.tar.xz` holds the
  samples and the stored scan, which `large-subset-reparse.pl` parses again), then the digest (above).  A change that is meant to
  move strings (a refusal removed or added): the differences sorted by kind, and each string that is taken now run by dash,
  `bash --posix` and ShellSpawn (the tools: tricks, `projects/Proc-Spawner.md`); and the two configure scripts parsed again
  (`deferlist.pl`): a refusal added for the shells' sake has stopped one of them (`: ~0 ...` in Perl's Configure, X152).
- `test` and `[` inside Perl (`Proc::ShellSpawn::Programs`; written so since post-0.16): each primary is one entry of `%UNARY`,
  `%OF_FILE` (those of a file, which take a path) or `%BINARY`, the operator with its code; what a run keeps has a line a variable.  The order of the decisions (the rules by
  the number of words, then `expr`, `and_`, `term`) is that of coreutils' `test.c`: its messages and oddities are that order,
  so keep it.  After a change: all that `test` returns compared with the code before, and status and message with the
  program of coreutils 9.4, on random lists of words; a new case goes into `t/programs.t`, its answer recorded from the
  program (`perl t/programs.t --record`).  `printf` and `pwd` there: after a change, status, output and messages compared with
  the programs of coreutils 9.4 on random arguments in the same way (what differs by decision is counted apart).
- The other builtins (`Proc::ShellSpawn::Builtins`; `Proc::ShellSpawn::Large`, which also has the functions, the
  declarations and the texts parsed at run time): the header of each lists its parts; a builtin is a sub `b_NAME`, by name
  in its group, under a line with the forms it takes; the calls of the shell layer are written out (`ProcSS::put`, `msg`,
  `done`: JU3), as in the executor.  A form that the parser refuses in the text is refused at run time too, when only an
  expansion makes it (`unsupported`, status 248).  After a change: what ShellSpawn does with random strings of builtin
  commands compared with the modules before, and single commands with dash and bash (most differences are by decision:
  the known issues and the spec first).
- After any change: tests, `Changes` (under the `post-...` entry), commit, push (the stop hook insists).  After a record,
  report or measuring script changed: `make docs-check`, bring the named parts in line, `make docs-synced DOC=...`; a new
  document part that shows results gets its lines in [`doc/docs-sync.tsv`](doc/docs-sync.tsv).

## Environment (Claude Code cloud container)
Commit as `ilyaz-ai` (set `user.name`/`user.email` in each new clone first).  Particular to this project:
- Installed when needed (a new container loses them): `apt-get update; apt-get install -y gcc-mingw-w64-x86-64 wine64`;
  `pip install shellcheck-py==0.11.0.1` (the parse results).
- Windows: Strawberry Perl 5.38.2.2 portable unzipped to `/tmp/claude-0/sp/sp` (the user approved running it under
  Wine, 2026-11-05); the DLL exports `boot_Proc__Spawner` and goes to `blib/arch/auto/Proc/Spawner/` beside a copy of
  [`lib/`](lib); `Run.pm` is copied into the test's `blib/lib`; [`t/windows.t`](t/windows.t) and [`t/loop.t`](t/loop.t) (the loop, W5: an I/O completion port, [`win_loop.h`](win_loop.h)) run through `cmd /c`.
  The distribution also builds the Windows way (`perl Makefile.PL`, `gmake`, `gmake test TEST_FILES="t/loop.t t/windows.t
  t/parsers.t t/programs.t t/portable.t t/win_spawn.t t/options.t"` with Strawberry's own gcc under Wine, then `perl t\flavors.pl` with those files: the
  spawn primitive's approaches (as built; `win_posix_spawn` with the redirections only; `system1`, through Run: `Run.pm`
  copied into `blib/lib`); `t/portable.t` is the shell layer
  there, against outputs recorded on Linux (`perl t/portable.t --record`; [`doc/pspawn-shell-windows.md`](doc/pspawn-shell-windows.md)); the Wine topic has the batch file).
  [`win_spawn.h`](win_spawn.h) alone: [`t/win_spawn.t`](t/win_spawn.t) builds and runs [`t/win/thooks.c`](t/win/thooks.c) (one more
  check there: one more `ok(...)` line); on Linux run it with `PROC_SPAWNER_WINE=1 prove t/win_spawn.t` (MinGW-w64 and
  Wine; `make test` skips it otherwise).  Batch-file `%` quoting is unverified on real Windows.
- The reports of dash's and bash's possible bugs, `upstream-reports-dash.md` and `-bash.md` in
  Proc-Spawner-results, were sent to their mailing lists by the user (the version of 2026-11-27, commit `f6b8610`):
  change them only with a dated line in their section "Changes since it was sent" (linked from their top), and tell
  the user, who decides whether a follow-up goes to the list.
- Perl's Windows bugs found (argv quoting, cmd.exe retry, batch files, inherited handles, ENOENT for every failure to start): drafts in
  [`doc/perl-win32-system-bugs.md`](doc/perl-win32-system-bugs.md), not yet filed (the user files them, or asks); its
  section 5 lists every workaround of ours and what to do when Perl is fixed: keep it current.
- Root here lacks `CAP_SYS_RESOURCE`, has `CAP_SYS_NICE` (what M1's tests can do as root).  Unprivileged checks:
  `useradd -M rc9`, then `runuser -u rc9` on a world-readable copy outside the scratchpad.
- The distribution's `.md` documents name repository files by relative links, only to files in `MANIFEST`; a place
  inside a document by our own anchors (the user, 2026-11-18): `<a id="my-section-N"></a>` in each numbered heading,
  `my-` and the heading's words in the others, `my-table-N`, `my-xNN` in a known issue's row; links `file.md#my-...`
  (each site's own heading anchors differ; ours are the same everywhere, and a site that drops them still opens the
  document); files of the old Project link to their shipped successor, else to MetaCPAN's view of the last release that
  shipped them (`https://metacpan.org/release/ILYAZ/Proc-Spawner-0.03/view/doc/...`); nothing links to the private branch
  `project-2026-11-03` (post-0.11: what was only there and still useful is shipped again, e.g. the fuzzer, the probes).

## Open
Everything open is in [`TODO.md`](TODO.md) (shipped, linked from [`README.md`](README.md); since 2026-11-26 Markdown: each item keeps its plain text in a code block after its own anchor, `my-aN` for part A's item N, `my-part-a` to `my-part-d`, `my-b-` and the first words for the others, `my-f1`; a new item gets one too, and references to items are links `TODO.md#my-...`): first the user's pending decisions (what to read, how to
act), then work, then what to watch, then the user's reminders (mention now and then, do not insist). Keep it current: add what is postponed, remove what is decided or done (and record
it where it belongs: known issues, Changes, the documents).
