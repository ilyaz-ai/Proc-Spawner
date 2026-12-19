# The large parser's rejections against POSIX.1-2024

*Status: checked 2026-12-19. The table of [section 2](#my-section-2) is of the code of 2026-12-19 before decision D17 of that day (after release 0.16 of Proc-Spawner). By that decision most of its rows are taken since post-0.16: [section 5](#my-section-5) says what became of each row.*

The names used here. *The large parser* is `Proc::ShellSubset::Large`; it is built on the two smaller parsers of the
distribution, `Proc::ShellSubset::Small` and `Proc::ShellSubset`. *ShellSpawn*, or *the executor*, is
`Proc::ShellSpawn`, which runs the parse trees. *The two shells* are dash 0.5.12 and `bash --posix` 5.2.21. The large
parser *rejects* a text by returning an error with a message instead of a tree. With its option `defer` it marks only
the command that has the rejected form, and ShellSpawn stops the shell when it gets to that command, with the status
248; ShellSpawn stops with the same status when an expansion gives, while the text runs, a form that the parser
rejects where it is written. A *setting* is a variable assignment written before a command (`x=1 cmd`).

The question: whenever the large parser rejects a text, or ShellSpawn stops in that way, does POSIX.1-2024 permit a
shell to do so? A rejection is
*permitted* here when the text is a syntax error by the grammar of XCU 2.10, when the standard calls the result
unspecified, undefined or implementation-defined, when it puts a duty on the application that the text does not
meet, or when the form is not in the standard at all. It is *not permitted* when the standard says what the text
does.

**The answer is no.** 44 kinds of text that POSIX specifies are rejected ([section 2](#my-section-2)): 37 that
the two shells run alike, as the standard says (but for two forms new in POSIX.1-2024, which this dash lacks, and
for the way `cd` prints a directory found through `CDPATH`); 6 where one of the two shells does otherwise than the
standard says; and 1 that is rejected for the modules' own purpose. Every other kind of rejection is permitted
([section 3](#my-section-3)). Two wrong results, which are no rejections, were found on the way
([section 4](#my-section-4)).

## <a id="my-section-1"></a>1. What was done

- **The code read**: every place in the three parsers that makes a rejection when the large parser runs, and every
  place where the executor stops with the status 248.
- **The corpus**: the project's 42,204 samples (shell texts, most of them one line, from the tldr pages, nl2bash,
  ShellCheck's tests and three smaller sources) parsed again. 1,656 are rejected; with the option `defer` the
  same 1,656 have a marked command or are rejected as a whole. Their messages, with every marked command's
  counted, are 104 different ones (a message that holds a variable's name or a number counted once). Each of the
  104 is a message of one of the places read in the code.
- **Random texts**: 30,000 strings of 2 to 13 tokens (words, expansions, reserved words, operators,
  redirections, here-documents, builtins' names); 11,968 of them are taken by both `dash -n` and
  `bash --posix -n`, and of these the large parser rejects a command in 4,760, with 25 different messages, each
  again of one of those places.
- **Probes**: 291 texts, one or more for each kind of rejection, each parsed, and run by dash and by
  `bash --posix` in an empty directory; 49 of them also by ShellSpawn.
- **The standard**: for each kind the sentence was read in POSIX.1-2024 (XCU chapters 1 and 2, the pages of the
  utilities, XBD chapters 3 and 12); the quotations below are copied from there.

Not done: the two smaller parsers' own rejections (they reject much more, by design); what the programs that
ShellSpawn runs inside Perl (`test`, `printf`, `pwd`, `echo`) do when they run; what the executor does with a
text that is taken (only the two results of section 4 were seen, by chance).

## <a id="my-section-2"></a>2. Rejected, though POSIX.1-2024 says what the text does

"Both" stands for the two shells; ⏎ for a newline in the text. Each text of a row was run alone. The message is
the parser's, word for word, with what it has in parentheses, unless the row says that the text is taken and
stopped when it runs.

### <a id="my-table-1"></a>2.1 Common in scripts

| # | Text | Message | The two shells | POSIX.1-2024 |
|---|---|---|---|---|
| 1 | `cd -- /tmp; pwd`; `d=/tmp; cd -- "$d" && pwd` | unsupported cd form | both `/tmp` | cd: "shall conform to XBD 12.2"; guideline 10: "The first -- argument that is not an option-argument should be accepted as a delimiter indicating the end of options" |
| 2 | `CDPATH= cd /tmp && pwd`; `x=1 cd /tmp; pwd` | unsupported cd form | both `/tmp` | XCU 2.9.1.2: "the variable assignments shall be exported for the execution environment of the command" |
| 3 | `set -x; echo a`; `set -v`; `set -n`; `set -o xtrace`, `verbose`, `noexec` | unsupported 'set' option '-x'; unsupported 'set -o' form | both alike (`+ echo a`, then `a`) | XCU 2.15 set: `set [-abCefhmnuvx] [-o option] [argument...]` |
| 4 | `set -o pipefail; false \| true; echo $?`; `set -euo pipefail` | unsupported 'set -o' form | bash `1`; dash: "Illegal option -o pipefail" (new in POSIX.1-2024) | set, the values of *option*: `pipefail` |
| 5 | `set -o >/dev/null; echo ok`; `set +o` | unsupported 'set -o' form | both `ok` | set: "-o Write the current settings of the options to standard output in an unspecified format"; "+o Write the current option settings to standard output in a format that is suitable for reinput to the shell" |
| 6 | `case $- in *i*) echo i;; *) echo no;; esac`; `echo "$-"` | unsupported parameter form | both `no`; the flags: none in dash, `hBc` in bash | XCU 2.5.2: `-` "Expands to the current option flags" |
| 7 | `export -p >/dev/null; echo ok`; `readonly -p` | unsupported 'export' argument | both `ok` | XCU 2.15 export: the second form `export -p` |
| 8 | `export a=1 >/dev/null; echo $a`; `x=1 export y; echo "[$x]"` | settings or redirections on 'export' | both `1`; both `[1]` | XCU 2.7, 2.9.1.2: any command may have them |
| 9 | `x=ls; type "$x" >/dev/null; echo $?`; `x=ls; hash "$x"; echo $?` | unsupported 'type' form; unsupported 'hash' form | both `0` | type: the operand *name*; hash: `hash [utility...]`: an operand is a word as any other. (What is rejected is the expansion: `type ls` and `hash ls` are taken) |
| 10 | `set a b; printf '<%s>' "${u-$@}"`; the same with `"${u-"$@"}"` | '$@' where it is not split (dash joins with IFS, bash with blanks) | both `<a><b>`, with `IFS=:` too: neither joins, so the message is false for this form | XCU 2.5.2, `@` within double-quotes, where "Field splitting (…) would be performed if the expansion were not within double-quotes": "the initial fields shall be retained as separate fields" |
| 11 | with `x` unset: `echo ${x:-~} \| wc -c`; `echo ${x:-{}`; `echo "${x:-a⏎b}"` | unsupported character in a ${...} word | both `14` (the home directory and a newline); `{`; `a⏎b` | XCU 2.6.2: "word shall be subjected to tilde expansion, parameter expansion, command substitution, arithmetic expansion, and quote removal"; for the matching `}` only "Any '}' escaped by a <backslash> or within a quoted string, and characters in embedded (…) expansions, shall not be examined" |
| 12 | `trap; echo ok`; `trap -p` | 'trap' without operands (it lists); unsupported 'trap' form | both `ok`; `-p`: bash lists, dash: "Illegal option -p" (new in POSIX.1-2024) | XCU 2.15 trap: "The trap command with no operands shall write to standard output a list of commands associated with each of a set of conditions" |
| 13 | `trap 'echo c' CHLD; echo ok`; `trap '' TSTP TTIN TTOU`; `trap : WINCH`; BUS, CONT, ILL, SEGV, SYS, TRAP, URG, VTALRM, XCPU, XFSZ | unsupported signal for 'trap' | both `ok` | trap: "a signal specified using a symbolic name, without the SIG prefix, as listed in the tables of signal names in the <signal.h> header" |
| 14 | `command -V ls >/dev/null; echo $?`; `command -- echo a`; `command -p -v ls`; `command -pv ls` | unsupported 'command' form; for the last two: 'command -p -v' (the default PATH differs between dash and bash) | both `0`; both `a`; the last two: dash `/usr/bin/ls`, bash `/bin/ls` | command: `command [-p][-v\|-V] command_name`; "shall conform to XBD 12.2"; -p: "Perform the command search using a default value for PATH that is guaranteed to find all of the standard utilities". The search is specified; the value of that PATH is the system's (`getconf PATH` prints `/bin:/usr/bin` here, which gives bash's answer) |
| 15 | `ulimit -a >/dev/null; echo $?` | unsupported 'ulimit' form | both `0` | ulimit: `ulimit [-H\|-S] -a` |
| 16 | `sleep 0 & wait %1; echo $?` | unsupported 'wait' argument | both `0` | wait, the operand *pid*: "A job ID (see XBD 3.182 Job ID)", on systems with the User Portability Utilities option of the standard (an optional part; both shells have it) |
| 17 | `</dev/null`; `<nonexistent; echo $?` | an input redirection without a command (bash: $(<file) reads the file) | both: status 0; a message, then `2` (dash) or `1` (bash) | XCU 2.9.1.3: "If a simple command has no command name (…), any redirections shall be performed in a subshell environment". Only inside `$( )` is it open (section 3) |
| 18 | `(cat <<E)⏎x⏎E` (the `)` stands on the line of the `<<E`, before the body) | here-document in a '(' or '$(' that ends on its line | both `x` | XCU 2.3: the lines "following the next NEWLINE token form the body"; the result is unspecified only "For "$(" and '`'" |
| 19 | ``x="`cat <<E⏎hi⏎E⏎`"; echo "$x"`` | here-document body not found (for backquotes that stand inside double quotes; without the quotes the text is taken) | both `hi` | XCU 2.3, rule 5: here-documents "nested within the substitution (…) shall be parsed according to the rules of 2.7.4" |
| 20 | `o=+; echo $(( 1 $o 2 ))`; `set 5; echo $(( $* + 1 ))` | bad arithmetic expression | both `3`; both `6` | XCU 2.6.4: "The shell shall expand all tokens in the expression for parameter expansion, command substitution, and quote removal. Next, the shell shall treat this as an arithmetic expression" |
| 21 | `eval 'alias x=y'; echo $?` | taken; when it runs ShellSpawn stops, status 248 ("'alias' in the text of eval or '.'") | both `0` | alias, eval: nothing excepts the text of `eval` |
| 22 | `ulimit -c 0; echo $?` | 'ulimit' that sets a limit (…: the option reflexive) | both `0` | ulimit: `[newlimit]`. Rejected unless the caller gives the parser's option `reflexive` (the variable `PROC_SHELLSPAWN_REFLEXIVE`): the limit would be set on the Perl process that runs the text, which is done only when the caller asks for it (decided 2026-12-18 (D12)) |
| 23 | `CDPATH=/; cd tmp && pwd` | assignment to 'CDPATH'; with `CDPATH` in the environment: cd while CDPATH has a value | dash `//tmp` twice, bash `/tmp` twice | cd, step 5: the search through `CDPATH`, which ShellSpawn's `cd` lacks |

### <a id="my-table-2"></a>2.2 Rare: seen in the probes and the random texts only (row 25 also in one corpus sample)

| # | Text | Message | The two shells | POSIX.1-2024 |
|---|---|---|---|---|
| 24 | `{(echo a); }`; `{</dev/null cat; echo b; }` | unexpected '{' | both `a`; both `b` | XCU 2.4: `{` is reserved as "The first word of a command"; XCU 2.3: an operator's first character ends the token before it |
| 25 | `"export" a=1; echo $a`; `e=export; $e a=1; echo "[$a]"` | 'export' without arguments, or quoted; the second is taken, and ShellSpawn stops when it runs, status 248 | both `1`; both `[1]` | XCU 2.9.1.1: the command name is the first field of the expanded word. Left open there is only how the arguments of the second text are expanded ("It is unspecified whether assignment context will be used if the command name would only become recognized as a declaration utility after word expansions"): `e=export; v='1 2'; $e a=$v; echo "[$a]"` prints `[1 2]` in dash, and a message and `[1]` in bash |
| 26 | `alias() { echo f; }; alias`; the same with `unalias` | function named 'alias' | both `f` | XCU 2.9.5: "not the name of a special built-in utility": `alias` and `unalias` are not special |
| 27 | `alias foo='if true; then echo y; fi'⏎foo` | alias 'foo' whose value starts with a keyword | both `y` | XCU 2.3.1: the value takes the word's place before the grammar reads it |
| 28 | `alias a,b='echo hi'; echo $?`; `alias a@='echo hi'` | unsupported 'alias' argument | both `0` | XBD 3.10: an alias name may have `!`, `%`, `,`, `-`, `@`, `_` |
| 29 | `alias q=ls; x=q; unalias "$x"; echo $?` | unsupported 'unalias' form | both `0` | unalias: `unalias alias-name...` |
| 30 | `x=1; unset -- x; echo "[$x]"`; `sleep 0 & wait -- $!; echo $?` | unsupported 'unset' argument; unsupported 'wait' argument | both `[]`; both `0` | unset: "The unset special built-in shall support XBD 12.2 Utility Syntax Guidelines" (guideline 10: the `--`); wait has no options, and XCU 1.4 has: such utilities "shall recognize "--" as a first argument to be discarded" |
| 31 | `cd /tmp; cd /; cd -L - >/dev/null; pwd` | unsupported cd form | both `/tmp` | cd, the operand `-`, with the option `-L` of the synopsis. (`cd -` without an option is taken) |
| 32 | `for i in 1 2; do echo $i; break 2>/dev/null; done`; the same with `x=1 break` | unsupported 'break' form | both `1` | XCU 2.7, 2.9.1.2 |
| 33 | `command exec 3>&1; echo a >&3`; `command alias x=y; echo $?` | unsupported 'command' form | both `a`; both `0` | command: any *command_name* |
| 34 | `exec cd /`; `exec command -v ls` | unsupported 'exec' form | both: "not found", 127 | XCU 2.15 exec: "the shell shall execute a non-built-in utility" of that name |
| 35 | `x=1 if`; `2>&1 fi -v`; `v=1 2>/dev/null }` | keyword 'if'; unexpected '}' | both: "if: not found", "fi: not found", nothing; each with the status 127 | XCU 2.10.2, rule 7b: after a setting or a redirection "the token WORD shall be returned" |
| 36 | `x[1] arg` | 'NAME[' as a command (bash reads an array) | both: "x[1]: not found", 127 | XCU 2.9.1.1: a word as any other, here one with a pattern, is the command name. (bash reads an array only with a `=`, as in `a[1]=x`; that rejection is permitted: section 3) |
| 37 | `LINENO=5; echo ok` | assignment to 'LINENO' | both `ok` | XCU 2.5.3: "If the user unsets or resets LINENO, the variable may lose its special meaning": the setting is allowed; only what `$LINENO` gives after it is open |

### <a id="my-table-3"></a>2.3 One of the two shells does otherwise than POSIX says (rows 38 to 43); rejected for the modules' own purpose (row 44)

| # | Text | Message | The two shells | POSIX.1-2024 |
|---|---|---|---|---|
| 38 | `echo a &>f; wait; echo "f has $(wc -c <f) bytes"` | '&>' (dash: '&', then a redirection; bash: both outputs) | dash: `a`, then `f has 0 bytes`; bash: `f has 2 bytes` | `echo a &`, then the command `>f` (XCU 2.9.3.1, 2.9.1.3): as dash |
| 39 | `echo x >/dev/tcp/localhost/1` | /dev/tcp or /dev/udp (bash opens a socket); the whole text, also with the option `defer` | dash: "cannot create /dev/tcp/localhost/1: Directory nonexistent", 2; bash: "connect: Connection refused", 1 | XCU 2.7.2: the file of that name is opened: as dash |
| 40 | `PPID=5; echo ok` | assignment to 'PPID' | dash `ok`; bash: "PPID: readonly variable", 127 | XCU 2.5.3 has nothing against it: "Set by the shell (…) during initialization of the shell" |
| 41 | `exec -- echo a` | unsupported 'exec' form | bash `a`; dash: "exec: --: not found", 127 | XCU 2.15, exec: "The exec special built-in shall support XBD 12.2 Utility Syntax Guidelines" (guideline 10: the `--`): as bash |
| 42 | `cat <<$(a)⏎x⏎$(a)` | here-document delimiter with '$(', an open '${' or a '$' before a quote (dash and bash read it differently) | bash `x`; dash: "Syntax error: "(" unexpected" | XCU 2.7.4: "The delimiter shall be the word itself"; the word holds the whole `$(a)` (XCU 2.3, rule 5): as bash |
| 43 | `coproc cat`; `enable -n echo; echo $?` | keyword 'coproc'; builtin 'enable' | dash: "not found", 127; bash: its own builtin | neither is a reserved word (XCU 2.4) nor in the table of names with unspecified results (XCU 2.9.1.4): a program of that name is looked for, as in dash |
| 44 | `-foo bar` | starts with - or +: sh would read it as options; the whole text | in a script file both look for a program: "-foo: not found", 127; as `sh -c '-foo bar'` both take the text for options, status 2 | by the grammar a command named `-foo`, as in the script file. The modules stand in the place of `sh -c TEXT` (what Perl's `system` runs for one string), where the text would be read as options: hence the rejection |

(23 + 14 + 7 = 44 rows. In rows 1 to 37 the two shells agree, except in rows 4 and 12, where dash 0.5.12 lacks a
form that is new in POSIX.1-2024, and in row 23. Two rows show a detail in which they differ beside the result
that they share: the value of `$-` in row 6, the status after the redirection that failed in row 17.)

## <a id="my-section-3"></a>3. Rejected, and POSIX.1-2024 permits it

- **Syntax errors by the grammar (XCU 2.10)**: a missing word or command; "unexpected" with an operator, a
  reserved word in a place where it is one (`fi`, `do`, `then`, `}`); an unterminated quote, `"`, backquote,
  `${` or `$'`; an empty subshell, group, condition or loop body; `! !`; `echo a | ! cat`; `for` without a
  name; a function body that is no compound command; `<(…)`; `<<<`; `<<` without a delimiter; `x >&2>f` (XCU
  2.10.1: digits right before a `<` or `>` are the number of a descriptor, "the token identifier IO_NUMBER shall
  result", and `>&` needs a word after it). In
  the corpus none of these messages is on a sample that `dash -n` takes.
- **Reserved words that a shell may have** (XCU 2.4: `[[`, `]]`, `function`, `namespace`, `select`, `time` "may
  be recognized as reserved words, in which case the results are unspecified"): `[[`, `function`, `select`.
- **`((` at the start of a command**, and `$((` that is no arithmetic (XCU 2.9.4.1: "A conforming application
  shall ensure that it separates the two leading '(' characters with white space"; XCU 2.6.3 the same for
  `$(` and `(`). `!(`: "The behavior of the reserved word ! immediately followed by the ( operator is
  unspecified" (XCU 2.9.2).
- **`{NAME}>file`** (XCU 2.7: "If this format is supported its behavior is implementation-defined").
  **`x+=1`, `a[1]=x`** (XCU 2.10.2, rule 7b: "it is implementation-defined whether the token WORD or
  ASSIGNMENT_WORD is returned").
- **Braces**, `{a,b}` and `{1..3}` where fields are split (XCU 2.6: a word with an unquoted `{`, then a `,` or
  a `..`, then a `}` "may be subject to an additional implementation-defined form of expansion"). By its letter
  that holds for a word such as `${x:+{a,b}}` too, which is rejected (as a character in a `${...}` word, row 11),
  though both shells print `{a,b}` for it.
- **`~+`, `~-`, `~root:x`** (XCU 2.6.1: "If these characters do not form a portable login name (…), the results
  are unspecified").
- **`$"…"`, `$[…]`** (XCU 2.6: a `$` before another character than those listed: "the result is unspecified").
  **`${x:0:1}`, `${x/a/b}`, `${!x}`**: forms that XCU 2.6.2 does not have. **`${#@}`, `${#*}`**: "the result of
  the expansion is unspecified". **`${1:=z}`**: "Only variables, not positional parameters or special
  parameters, can be assigned in this way".
- **Arithmetic**: `++` and `--` ("are not required"); `,`, `**`, `16#ff` (beyond the operators of XCU 1.1.2.1:
  "As an extension, the shell may recognize arithmetic expressions beyond those listed"); an expression that
  is none, as `$(( ))`, `$(( 08 ))`, `$(( "1" + 1 ))` ("If the expression is invalid (…) the expansion
  fails"; of the last: "a double-quote inside the expression is not treated specially", so it stays in the
  expression).
- **`$@` where no fields are split** (XCU 2.5.2: "In all other contexts the results of the expansion are
  unspecified"): as the word of `case` (`set a b; IFS=:; case "$@" in a:b) echo colon;; "a b") echo blank;;
  esac` prints `colon` in dash, `blank` in bash), in a redirection's target; in a setting's value and in a
  here-document it is taken, and stopped when it runs only with two or more parameters and an `IFS` that
  does not begin with a space (`set a b; IFS=:; x=$@; echo "$x"`: `a:b` in dash, `a b` in bash).
- **`$'…'`** (XCU 2.2.4): another escape, as `\u00e9` ("is unspecified"); more than two digits after `\x`; an
  octal value that "will not fit in a byte"; a byte of the value 0 (each "unspecified").
- **Here-documents**: `echo $(cat <<E)` with the `)` before the newline (XCU 2.3, rule 5: "the behavior is
  unspecified"); no line with the delimiter (XCU 2.7.4: "the shell should, but need not, treat this as a
  redirection error"); a backquote in the body of one inside backquotes (XCU 2.6.3: "undefined results
  occur"); `\"` in backquotes inside `"${…}"` or a here-document (``cat <<E⏎`echo \"a\"`⏎E`` prints `a` in
  dash and `"a"` in bash; XCU 2.2.3 and 2.7.4 do not say which).
- **`>&word`, `<&word`** with a word that is neither digits nor `-` (XCU 2.7.5: "If word evaluates to
  something else, the behavior is unspecified"); `>&10` (XCU 2.7: "all implementations shall support at least
  0 to 9").
- **`$(<file)`** (XCU 2.6.3: "If the commands string consists solely of redirections, the results are
  unspecified").
- **Names of commands**: the builtins that the parser rejects by their name and that are in the table of XCU
  2.9.1.4 ("If the command name
  matches the name of a utility listed in the following table, the results are unspecified"): `builtin`,
  `caller`, `chdir`, `compgen`, `complete`, `declare`, `dirs`, `disown`, `let`, `local`, `mapfile`, `popd`,
  `pushd`, `readarray`, `shopt`, `source`, `suspend`, `typeset`. A function named as a special builtin
  (XCU 2.9.5: "the application shall ensure (…) that it is not the name of a special built-in utility"), or
  `source`, `local`.
- **`local`**, every rejection of it; `unset` of a name that a function makes local.
- **Builtins, forms that the synopsis lacks or the text leaves open**: `exec -a`; `break 0`; `read` with
  another option than `-r`, `-d`, or without a name; `read -d ab` ("Otherwise, the behavior is
  unspecified"); `export` and `readonly` without arguments ("When no arguments are given, the results are
  unspecified"), with a word that is no name, with another option; `.` with two operands; `exit` and `return`
  with what is no unsigned decimal number, or above 255 ("the behavior is unspecified"); `getopts` with what
  is no name; `hash -d`; `jobs -r`; a signal's name with `SIG` in `kill` (kill: the names "without the SIG
  prefix"; `kill -s SIGCONT $$; echo $?` prints "invalid signal number or name" in dash and "SIGCONT: invalid
  signal specification" in `bash --posix`); `pwd -x`; `set -` ("If the first argument is '-', the results are
  unspecified"), `set -B`;
  `shift -1`; `times x`; `trap` with `SIGINT` ("Implementations may permit names with the SIG prefix (…) as
  an extension"), `ERR`, `DEBUG`, `-l`; `type -t`; `ulimit -u`; `umask -p`; `unalias` and `unset` without an
  operand; `unset a[1]`; `wait -n`; `test` with `<` or `>` among more than four arguments ("the results are
  unspecified").
- **A NUL character** (sh, INPUT FILES: the text "shall not contain the NUL character").

- **A read of `$PATH` while the environment has none** (rejected when the text is parsed, by the environment of
  that moment: "shell-set variable 'PATH'"). XCU 2.5.3 has "Variables shall be initialized from the environment",
  and lets a shell define variables "with other mechanisms provided as implementation extensions"; both shells
  give `PATH` a value of their own then, here the same (`env -u PATH dash -c 'echo "[$PATH]"'` and the same with
  `bash --posix` print `[/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin]`).

## <a id="my-section-4"></a>4. Wrong results found on the way

Known issues [X155](../pspawn-known-issues.md#my-x155) and [X156](../pspawn-known-issues.md#my-x156). Both are fixed: X155 on the day it was found, X156 with the change of [section 5](#my-section-5).

- (Fixed the same day.) `set 'a b' c; printf '<%s>' ${1+"$@"}; echo` printed `<a b c>` in ShellSpawn, and `<a b><c>` in both shells,
  as XCU 2.5.2 has it (`"$@"` in the word of an unquoted `${parameter+word}`: "the initial fields shall be
  retained as separate fields"). The same with `${1:+"$@"}`, with `${u-"$@"}` and `${u:-"$@"}` for an unset `u`,
  in the words of `for`, and for a function's arguments.
- (Fixed post-0.16, 2026-12-19: `wait` takes the job IDs `%N`, `%%`, `%+`, `%-`, written or from an expansion.)
  `j=%1; sleep 0 & wait $j; echo $?` printed `127` in ShellSpawn, and `0` in both shells: a job ID that an
  expansion gives was taken for an unknown process ID, where the written `wait %1` was rejected (row 16).

## <a id="my-section-5"></a>5. What became of each row (decided 2026-12-19 (D17))

The decision: a text whose result POSIX.1-2024 specifies is taken, and ShellSpawn does with it what the standard
says. The change is in the code since post-0.16 ([`Changes`](../../Changes), under post-0.16; the forms by kind:
[`large-subset-spec.md`](large-subset-spec.md#my-d17)).

- **Taken**: rows 1 to 21, 23 to 37 and 40 to 42. Their texts were run again by dash, `bash --posix` and ShellSpawn
  (184 texts): ShellSpawn gives what both shells give, or what one of them gives where the two differ. Where the
  result of a row differs between them: as bash in rows 4 and 12 (forms that dash 0.5.12 lacks), 14 (the path of
  `command -p`), 23, 41 and 42; as dash in row 40. The listings of `set -o` and `ulimit -a` and the trace of
  `set -x` are written as dash writes them.
- **Of row 3**, `set -m` stays rejected: it asks for job control, which ShellSpawn lacks. (`set +m` is taken, and
  does nothing.)
- **Of row 16**, the job IDs `%string` and `%?string` stay rejected: ShellSpawn lacks them. `%N`, `%%`, `%+` and
  `%-` are taken.
- **Row 22** (`ulimit` that sets a limit) is as before: rejected unless the caller gives the parser's option
  `reflexive` (decided 2026-12-18 (D12)).
- **Still rejected**: rows 38, 39, 43 and 44.
  - Row 38, `cmd &>file`: a text written for bash, which sends both outputs to the file; POSIX and dash run `cmd &`
    and then `>file`.
  - Row 39, a redirection to `/dev/tcp/...` or `/dev/udp/...`: a text written for bash, which opens a network
    connection.
  - Row 43, the command names `coproc` and `enable`: bash's own.
  - Row 44, a text that starts with `-` or `+`: the modules stand in the place of `sh -c TEXT`, which would read
    it as options.
