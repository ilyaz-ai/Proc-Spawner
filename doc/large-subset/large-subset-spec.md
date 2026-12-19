# Proc::ShellSubset::Large: the large shell subset (written 2026-11-01, kept in line since)

This document specifies the large shell subset: the grammar that `Proc::ShellSubset::Large` accepts, what it adds to the parse tree, and the rules that `Proc::ShellSpawn`, which runs the trees, follows at run time. It amends the specification of the base grammar, [`doc/parsers/shell-subset-spec.md`](../parsers/shell-subset-spec.md) (*the base spec* below); rule names such as V3, B3, E1 are those of the base spec. The other names are items of the decision pages of the time (A1, F3, T1, X1, N4, …, recorded where they apply), the user's later decisions (IP1: ShellSpawn runs `echo`, `printf`, `test`, `[`, `true`, `false`, `pwd` inside Perl), and rule E's choices (G2, G4, …: [`large-subset-logical.md`](large-subset-logical.md)). Some names stand for items of different lists: B2 and B3 here (sections 3 and 5) are not the base spec's, and P1 names three items of different days; each place says which. *dash* is dash 0.5.12, *bash* is `bash --posix` 5.2.21.

- Sections 1 to 5 are kept in line with the code. Where a later decision changed a rule, the decision is named there (rule E: [`large-subset-logical.md`](large-subset-logical.md)).
- Sections 7 and 8 are history.
- "Since 0.05" names the first release that has a rule. The labels of measured code (pre-0.01, early-post-0.02, …) are defined in the table at the end of [`../README.md`](../README.md).
- *Settings* are the assignments written before a command (`x=1 cmd`), as in the base spec.

### <a id="my-history-and-decisions"></a>History and decisions

