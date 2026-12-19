# Proc-Spawner version 0.16 (EXPERIMENTAL)

Runs shell one-liners (or portable shell scripts) from Perl without `/bin/sh` and, where the platform can spawn child processes, without explicit `fork()`ing of the Perl process, following dash and bash. Where dash and bash differ, it mostly follows dash: among 41,952 public shell snippets we tested, dash and bash disagree on 1,902 that it runs, and on 1,263 of these it follows dash ([How close](#my-how-close)). Where POSIX.1-2024 specifies what to do, it does as the standard says, even where both shells do otherwise ([POSIX conformance](#my-posix-conformance)).

A snippet is parsed by one of the `Proc::ShellSubset` parsers and run by `Proc::ShellSpawn`, which runs loops, subshells, `$( )` and pipelines of compound commands inside the Perl process, and starts every program as a child of that process (not a more distant descendant). Depending on the capabilities of the platform, it starts them by `posix_spawn()`; by `fork()` and `exec()`; by Perl's own spawn, through another Perl module, [Run](https://metacpan.org/dist/Run); or, on Windows, by a `posix_spawn()` implemented in the distribution's `.xs` component ([`win_spawn.h`](win_spawn.h)). For tests, one can switch freely between [four approaches](#my-the-approaches) of starting a child: these ways, and `posix_spawn()` executing only the redirections.

| Module | What it is |
|---|---|
| [`Proc::Spawner`](lib/Proc/Spawner.pm) | starts a child with every setting `posix_spawn()` can give it, and the umask, resource limits, ignored signals and nice value; what the platform's way of starting a child lacks, it does *around the call*: in Perl's own process just before the call, undone just after it |
| [`Proc::Spawner::Loop`](lib/Proc/Spawner/Loop.pm) | the event loop, one interface on POSIX and on Windows |
| [`Proc::Spawner::Graph`](lib/Proc/Spawner/Graph.pm) | the spawn graph: the children, pipes and files in use now, and what the end of each child sets off (more children, closed pipes, …) |
| [`Proc::ShellSpawn`](lib/Proc/ShellSpawn.pm) | runs the parsers' trees (the shell's expansions, redirections, builtins, control flow) by building the spawn graph |
| [`Proc::ShellSubset`](lib/Proc/ShellSubset.pm), [`::Small`](lib/Proc/ShellSubset/Small.pm), [`::Large`](lib/Proc/ShellSubset/Large.pm) | parsers of three sizes of the shell language: `Small`, the base parser `Proc::ShellSubset`, and `Large`, the *large parser*, whose language is the *large subset* |

How to call a module is on its own page, the POD at the end of its file (`perldoc Proc::ShellSpawn`): its functions with their arguments, results and failures, its variables and its settings. For the full rules of the shell language that the parsers take, and for the design, the pages point to the documents: [`Proc::Spawner::Docs`](lib/Proc/Spawner/Docs.pod), and their map, [`doc/README.md`](doc/README.md).

## <a id="my-posix-conformance"></a>POSIX conformance

**In short.** `Proc::ShellSpawn` (*ShellSpawn* below) is not a POSIX shell: it takes only a part of the shell language, and refuses the rest. The claim made here is about what it does run: there it follows POSIX.1-2024ᵃ, but for the departures of the first table below. The second table says which settings and options change that; the last part says what the claim rests on, and what was not checked.

ᵃ POSIX.1-2024 is the current edition of the POSIX standard. Its volume *Shell and Utilities*, XCU for short, specifies the shell language and the standard utilities, such as `echo` and `test`: "XCU 2.9.1.4" is section 2.9.1.4 of that volume, and "XCU echo" is its page on the utility `echo`. XBD is its volume *Base Definitions* (environment variables such as `PATH`; how a utility's arguments are written).

**The rule**, "POSIX first". Where POSIX.1-2024 specifies what the shell or a utility does, ShellSpawn does that, even where dash and bash both do otherwise. This is [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7), of 2026-12-01, one of the author's *rulings*: recorded decisions, each on one kind of case, each with a short name. Where POSIX leaves the behaviour openᵇ, other rulings decide:

- Where dash and bash read a *text* (a shell command string or a script) alike, but do different things when it runs, ShellSpawn does as dash does (ruling [A5](doc/large-subset/large-subset-environment.md#my-ruling-a5)).
- Where dash and bash read a text differently (one of them refuses it, say), [rule E](doc/large-subset/large-subset-logical.md) picks one reading, case by case, or has the parser refuse the text.
- The other rulings each decide one narrower kind of case (the table "The rulings" in [section 11 of `large-subset-environment.md`](doc/large-subset/large-subset-environment.md#my-section-11)).

ᵇ POSIX calls such behaviour *unspecified* (the standard does not say what happens) or *implementation-defined* (each implementation chooses, and documents its choice).

**Not counted as a departure: a refusal.** Each parser takes only a part of the shell language, its *subset*; that of the large parser, `Proc::ShellSubset::Large`, is the widest. A text that the parser finds to be outside the subset is *refused* before anything runs: `Proc::ShellSpawn::run()`, the call that runs a text, then returns `undef` and the parser's error in place of a status, so that the caller can give the text to `/bin/sh` instead. That is why a refusal is not counted as a departure. Since [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7) the large parser takes, and ShellSpawn runs, the two forms that POSIX.1-2024 added and that dash 0.5.12 lacks: the quotes `$'...'` (XCU 2.2.4) and the terminator `;&` in `case` (XCU 2.9.4.3) ([X100](doc/pspawn-known-issues.md#my-x100)). Since post-0.16 (decided 2026-12-19 (D17)) it also takes the texts that it refused though POSIX.1-2024 says what they do, 44 kinds of them ([`large-subset-posix-refusals.md`](doc/large-subset/large-subset-posix-refusals.md)), and ShellSpawn does what the standard says with them; six forms among them stay refused ([section 3 of `large-subset-spec.md`](doc/large-subset/large-subset-spec.md#my-d17)).

One kind of refusal costs more. Three things the parser cannot see, because they come to be only while the text runs: the text given to `eval`; a command name made by an expansion; an option of `set` made by an expansion, as in `set $o` with `o=-m`. When such a thing is outside the subset, the text stops there, with a message on the standard error, and `run()` returns 248, a status of ShellSpawn's own. The commands before it have run, so this text cannot simply be given to `/bin/sh` afterwards. This, too, counts as a refusal: not for the reason above, which does not hold here, but by ruling [A4](doc/large-subset/large-subset-environment.md#my-ruling-a4), which has such a text stopped. An option of the large parser, `defer`, off by default, adds a fourth such thing: a command outside the subset that the parser can read to its end. With the option the text is taken, and it stops in this way only if the run gets to that command ([section 5 of `large-subset-spec.md`](doc/large-subset/large-subset-spec.md#my-defer)).

**Departures with the default settings.** The table has every known one; [X98](doc/pspawn-known-issues.md#my-x98), an entry of the list of known issues, lists them at its end, except the one on background jobs. The first column says when a departure shows; no text shows it otherwise.

| Shows only | POSIX | ShellSpawn | Why it remains |
|---|---|---|---|
| for the seven commands `echo`, `printf`, `test`, `[`, `true`, `false`, `pwd`, when `PATH` has no program of that name, or has one that does otherwise than ShellSpawn's own code for it | the command is searched for through `PATH`, and what the search finds decides; none found: "not found", status 127 (XCU 2.9.1.4) | does their work itself, in Perl, whatever `PATH` holds | not decided, among three ways: [TODO A28](TODO.md#my-a28) |
| when a text ends while its *background jobs* (command lists run with `&`, such as `{ a; b; } &`) have commands not started yet | the shell exits without waiting for them (XCU 2.9.3.1) | the calling Perl program, when it exits, first waits until the last command of each job has started | the design: removing it takes `fork()` ([At exit](doc/pspawn-design.md#my-at-exit)) |
| in a locale whose character set is neither UTF-8 nor the POSIX locale's | `${#x}`, the patterns and `IFS` go by characters | in a character set of single bytes (ISO 8859), where a byte is a character, only a class such as `[[:alpha:]]` departs: it has its ASCII members alone; in one of several bytes (EUC, Shift-JIS, GB18030), all of these go by bytes | not done: [TODO](TODO.md#my-b-d7-posix-first-the) |
| for `read`, when the line ends in a character of `IFS` that is no blank, and only one field is left for the last variable: `echo a: \| { IFS=: read x; }` | keeps the delimiter: `x` is `a:` (XCU read) | drops it: `x` is `a`, as in dash and bash | not decided: [X61](doc/pspawn-known-issues.md#my-x61) |
| in a locale whose collation takes several characters as equal (`a` and `á`), or two characters as one *collating element* (`ch`), for a pattern's bracket expression that names an *equivalence class*, `[[=a=]]`, or such a *collating symbol*, `[[.ch.]]` | `[=a=]` stands for `a` and the characters that the locale sorts as equal to it, and `[.ch.]` for the element `ch` (XBD 9.3.5, through XCU 2.14.1) | `[=a=]` is `a` alone, and `[.ch.]` is no valid expression, so its first `[` stands for itself: the locale's collation tables are not read. In the POSIX locale and in `C.UTF-8`, which have neither, there is no departure | not done: [X139](doc/pspawn-known-issues.md#my-x139) |
| in the output of `jobs` | each job's number, state and command (XCU jobs) | the number and the state, not the command, as dash does in `sh -c` | not done: [TODO](TODO.md#my-b-d7-posix-first-the) |
| for a command `sh`, when the search finds no `sh` (never where `PATH` has one) | "not found", status 127 | ShellSpawn runs that command itself, inside Perl | meant so: Windows has no `sh` (the setting `PROC_SHELLSPAWN_SH`) |

- *The seven commands*: XCU 2.9.1.4 lets a shell use its built-in version of a utility only when the search through `PATH` finds the program that the built-in stands for. So `PATH=/nowhere; echo hi` prints `hi`, where POSIX gives "not found". dash and bash, too, run their own `echo` and the rest whatever `PATH` holds. ShellSpawn's code does as GNU coreutils' programs do, except where POSIX specifies otherwise (so coreutils' own `test`, which lacks `<` and `>`, is such a program). The three ways: to search `PATH` first; to declare the seven *intrinsic*, that is, never looked up in `PATH`, which XCU 1.7 allows and advises against; to leave them.
- *Background jobs*: ShellSpawn does not `fork()`, so only the calling Perl program can start the commands of a job, the next one when the one before ends. `run()` returns without waiting for the jobs. While the Perl program runs, the module starts each next command from a handler of the signal SIGCHLD, which it installs; the caller does nothing. When the Perl program exits, the module waits until the last command of each job has started; the processes that still run then go on, as a shell leaves them. So, with the default setting, the jobs' output is the same, and only the exit comes later. (A shell can exit at once because it leaves a copy of itself to start the rest.)
- *Not done* (the two rows of the locale and the row of `jobs`): nobody has estimated the work.

**The settings and the options: which values conform, which depart.** A *setting* of ShellSpawn is an environment variable, read when the module is loaded: the first seven rows, which are all its settings that bear on POSIXᶜ. An *option* is an argument that a Perl caller passes: the last four rows; each makes a parser, or `run()`, do as bash does, which for `brace` and `fdmulti` is within POSIX. What each value does: `perldoc Proc::ShellSpawn`, section ENVIRONMENT (the POD at the end of [`lib/Proc/ShellSpawn.pm`](lib/Proc/ShellSpawn.pm), with a line "POSIX:" for each setting), and `perldoc Proc::ShellSubset` ([`lib/Proc/ShellSubset.pm`](lib/Proc/ShellSubset.pm)).

| Setting or option | What it chooses | Conforms | Departs |
|---|---|---|---|
| `PROC_SHELLSPAWN_INPROC` | which of the seven commands run inside Perl | no value fully; `none` but for `test`'s `<` and `>` | `all`, the default; a list of names, for those names |
| `PROC_SHELLSPAWN_END` | how long the Perl program's exit waits for the background jobs | no value | `shell`, the default; `all`; `none`; each also with a limit, as in `all:30` |
| `PROC_SHELLSPAWN_ECHO` | whose `echo` the one inside Perl is | `coreutils`, the default; `dash`; `bash` | no value |
| `PROC_SHELLSPAWN_SH` | when ShellSpawn runs a command `sh` itself | `program` | `auto`, the default; `perl` |
| `PROC_SHELLSPAWN_BIN` | directories searched before `PATH` | unset, the default; `none` (as unset; but on Windows unset searches the program directories of Git for Windows, MSYS2 or Cygwin, and `none` does not) | a list of directories: POSIX searches `PATH` alone (XBD 8.3) |
| `PROC_SHELLSPAWN_CD_EXTRA_OPERANDS` | what `cd a b` does | `error`, the default, as bash; `ignore`, as dash | no value |
| `PROC_SHELLSPAWN_REFLEXIVE` | whether a text may act on the shell itself, which is the Perl process (so far: `ulimit` that sets a limit) | `refuse`, the default: such a text is refused, which is no departure; `process`, for the text's own shell | `process`, in a subshell: its limit is given to its programs, and what the subshell does inside Perl is not limited |
| option `brace` of the base parser, `Proc::ShellSubset` | brace expansion: `echo {a,b}` prints `a b` | off, the default; on | |
| option `fdmulti` of the base parser (`::Small` and `::Large` have it on) | whether a descriptor number may have two digits or more, as in `10>f` | off, the default; on | |
| option `tilde_args` of the base and the large parser | `~` after `NAME=` in an argument: `echo a=~/x` prints `a=/home/me/x` for the home directory `/home/me` | off, the default | on |
| option `redir_strict` of `Proc::ShellSpawn::run()` | the error "ambiguous redirect" for a file name, made by an expansion, that is empty or holds a blank or a pattern character | off, the default | on |

- *`INPROC`*: with `none`, each of the seven runs as the program that `PATH` finds, except that `test` and `[` still compare two strings with `<` or `>` themselves, whatever `PATH` holds (POSIX's `test` has these two operators, coreutils' lacks them). There `none` departs as `all` does.
- *`END`*: `shell` is the wait of the table above, so only the time of the exit departs. `all` waits until every job has ended; `none` does not wait. With `none`, and with any value once its limit of seconds is up, the commands of a job not started yet never run (those already running go on).
- *`SH`*: `auto` is the last row of the table above. With `perl`, ShellSpawn runs a command `sh` itself even when `PATH` has one, and that `sh` takes only a text in the subset.
- *`CD_EXTRA_OPERANDS`*: both conform, since a text that gives `cd` two operands is outside POSIX: `cd`'s synopsis allows one, and XBD 12.1 makes a utility's synopsis a rule for the text that calls it.
- *`brace`, `fdmulti`*: off, the parser refuses such a text. On, they conform: XCU 2.6 allows an implementation one more expansion, of its own choice, that makes several fields of one word (brace expansion is such a one), and XCU 2.7 has descriptor numbers of one digit or more.
- *`tilde_args`* departs: XCU 2.6.1 expands `~` after `NAME=` only in assignments.
- *`redir_strict`* departs: XCU 2.7 takes the name as the expansion gives it.

ᶜ The other environment variables that the modules read: `PROC_SHELLSPAWN_ENVNAMES` has no effect outside Windows; `TRACE` and `TRACE_DIR` draw the running processes and change nothing that a text does; `PROC_SPAWNER_MISSING` is a setting of `Proc::Spawner`, for tests ([the approaches](#my-the-approaches)).

To follow POSIX as closely as ShellSpawn can: set `PROC_SHELLSPAWN_INPROC=none` and `PROC_SHELLSPAWN_SH=program`, and pass neither `tilde_args` nor `redir_strict`. What then still departs: the first table's rows on background jobs, `$!`, the locale (two rows), `read` and `jobs`; and `test`'s `<` and `>`.

**Within what POSIX allows**, though a reader might take it for a departure:

- *The three `echo`s* that `PROC_SHELLSPAWN_ECHO` chooses among differ only where XCU echo makes the results "implementation-defined": when the first operand is `-n`, `-e`, `-E` or a combination of these letters, and when an operand holds a backslash. (The `coreutils` one heeds the variable `POSIXLY_CORRECT`, as the program does.) None of the three is the `echo` of XSI, an option of POSIX that settles these cases; ShellSpawn does not claim XSI conformance.
- *`printf --help`, and `[ --help` with no closing `]`* (`--version` likewise), print a short text, as coreutils' programs do. The OPTIONS section of `printf`'s page reads "None", and XCU 1.4 then says only that the implementation "need not support any options", so it may support some. A `[` without its closing `]` is outside POSIX, since XCU test requires the `]`. But `test --help` and `[ --help ]` print nothing, and `echo --help` prints `--help` (unlike coreutils' `echo`). There `--help` is a string like any other, as XCU test ("No options shall be supported") and XCU echo ("Implementations shall not support any options") require.
- *Other extensions*, such as `local`, `test`'s `==` and `printf`'s `%q`: each is marked `[not POSIX: …]` in the code.
- *The six interactive builtins* `history`, `fc`, `bind`, `help`, `compopt` and `logout` do nothing (ruling [B2](doc/large-subset/large-subset-environment.md#my-ruling-b2)): ShellSpawn is never an interactive shell, and has no job control (`set -m` is outside the subset). POSIX leaves `history`, `bind`, `help` and `logout` unspecified (XCU 2.9.1.4); it does not name `compopt`; and its `fc` acts on the commands typed into an interactive shell, which a text run here does not have.

The reasons at more length: `perldoc Proc::ShellSpawn::Programs` and `perldoc Proc::ShellSpawn::Builtins`, section POSIX CONFORMANCE ([`Programs.pm`](lib/Proc/ShellSpawn/Programs.pm), [`Builtins.pm`](lib/Proc/ShellSpawn/Builtins.pm)).

**What the claim rests on, and what was not checked.**

- *A reading, not a proof.* Claude (an AI) read the code of ShellSpawn, of its modules `::Large`, `::Builtins` and `::Programs`, and of the parsers against the standard, choice by choice. A comment in the code now cites the standard at each choice: `[XCU 2.9.1.4]` where the code does as that section specifies, `[≠POSIX XCU jobs]` at a departure (the other forms of the mark: `perldoc Proc::ShellSpawn`, section POSIX CONFORMANCE). [X98](doc/pspawn-known-issues.md#my-x98) lists what the reading found in ShellSpawn: the departures fixed under [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7) and, at its end, those left. [X100](doc/pspawn-known-issues.md#my-x100) does the same for the parsers.
- *Tests of what the reading found*: the 323 tests of [`t/posix-shellspawn.t`](t/posix-shellspawn.t), [`t/posix-large.t`](t/posix-large.t), [`t/posix-builtins.t`](t/posix-builtins.t) and [`t/posix-programs.t`](t/posix-programs.t) check each departure fixed under [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7); the parsers' cases are lines of [`t/parser/large-subset-tests.pl`](t/parser/large-subset-tests.pl). They pass on Linux, at each of the four [approaches](#my-the-approaches) of starting a child.
- *The corpus* of the next part, [How close to dash and bash](#my-how-close), measures something else: how often ShellSpawn does what dash and bash do. A difference that [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7) makes counts there as allowed by a ruling ([the differences](#my-the-differences)).
- *Not checked.* No conformance test suite was run. The reading went through the code, so it can have missed what the standard requires and the code has no line for. The tests were not run under Wine: POSIX does not cover Windows ([`pspawn-shell-windows.md`](doc/pspawn-shell-windows.md) has what ShellSpawn does differently there). The modules that start the programs, `Proc::Spawner`, `Proc::Spawner::Graph` and `Proc::Spawner::Loop`, were not read against POSIX.1-2024: neither against its page on `posix_spawn()` nor against the related pages of its volume *System Interfaces* (XSH). Nothing is claimed for them either way ([section 8 of `pspawn-spawner.md`](doc/pspawn-spawner.md#my-section-8): what they need from the C library's `posix_spawn()`). What is left to do on this part: [TODO](TODO.md#my-b-the-readme-s-part-posix).

## <a id="my-how-close"></a>How close to dash and bash

We took 41,952 shell snippets from six public collections (the *corpus*: tldr, NL2Bash, ShellCheck's tests, the bash Cookbook, the pure sh and bash bibles). The large parser (`Proc::ShellSubset::Large`) accepts 40,465 of them¹. These were run in dash, in bash and in `Proc::ShellSpawn` (*ShellSpawn* below), to test whether ShellSpawn does what dash and bash do. *bash* is `bash --posix` throughout.

¹ On the remaining (rejected) 1,487, ShellSpawn would refuse to run anyway, with an error, before starting anything. The rejected snippets were run in dash and bash alone, to test whether they should have been accepted ([The 1,543 rejected snippets](#my-the-rejected-snippets), below: those runs had 1,543, 56 of which the parser accepts now).

The parts below summarize how the snippets were run and what came out; the whole account is in [`large-subset-state.md`](doc/large-subset/large-subset-state.md) and [`large-subset-environment.md`](doc/large-subset/large-subset-environment.md), and each part names its section there. The records of every run, and how to redo it, are in the repository [**Proc-Spawner-results**](https://github.com/ilyaz-ai/Proc-Spawner-results). To redo a measurement: `make corpus-help` (after `perl Makefile.PL`; it needs Linux, and the runs need root; see [section 0 of `doc/test-pools.md`](doc/test-pools.md#my-section-0)).

The runs were made on 2026-12-07, in parts on 8 machines at once ([section 0 of `doc/test-pools.md`](doc/test-pools.md#my-section-0)), with the modules as they were on that day. What changed since is in [`Changes`](Changes), under post-0.16, and is not in these runs: the large parser's refusals that nothing supported went (it takes a few more snippets), so did, on 2026-12-19, its refusals of what POSIX.1-2024 specifies (D17), and ShellSpawn does what POSIX says in five snippets where it did not. That code follows decision D7, POSIX.1-2024 first ([POSIX conformance](#my-posix-conformance)). What it and the measuring tools changed against the runs before these: [`Changes`](Changes), under 0.15.

### <a id="my-the-accepted-snippets"></a>The 40,465 accepted snippets

Each accepted snippet was run by dash, by bash and by ShellSpawn, and the three results were compared: the exit status, the output, the programs called with their arguments, and the files left; not the error messages, which each shell words its own way (dash's `x: not found`, bash's `x: command not found`). These three together are a *run* of the snippet. Every snippet had one run in one and the same environment, the *base run* ([below](#my-one-run-of-every-accepted-snippet)); a snippet whose result may depend on the environment had more runs, in *example environments* made for it ([Three further measurements](#my-beyond-the-one-run)). Over all its runs, each snippet is one of these, 40,465 = 38,545 + 1,907 + 13:
- **Alike**, 38,545: in every run, ShellSpawn did what dash and bash did.
- **Different**, 1,907: in some run, ShellSpawn did otherwise than dash, or than bash. 1,907 = 1,902 in which dash and bash also differ from each other + 5 in which they agree and ShellSpawn does not. In the 1,902, ShellSpawn does what dash does in 1,263 + what bash does in 442 + neither in 141 + one or the other, depending on the environment, in 56.
- **Did not end**, 13 = 11 + 2: in every run, a shell was still running after the 5 seconds, so nothing could be compared (a run in which a shell did not end is not compared): all three shells in 11, 10 endless loops (`while`, `until`, `tail -f`, …) and `yes | sed -n '200000000,…'`, which takes about 5 seconds; ShellSpawn in 2 endless writers, in which the 20 MB limit on a file's size stopped dash (in one of them bash too).

The 1,907 different snippets are divided further, by why they differ, in [a later part](#my-the-differences): that division needs the measurements described first.

### <a id="my-one-run-of-every-accepted-snippet"></a>The base run (3 open: [A13](TODO.md#my-a13))

In the *base run*, each accepted snippet ran once in dash, in bash and in ShellSpawn, each time from the same fresh state, so that the result depends neither on the machine nor on other runs ([section 7 of `large-subset-state.md`](doc/large-subset/large-subset-state.md#my-section-7)):
- Every external program that a snippet calls is replaced by a *recorder*: a small program of the same name that logs its arguments. For 41 programs that only read, print or make files (`cat`, `grep`, `sed`, `ls`, `mkdir`, …), the recorder then runs the real program, so that the comparison sees their output; for every other program it stands in: it prints nothing, returns status 0, and logs the size and SHA-256 of what the snippet feeds it (so `rm`, `mv`, `cp` and `ln` change nothing). A program outside the recorders' list ([`large-subset-programs.txt`](doc/large-subset/tools/large-subset-programs.txt)) is "not found" in all three shells, even where the machine has it.
- `echo`, `printf`, `test`, `[`, `true`, `false`, `pwd` and `kill` are not external programs to dash and bash, which run builtins of their own; ShellSpawn runs Perl code that behaves as the coreutils programs (for `kill`, the `kill` program itself). So they get no recorders.
- Each shell is given 5 seconds, and background jobs still running when it ends up to 5 more. Each run gets a fresh `/tmp`, a `/dev/urandom` that gives the same bytes every time, and one fixed modification time for its files.

| In the base run | calling one of *the six commands* | calling none of them | all |
|---|---:|---:|---:|
| all three the same | 886 | 14,896 | 15,782 |
| + only the error messages differ | 313 | 23,090 | 23,403 |
| + dash and bash agree, ShellSpawn differs | 2 | 12 | 14 |
| + dash and bash differ | 143 = 46 + 72 + 25 | 1,109 = 921 + 60 + 128 | 1,252 = 967 + 132 + 153 |
| of which: ShellSpawn as dash | 46 | 921 | 967 |
| of which: ShellSpawn as bash | 72 | 60 | 132 |
| of which: ShellSpawn as neither | 25 | 128 | 153 |
| + did not end | 3 | 11 | 14 |
| = all | 1,347 | 39,118 | 40,465 |

- *The six commands*: `echo`, `printf`, `test`, `[`, `kill`, `pwd` (not `true` and `false`); their column compares the coreutils programs and `kill`, which ShellSpawn follows, with the shells' builtins.
- *Only the error messages differ*: in 23,141 of the 23,403, dash's `x: not found` against bash's `x: command not found`.
- *dash and bash agree, ShellSpawn differs*, 14 = 12 + 2: 12 `cd` given an empty operand by an expansion (`cd "$TAG"` with `TAG` unset), where ShellSpawn fails, as POSIX.1-2024 says, and dash and bash take it as `cd .` (legalized by a ruling [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7)); and both `printf -v`, legalized by [Q2](doc/large-subset/large-subset-environment.md#my-ruling-q2) (ShellSpawn does as coreutils' `printf`, which prints `-v` and warns).
- *dash and bash differ*, 1,252: three of them are races, among the 49 of chance ([the races, run many times](doc/large-subset/large-subset-environment.md#my-the-races-run-many-times)): 3 = 1 as dash (`ls -a | tee output.file`) + 1 as bash (the `zenity` subshell, `(echo "#1"; sleep 1; …) | zenity --progress`, where dash's subshell ended at its first `echo`) + 1 as neither (`seq 10 | xargs -P4 …`). In the first of the three, the question is whether `ls` lists the file that `tee` creates: in this run only bash's `ls` did; in 50 runs by hand, dash's listed it 31 times, bash's 33 times and ShellSpawn's 2 times, as ShellSpawn starts `tee` a few milliseconds later (kept so by decision [K6](doc/large-subset/large-subset-environment.md#my-names-used-below)). The 153 as neither, by the first of these *codes* that the snippet has:

  | 153 = | `start` + | `pid` + | `time` + | `interactive` + | none of these |
  |---|---:|---:|---:|---:|---:|
  | | 41 | 25 | 15 | 37 | 35 |

  *Codes* are labels that a program gives a snippet from its text ([below](#my-how-far-one-run-s-agreement-carries)), not rulings: `start`, `$0` (how the shell was started); `pid`, a process ID; `time`, the time; `interactive`, an interactive builtin such as `history`.
- *Open*: of the 7 open differences ([below](#my-the-differences)), 3 already show in the base run, all of them waiting for rulings of [A13](TODO.md#my-a13).
- *Did not end*, 14: the 13 of the result, and `grep -Ril … /`, which reads the whole file system, and ended, alike in all three shells, in its example environments.

The base run cannot show whether an agreement holds in other environments ([X27](doc/pspawn-known-issues.md#my-x27)): the next two parts take that up.

### <a id="my-how-far-one-run-s-agreement-carries"></a>How far the base run's agreement carries

An agreement in the base run settles the question only if the snippet would give the same result in any other environment. Whether it could is judged from its parse tree: a program, [`large-subset-blocks.pl`](doc/large-subset/tools/large-subset-blocks.pl), labels each accepted snippet with *codes*, one for each thing its result may depend on (`pid`, `time`, `start` for `$0`, `files`, `vars`, `program`, …: [section 3 of `large-subset-environment.md`](doc/large-subset/large-subset-environment.md#my-section-3); every snippet's codes: [`large-subset-provenance.tsv`](doc/large-subset/large-subset-provenance.tsv)). From the codes it puts each snippet into a *level* ([section 1 of `large-subset-environment.md`](doc/large-subset/large-subset-environment.md#my-section-1)); a count *N* + *M* is the program's *N* + the *M* that Claude (an AI) placed by reading them; [= …] is the sum of the rows below it. 40,465 = 400 + 2 + 34,322 + 676 + 1,485 + 3,580:

| Level | Snippets | In another environment, the comparison |
|---|---:|---|
| *strict* | 400 = 372 + 28 | cannot change |
| *held* | 2 = 2 + 0 | cannot change, under assumptions that held in every environment tested (such as `/dev/null` existing) |
| *almost strict* | 34,322 = 34,322 + 0 | cannot change, if the assumptions it needs hold: some of the 15 [*named assumptions*](doc/large-subset/large-subset-environment.md#my-table-1) |
| *values passed on, unchanged* | 676 = 669 + 7 | cannot change under those assumptions, but by a blatant bug of a shell: each value that the snippet takes from the environment only passes through the shell to a command² |
| *values passed on, split* | 1,485 = 1,478 + 7 | the same, though the values are split at `$IFS` and matched against file names on the way² |
| *undecided* | 3,580 [= 3,525 + 55] | can change; of them: |
| — *partially decided* | 3,525 = 3,525 + 0 | the program finds exactly what the snippet depends on |
| — the rest | 55 = 0 + 55 | no example environment could be made; Claude read all 55 and could not decide them; they had only the base run |

² A value from the environment (a variable, an argument, a program's output, the file names a pattern matches, …) that only passes through the shell could give a different result in dash, bash or ShellSpawn only by a blatant bug of that shell, which would most likely show elsewhere too. Probed with odd values and file names (`make probe-values`), the three pass values on alike, but for three patterns on which dash and bash themselves differ (`[^…]`, `.*`, and `//` after a pattern component).

- *The assumptions*: of the 36,471 = 2 + 34,322 + 669 + 1,478 snippets that the program put into held, almost strict and values passed on, 36,278 need that an external program does the same in each run, given the same arguments, input and environment; 4,792, that a pipeline's writer dies silently when its reader stops; others, that the files a snippet uses in `/usr`, `/etc`, `/dev`, `/home`, … are the same, or missing, in every run.
- *Partially decided*: such a snippet depends on a file (redirected, tested, sourced, or run as `./run.sh`), the files a pattern matches, a variable read before it is set, `$1`, `$@`, …, what `read` takes from the input, the directory of `cd`, the home of `~`, what a program answers, or the like. The exact dependences, and the environments made from them: [sections 10](doc/large-subset/large-subset-environment.md#my-section-10) and [12](doc/large-subset/large-subset-environment.md#my-section-12) of `large-subset-environment.md`.

### <a id="my-beyond-the-one-run"></a>Three further measurements (+4 open: 3 [A13](TODO.md#my-a13), 1 [TODO A5](TODO.md#my-a5))

**Runs in example environments.** Where a snippet's codes show that it reads a file, a variable or a program's output, it ran again in environments made for it: the file present or absent, the variable with other values, the program printing other things. These runs were made for the 3,525 partially decided snippets, except 129 that depend on something no example environment can change (such as the timing of a race). They were also made for 271 of the 676 snippets of the level *values passed on, unchanged*, and for 950 of the 1,485 of *values passed on, split*: those two levels were split off from the undecided snippets after these runs. A snippet counts as ***alike*** only if ShellSpawn does what both shells do in every one of its runs. Error messages are not compared here either, and here also [lines that start as a shell's error message](doc/large-subset/large-subset-environment.md#my-how-it-was-measured), in the output and in files, are left out (whether to compare them: [TODO A25](TODO.md#my-a25)). The other 4 of the 7 open differences show only in these runs: 3 wait for [A13](TODO.md#my-a13), 1 for [TODO A5](TODO.md#my-a5), which is another thing than the ruling A5. Details: [sections 10 to 12 of `large-subset-environment.md`](doc/large-subset/large-subset-environment.md#my-section-10).

**Runs with an assumption flipped.** Four of the named assumptions are about a switch of the environment with two settings: `POSIXLY_CORRECT` unset, the locale `C`, SIGPIPE at its default action, `/proc` present. For each switch, every snippet whose text it could affect ran again with the switch in its other setting. A snippet's comparison is *shown to depend on the switch* when its class ("the same in all three shells" / "only the error messages differ" / "ShellSpawn as dash" / "as bash" / "as neither" / …) is another with the switch flipped than with the usual setting ([section 9 of `large-subset-environment.md`](doc/large-subset/large-subset-environment.md#my-section-9)):

| The switch, flipped | Snippets run again | Shown to depend on it | How |
|---|---:|---:|---|
| `POSIXLY_CORRECT` set | 449, with an `echo` it affects | 38 = 34 + 2 + 2 | in 34, ShellSpawn's `echo`, as coreutils' `echo` with `POSIXLY_CORRECT` set, interprets backslashes and takes no options, as dash's builtin does and bash's does not; in 2, `echo '\x4a'` and `echo '\xat'`, only ShellSpawn reads `\x`; in 2 more, ShellSpawn's `echo` goes as dash's while the `$'...'` or `read -d` around it stays as bash's, so as neither |
| SIGPIPE ignored | 5,772, with a pipeline | 34, and 14 more whose class differs between two runs with the usual setting too | of the 48: 10 endless writers (`yes`, through `nl`, into `sed 100q`) no longer stop when their reader stops, and do not end; 30 differ only in the error messages (mostly ShellSpawn's `echo` saying `write error`; in one, a subshell runs on in all three); 8 by timing or chance |
| the locale `C.UTF-8` instead of `C` | 25, with a form the locale affects | 1 | `printf "\u20AC %.2f\n" 123.4`: bash and ShellSpawn print `€`; dash's `printf` has no `\u` |
| `/proc` hidden | 13, using `/dev/stdin`, `/dev/fd/N` or the like | 3 | without `/proc`, `/dev/stdin` and the like are missing, and all three shells fail: in `paste` they now agree, in `mv` ShellSpawn now does what dash does, in `tee` only the error messages now differ |

**_The six commands_, one call at a time.** Dash's and bash's builtins differ from the coreutils programs and the `kill` program, which ShellSpawn follows ([R-program](doc/large-subset/large-subset-environment.md#my-ruling-builtin-vs-coreutils)), and from each other. To see how far: in the base run, ShellSpawn made 651 different *calls* of *the six commands* (a call is one of them with the arguments it was given, such as `kill -l`; the same call in two snippets counts once), made by 1,165 snippets (a snippet making two calls counted twice). Each call was run again on its own, outside its snippet, by dash's builtin, by bash's builtin and by the coreutils program (or `kill`), and compared as in the base run:

| The 651 calls | Calls | Snippets making them |
|---|---:|---:|
| the same in all three | 514 | 1,004 |
| + only the error messages differ | 41 | 45 |
| + differ | 96 | 116 |
| = all | 651 | 1,165 |

| The 116 snippets whose calls differ | Snippets | Differs from the other builtin and the program |
|---|---:|---|
| `echo -e` and backslashes | 68 | dash's builtin |
| + the unary `-a -o -v -R` of `[` and `test` | 14 | bash's builtin |
| + `kill` with a word that is no process ID, or `%1` | 13 | dash's builtin |
| + `printf`'s `%q`, `\x`, `%(…)T` and `-v` | 12 | |
| + `==` and `-N` in `[` and `test` | 7 | |
| + `kill -l` | 2 | |
| = all | 116 | |

Every call: [section 7 of `large-subset-state.md`](doc/large-subset/large-subset-state.md#my-the-atomic-calls-dash-s-builtin-bash-s-b). A second check, of ShellSpawn itself: each of the 401 distinct calls of *the six commands* that ShellSpawn made in any run of the 1,907 different snippets was run on its own four ways, by dash's builtin, by bash's builtin, by the coreutils program (or `kill`) and by ShellSpawn; ShellSpawn did as the coreutils program (or `kill`) in every one.

### <a id="my-the-differences"></a>The 1,907 snippets (of 40,465) classified as "different" (1,851 in limbo; 7 open = 3 + 4)

This part divides only the 1,907 snippets that [the result above](#my-the-accepted-snippets) calls *different* (in at least one of their runs, ShellSpawn did otherwise than dash, or than bash), by why they differ: 1,907 = 1,851 *legalized* + 49 *chance* (results expected to change from run to run) + 7 *open* (differences that may be bugs of ours). The other divisions above are of all 40,465: the base run's table by that one run, the levels by how far one run can be trusted. Of the 5 in which dash and bash agree and ShellSpawn does not, 4 are legalized and 1 is open.

A difference is *legalized* if a *ruling* of the author allows it. Legalized differences are *in limbo*, as are the rejected snippets that decisions keep out ([below](#my-the-rejected-snippets)): most rulings are stopgap decisions, and the widest, A5, covers every difference at run time. The rulings ([A5](doc/large-subset/large-subset-environment.md#my-ruling-a5), [Q2](doc/large-subset/large-subset-environment.md#my-ruling-q2), [G16](doc/large-subset/large-subset-environment.md#my-ruling-g16), [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7), …) are each in the table "The rulings" of [section 11 of `large-subset-environment.md`](doc/large-subset/large-subset-environment.md#my-section-11). The author's other decisions have names of the same kind, such as [D1](doc/large-subset/large-subset-state.md#my-section-4) and [K6](doc/large-subset/large-subset-environment.md#my-names-used-below). Questions still waiting for the author are items of [`TODO`](TODO.md), such as [TODO A12](TODO.md#my-a12); [X56](doc/pspawn-known-issues.md#my-x56) and the like are known issues ([`pspawn-known-issues.md`](doc/pspawn-known-issues.md)).

**Legalized**, 1,851 = 1,259 + 432 + 101 + 55 + 4, by what ShellSpawn does. A cell names the rulings and the snippets each legalizes; the notes under the table say what each ruling allows:

| ShellSpawn does | Snippets | By rulings |
|---|---:|---|
| what dash does | 1,259 | [A5](doc/large-subset/large-subset-environment.md#my-ruling-a5), 1,234; [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7), 46 (21 need both) |
| what bash does | 432 | [G16](doc/large-subset/large-subset-environment.md#my-ruling-g16), 230; [R-program](doc/large-subset/large-subset-environment.md#my-ruling-builtin-vs-coreutils), 132; [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7), 91; [B2](doc/large-subset/large-subset-environment.md#my-ruling-b2), 32; [rule E](doc/large-subset/large-subset-environment.md#my-ruling-rule-e), 12; [R3](doc/large-subset/large-subset-environment.md#my-ruling-r3), 1 (66 need two) |
| neither | 101 | [B2](doc/large-subset/large-subset-environment.md#my-ruling-b2), 37; [`$0`](doc/large-subset/large-subset-environment.md#my-ruling-dollar-0), 36; [A4](doc/large-subset/large-subset-environment.md#my-ruling-a4), 17; [R-program](doc/large-subset/large-subset-environment.md#my-ruling-builtin-vs-coreutils), 8; [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7), 1; [Q2](doc/large-subset/large-subset-environment.md#my-ruling-q2), 1; [the runner](doc/large-subset/large-subset-environment.md#my-ruling-the-runner), 1 |
| one shell or neither, depending on the environment | 55 | [A5](doc/large-subset/large-subset-environment.md#my-ruling-a5), [`$0`](doc/large-subset/large-subset-environment.md#my-ruling-dollar-0), [R-program](doc/large-subset/large-subset-environment.md#my-ruling-builtin-vs-coreutils), [rule E](doc/large-subset/large-subset-environment.md#my-ruling-rule-e), [G16](doc/large-subset/large-subset-environment.md#my-ruling-g16) and [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7), each in the environments where it applies; [R3](doc/large-subset/large-subset-environment.md#my-ruling-r3) in 30 of them; [R2](doc/large-subset/large-subset-review.md#my-section-5) in 2 |
| otherwise than dash and bash, which agree | 4 | [D7](doc/large-subset/large-subset-environment.md#my-ruling-d7), 2; [Q2](doc/large-subset/large-subset-environment.md#my-ruling-q2), 1; [A4](doc/large-subset/large-subset-environment.md#my-ruling-a4), 1 |

- *A5*: where dash and bash differ at run time, ShellSpawn follows dash. In each of these POSIX.1-2024 leaves open what to do; the kinds, each with the standard's sentence, are in the table [A5 by kind](doc/large-subset/large-subset-environment.md#my-a5-kinds) (the most frequent: a redirection that fails gives status 2 in dash and 1 in bash). In these ShellSpawn stays as dash: decided 2026-12-19 (D13).
- *D7*: where POSIX.1-2024 decides, ShellSpawn does as it says. As dash, 46: 35 of three kinds where dash and bash differ and the standard says to do what dash does (an expansion that fails ends the shell with a status from 1 to 125, where `bash -c` gives 127; `%1` is a command name like any other; `read` with a word that is no name fails with a status above 1), 24 of them by D7 alone; `echo "${var%%$(x)}"`, whose word is always expanded (XCU 2.6.2), by D7 alone; and 10 that also give `cd` an empty operand, which fails, where dash and bash agree (so do the 2 of the last row). As bash, 91: `~` with `HOME` empty gives one empty field (64, the case of [A12](TODO.md#my-a12); 2 more of that case, `NB:5398` and `NB:8172`, are in the row "depending on the environment", which makes the 66 named below), the forms the parser takes since D7 (`$'...'`, `read -d`, `;&`, `cd -e`), a descriptor of two digits. As neither: `cd ../../.../..`. Depending on the environment: `cd ""`, `.` of a directory, ….
- *G16*: `~` with `HOME` unset gives the home from the password file, as bash.
- *R-program*: the six commands `echo`, `printf`, `test`, `[`, `kill`, `pwd` are done as the coreutils programs and `kill`.
- *B2*: the interactive builtins such as `history` do nothing.
- *rule E*: where dash and bash read a text differently, one reading is picked, case by case; here bash's (a pattern never matches `.` or `..`; `return` outside a function is an error; `[^…]` negates).
- *`$0`*: each shell is started under its own name.
- *A4*: a form outside the large subset, met at run time, stops the run.
- *Q2*: `printf -v`: ShellSpawn does as coreutils' `printf`, which prints `-v` and warns.
- *R3*, of 2026-12-03: `cd` with more than one operand answers "too many arguments", as bash ([X54](doc/pspawn-known-issues.md#my-x54)); `PROC_SHELLSPAWN_CD_EXTRA_OPERANDS=ignore` makes it take the first, as dash. It legalizes 31 snippets: 1 with the operands written in its text (`NB:10012`), and 30 in which a program's answer gives `cd` two words or more: these have R3 in the environments where that happens, and A5 in their others.
- *R2*: in `NB:4365` and `TL:common/nix.md:11`, with `HOME` unset, each step follows a decided ruling, `~` as bash (G16), then the failed redirection's status 2 as dash (A5), so that the whole is neither shell's.
- *The runner*: a difference made by the test runner.
- *Two rulings*: in the row of bash the counts add up to 498, for 432 snippets: 66 need two rulings, 64 of them G16 and D7, having `HOME` unset in some of their environments and empty in others.

**What POSIX.1-2024 says of them.** For each of the 1,907 snippets the record has, beside each ruling found (and beside chance, and for the snippets with no ruling), what POSIX.1-2024 says of the matter that the ruling decides ([section 11 of `large-subset-environment.md`](doc/large-subset/large-subset-environment.md#my-posix-verdicts)). One of three, and a snippet with several rulings may count under more than one:

- *POSIX says what to do*, in 152 snippets. In 147 of them ShellSpawn does it: in 95 as bash does and dash does not; in 35 as dash does and bash does not; in 1 (`echo "${var%%$(x)}"`) bash does not, and dash only in one of two cases; in 13 (`cd ""`) and in 3 (`.` with the name of a directory) neither shell does it, and the two shells do the same as each other in the 13 and differ in the 3. In the other 5 ShellSpawn does not do it. `set` left with no arguments (3) and `command` with an option that it has not (1) are outside the subset: ShellSpawn refuses them when the run gets there (in the second of these dash and bash do not do what POSIX says either: status 2, where POSIX has 127). `$!` is empty after a background job that starts no process (1: the snippet `command & progress -m -p $!` under **Open** below). These 5 are as the runs of 2026-12-07 had them. Since then ShellSpawn does what POSIX says in each, decided 2026-12-19 (D14): `set` with no arguments lists the variables, `command` with an option that it has not gives its message and the status 127, and `$!` is a process ID also after a job that starts no process. [A table](doc/large-subset/large-subset-environment.md#my-posix-says) has each matter, 16 in all: what dash does, what bash does, the standard's sentence, what ShellSpawn does.
- *POSIX leaves it open*, in 1,759 snippets: the standard calls the behaviour unspecified or implementation-defined, or has no such form, or gives only a bound that all meet (an exit status "greater than zero", where dash gives 2 and bash 1). All of A5 is of this kind.
- *All correct, and the result varies* (in the record: "no matter of POSIX"), in 91: the 49 of chance below; 41 that read `$0`, which each of the three sets as POSIX says, to the name it was started under; and the 1 of the runner.

**Chance**, 49 = 41 + 8: results expected to change from run to run, so that the comparison says nothing. The 41 were judged so by their [codes](#my-how-far-one-run-s-agreement-carries): they print process IDs (25), times, random numbers, the environment's variables, or what is under `/proc` or `/`; they were not run again, and 7 of them in fact give the same result every time, which no ruling covers yet ([TODO A17](TODO.md#my-a17)). The other 8 are named chance one by one, because their results varied when they were run again (in 7 races, dash and bash themselves gave more than one result in 10 to 200 runs: [the races, run many times](doc/large-subset/large-subset-environment.md#my-the-races-run-many-times); an `ls -lhrt` of files the snippet writes gave another result in a second base run).

**Open**, 7 = 6 + 1, differences that may be bugs of ours, none decided yet. 6 have no ruling yet ([TODO A13](TODO.md#my-a13)): they are of kinds that rule E decides (`[^…]` negates, `return` outside a function, `$LINENO`), but the list by which the counting program legalizes snippets ([`large-subset-match-known.tsv`](doc/large-subset/tools/large-subset-match-known.tsv)) does not name them yet; one of them, `TL:common/du.md:33` (`du … .[^.]* *`), shows only with a *stand-in*³. The last 1, which also shows only with a stand-in, is an item of [`TODO`](TODO.md) of its own: `command & progress -m -p $!`, where `$!` is empty, as a background job that starts no process leaves it ([X2](doc/pspawn-known-issues.md#my-x2), [TODO A5](TODO.md#my-a5)).

³ In the runs in example environments, a program that is not on the recorders' list is not "not found": it gets a stand-in, a program of that name put in its place for that snippet's runs (decision D6, [X84](doc/pspawn-known-issues.md#my-x84)).

Claude (an AI) reviewed 5 of the 6, the 31 of R3, the 66 of `~` with `HOME` empty and the 2 of R2 one by one, each run again in every environment ([`large-subset-review.md`](doc/large-subset/large-subset-review.md)). The bugs of ours that it found, among them [X80](doc/pspawn-known-issues.md#my-x80) (`cd` read its options and counted its operands before expanding them), are fixed.

### <a id="my-other-ways-and-windows"></a>Other ways of starting a child, and Windows (+1 open: [X71](doc/pspawn-known-issues.md#my-x71))

The runs above start the children by `posix_spawn()` on Linux (approach 1, *as built*: [below](#my-the-approaches)). An older code, of post-0.12 (the work after release 0.12: [the version labels](doc/README.md#my-version-labels-of-the-results)), also ran its 40,410 snippets (the 40,465 of now without the 56 that the parser takes only since D7, and with one more: `exec command -with -flags`, refused since decision [D1](doc/large-subset/large-subset-state.md#my-section-4)) with two other ways of starting a child, compared with the Linux runs of 2026-11-17:
- **Linux, approach 4** (*system1*: Perl's `system 1, LIST`, which the module Run emulates by `fork()` and `exec()`), 2026-11-18: no difference was caused by Run. 45 snippets gave a result other than through `posix_spawn()`, error messages compared too: 44 of them also vary between two runs through `posix_spawn()`, and the 45th differs only in an error message whose presence depends on timing ([section 7 of `large-subset-state.md`](doc/large-subset/large-subset-state.md#my-through-run-post-0-09-2026-11-08-again-p)).
- **Linux, approaches 2 and 3** (*redirections only*, *fork*): not run over the corpus; only the tests ([Where the tests ran](#my-where-the-tests-ran)).
- **Windows, under Wine** (Wine 9.0, Strawberry Perl 5.38.2.2), 2026-11-18/19: ShellSpawn alone ran every snippet at approaches 1 and 4, every difference from Linux traced to a cause ([`pspawn-shell-windows.md`](doc/pspawn-shell-windows.md#my-the-large-subset-under-wine); the counts: [`wine-large-subset.txt`](doc/test-results/wine-large-subset.txt); each snippet: Proc-Spawner-results):

| Snippets: not among the 368 that Perl's bugs, (c), take at approach 4 + among them = the count | approach 1, [`win_spawn.h`](win_spawn.h) | approach 4, Perl's `system` |
|---|---:|---:|
| the same as on Linux (while ignoring how paths are written) | 39,828 + 362 = 40,190 | 39,828 + 0 = 39,828 |
| + no stable result on Linux itself | 135 + 0 = 135 | 135 + 0 = 135 |
| + differences made by the test setup, not by Windows | 5 + 1 = 6 | 5 + 0 = 5 |
| + (a) Windows itself differs; only these cannot be removed (no `/usr/bin/find`, 18; file names that ignore case, 5; …) | 46 + 4 = 50 | 46 + 0 = 46 |
| + (b) choices of the module for Windows (`pwd` in Windows' form, `umask` 0000, no `ulimit`, …) | 10 + 0 = 10 | 10 + 0 = 10 |
| + (c) due to bugs in Perl's own `system` ([`perl-win32-system-bugs.md`](doc/perl-win32-system-bugs.md)), which approach 1, the default, avoids | 0 + 0 = 0 | 0 + 368 = 368 |
| + (d) Git for Windows' `kill` and `comm` differ from Linux's: other programs' differences, not the module's | 17 + 1 = 18 | 17 + 0 = 17 |
| + (e) due to a known bug of ShellSpawn, [X71](doc/pspawn-known-issues.md#my-x71), open | 1 + 0 = 1 | 1 + 0 = 1 |
| = all | 40,042 + 368 = 40,410 | 40,042 + 368 = 40,410 |

As the first summands show, outside the 368 that Perl's bugs take there is no difference between the two approaches: not only the counts but the snippets themselves coincide; each of the other 40,042 is in the same row at both ([with a minor peculiarity due to system files' names](doc/pspawn-shell-windows.md#my-the-same-snippets-through-both-ways)).

### <a id="my-the-rejected-snippets"></a>The 1,543 rejected snippets (11 in limbo; 34 pending: [TODO A27](TODO.md#my-a27))

(These may help in deciding what the large parser should accept next.) They are the 1,543 snippets that the parser rejected when this part was measured, on 2026-11-26; it accepts 56 of them since D7, which leaves the 1,487 rejected now. They were classified without running them. A [detector](doc/large-subset/tools/large-subset-features.pl) lists, for each snippet, the *features* it uses: constructs on which dash and bash may differ. Each feature was classified once, by [the bash manual](https://www.gnu.org/software/bash/manual/html_node/Bash-POSIX-Mode.html), [tests run in both shells](doc/large-subset/dialect-cases), [ShellCheck's warnings](https://www.shellcheck.net/wiki/SC3010) or [Claude's judgement](doc/large-subset/large-subset-dialect-features.md#my-section-2), as [blatant, subtle or no difference](doc/large-subset/large-subset-dialect-features.md), or left open. A snippet goes into the group of its worst feature. Each snippet was also run once in dash and in bash (`make corpus-rejected`), which came out *alike* (the same, or differing only in the wording of error messages), *differ*, or *did not end* (within the 5 seconds a run is given):

| Group | Snippets = alike + differ + did not end |
|---|---|
| **foreign**: a blatant feature (mostly bash's own syntax or features: 1,327), or a text that one shell cannot parse; rejected on purpose | 1,458 = 313 + 1,138 + 7 |
| **subtle**: a subtle or open feature (listings such as `set` alone, traces, `$-`) | 40 = 20 + 20 + 0 |
| **work list**: no feature on which dash and bash differ | 45 = 15 + 30 + 0 |
| all | 1,543 = 348 + 1,188 + 7 |

Of the work list, decisions of the author (see below) keep 11 out: these are *in limbo*. The other 34 are *pending*: candidates for acceptance:

| Work list | Alike | Differ |
|---|---:|---:|
| in limbo, kept out by [B1](doc/parsers/shell-subset-spec.md#my-simple-commands) (`alias`), [B3](doc/parsers/shell-subset-spec.md#my-simple-commands) (`ulimit` setting a limit, or `-a`), [D1](doc/large-subset/large-subset-state.md#my-section-4) (`exec` followed by a builtin's name), or as `set` of other programs | 6 | 5 |
| + pending | 9 | 25 |
| = all | 15 | 30 |

The 25 that differ are pending too: both shells accept these texts and differ only in what they do when running them, and for such differences ruling [A5](doc/large-subset/large-subset-environment.md#my-ruling-a5) lets ShellSpawn follow dash.

**Multiple runs** (in example environments, as [for the accepted snippets](#my-beyond-the-one-run), but written by reading the snippet, which has no parse tree) were judged needed for 25 = 6 + 19 of the pending ones, those that read something from their environment: 6 of the 9 alike and 19 of the 25 that differ. Of the 6, 5 stay alike in every environment, and `ls ~-` differs once `OLDPWD` is set; of the 19, 12 differ in every environment and 7 come out alike in some. Every snippet, with the reasons: [section 4 of `large-subset-state.md`](doc/large-subset/large-subset-state.md#my-the-rejected-samples-run-in-dash-and-bash), and the record [`large-subset-rejected.tsv`](doc/large-subset/tools/large-subset-rejected.tsv).

### <a id="my-counts-that-do-not-match"></a>Counts that do not match

We apologize for counts that seem to disagree: they were measured at different times, with different code and tools. The cases known: 14 snippets where only ShellSpawn differs in the base run's table, against 5 in the result; 1,252 where dash and bash differ in that table, against 1,902; 1,347 snippets calling the six commands, against 1,165 one call at a time; error messages, agreement in the result but a change when an assumption is flipped; Windows' 135 that say nothing, against the 49 of chance and the 13 that did not end. Each, explained or still open: [section 7 of `large-subset-state.md`](doc/large-subset/large-subset-state.md#my-counts-that-do-not-match); the open ones are work in [`TODO`, part B](TODO.md#my-part-b).

## <a id="my-our-tests"></a>Our tests

The tests of this distribution (the corpus snippets above are "measurements", not "tests") are meant to pass on every platform we could check. A test that needs what a platform lacks is *skipped*, as Perl's test files do: not run, with the reason printed. A test that fails by a known bug in someone else's code is marked *TODO*, as Test::More marks it: it runs and is reported, its failure expected. Each test's outcome on each platform and at each approach: [`doc/test-results/`](doc/test-results) (`*-flavors-by-test.txt`).

### <a id="my-the-approaches"></a>How a child is started: four approaches

`Proc::Spawner` uses the most capable of four *approaches* that the platform has; a test run can choose a less capable one (`PROC_SPAWNER_MISSING`, as [`t/flavors.pl`](t/flavors.pl) does), so that one machine tests them all. The test records name them *as built*, *redirections only*, *fork* and *system1*. A setting that the call cannot take is made in Perl's process around the call, or refused ([Threads](#my-threads)):
1. **As built**: the C library's `posix_spawn()` takes every setting it has an option for.
2. **Redirections only**: `posix_spawn()` executing only the redirections (`dup2`, `close`, `open`), as an older C library: it refuses ignored signals, resource limits and the nice value (the module's C code for them around the call is turned off too), a new session (which cannot be undone in Perl's process), and a new process group led by the child (which needs the child's process ID, known only after the call). Their tests are skipped.
3. **Fork**: `fork()` and `exec()` (our code, in C), nothing done between them: every setting it makes is made around the call. Meant for a POSIX system without `posix_spawn()`, which would more likely define `posix_spawn()` itself; in practice, it tests the code that makes settings around the call. It refuses a new session or group too (whether to make them between `fork()` and `exec()`: [TODO F1](TODO.md#my-f1)).
4. **System1**: Perl's own `system 1, LIST`, through the module Run, for a platform with neither `posix_spawn()` nor `fork()`; it refuses what approach 2 refuses. On Linux, Run emulates it with `fork()` and `exec()` (so there it tests Run); on Windows it is Perl's real one, used only when approach 1 there, our [`win_spawn.h`](win_spawn.h), is masked for tests.

The approaches can differ in the signals a program starts with, by the C library. Under the GNU C library 2.36 (Debian 12; 2.35 does the same by its source), a child started by `posix_spawn()`, at approaches 1 and 2, begins with signals 32 and 33 ignored; one started by `fork()` and `exec()`, at approaches 3 and 4, does not. The two are the library's own, which it uses inside threaded programs; it sets them so in the child before running the program, and no setting of `posix_spawn()` can prevent it. Under 2.39 a child started by `posix_spawn()` keeps them as they were. A signal ignored stays ignored in every program started later, so whatever a program started at approach 1 or 2 starts in turn has them ignored too, however it starts it ([X118](doc/pspawn-known-issues.md#my-x118)).

### <a id="my-where-the-tests-ran"></a>Where the tests ran

Before each release, the tests ran only on Linux (glibc 2.39, Perl 5.38.2) and, for Windows, under Wine on that Linux. Modelled there: an older C library, by approach 2 and by [`t/missing-matrix.pl`](t/missing-matrix.pl), which takes `posix_spawn()`'s settings away one at a time; a system where Perl's `system 1, LIST` is the only way to start a child, by approach 4; a BSD system, by hiding `/proc`.
- **Linux**: the whole suite passes at all four approaches (with the skips each approach brings). [`t/dash.t`](t/dash.t) compares with dash the signals that a program starts with ignored, without the C library's own (from 32 up to `SIGRTMIN`, those without a name: 32 and 33 under the GNU C library; decided 2026-12-08, D9, stopgap): under the GNU C library 2.36 (found on Debian 12) `posix_spawn()` leaves those two ignored and dash's `fork()` does not, so that, compared whole, the test failed when started from a shell and passed when started by GNU make, which starts its commands by `posix_spawn()` ([X118](doc/pspawn-known-issues.md#my-x118)).
- **Without `/proc`, as on FreeBSD** (where a failure, RT #182479 on rt.cpan.org, showed what that breaks): in every release, as root, in a private mount namespace: `unshare -m --propagation private sh -c 'mount -t tmpfs none /proc && make disttest'`. [`t/graph.t`](t/graph.t) and two batteries (below) of [`t/dash.t`](t/dash.t) are skipped there, since they read `/proc`. Possible there, though not reproduced: Perl's own writes into a pipe the caller gave may block ([X32](doc/pspawn-known-issues.md#my-x32)). Not modelled: the BSDs' other differences (no `/bin/true`, another `ulimit`).
- **Windows**: under Wine only (Strawberry Perl 5.38.2.2), never on real Windows, at approaches 1, 2 and 4 (Windows has no `fork()`), with seven test files: [`t/loop.t`](t/loop.t), [`t/windows.t`](t/windows.t), [`t/parsers.t`](t/parsers.t), [`t/programs.t`](t/programs.t), [`t/portable.t`](t/portable.t), [`t/win_spawn.t`](t/win_spawn.t), [`t/options.t`](t/options.t). At approach 1, 25 of their 244 tests are skipped: comparisons with dash, bash, `/bin/sh` or coreutils, which Windows lacks, and checks of what Windows does not have (an execute bit, SIGINT to ignore, `*` in a file name); how many of each is not recorded. At approach 4, 5 tests are TODO by Perl's bugs ([`perl-win32-system-bugs.md`](doc/perl-win32-system-bugs.md)): in 4, Perl writes the arguments into the child's command line in a form the child's C runtime reads back otherwise; in 1, Perl puts a batch file's line in quotes, which Wine's `cmd.exe` keeps (real Windows unchecked).
- **Not tested at all**: FreeBSD and the other BSDs themselves, macOS, other C libraries (musl, …), OS/2, VMS.

### <a id="my-the-test-files"></a>The test files

The main ones:

| Test file | What it checks |
|---|---|
| [`t/spawner.t`](t/spawner.t) | `Proc::Spawner`: each setting of a child, and the graph's reactions |
| [`t/graph.t`](t/graph.t) | hand-written spawn graphs ([`t/sgraph/`](t/sgraph)): every process gets exactly the fds and pipe contents drawn |
| [`t/parsers.t`](t/parsers.t) | the parsers: 1,145 snippets ([`t/parser/`](t/parser)) accepted or rejected as expected, some whole trees |
| [`t/dash.t`](t/dash.t) | the shell layer against dash: every battery snippet (below), run by both and compared (skipped without dash; known differences: [`t/dash-known.txt`](t/dash-known.txt)) |
| [`t/portable.t`](t/portable.t) | the shell layer on any platform, Windows included: the 250 battery snippets that need no program but perl, against their outputs recorded on Linux ([`portable.txt`](t/batteries/portable.txt)) |
| [`t/options.t`](t/options.t) | two of the caller's options that bring in bash's ways: `brace` and `redir_strict` ([POSIX conformance](#my-posix-conformance) has all four) |
| [`t/programs.t`](t/programs.t) | `echo`, `printf`, `test`, `[` run inside Perl, against what GNU coreutils did |
| [`t/posix-shellspawn.t`](t/posix-shellspawn.t), [`t/posix-large.t`](t/posix-large.t), [`t/posix-builtins.t`](t/posix-builtins.t), [`t/posix-programs.t`](t/posix-programs.t) | the shell layer where POSIX.1-2024 decides (decision D7 in [`Changes`](Changes)), one file per module: each case as the standard says, quoting its section |
| [`t/loop.t`](t/loop.t), [`t/windows.t`](t/windows.t), [`t/win_spawn.t`](t/win_spawn.t) | the event loop on POSIX and Windows; starting a child on Windows; [`win_spawn.h`](win_spawn.h) on its own |

The *batteries* ([`t/batteries/`](t/batteries)): 458 shell snippets we wrote by hand, one per line, in 14 files by topic (fds, signals and the environment, `echo`, the large subset's features, …). To run one snippet by hand: `perl t/try.pl 'SNIPPET'` ([`t/try.pl`](t/try.pl)).

## <a id="my-threads"></a>Threads

The modules can be used in a program with several threads, if the other threads do not rely, at those moments, on what starting a child or running a snippet changes in the process for a while (not tested with threads; setting by setting, with the exceptions and Windows: [section 9 of `doc/pspawn-spawner.md`](doc/pspawn-spawner.md#my-section-9)).

**Starting a child.** Each setting asked of the child (a redirection, the directory, the umask, …) is made in one of three ways:
- **C**, by the call: the setting is given to the system call that starts the child, which applies it to the new process; nothing of Perl's process changes.
- **A**, around the call: Perl's own process is changed just before the call, so that the child inherits the change, and put back just after it. Every thread sees the change for that moment, and two threads doing this at once could put back each other's changes.
- **R**, refused: no child is started, and the call fails with `ENOTSUP`; or, where the caller asks so for that setting (`%Proc::Spawner::UNSUPPORTED`), the child is started without it.

| Setting of the child, on POSIX | 1: as built | 2: redirections only | 3: fork | 4: system1 |
|---|---|---|---|---|
| descriptors: `dup2`, `close`, `open`, `closefrom` | C | C | A | A |
| directory, signal mask, `sigdefault`, joining a process group, `resetids` | C (the directory: A where the C library lacks the option) | A | A | A |
| a new process group, `sched`, `setsid`, `tcsetpgrp`, `cgroup` | C (the last three: R where the C library lacks the option) | R | R | R |
| `umask` | A | A | A | A |
| `sigignore`, `rlimit`, `nice` | A, or R where the change could not be put back | R | A, or R likewise | R |

**Running a snippet** (`Proc::ShellSpawn`'s `run()`). Each program starts with the snippet's umask (not on Windows), with the signals that Perl ignores set back to their default, and in the snippet's directory: so each start changes Perl's umask around the call, and at approaches 2 to 4 also its signal actions and directory. Besides, while `run()` runs, SIGINT, SIGQUIT and SIGPIPE are ignored and `%SIG` holds the snippet's traps; while a redirection's file is opened, the umask is the snippet's; on POSIX, while the event loop waits for children and while background jobs remain, the loop's own SIGCHLD handler stands in place of the calling Perl program's.

**So, with several threads:**
- Starts whose settings are all C (at approach 1: no `umask`, `sigignore`, `rlimit` or `nice`, and the C library has every option asked for) may be made in several threads at once. Two exceptions: where the C library lacks `closefrom()`, the setting is given to the call as a `close` of each descriptor, which misses one that another thread opens meanwhile; on Windows, a child started by another thread at that moment could take the handles being passed.
- Any other start, and every run of a snippet, from one thread at a time. Meanwhile the other threads should not use what its A settings change (Perl's descriptors, directory, umask, signal mask and actions, process group, effective ids, limits, nice value), nor start a child, nor, while a snippet runs, rely on SIGINT, SIGQUIT, SIGPIPE, `%SIG` or SIGCHLD.
- An explicit `fork()` could move all of this out of Perl's process: the settings into the child before its `exec()`, the shell's state into a child that runs the snippet. The modules do neither ([TODO F1](TODO.md#my-f1)).

## <a id="my-what-is-open"></a>What is open

Everything postponed is in [`TODO`](TODO.md): the decisions waiting for the author, the work, what to watch. Every known bug, open or fixed: [`doc/pspawn-known-issues.md`](doc/pspawn-known-issues.md).

## <a id="my-installation"></a>Installation

```sh
perl Makefile.PL
make
make test
make install
```

## <a id="my-dependencies"></a>Dependencies

Only modules that come with Perl, and Run 0.07 from CPAN where there is neither `posix_spawn()` nor `fork()`; a C compiler. [`Makefile.PL`](Makefile.PL) finds whether the libc has `posix_spawn()`, and which of its extensions (chdir, fchdir, closefrom, tcsetpgrp, pidfd_spawn, cgroup), by compiling a call to each. What the libc lacks is made around the call, or refused ([Threads](#my-threads)).

## <a id="my-copyright-and-licence"></a>Copyright and licence

Copyright (C) 2026 by Ilya Zakharevich

This library is free software; you can redistribute it and/or modify it under the same terms as Perl itself, either Perl version 5.22.2 or, at your option, any later version of Perl 5 you may have available.