- 2026-11-01: the parser was written and tested, as `ShellSubsetLarge.pm` of the old Project (258 lines); it is now [`lib/Proc/ShellSubset/Large.pm`](../../lib/Proc/ShellSubset/Large.pm). The same day the posix_spawn session applied its patch to `Proc::ShellSubset` ([section 7](#my-section-7)), and made its executor run these trees (now [`lib/Proc/ShellSpawn.pm`](../../lib/Proc/ShellSpawn.pm) and [`lib/Proc/ShellSpawn/Large.pm`](../../lib/Proc/ShellSpawn/Large.pm); [`../pspawn-extensions.md`](../pspawn-extensions.md)).
- The evening of 2026-11-01: `for NAME` without `in` ([section 3](#my-section-3)), applied by the posix_spawn session the same evening ([section 7](#my-section-7)).
- 2026-11-02: here-documents inside `"$( … )"`, and `command` with no arguments.

The decisions came from the checklist page "Shell Large Subset" (item IDs A1, F3, … below) and from the user's message of 2026-11-01: implement the large grammar as an addition to [`lib/Proc/ShellSubset.pm`](../../lib/Proc/ShellSubset.pm), which is asked first, in a module named [`lib/Proc/ShellSubset/Large.pm`](../../lib/Proc/ShellSubset/Large.pm). Where the page offered alternatives and the user had not chosen, Claude took the page's recommendation (A3: A, A4: A, F6 `-x`: A; A4's status was then the user's decision of 2026-11-02, section 5).

## <a id="my-section-1"></a>1. How it works

`Proc::ShellSubset::Large::parse($string, %opt)` returns a List or an error hash, exactly like `Proc::ShellSubset::parse`.

1. It calls `Proc::ShellSubset::parse` with the options `if while for case read assign param_ops` on. If that accepts the snippet, its tree is the answer. So everything `Proc::ShellSubset` accepts keeps its tree and its meaning. For example `pwd` keeps the meaning of the base spec's B2, `pwd -L`: by default it runs inside Perl (since 0.11, IP1); with `PROC_SHELLSPAWN_INPROC=none` it runs the program `/bin/pwd -L`. So F12's "pwd as a builtin" is dropped.
2. If `Proc::ShellSubset` rejects the snippet for any reason other than U1 (a snippet starting with `-` or `+`, section 2, which `sh -c` too would take for options), the snippet is parsed again by the large grammar:
   - First the here-document bodies are cut out of the snippet. Positions in errors still refer to the original snippet.
   - The large grammar is the code of `Proc::ShellSubset::Small` with what `Proc::ShellSubset` adds to it, run with some of its parts replaced for the time of the call (`local`): the subs `shell`, `andor`, `command`, `simple`, `redir`, `word`, `pieces`, `arith`, `vname` and `P`; `xc` and `dots`, which check nothing here; seven of the handlers of a word's pieces (`%DO`) and the readers of `$` and of a backquote (`%EX`); the tables and switches `%O`, `%BI`, `%SH`, `$FORALL`, `$P24`, `$SEP` and `$UPTO{';;'}`. Each replacement is a sub named `l_…` in [`lib/Proc/ShellSubset/Large.pm`](../../lib/Proc/ShellSubset/Large.pm), and its `large()` lists them all.

Options: those of `Proc::ShellSubset`, except `brace`, which is ignored (brace expansion is bash-only; T1). The `check` callback and the test for NUL characters see the whole original snippet.

## <a id="my-section-2"></a>2. Rules that change

### <a id="my-rules-dropped"></a>Rules dropped

These rules of the base spec do not hold in the large grammar:

- V3: the command name may come from an expansion (`$cmd -l`, `"$EDITOR" f`). It is a Word in `argv->[0]`; what it names is decided at run time (F3).
- B3, V19: `exec cmd` may stand anywhere; it runs cmd and ends the shell (or the subshell it is in) with cmd's status. `exec` with redirections only is accepted (F3); since post-0.16 also `exec` alone and `exec` after settings (`x=1 exec`: the settings stay, as the redirections do). A quoted `"exec"` is `exec` too.
- V5: settings before `:` and `exit` are accepted; they stay set afterwards, as in both shells.
- E1's ban on `$0`–`$9`, `${10}`…, `$#`, `$@`, `$*`, `$$` (F1, F9). At the top level they are as in `sh -c` with no arguments: `$0` is `sh`, `$#` is 0.
- The options `assign` and `param_ops` (they are always on); `IFS`, `OPTIND` and `OLDPWD` may now be read and assigned.

### <a id="my-rules-kept"></a>Rules kept

Every other rule of the base spec holds, in particular:

- V4 for literal `return` statuses (for `exit`, P4 since 2026-11-02: up to 9 digits, section 3); since post-0.16 zeros in front and a `+` are taken for both (`exit 07`, `return +1`: decimal in both shells);
- V7: no `exec -x`. `exec` with a builtin's name was rejected until post-0.16; since (decided 2026-12-19 (D17)) it looks for the program of that name, as XCU 2.15 has it (`exec cd /`: "not found", 127, in both shells), and `exec --` is taken ([D17](#my-d17));
- V15: the forms of `cd` (`cd -` is now allowed; since post-0.16 (D17) also `cd -- DIR`, settings before `cd`, and `cd -L -`);
- `CDPATH` may be set as any variable, and ShellSpawn's `cd` searches through its directories (XCU cd, step 5; decided 2026-12-19 (D17), since post-0.16: [D17](#my-d17)). Until then it could only be emptied (`CDPATH=`) or unset, and `cd` was rejected while the environment had a value for `CDPATH`. `HOME` may be set and unset since 0.05; `PPID` and `LINENO` may be read, and since post-0.16 (D17) assigned: `PPID=5; echo "$PPID"` prints `5`, as in dash (bash: "PPID: readonly variable"), and `LINENO` keeps giving the line after an assignment, as in bash;
- every bash-only construct is rejected (A3, alternative A; since 0.04 rule E decides where dash and bash differ, section 5, and what dash lacks altogether is still rejected).

### <a id="my-new-rules"></a>New rules

These rules are also in `Proc::ShellSubset` ([section 7](#my-section-7)): they fix bugs of `Proc::ShellSubset` found on the way.

- U1: a snippet whose first character other than white space is `-` or `+` is rejected. Perl hands it to `sh -c` with no `--`, so sh takes it as options and fails.
- U2: a pattern that can match a whole file name component `.` or `..` is rejected, because dash's globbing includes `.` and `..` and bash 5.2's does not.
  - Only components that start with a written `.` count (`.*`, `.?`, `"."*`, `x/.*`, `.[!]]*`); `.*perf.*`, `.[!.]*`, `./*`, `"$d"/*` are not affected.
  - The rule is over-strict in `case` patterns, where no files are involved.
  - In the large grammar, rule E (G2, since 0.04) replaces U2: patterns never match `.` or `..`, as in bash, so these patterns are accepted there.
- U3: `` "${x:-`echo \"q\"`}" ``: inside backquotes inside a double-quoted `${…}`, `\"` is `"` for dash and stays `\"` for bash, so dash prints `q` and bash `"q"` (probe bqdq); rejected.
- U4: a redirection target of digits directly followed by `<` or `>` (`x >&2>f`, `x >1>f`): dash reads the digits as the next redirection's descriptor and fails; rejected.
- U5: settings before a command may not use the names a shell sets itself (`UID=5 cmd`: bash fails, since its `UID` is read-only); `IFS` stays allowed. In the large grammar, rule E (G15, since 0.05) changed this for `UID`: where the snippet sets `UID`, it is an ordinary variable, as in dash; since post-0.16 every name that POSIX does not know is one there ([Names](#my-d12)).

## <a id="my-section-3"></a>3. What the large grammar accepts in addition

### <a id="my-functions-loops-and-parameters"></a>Functions, loops and parameters

- **Functions (F1).** `NAME() BODY`, where BODY is a group, a subshell, `if`, `while`, `until`, `for` or `case`, with its redirections (applied at each call).
  - Rejected: a name that is a keyword; a special builtin (`break continue eval exec exit export readonly return set shift times trap unset`); `local` (dash refuses it); `source` (bash refuses it); a body that is a simple command; `function f`.
  - A function named `alias` or `unalias` is accepted since post-0.16 (D17; until then it was rejected, B1): where the snippet defines such a function, each command of that name is decided when it runs, and the lines after it are read then.
  - A function named `cd`, `read` or another regular builtin is accepted (3A, [section 5](#my-section-5)).
  - Inside a body, `break` and `continue` do not reach loops outside it.
- **`for NAME` without `in`** (`for a; do`, `for a do`, `for a⏎do`) loops over `"$@"`. The tree is the one of `for NAME in "$@"`, so an executor needs nothing new.
- **`return [n]`** inside a function body (also nested in loops). Since 0.04 it is also accepted elsewhere (rule E, G6: an error at run time, as bash). Also **`shift [n]`** and **`set -- …`**.
- **Parameter forms (F2).** `${N:-w} ${N-w} ${N:+w} ${N+w} ${N:=w} ${N=w} ${N:?w} ${N?w} ${N%p} ${N%%p} ${N#p} ${N##p} ${#N}`, where N is a NAME, a positional parameter or one of `? ! # $ @ *`, with these limits:
  - `=` and `:=` take only a NAME.
  - `@` and `*` with `% %% # ##` are accepted since 0.05, and apply to each parameter, as bash does (rule E, G4); dash applies them to the parameters joined into one value.
  - `${#…}` takes a NAME, a positional parameter, or (since 0.05, below) `#`, `?`, `!`, `$`; not `${#@}` or `${#*}` (G4: rejected).
  - In the word, quotes and backslashes work as in sh, and backslash-newline is removed; both shells agree on the cases checked. In a `%`/`#` pattern, unquoted `* ? […]` are pattern characters.
  - Unquoted `~`, `{` and newline in the word were rejected until post-0.16. Since (D17): a `~` at the start of the word of an unquoted `${…}` is the home directory, elsewhere it is text; a `{` and a newline are text. Unquoted `* ? [` in a word that is not a pattern were rejected too before 0.05; since then they are accepted ([below](#my-other-forms)).
  - Bash forms (`${x/a/b} ${x:1:2} ${!x} ${x^^}`) stay rejected.
- **`$@` only where it is split.** Where the shells join `$@` into one value instead (dash with the first character of `IFS`, bash with blanks), it is rejected: in setting and declaration values, redirection targets, the word of `case`, the word of `${N=w}` and of a `${…}` inside double quotes, and here-document bodies. One case inside double quotes is accepted since post-0.16 (D17): `"${N-w}"` and `"${N+w}"`, with or without the colon, among a command's words; there `$@` in the word gives one field a parameter, as in both shells. Inside `$( … )` and backquotes it is allowed again.
- **Lengths of special parameters** (since 0.05): `${##}`, `${#?}`, `${#!}`, `${#$}` (the lengths of `$#`, `$?`, `$!`, `$$`), which both shells run.
- **Arithmetic (F10).** The assignment operators `= += -= *= /= %= <<= >>= &= ^= |=` (right-associative, lowest precedence; not as the last operand of `?:`); `$1`, `${10}`, `$#`, `$$` as operands. `++` and `--` stay rejected; an assigned name must be assignable.

### <a id="my-here-documents-read-and-declarations"></a>Here-documents, `read` and declarations

- **Here-documents (F4).** `<<WORD` and `<<-WORD`, several per line, also inside `$( … )`, inside `"$( … )"` nested to any depth, and in function bodies.
  - A delimiter with any quote or backslash makes the body literal. Otherwise `$`, `` ` `` and `\` work in the body as inside double quotes, `"` is an ordinary character, and a line ending in an odd number of backslashes is joined to the next before the end line is looked for.
  - `<<-` removes leading tabs.
  - A `$` in the delimiter is a character of it (XCU 2.7.4: "The delimiter shall be the word itself"; since post-0.16). Inside backquotes (since post-0.16) the backslashes that the backquotes take away, those before `$`, `` ` `` and `\`, are taken from the delimiter and the body first, as both shells do.
  - Since post-0.16 (D17) accepted: a delimiter with a whole `$( )` that has neither a quote nor an expansion inside (`cat <<$(a)`: the delimiter is `$(a)`, as in bash; dash 0.5.12 does not read it); a here-document inside `` "`…`" ``, unless the text between the backquotes has a double quote; one in a `( … )` that closes on the `<<` line (its body follows that line, as for any here-document).
  - Rejected: a delimiter with `` ` ``, with a `$(` that has a quote or an expansion inside, with a `${` that has no `}` of its own, or with a `$` before a quote (dash ends the word there, or reads `$'…'` as text; bash reads on); a body without its end line; `<<<`; a here-document inside backquotes whose body has a backquote without a backslash (XCU 2.6.3: undefined), or inside a `` "`…`" `` whose text has a double quote (that text is not read for here-documents); one in a `$( … )` that closes on the `<<` line (XCU 2.3: unspecified); a `<<` whose body was cut out but which the grammar read as text (`${x#<<E}`); `\"` inside backquotes in a body.
- **`read` with names from expansions** (since 0.05): `read $v`, `read -r "$v" y`. The names are checked when `read` runs:
  - a word that is not a name gives dash's message `read: NAME: bad variable name` and status 2 (bash: status 1; rule A5);
  - a read-only name gives `read: NAME: is read only`, status 2 (also for a written name, as dash; before 0.05 that ended the shell);
  - a name the subset may not set stops the run with status 248 (A4); until post-0.16 `PPID`, `LINENO` and `CDPATH` were such names, and since (D17) they are set as any other;
  - no name at all gives `read: arg count`, status 2 (dash; bash reads into `REPLY`).

  A name with `[` (an array element) is still refused.
- **Declarations (F5).** `export NAME[=value]…`, `readonly NAME[=value]…`, `local NAME=value…` (only in a function body). The values are not split; `~` is expanded after `=` and `:` (both shells).
  - Since post-0.16 (D17) accepted: `export -p` and `readonly -p`, which list the names that have the attribute, as commands, in the collation's order; the command's own name written quoted (`"export" a=1`, `\export PATH`); settings or redirections on `export` and `readonly` (the setting stays).
  - Rejected: these without arguments (XCU 2.15: the results are unspecified); an argument that is not `NAME` or `NAME=…`; `-p` beside other arguments; settings or redirections on `local`; `local NAME` without a value (dash keeps the outer value, bash unsets it).
  - `unset NAME` of a name that some function makes `local` is rejected (dash and bash then differ in what becomes visible).

### <a id="my-builtins"></a>Builtins

ShellSpawn runs these builtins itself. The table gives the forms accepted when the arguments are literal; an argument from an expansion is checked at run time.

| Builtin | Accepted | Rejected |
|---|---|---|
| `set` (F6) | `-e -u -f -C -a` and `+…`, combined (`-eu`); `-o`/`+o` `errexit nounset noglob noclobber allexport`; operands, `--`; those that do nothing here (below, and B2's `set -o history`); and, since post-0.16 (decided 2026-12-19 (D14)), no arguments: it lists the variables, a line a variable, in the locale's order, each value quoted as dash quotes it (XCU 2.15 set); and, since post-0.16 (decided 2026-12-19 (D17)): `-x`, `-v`, `-n`, `-h`; `-o`/`+o` `xtrace verbose noexec pipefail`; an `o` among combined letters, which takes the next word as its name (`set -euo pipefail`); `-o` or `+o` with no name after it, which lists the options (what each does: [D17](#my-d17)) | `-m` and `-o monitor` (job control, which ShellSpawn lacks), other letters |
| `.` (F7) | one argument | none or two or more |
| `eval` (F7) | anything | |
| `trap` (F8) | ACTION and one or more of `EXIT HUP INT QUIT ABRT FPE PIPE ALRM TERM USR1 USR2 KILL STOP` and `0`, named in any case or by number (P6); ACTION `-` or `''`; a literal ACTION must itself be accepted by the large grammar (with the caller's options); and, since post-0.16 (D17): every signal of `<signal.h>` (also `BUS CHLD CONT ILL SEGV SYS TRAP TSTP TTIN TTOU URG VTALRM WINCH XCPU XFSZ`); no operands, and `-p` with or without conditions: the list of the traps | another option than `-p` (`-l`), `ERR DEBUG RETURN`, a `SIG` prefix, what is no signal of `<signal.h>` |
| `wait` (F8) | no argument, process IDs; and, since post-0.16 (D17): the job IDs `%N`, `%%`, `%+`, `%-` (the jobs as `jobs` numbers them; one that names no job gives the message `wait: No such job: %5` and the status 127), and a first `--` | the job IDs `%string` and `%?string` (ShellSpawn lacks them) |
| `umask` (F12) | no argument, an octal mask, `-S` (P4), a symbolic mode (`g+w,o=rx`, since 0.04) | `-S` with a mask |
| `command` (F12) | no argument (does nothing, status 0); `command -v NAME`; `command [-p] PROGRAM ARGS` (`-p`: P4); `command BUILTIN ARGS` for the regular builtins that ShellSpawn runs (`cd`, `read`, `getopts`, `umask`, `wait`, `jobs`, `fg`, `bg`, `hash`, `type`, `ulimit`; 3A, since 0.05); and, since post-0.16 (D14), an option that `command` has not (`command -n true`): when it runs, `command`'s message and the status 127 (XCU 1.4, OPTIONS; XCU command, EXIT STATUS); and, since post-0.16 (D17): `-V NAME` (what the name is, in `type`'s words), `-p` with `-v` or `-V`, grouped options (`-pv`), `--` after the options, a name that starts with `-` after them (`command -`), and `command` before `exec`, `alias` and `unalias` | `-v` or `-V` with no name or with more than one; a builtin left to sh after it; `command local` (what else is taken after `command`: [the bullet of D12](#my-d12)) |
| `getopts` (F12) | `OPTSTRING NAME [ARGS]` | fewer than two arguments, a NAME that is not an identifier (until post-0.16 also `PPID`, `LINENO` and `CDPATH`, which may be set since D17) |
| `unset` | `[-v\|-f] [--] NAME…` (the `--` since post-0.16, D17) | other options, non-identifiers (`HOME` may be unset since 0.05; `CDPATH`, `PPID`, `LINENO` and every name that POSIX does not know since post-0.16), `NAME[…]` |
| `shift`, `exit`, `return` | no argument or a number (`return`: 0–255; `exit`: up to 9 digits, taken modulo 256, P4; both also with zeros in front or a `+`, since post-0.16) | others: a `-`, more digits, what is no number, two operands |
| `cd` | as before, plus `cd -`, `cd -P`, `cd -L`; and, since post-0.16 (D17): `--` before the operand also where no option stands (`cd -- "$dir"`), settings before `cd`, which hold while it runs (`CDPATH= cd dir`, `HOME=/tmp cd`), `cd -L -`, and the search through `CDPATH` | an option that `cd` has not |
| `alias` (B1) | `NAME=VALUE…`; queries `alias NAME`; the listing `alias`, anywhere. A definition with literal names and values, as a whole top-level command (not in a compound command, a function, an and-or list, a pipeline or the background), is expanded by the parser; since 0.05 a name or value from an expansion, or a definition in a compound command, a function, an and-or list, a pipeline or the background, is accepted too, and is known only when it runs (P1, below); since post-0.16 (D17) a value that starts with a reserved word or a function definition, an alias in a value (expanded in turn), and `!`, `%`, `,`, `@` in a name | |
| `unalias` (B1) | `-a`, literal names; anywhere since 0.05, as `alias` (the row above); a name from an expansion since post-0.16 (D17) | others |
| `jobs` (B3) | no arguments, `-p`, `-l`, then `%N`, `%%`, `%+`, `%-` (in pipelines and in `$( )` they list the jobs, as bash: rule E, since 0.04; the job IDs since 0.05) | other arguments |
| `times` (B3) | no arguments | any argument |
| `bg`, `fg`, `hash`, `type` (B3) | anything; `hash` with `-r` or names; `type` with names; the names of the two also from expansions since post-0.16 (D17) | `hash`, `type` with other options |
| `ulimit` (B3) | reading one limit: `[-H\|-S][-n -s -c -t -v -l -m -d -f]`; with the parser's option `reflexive` (since post-0.16; ShellSpawn gives it when `PROC_SHELLSPAWN_REFLEXIVE` is `process`) also setting it: a number or `unlimited` after it; and, since post-0.16 (D17), `-a`, also with `-H` or `-S`: every limit that is known here, a line each, in dash's words | without that option, setting a limit (it would change the Perl process); `-a` beside a limit's letter or a value; `-u` (not in dash) |
| `history`, `fc`, `bind`, `help`, `compopt`, `logout`; `set -o history` (B2) | anything, unless the caller's option `interactive` is `reject` | |
| `set -o vi`, `set -o emacs` (B2) | always (they do nothing in both shells) | |
| `kill` (Q1) | as a program | an argument `-SIGNAME`, `-sig…`, or `SIGNAME` after `-s` or `-l`: both shells refuse the `SIG` prefix |
| `[`, `test` (P5, R1, rule F) | every form: coreutils' `[` decides (by default since 0.10 run inside Perl, `Proc::ShellSpawn::Programs` after coreutils 9.4, IP1; with `PROC_SHELLSPAWN_INPROC=none` the program `/usr/bin/[`), except `s1 < s2` and `s1 > s2` alone (also after `!`), which the executor compares itself, by bytes, as both shells (rule F, since 0.05; POSIX 2024 has them: "collates before/after … in the current locale", the same in the C locale); since post-0.14 (D7, POSIX first) by the collation of the command's locale (`LC_ALL`, `LC_COLLATE`, `LANG` of its environment), with the function of the in-process `test` | other forms with `<` or `>` between two operands (`[ a \< b -a c ]`), unless the caller's option `test_lt_gt` is set (then the program runs them, and fails; since post-0.14 the `test` run inside Perl compares them as above) |

Still left to sh (`X1`: rejected, so that the caller runs the snippet with `/bin/sh`): `chdir source let declare typeset shopt enable builtin caller dirs pushd popd disown mapfile readarray suspend compgen complete` (`compopt` is one of B2's, above).

Also rejected: a command word starting `NAME[` that has a `=` after its `]`, or whose `]` is not in the word (`a[1]=x`, `x[a; b]`: bash reads an array), and a keyword written as a pattern (`[[`). Since post-0.16 (D17) `NAME[...]` without a `=` is a command name as any other (`x[1] arg`: "x[1]: not found", 127, in both shells), and settings of `PPID`, `LINENO` and `CDPATH` before a command are accepted (until then they were rejected; `HOME` allowed since 0.05).

### <a id="my-redirections-without-a-command-and-backslash-newline"></a>Redirections without a command, and backslash-newline (D2, 2026-11-02)

- **Redirections alone** (`> file`, `> f | grep x`) run as a command with no words.
- **Settings with redirections** (`x=1 >f`). Dash redirects first and then expands the values; bash does it the other way round. So `x=$(cmd) 2>/dev/null` hides the messages of `cmd` in dash only.
  - Before 0.04 such a command was accepted only when neither the command nor a here-document held `$` or a backquote, and was rejected otherwise (A3).
  - Since 0.04 it is accepted (rule E, category effect, as dash: the values are expanded with the redirections in force).
  - At run time, as dash: redirect, then set. A failed redirection sets nothing and gives status 2.
- **Backslash-newline** is removed everywhere except inside `'…'` and comments (so also inside words, `"…"`, backquotes and `$(( ))`), before parsing, in the same pass that cuts out here-document bodies, as both shells do: `ec\<newline>ho` is `echo`, `i\<newline>f` is the keyword `if`.
- **Still rejected**, because the shells differ:
  - `cmd &>file` (dash: `cmd &`, then `>file`);
  - an input redirection alone as the whole text of a `$( )` (`$(<file)`: dash gives nothing, bash the file; XCU 2.6.3: unspecified). Anywhere else a command that is only an input redirection is accepted since post-0.16 (D17): `</dev/null`, as XCU 2.9.1.3 has it;
  - `/dev/tcp/…`, `/dev/udp/…` as targets (bash opens a socket; checked before Proc::ShellSubset too).

### <a id="my-aliases"></a>Aliases

- **Aliases (B1, 2026-11-03).** An alias defined by a top-level `alias NAME=VALUE` holds from the next line on, as in both shells (on the same line it does not).
  - The parser puts VALUE in place of NAME where NAME is the first word of a simple command, also inside function bodies and `$( … )`. A VALUE that ends in a blank makes the next word a candidate too. A name is not expanded again inside its own value (`alias ls=ls`). Since post-0.16 (D17) a VALUE may start with a reserved word or a function definition, and an alias in a VALUE is expanded in turn (`alias foo='if true; then echo y; fi'`, then `foo` on the next line: `y` in both shells).
  - `unalias` removes it from the next line on.
  - The tree holds the expanded commands; `alias` itself stays a command, which keeps the executor's table for the text of `eval` and `.`.
  - Snippets that define an alias are parsed by the large grammar only (the base grammar knows no aliases).
- **Aliases known only when they run (P1, the user, 2026-11-03: "go with better aliases"; since 0.05).** Both shells read a snippet one complete command at a time, up to the end of a line (with the here-documents that line starts), and expand aliases while reading.
  - So where an alias definition cannot be known while parsing (a word with an expansion, `alias $1=…`, `alias a="echo $v"`; or `alias`/`unalias` inside a compound command, a function, an and-or list, a pipeline or the background), the parser stops after the end of that line, and the tree ends in a node `{ rest => TEXT, lineoff => N }` (N: the lines before TEXT).
  - The executor parses TEXT when it reaches it, with the aliases defined by then, and runs it in the same shell; TEXT may stop again the same way.
  - Example: `{ alias x=y` / `x` / `}` / `x` gives `x: not found` (line 2 was read before the alias existed), then `y`, as both shells.
  - A form outside the subset in TEXT is found only then: the run stops with status 248 (A4) at that point.

### <a id="my-other-forms"></a>Other forms

- **Forms both shells run alike (P6, since 0.04):**
  - `read -p PROMPT NAME…` (at least one name; also `-rp`; the prompt goes to fd 2, and only when fd 0 is a terminal);
  - `cd -P` and `cd -L` (the last one counts; `--` may follow; `cd -P -` and `cd -L -` were rejected until post-0.16, D17);
  - a pattern in a redirection target is literal text (`echo a >*.log` writes the file `*.log`: dash, and bash in POSIX mode, M:13);
  - `set -o` with `ignoreeof`, `notify`, `nolog`, and `set -b`, `set +m`, which do nothing in a non-interactive shell;
  - `trap` with the signals EXIT, HUP, INT, QUIT, ABRT, FPE, PIPE, ALRM, TERM, USR1, USR2, named in any case (`int`) or by number, and KILL and STOP, which cannot be caught (both shells answer 0); every other signal of `<signal.h>` since post-0.16 (D17).

  Options of `pwd` other than `-L` and `-P` are rejected, as both shells refuse them (rule Q1). `jobs`, `jobs -p`, `jobs -l` (B3) list the shell's jobs also in a pipeline element and in `$( )`, as bash (rule E, 0.04; dash lists nothing there); in a subshell `( )` both shells list nothing, and so does the subset.

  Also accepted since 0.04, as both shells run them alike: reading `$PPID` (assigning it was rejected until post-0.16, D17), `export "$name"`, symbolic `umask` modes (`umask g+w,o=rx`), redirections on `cd` (`cd - >/dev/null`).

  Still rejected: `set -m`, `set -o monitor` (job control); `trap` with a `SIG` prefix (`sigint`: dash refuses it) and with what is no signal of `<signal.h>` (`65`). `set -o pipefail`, and `trap` with `chld` and the other signals of `<signal.h>`, are accepted since post-0.16 (D17).
- **Bracket expressions with quotes, expansions or `/`** (since 0.05; the base grammar's V12 rejects them; both shells agree: probes brquote, brslash, dqpword): `grep ^[\>\<]`, `ls [a"]"]`, `^["$v"]`, `[$v]`, `something[^/]*`, also in the pattern of `${x%[…]}`.
  - Quoted characters are members, never operators (also `!`, `^`, `-`, `]`); an unquoted expansion's characters are active.
  - In the tree such a bracket expression spans several Parts: `['*', '^[']`, `'><'`, `['*', ']']`. The executor puts a pattern together whole, with quoted text escaped, before it globs or matches.
  - In pathname expansion a bracket expression containing `/` is none: its `[` is literal (both shells; in a `case` pattern it is a bracket expression as usual).
  - A word that matches no file keeps its text, `[^…]` included (rule E: `^` negates, the executor reads it).
  - Unquoted `{`, `}`, `,`, or a `^` that is not first, inside such a bracket expression stay rejected (`a[b^c]*`; a first `^`, as in `[^/]`, negates).
  - `unset NAME[…]` is rejected (bash's arrays; known issue [X26](../pspawn-known-issues.md#my-x26)).
- **`* ? [` in the word of `${N:-w}` and the like (since 0.05)**: literal where the `${…}` is quoted (`"${1:-sure? [y/N]}"`), active where it is not (both shells).
- **A final backslash (Y2, 2026-11-03)** at the very end of the snippet is a literal `\` (both shells: `echo a\` prints `a\`).
- **Literal braces (P1), expansions inside `$(( ))` (P2), shell-set names both shells let a snippet set (P3), `export $v=…`, `exit N` above 255 (P4)**, 2026-11-02: see [`large-subset-state.md`](large-subset-state.md) and the tests LS:212–245.
- <a id="my-d12"></a>**Rejections that nothing supported, removed; four narrowed** (decided 2026-12-18 (D12); since post-0.16; tests LS:352–413 and [`t/posix-shellspawn.t`](../../t/posix-shellspawn.t)). Each of these forms gave the same in dash 0.5.12 and in `bash --posix` 5.2.21 with every text tried, and nothing of ShellSpawn's own stood against it; beside each, what stays rejected, with what the two shells do there.
  - **`break` and `continue` with no loop around them**, also in a function that a loop calls: nothing happens, status 0. In an element of a pipeline, a subshell or `$( )` inside a loop they end that shell, as before. From the text of `eval`, of a dot script and of a trap's action they act on the loop that is being run. Rejected: an operand that is no number from 1 on.
  - **`exec` alone**, and after settings: section 2.
  - **Control characters** outside quotes (the 30 from 1 to 31 and 127 without tab and newline) are characters of a word as any other; none is a blank.
  - **`~`.** The login name is the unquoted text up to the `/` (in a setting's value also up to a `:`); a name that no user has leaves the word as written. Where a quote, a backslash, an expansion or a pattern character comes first (`~"root"`, `~$u`, `~*`), the `~` is text. Rejected: `~+`, `~-`, also with zeros after them (bash puts a directory, dash looks for a login name; `~0` alone is taken, as a login name: known issue [X152](../pspawn-known-issues.md#my-x152)); in an argument, a name with a `:` in it (`~root:x`: bash ends the name at the `:`, dash at the `/`).
  - **Braces**, by the standard's own rule. XCU 2.6: where fields are split, "a word that contains all of the following somewhere within it, before any expansions are applied, in the order specified: an unquoted <left-curly-bracket> ('{') that is not immediately preceded by an unquoted <dollar-sign> ('$'); one or more unquoted <comma> (',') characters or a sequence that consists of two adjacent <period> ('.') characters surrounded by other characters (which can also be <period> characters); an unquoted <right-curly-bracket> ('}'); may be subject to an additional implementation-defined form of expansion". bash has such an expansion and dash has none, so such a word is rejected: `{a,b}`, `{1..3}`, `{a,${v}}`, `{a}b,c}`, and also `{1..a}` and `{1..$n}`, which bash happens to leave as written. Every other `{` and `}` is text: `{${v}}`, `{1..}`, `{..}`, `{"a,b"}`, `{a\,b}`, `x_${v}=\${${v}+set}`. What stands inside a `$( )` or a `${ }` of the word belongs to that expansion, not to the word: `{$(echo a,b)}` is text. Fields are split in an argument and in the words of `for`. They are not split in the value of a setting, in a redirection's target, in the value that `export` or `readonly` gives a name (XCU 2.9.1.1: "no field splitting or pathname expansion"), nor in the word and the patterns of `case`: there every `{` is text, so `export z={a,b}` sets `z` to `{a,b}` and `echo x >f{1..2}` writes the file `f{1..2}`, as in dash; bash expands both, against the standard (decided 2026-12-16 (D10): where POSIX says what to do, that is done). `local` is not in POSIX, which lets a shell have declaration utilities of its own (XBD 3.100: "An implementation may provide other declaration utilities"); both shells read its value without splitting it (`f() { v='a b'; local l=$v; echo "<$l>"; }; f` prints `<a b>` in both), so the value is read as that of `export`: `f() { local l={a,b}; echo "$l"; }; f` prints `{a,b}`, as in dash, where bash prints `b` (decided 2026-12-19 (D15); until then such a value was rejected). (Before 2026-12-19 a `{` was text only where its `}` followed with no `,` and no `..`, or where the word ended before a `}`, and a `${`, a `$(` or a backquote on the way made it rejected; `{a}b,c}` and `a{},b}` were taken though bash expands them, known issue [X151](../pspawn-known-issues.md#my-x151).)
  - **Bracket expressions**: `{`, `}`, `,` and a `^` that is not the first are members as any other character (`[{a]`, `[a,]`, `[a^]`); a word with `[{a,b}]` falls under the rule of the braces and is rejected.
  - **`$(( ))`**: every `${…}` form is expanded first, as `$( )` and `${#x}` were (`$(( ${x:-1} + 1 ))`); it must stand for an operand or a part of one. Rejected still: `$@`. (An expansion that stands for an operator, as in `$(( 1 $o 2 ))`, and `$*` were rejected until D17, below.)
  - **`command`**: `-p` before any builtin (it changes the search for a program only); `command` before `break`, `continue`, `return` and `command` itself; `command export` and `command readonly`, which stay declarations (the values not split), and whose error for a readonly name does not end the shell. Rejected: `command local`. (`command -p -v NAME`, `-V`, `command exec` and `command alias` were rejected until D17, below.)
  - **`export` and `readonly` with a name from an expansion** (`export $v=$y`, `export "$v"=1`, `export ${v}b=2`): the argument is a word as any other, since it does not begin with a written name: it is split, pathname expansion is done, no `~` is expanded after its `=`, and each field is a name, or a name with `=` and a value. Rejected: a written word that is no name (`export 1x=2`: dash ends, bash goes on), an option, `NAME[…]=` (bash's array), the same for `local`.
  - **Names.** Every name is a variable as any other: its value is what the environment or the text gave it (XCU 2.5.3: "Variables shall be initialized from the environment (…) and can be given new values with variable assignment commands"). That holds also for the names that bash gives values of its own and that POSIX does not know: `RANDOM`, `SECONDS`, `UID`, `EUID`, `SHLVL`, `_`, `HOSTNAME`, `HOSTTYPE`, `MACHTYPE`, `OSTYPE`, `OPTERR`, `PIPESTATUS`, `FUNCNAME`, `BASH`, every `BASH_…`, `COMP_…` and `READLINE_…`, `POSIXLY_CORRECT`. They are read, set, unset and exported as in dash: with `SHLVL=5` in the environment, `echo "[$SHLVL][$RANDOM][${UID-unset}]"` prints `[5][][unset]` in dash and here, and `[6][16620][0]` in `bash --posix` (a random number; the user's ID). Until 2026-12-19 a read of such a name was rejected, since the two shells differ, and a text could only set some of them. (Of these names the standard knows two: XBD 8.1 lists `RANDOM` and `SECONDS` among the variables "frequently exported by widely used command interpreters and applications" with which "it is unwise to conflict", and says nothing of their values; the others it does not name.) `$PS4` may be read (`+` and a blank in both); `PS1` and `PS2` may be read and set as any variable, and start with the values that POSIX gives them, `$` and `>` with a blank after each (XCU 2.5.3: "The default value shall be "$ "", "> "), as in dash; bash has neither while it is not interactive (a script with `echo "<$PS1><$PS2>"` prints `<$ ><> >` in dash and `<><>` in `bash --posix`; decided 2026-12-16 (D10): where POSIX says what to do, that is done; until 2026-12-19 a read of them was rejected). Still rejected: a read of `PATH` while the environment has none (each shell then has a value of its own). (A setting of `PPID` or `LINENO`, and of `CDPATH` with a value, were rejected until D17, below.) The two smaller parsers reject these names as before.
  - **`>&` and `<&` before a word with an expansion** (`>&$fd`, `2>&"$n"`): taken, and decided when the command runs ([section 5](#my-section-5)). Rejected: a written word that is neither one digit nor `-` (`>&f`, `>&10`: dash rejects it, bash writes a file or takes the descriptor).
  - **`$@` in the value of a setting or in a here-document** (`x=$@`, `x="$@"`, `x=${1+"$@"}`): taken, and decided when it runs (section 5). Rejected still: `$@` in a redirection's target, in the pattern of `${x%…}`, as the word of `case`. (`"${u-$@}"` among a command's words was rejected until D17, below.)
  - **`CDPATH`**, **here-documents**, **`exit` and `return`**, **`ulimit`**: where each is described above.
- <a id="my-d17"></a>**Forms that POSIX.1-2024 specifies, taken (decided 2026-12-19 (D17))** (since post-0.16; tests in [`t/parser/large-subset-tests.pl`](../../t/parser/large-subset-tests.pl), [`t/posix-large.t`](../../t/posix-large.t) and [`t/posix-shellspawn.t`](../../t/posix-shellspawn.t)). A check of the parser's rejections against the standard found 44 kinds of text that were rejected though POSIX.1-2024 says what they do: [`large-subset-posix-refusals.md`](large-subset-posix-refusals.md#my-section-2) has each with its text, what dash and `bash --posix` print, and the standard's sentence. They are accepted, and ShellSpawn does what the standard says, except the six at the end of this list.
  - **`cd`**: `--` before the operand (`cd -- "$dir"`); settings before `cd`, which hold while it runs (`CDPATH= cd dir`, `HOME=/tmp cd`); `cd -L -`; and the search through `CDPATH` (XCU cd, step 5): the first of its directories that has the operand is taken, an empty one being the current directory; when the directory is found through one that is not empty, the new directory is written. `CDPATH` may be set.
  - **`set`**: `-x` (each simple command is written to standard error after its expansions: the settings and the words with blanks between, after the value of `PS4`, which is expanded when it has a `$`; as dash writes it); `-v` (a dot script's text is written as it is read; the snippet itself is read before its `set -v` runs, as with `sh -c`); `-n` (nothing more is run); `-h` (nothing to do); `-o pipefail` (new in POSIX.1-2024; dash 0.5.12 lacks it); `-o xtrace`, `verbose`, `noexec`. The letters of a group may hold an `o`, which takes the next word as its name (`set -euo pipefail`). `set -o` and `set +o` alone list the options (dash's format; `+o` as commands). `$-` gives the letters of the options that are on, in dash's order.
  - **`export` and `readonly`**: `-p` (the names with the attribute, as commands, in the collation's order); a redirection or a setting on them (the setting stays); the name written in quotes (`"export" a=1`, `\export PATH`) or given by an expansion (`$e a=1`: the arguments then are ordinary words, which XCU 2.9.1.1 leaves open). **`break` and `continue`** with a redirection or a setting.
  - **`trap`**: with no operands and with `-p` it lists the traps (lines of the form `trap -- ACTION CONDITION`; in a subshell those of the shell around it until a trap is set there, as XCU 2.15 has it and dash 0.5.12 has not); every signal of `<signal.h>` (`CHLD`, `TSTP`, `TTIN`, `TTOU`, `WINCH`, `BUS`, `CONT`, `ILL`, `SEGV`, `SYS`, `TRAP`, `URG`, `VTALRM`, `XCPU`, `XFSZ`).
  - **`command`**: `-V` (what the name is, in `type`'s words), `-p` with `-v`, grouped options (`-pv`), `--`; a name that starts with `-` after the options (`command -`, `command -- -x`: "not found", 127, in both shells); `command exec` (a redirection that fails does not end the shell), `command alias` and `command unalias`. The default path of `command -p` is `/bin:/usr/bin`, what `getconf PATH` prints (it was `/usr/bin:/bin`).
  - **Other builtins**: `ulimit -a` (a line a limit, dash's words); `wait` with a job ID (`%N`, `%%`, `%+`, `%-`; one that names no job: a message and the status 127) and with `--`; `unset` with `--`; `type` and `hash` with a name from an expansion; `exec` with a builtin's name, which looks for the program; `exec --`.
  - **Redirections and here-documents**: a command that is only an input redirection (`</dev/null`); as the whole text of a `$( )` it stays rejected (XCU 2.6.3: unspecified). A here-document in a `( )` that closes on the line of its `<<`; one inside backquotes that stand in double quotes (if that text has a double quote it is not read, as before); a delimiter with a `$( )` in it (`cat <<$(a)`), which dash 0.5.12 does not read.
  - **Expansions**: in `$(( ))`, an expansion that gives an operator (`$(( 1 $o 2 ))`), and `$*`; the expression is then checked when it runs, and one that is none ends the shell with a message; a text with a character that no expression has stays rejected (`$(( 10#$x ))`: bash's numbers with a base). In the word of `${x:-word}`: a `~` at its start (the home directory, where the `${ }` is not in double quotes), a `{` and a newline. `"$@"` in the word of a quoted `"${x-word}"` or `"${x+word}"` among a command's words: one field a parameter, as both shells; with no parameters one empty field.
  - **The grammar and the names**: `{` right before `(` or a redirection starts a group. A reserved word after a setting or a redirection is a word (`x=1 if`: "if: not found"). `NAME[...]` without `=` is a command name, if its `]` is in the word. `PPID` and `LINENO` may be set (`LINENO` keeps giving the line, as in bash).
  - **Aliases**: a function may be named `alias` or `unalias`; a value may start with a reserved word or a function definition, and an alias in a value is expanded in turn; `!`, `%`, `,`, `@` in a name; `unalias` with a name from an expansion; `alias` and `unalias` in the text of `eval`, of a dot script and of a trap's action ([section 5](#my-section-5)).
  - **Still rejected though POSIX specifies the form**, by the same decision. Four of them because the text was written for bash, or because the modules stand in the place of `sh -c TEXT`: `cmd &>file` (bash sends both outputs to the file; POSIX and dash run `cmd &` and then `>file`); a redirection to `/dev/tcp/...` or `/dev/udp/...` (bash opens a network connection); the command names `coproc` and `enable` (bash's own); a text that starts with `-` or `+` (`sh -c TEXT` would read it as options). Two because Proc::ShellSpawn lacks what they need: `set -m` (job control); the job IDs `%string` and `%?string`.

## <a id="my-section-4"></a>4. Tree additions (to [section 8 of the base spec](../parsers/shell-subset-spec.md#my-section-8))

```perl
Command  = { func => NAME, body => Command }                 # body: a group, subshell or compound command
         | { export => [NAME, Word or undef, ...], env => [...], redir => [...] } | { readonly => [...], ... }
         | { local => [NAME, Word, ...] }
         | { exec => 1, redir => [Redir, ...] }               # exec without a command (redir empty: exec alone)
         | { argv => [], exec => 1, env => [...], redir => [...] }   # the same after settings (x=1 exec)
         | { argv => [], redir => [Redir, ...] }               # redirections alone (D2)
         | { set => [...], redir => [Redir, ...] }           # settings with redirections (D2): redirect, then set
         | { argv => [Word, ...], ... }                       # argv->[0] may now be a Word with expansions
         | { case => Word, in => [...], fall => [N, ...] }    # the items (from 0) that end in ';&' (D7)
         | { refused => REASON, pos => N, lineno => N }       # the option defer: a command outside the subset (section 5)
Redir    = [ fd, '<<', Word ]                                 # a here-document: the Word is the whole body
         | [ fd, '>&' or '<&', Word ]                         # a word with an expansion: checked when it runs
         # export, readonly: a NAME may be a Word (export $v=x), with undef after it; viacmd => 1 after 'command' 
Part     = [ '$', N ], [ '"$', N ]                            # N may also be 0-9 (10... when braced), # @ * $
         | [ '${', N, OP, Word ], [ '"${', ... ]              # OP also = := ? :? % %% # ##
         | [ "'", 'text' ]                                    # quoted text in the Word of an unquoted ${N:-w}
         | [ '$@', LINE ]                                     # $@ in a setting's value or a here-document (section 5)
         | [ "'", '' ]                                        # in a Word with "$@": an empty quoted piece (D7)
```

- D7 (post-0.14, POSIX.1-2024 first; [X100](../pspawn-known-issues.md#my-x100)): `$'...'` (XCU 2.2.4) is quoted text, with its escapes
  done, in the Word; it makes no Part of its own. `;&` (XCU 2.9.4.3) ends a `case` item whose list is followed by the next
  item's list, without its patterns: such items are listed in `fall`. Both are refused by `Proc::ShellSubset` (dash 0.5.12
  lacks them). In a Word with `"$@"` (or `"${@...}"`), an empty quoted piece (`''`, `""`) is the Part `["'", '']`, so that
  `''"$@"` with no parameters gives one empty field (XCU 2.5.2), not none as `"$@"` does.

- In a `%` or `#` Word, `['*', '…']` Parts are pattern text; Parts that are plain Perl strings are literal.
- In the Word of an unquoted `${N:-w}`, Parts that are plain Perl strings are unquoted text (split with the rest of the expansion) and `["'", …]` Parts are quoted text (not split). `""` there gives `["'", '']`.
- A here-document Word is expanded like a word in double quotes: no splitting, no patterns; its trailing newline is part of it. For `<<-` the tabs are already removed.
- `$((…))` text may now contain assignments and positional parameters.
- `set`, `shift`, `eval`, `.`, `trap`, `wait`, `umask`, `command`, `getopts`, `unset`, `return` are ordinary `argv` commands.
- `cd -P` adds `cd_p => 1` to the `cd` node (P6, since 0.04).
- Since post-0.16 (D17): the nodes `cd`, `export` and `readonly` may have `env` (the settings written before the command) and `redir`; `export -p` and `readonly -p` have the list `['-p', undef]`; `exec` without a command that is written after `command` has `viacmd => 1` (a redirection that fails then does not end the shell); N in `['$', N]` may be `-`; in a `$((…))` text that is no expression as written and has an expansion, every expansion is a Part (also `$NAME` and `$*`), and the executor checks the expression after the expansions.
- `fn => 1` on an `argv` command (3A, since 0.05) marks a command whose literal name is both a builtin with checks of its own (`cd`, `read`, `jobs`, `kill`, `pwd`, `umask`, …) and defined as a function somewhere in the snippet. The parser finds such definitions by a loose textual scan, so a name in quotes may count. The builtin's checks are left to run time:
  - if a function by that name is defined by then, it runs;
  - otherwise the expanded words are quoted and parsed again, and the builtin runs as if parsed so (or A4, if that parse rejects them).

  Such a call is never a `cd` node.
- `line => N` on every command (G8, since 0.05), only when the snippet mentions `LINENO`: the line where the command starts. Not in the text of `eval` or of a trap's action, which has no lines in the script: there `$LINENO` is the line of the command that runs the text (since post-0.16; until then it was rejected there).
- `refused` (post-0.16) stands in the place of a command, only in a tree parsed with the option `defer` ([section 5](#my-section-5)): REASON is the rejection's message, `pos` its position in the snippet, `lineno` the line of that position (absent with the option `nolineno`, so in the text of `eval` and of a trap action). Both `pos` and `lineno` are absent where the rejection was found in the tree after the parse (`test`, `[`, `kill`, `pwd`). `Proc::ShellSubset::Large::deferred(TREE)` lists the tree's `refused` nodes.

## <a id="my-section-5"></a>5. Rules for the executor at run time

- **A4:** something outside the subset that shows up only at run time writes `Proc::ShellSubset::Large: … is not supported` to standard error and ends with status 248, like `exit 248` at that point (it ends the whole snippet, or the enclosing subshell, `$( … )`, background chain or pipeline element). Such things are, among others named where they apply (`read` into a shell-set name, a `rest` text, a function's reparse; and, since post-0.16, the two below in which the shells differ for some values only):
  - **`>&WORD` and `<&WORD` where an expansion makes the word.** One digit or `-` is as if written. For anything else dash has "Bad fd number" and ends, and bash writes a file (or takes a descriptor of several digits): A4. Every such word of a command is looked at before any of the command's redirections is made, as dash does it, so the command has opened and created nothing when the shell stops.
  - **`$@` in the value of a setting or in a here-document.** dash joins the parameters with the first character of `IFS`, bash with a space. The two are the same with fewer than two parameters, or with an `IFS` that begins with a space or is unset: then the parameters joined with spaces are the value. Otherwise: A4. (637 cases measured by dash, `bash --posix` and ShellSpawn: the same in all 377 where the two shells agree, a stop in the 260 where they differ.)
  - `eval` or `.` text that the large grammar rejects;
  - `set -m` or `set -o monitor`, and a job ID `%string` or `%?string` given to `wait`, where an expansion makes them (since post-0.16, D17; where they are written the parser rejects them);
  - a command name from an expansion that names a builtin left to sh (the list `X1` above), as `${x}let` becomes `let` (checked 2026-11-19; a name that becomes one of B2's, such as `fc`, runs it);
  - a trap action from an expansion.
- **Decided when the command runs** (since post-0.16; decided 2026-12-19 (D17): [section 3](#my-d17)):
  - the text of `$(( ))` where an expansion may give an operator (`$(( 1 $o 2 ))`): the expression is checked after the expansions, and one that is none ends the shell with a message (XCU 2.6.4: "If the expression is invalid (…) the expansion fails");
  - `export` or `readonly` named by an expansion (`$e a=1`): the builtin runs, and its arguments are expanded as ordinary words, which XCU 2.9.1.1 leaves open;
  - a job ID that an expansion gives to `wait` (`j=%1; wait $j`): the job, as for a written one (known issue [X156](../pspawn-known-issues.md#my-x156), fixed);
  - `command` before `export`, `readonly`, `exec`, `alias` or `unalias` in a text that has `command()` somewhere, so that it may define a function of that name: the function is called if there is one then (as in both shells); if there is none, the run stops with the status 248.
- <a id="my-defer"></a>**The option `defer`** (post-0.16; off unless the caller of the parser gives `defer => 1`; for the executor `PROC_SHELLSPAWN_DEFER=1`, which sets it for the snippets and for the texts parsed at run time). It widens A4 from what *cannot* be seen before the run to what the parser *can read past*. Without it, one rejected command rejects the snippet. With it:
  - **Read past.** A command whose text the parser reads to its end as the grammar reads it, and of which only the meaning is outside the subset, becomes a `refused` node ([section 4](#my-section-4)); the commands before and after it are parsed as always. The executor runs the tree; if it gets to the node, that is A4, with the message `Proc::ShellSubset::Large: line N: REASON is not supported`; if it never gets there (a branch not taken, a function not called), the node has no effect. Until post-0.16 (D17) also an assignment to `CDPATH`, `PPID` or `LINENO`, `"${u-$@}"` among a command's words, `$-`, `$*` in `$(( ))`, and an input redirection without a command anywhere: they are accepted since. The rejections that are read past: a variable that the shell sets (`$RANDOM`, `$MACHTYPE`, `BASH_ENV=`); `$@` in a redirection's target, and as the word of `case`; a word with braces that XCU 2.6 leaves to the implementation (above); `>&` or `<&` before a written word that is neither a digit nor `-`; `NAME+=`; in `$(( ))`, `$@`, `++`, `--`, and an expression that is not of the grammar and has no expansion, or has a character that no expression has; `\"` inside backquotes in `"${…}"` or in a here-document; an input redirection alone as the whole text of a `$( )`; a builtin left to sh (`let`, `shopt`, …); every rejected form of `exec`, `break`, `continue`, `read`, `export`, `readonly`, `local`, `cd` and of the builtins with a row in the table "Builtins" ([section 3](#my-section-3)); a function with a name that no function may have (`set`, `eval`, …); and what the check of the tree finds (`test`, `[`, `kill`, `pwd`).
  - **What a node replaces.** The simple command in which the rejection stands. A compound command as a whole for what is its own (the word of `case` and its patterns, the words of `for`, its redirections); the commands inside it each for itself. A function definition for its name; the commands of its body each for itself, so they are met when the function is called.
  - **Where the parser cannot read on** (a syntax error; a form whose end it does not know: `[[ ]]`, `(( ))`, `<( )`, an array, a `${…}` form it does not know, …): what stands before the command at the top of the snippet in which it stopped is kept, and one `refused` node stands for that command and all after it. The shells do the like with a script: they run it command by command, and stop where they cannot read on.
  - **Rejected as a whole** with the option too, since it concerns the whole snippet: a NUL character; a first character `-` or `+`; the caller's `check`; `/dev/tcp`, `/dev/udp`; a here-document that the first pass cannot cut out (a delimiter with a `$( )` that has a quote or an expansion inside, an open `${` or a `$` before a quote; no end; inside backquotes with a backquote in its body; in a `$( )` that ends on its line); a here-document body that no `<<` took; `unset` of a name that a function makes `local`.
  - **Texts parsed at run time** (`eval`, `.`, a trap action, the `rest` after an alias) are parsed with the option too, so a rejected command in such a text is met when the text gets to it. A trap action written in the snippet, which is parsed with the snippet to see that it is in the subset, is parsed with the option there too: its rejected commands are met when the action runs, and they are no nodes of the snippet's tree.
  - **The cost.** A snippet with a `refused` node may run in part before it stops, so the caller cannot give it to `/bin/sh` instead, as it can a rejected one; and, as with all of A4, inside `$( … )`, a subshell, a pipeline element or a background chain only that shell stops, and the shell around it goes on with the status 248. A snippet that is accepted without the option has the same tree with it.
  - **What it is for:** long scripts written for many shells, such as Perl's `Configure` and the `configure` scripts of Autoconf, where branches for other shells hold what the subset does not take. It does nothing for a rejected command that every run reaches.
- **The builtins of B1–B3 (2026-11-03)** live in `Proc::ShellSpawn::Builtins`, one function each. The executor looks command names up in the list of tables `@Proc::ShellSpawn::CMDS` (B2: other modules add their own tables in front).
  - `alias` and `unalias` inside the text of `eval`, of `.` or of a trap's action (decided 2026-12-19 (D17), since post-0.16): the texts that are read after it have the alias. The lines after the command that ran the text were parsed without the change; so the executor reads the rest of the text around again, from the next command that starts a line, with the aliases as they are then (the parser's option `tops` gives the places where the commands start). Until then such a command ended with status 248.
  - `history` and the other interactive-only builtins do nothing (status 0). With `run(..., interactive => 'dash')` they behave as in dash: a program of that name, or `not found`, 127; `set -o history`: `Illegal option`, status 2.
  - The texts and statuses of `jobs`, `bg`, `fg`, `hash`, `type`, `times`, `ulimit` are dash's; `hash` and `type` know the paths remembered when commands ran.
  - The alias listing is sorted (bash's order; dash uses the order of its hash table).
- **Exit statuses of the module itself** (the user's decision on A4, 2026-11-02: "2 is too common"). The module makes up only one status; every other status is the one dash would give, but where rule E chose bash's (`cd` with `HOME` unset: below; `return` outside a function: section 3).

| Status | Meaning |
|---|---|
| 248 | Something outside the subset showed up only at run time (A4). 248 = 250 − 2: sh's status for a syntax error, moved out of the range that commands commonly use. |

- **Dialect choices.** Where dash and bash differ, rule E holds since 0.04 (the user, 2026-11-03; it replaces A3): the plainly logical behaviour where there is one, otherwise rejection; a difference that shows only at run time follows dash (A5), unless rule E chose bash's (the list below). The choices, item by item, with their categories: [`large-subset-logical.md`](large-subset-logical.md).
- **A5:** where dash and bash differ only at run time, do what dash does:
  - `shift` past the end, `export`/`unset`/`local` of a bad name from an expansion, `local` outside a function reached through a dynamic name, and an assignment to a readonly variable stop the shell with status 2;
  - `${x:?w}` stops with 2;
  - `cd` with `HOME` unset: before 0.04 it stayed and succeeded, as dash; since 0.04 it is an error, `cd: HOME not set`, status 1, as bash (N4, rule E);
  - `cd` with more than one operand, written in the text or made by an expansion: `cd: too many arguments`, status 1, as bash (rule E's `cdargs`; known issue [X54](../pspawn-known-issues.md#my-x54)); since post-0.14 a setting (R3, 2026-12-03: POSIX leaves it to the application, XBD 12.1): `PROC_SHELLSPAWN_CD_EXTRA_OPERANDS`, or `$Proc::ShellSpawn::CD_EXTRA_OPERANDS` at run time, is `error` (the default, as above) or `ignore` (the first operand, as dash; everything else as with that one alone: options, `cd -`, the messages); POSIX: either conforms, as `cd`'s synopsis allows one operand and binds the application (XBD 12.1);
  - `command -v` of an unknown name gives 127;
  - `getopts` with grouped options sets `OPTIND` as dash does.
- `eval` and `.` parse with `Proc::ShellSubset::Large::parse`; `.` searches only `PATH` for a name without `/`.
- `$$` (F9) is the Perl process's ID when the snippet started, also in subshells; `kill … $$` is taken by the shell itself (its trap, or the status of a death by that signal).
- `command -v` prints the name for `echo printf test [ kill true false pwd`, as both shells do, although they run as programs (all but `kill` inside Perl by default, IP1: since 0.10, `pwd` since 0.11). Since post-0.14 (D7, POSIX first: XCU command -v, "Executable utilities ... that are found using the PATH variable ... shall be written as absolute pathnames") it prints the absolute pathname that `PATH` gives for `echo printf test [ true false pwd`, and their name only where `PATH` has none; `kill`, intrinsic (XCU 1.7), and the builtins: the name.
- Patterns never match `.` or `..` (rule E, category harm, as bash; also from expansions).
- **3A** (the user, 2026-11-03; since 0.05): POSIX's order of lookup. A special builtin comes first (no function may take its name), then a function, then the other builtins and the commands run as programs. `command NAME` skips the function; it also reaches the regular builtins that ShellSpawn runs (`cd`, `read`, `getopts`, `umask`, `wait`, `jobs`, `fg`, `bg`, `hash`, `type`, `ulimit`), with their checks done at run time; `command -p` still takes only programs. A function may be named `alias` or `unalias` since post-0.16 (D17); until then none could, since their calls must be known at parse time (B1).
- **Rule-E choices of 0.05** ([`large-subset-logical.md`](large-subset-logical.md)):
  - `${@#p}` and `${*%p}` act on each parameter (as bash);
  - `$LINENO` is the line where the command starts (as bash). In a text that `eval` reads, and in a trap's action, the commands have no lines in the script, and `$LINENO` is the line of the script's command that runs the text: the `eval` command, or the command at which the trap is taken (XCU 2.5.3: "the current sequential line number (numbered starting with 1) within a script or function before it executes each command"). With `eval 'echo $LINENO'` on line 3 of a script that gives 3, as in `bash --posix`; where the text has two lines, on the lines 7 and 8 of the script, 7 for both (bash: 8 and 9, counting on by its own rule); in a trap's action taken at a command on line 5, 5 (bash: 1). The dash of the comparison has no `LINENO` at all. A function that such a text defines has no lines either: `$LINENO` in it is the line of the command that calls it;
  - `UID` is an ordinary variable where the snippet sets it (as dash); since post-0.16 everywhere, as every name that POSIX does not know ([Names](#my-d12));
  - `~` without `HOME` is the home of the password file (as bash; `HOME` may be set and unset);
  - `break` and `continue` in a subshell inside a loop end the subshell with status 0 (as dash; also in `$( )` and in a pipeline element). With no loop around them at all they do nothing (both shells; since post-0.16).

  Also since 0.05, `jobs` takes `%N`, `%%`, `%+`, `%-` (both shells do), with dash's message and status 2 for a job that does not exist.

## <a id="my-section-6"></a>6. Not done

- [`verify.pl`](../parsers/tools/verify.pl) (trees checked against the shells with recording programs) knows only `Proc::ShellSubset` trees; the large subset's behaviour is checked instead by the batteries and the corpus run ([`large-subset-state.md`](large-subset-state.md#my-section-7), section 7).

Done since 2026-11-02: the executor runs these trees ([`lib/Proc/ShellSpawn/Large.pm`](../../lib/Proc/ShellSpawn/Large.pm)), and the differences from dash that [`tools/large-subset-difffuzz.pl`](tools/large-subset-difffuzz.pl) found, L1–L5, are fixed ([`doc/pspawn-known-issues.md`](../pspawn-known-issues.md)); U1, U2, U4 and U5 are in [`lib/Proc/ShellSubset/Small.pm`](../../lib/Proc/ShellSubset/Small.pm) too.

## <a id="my-section-7"></a>7. Changes to [lib/Proc/ShellSubset.pm](../../lib/Proc/ShellSubset.pm) (history: the patches of 2026-11-01/02, now in lib/)

The old Project kept these changes as patches (`claude/large-subset-shellsubset.patch` and those named below), made against `Proc::ShellSubset` with the P1 fix of 2026-11-01 (`claude/pspawn-parser-setting-name.patch`) applied. The patches are not shipped; their changes have been in [`lib/Proc/ShellSubset.pm`](../../lib/Proc/ShellSubset.pm) since.

- Its tables and regexes (`%KW %BI %SH $NM $END $B $BN %STOP $PIECE $ARITH`) become package variables (`our`), and `%EX` calls `dollar` and `bq` by name, so `Proc::ShellSubset::Large` can replace them for the time of its parse. No change in behaviour.
- `claude/large-subset-forall.patch` (evening of 2026-11-01, applied the same evening): a package variable `$FORALL`, set by `Proc::ShellSubset::Large` only, lets `for NAME` without `in` through, as `for NAME in "$@"`. Without it set, nothing changes: the 222 tests of `shell-subset-tests.pl` and the 612 of `shell-subset-corpus-tests.pl` give 0 unexpected results (222/0, 612/0), and 0 of 1,185 snippets differ from `Proc::ShellSubset::Small`.
- U1–U5 ([section 2](#my-section-2)), with tests OWN:208–222 in [`shell-subset-tests.pl`](../../t/parser/shell-subset-tests.pl); three corpus tests that relied on the old behaviour now expect rejection (NB:11515, NB:6367, BC:ch16/run_screen:48).
- `claude/large-subset-d2-base.patch` (2026-11-02): the check for `break`/`continue` in a pipeline no longer reads the first word of a command that has none (a warning with redirections alone). No change in behaviour: 222/0, 612/0 (as above).

## <a id="my-section-8"></a>8. Tests and measurements

The results of this section were measured on the code labelled pre-0.01 and 0.01 (the labels: the table at the end of [`../README.md`](../README.md)). Those of 0.03 are in [`large-subset-state.md` as shipped in 0.03](https://metacpan.org/release/ILYAZ/Proc-Spawner-0.03/view/doc/large-subset/large-subset-state.md), section 3, and in [`large-subset-dialect-features.md`](large-subset-dialect-features.md#my-section-8), section 8; the test counts of 0.03 are given below in parentheses.

### <a id="my-the-parser-tests"></a>The parser tests

- [`t/parser/large-subset-tests.pl`](../../t/parser/large-subset-tests.pl) (then `claude/large-subset-tests.pl`): 171 tests in 0.01 (LS:n; 0.03: 232), 23 of them compare the whole tree (also in 0.03). With `-s` it also gives every accepted snippet to `dash -n` and `bash --posix -n`. 0 unexpected.
- [`shell-subset-tests.pl`](../../t/parser/shell-subset-tests.pl): 222 tests, and [`shell-subset-corpus-tests.pl`](../../t/parser/shell-subset-corpus-tests.pl): 612, both with 0 unexpected with the patch (pre-0.01; 0.01 and 0.03 have the same 222 and 612 tests, 0 unexpected).
- [`t/parser/large-subset-crosscheck.pl`](../../t/parser/large-subset-crosscheck.pl) (then `claude/large-subset-crosscheck.pl`) runs the 834 snippets of the two `Proc::ShellSubset` test files. Of those that `Proc::ShellSubset` rejects, the large parser accepted 77 (pre-0.01; 0.01: 86; 0.03: 103). Dash and bash accept the syntax of all 77 (and of all 86 and all 103: the script checks them).

### <a id="my-a-review-and-fuzzing"></a>A review and fuzzing

Before 0.01 a separate agent, which had not seen the work, reviewed it: it fuzzed about 170,000 snippets and checked its findings in both shells. It found 25 problems.

- All are fixed, with tests LS:150–182 and OWN:214–222, except the run-time differences of `getopts`, now under A5. (The other one kept at first, here-documents in `"$( … )"`, is accepted since 2026-11-02.)
- Fuzzing again after the fixes found no crashes, no warnings, and no accepted snippet whose syntax a shell rejects. The remaining differences in behaviour are run-time cases of A4 and A5.

### <a id="my-corpus-acceptance"></a>Corpus acceptance

Measured with 0.01 (the parser of 0.02 too) on 2026-11-02, with D2, the tldr rules and ShellCheck (`shellcheck -s dash`) as the detector of bash-only constructs; the details are in [`large-subset-ceiling.md` (0.03)](https://metacpan.org/release/ILYAZ/Proc-Spawner-0.03/view/doc/large-subset/large-subset-ceiling.md) (in Proc-Spawner 0.03). The *POSIX ceiling* is the share of the samples that both shells parse and in which the detector finds no bash-only construct. The ShellCheck results were corrected on 2026-11-03 to those of the ceiling document.

| Source | Accepted | POSIX ceiling |
|---|---|---|
| tldr | 98.8% | 99.2% |
| NL2Bash | 92.1% | 94.6% |
| bash Cookbook | 30.9% | 37.0% |
| pure-sh-bible | 95.5% | 100% |
| pure-bash-bible | 39.3% | 44.3% |
| ShellCheck, clean | 58.7% | 67.2% |
| ShellCheck, warned | 57.6% | 61.7% |

The results of the morning of 2026-11-02 (pre-0.01), kept for comparison, used the older ceiling, whose detector was a set of regular expressions. They count whole samples (scripts whole), first accepted by `Proc::ShellSubset` with all options, then by `Proc::ShellSubset::Large`, and the POSIX ceiling of that investigation:

| Source | `Proc::ShellSubset` | `Proc::ShellSubset::Large` | POSIX ceiling |
|---|---|---|---|
| tldr | 97.7% | 98.3% | 98.8% |
| NL2Bash | 89.5% | 92.1% | 93.6% |
| bash Cookbook | 14.8% | 30.9% | 43.2% |
| pure-sh-bible | 47.7% | 93.2% | 93.2% |
| pure-bash-bible | 28.7% | 38.5% | 48.4% |
| ShellCheck, clean | 42.1% | 58.4% | 69.4% |
| ShellCheck, warned | 45.6% | 56.5% | 71.2% |

What was still rejected within the ceiling was almost all deliberate: builtins left to sh (`alias`, `history`, `jobs`, `source`, `help`, `type`, …), tldr's placeholders (`<r>`, `...`), listing forms (`set`, `set -o`, `trap`), `$( … )` inside `$(( ))`, `cd -P`, `return` outside a function. Script: [`tools/large-subset-remeasure.pl`](tools/large-subset-remeasure.pl) (then `claude/large-subset-remeasure.pl`; it needs `large-scan.jsonl` from [`tools/large-subset-scan.pl`](tools/large-subset-scan.pl)).
