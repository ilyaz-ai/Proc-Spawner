# The match across environments, messages not compensated

*The branches.* Decision D7 (POSIX.1-2024 first) was made on the branch `posix-first`, which was merged into `main` on 2026-12-04. This document was written while the two were apart: "this branch" and "here", set against `main`, mean the code with D7, which is `main`'s since the merge; "on `main`" and "`main`'s runs of 2026-12-01" mean `main` before the merge, the code without D7.

*Not part of the analysis of [section 11 of `large-subset-environment.md`](large-subset-environment.md#my-section-11).*

[Section 11 of `large-subset-environment.md`](large-subset-environment.md#my-section-11) compares, for every snippet the large parser accepts, what dash, `bash --posix` and `Proc::ShellSpawn` (*ShellSpawn*) did, over every environment the snippet ran in. There, messages are not compared at all, wherever a redirection sends them, since each shell words them its own way. This page shows the same comparison with messages compared as in the releases up to 0.11: a message that went to standard output (`2>&1`) or into a file (`2>file`) counts as a difference. So the shells' own prefixes and wordings (`dash: 1: x: not found`, `bash: line 1: x: command not found`, `sh: x: not found`, ShellSpawn's) make differences, which rulings for messages then have to legalize.

## <a id="my-how-it-was-made"></a>How it was made

- The runs are those of section 11: the runs of 2026-12-02 on the branch `posix-first` (code label post-0.14, with X87 and X88 fixed, X89 in part and its second step, and decision D7, POSIX.1-2024 first; 40,465 snippets, 56 more than on `main`; with decision IN1: a recorded program logs what the snippet feeds it; in step 3 a stand-in for every program a snippet calls that is not on the runner's list, [X84](../pspawn-known-issues.md#my-x84)), over every environment a snippet ran in: the base run, step 2's setups, and step 3's base runs and setups.
- They are reported by [`tools/large-subset-matchreport.pl`](tools/large-subset-matchreport.pl) with `-raw`. The rulings for messages in its table of known differences, [`tools/large-subset-match-known.tsv`](tools/large-subset-match-known.tsv), apply only with `-raw`; without it messages are not compared.

## <a id="my-why-it-is-kept"></a>Why it is kept

It shows what leaving the messages out of the comparison (*compensating* them) changes. Against section 11:

- 11 snippets in which all three agree only when messages are left out: 38,534 agree here, 38,545 there. Here 8 of them are legalized by the ruling "messages" (each shell's own prefix and wording in a file or a pipe; the ruling legalizes 11 here in all), 3 by A5;
- 5 that are chance here, and legalized by A5 there;
- 1 (`test 2>&1 > cow`) that is not legalized here, and legalized by A5 there.

## <a id="my-the-words-and-the-columns"></a>The words and the columns

As in [section 11 of `large-subset-environment.md`](large-subset-environment.md#my-section-11), where they are defined in full:

- **≠coreutil**: in every environment where ShellSpawn differs from a shell, the snippet runs one of the six commands (`echo`, `printf`, `test`, `[`, `kill`, `pwd`: those the subset runs as programs, but `time`, `true` and `false`) with arguments for which coreutils differs from that shell's builtin, and ShellSpawn does what coreutils does.
- **¬coreutil**: the snippet runs none of the six commands.
- **rest**: it runs one of the six in some environment, but not in every environment where ShellSpawn differs in the way ≠coreutil says.
- *Legalized*: a ruling of the user allows the difference. *Chance*: a result expected to vary from run to run anyway (a race, process IDs, times, …). *Awaiting A12*: a proposed ruling, waiting for the user's decision ([`TODO`, A12](../../TODO.md#my-a12): `~` with `HOME` empty, where dash drops the word and bash gives an empty word); on this branch none: a ruling D7 decides it (XCU 2.6.1).
- *Timeout*: a shell ran out of the runner's time in every environment of the snippet. There is nothing to legalize, so tree 2 does not split that row; the column totals include it (157 + 1,687 + 87 = 1,931 = 13 + 1,918).
- The rulings (A5, G16, B2, Q2, A4, $0, rule E, builtin-vs-coreutils, the runner, R2, D7) are stated in section 11 of that document. Only this page has the ruling *messages*: a message in a file or a pipe, worded with each shell's own prefix, is not a difference; *A5 + messages* is one snippet's record that names both at once.

## <a id="my-tree-1"></a>Tree 1

```
40,465  all snippets the parser accepts; each run by dash, bash and ShellSpawn
│
│                                                             ≠coreutil  ¬coreutil  rest
├── 38,534  ShellSpawn = dash = bash, in every environment¹
├──     13  timeout                                                   0         11     2
├──      6  dash = bash; ShellSpawn ≠ them                            1          5     0
└──  1,912  dash ≠ bash, in some or all environments
     ├── 1,253  ShellSpawn = dash                                    14      1,197    42
     ├──   440  ShellSpawn = bash                                   132        294    14
     ├──   154  ShellSpawn ≠ dash, ShellSpawn ≠ bash                  9        126    19
     └──    65  depends on the environment                            1         54    10
                ├── 43  ShellSpawn = dash in some, = bash in others         0         37     6
                ├── 15  ShellSpawn = dash in some, ≠ both in others         0         11     4
                ├── 4  ShellSpawn = bash in some, ≠ both in others         1          3     0
                └── 3  ShellSpawn = dash, = bash, ≠ both, by environment         0          3     0
                                                              ─────────  ─────────  ────
                                                                    157      1,687    87
```

¹ The runner did not record which of the six commands these snippets run (it records them only for snippets where ShellSpawn differs from a shell): nothing in them needs a reason, so they have no column counts.

## <a id="my-tree-2"></a>Tree 2

```
40,465  all snippets the parser accepts; each run by dash, bash and ShellSpawn
│
│                                                             ≠coreutil  ¬coreutil  rest
├── 38,534  ShellSpawn = dash = bash, in every environment¹
├──     13  timeout                                                   0         11     2
├──      6  dash = bash; ShellSpawn ≠ them                            1          5     0
│           ├── 4  legalized by rulings²                              1          3     0
│           ├── 1  chance                                             0          1     0
│           └── 1  not legalized (1 already in TODO)                  0          1     0
└──  1,912  dash ≠ bash, in some or all environments
     ├── 1,253  ShellSpawn = dash                                    14      1,197    42
     │          ├── 1,250  legalized by rulings³                     14      1,194    42
     │          └──     3  chance                                     0          3     0
     ├──   440  ShellSpawn = bash                                   132        294    14
     │          ├── 432  legalized by rulings⁴                      132        291     9
     │          ├──   2  chance                                       0          0     2
     │          └──   6  not legalized                                0          3     3
     ├──   154  ShellSpawn ≠ dash, ShellSpawn ≠ bash                  9        126    19
     │          ├── 113  legalized by rulings⁵                        9         90    14
     │          ├──  40  chance                                       0         36     4
     │          └──   1  not legalized                                0          0     1
     └──    65  depends on the environment                            1         54    10
                ├── 43  ShellSpawn = dash in some, = bash in others         0         37     6
                │      ├── 42  legalized by rulings⁶                  0         36     6
                │      └──  1  chance                                 0          1     0
                ├── 15  ShellSpawn = dash in some, ≠ both in others         0         11     4
                │      ├── 10  legalized by rulings⁷                  0          6     4
                │      └──  5  chance                                 0          5     0
                ├── 4  ShellSpawn = bash in some, ≠ both in others         1          3     0
                │      ├── 3  legalized by rulings⁸                   1          2     0
                │      └── 1  chance                                  0          1     0
                └── 3  ShellSpawn = dash, = bash, ≠ both, by environment         0          3     0
                          legalized by rulings⁹
                                                              ─────────  ─────────  ────
                                                                    157      1,687    87
```

¹ As above.
² D7 2, A4 1, Q2 1.
³ A5 1,249, D7 11.
⁴ G16 230, builtin-vs-coreutils 132, D7 91, B2 32, rule E 12, R3 (2026-12-03) 1.
⁵ B2 37, $0 36, A4 17, builtin-vs-coreutils 8, messages 8, A5 4, D7 1, Q2 1, the runner 1.
⁶ A5 41, R3 (2026-12-03) 30, builtin-vs-coreutils 6, D7 3, rule E 3, G16 2.
⁷ A5 6, D7 3, messages 3, R2 (2026-12-01) 2, A5 + messages 1, D7 and A5 1.
⁸ $0 2, builtin-vs-coreutils 1.
⁹ $0 3, A5 3.

In each footnote a snippet counts once under every ruling its record names (a record that names "A5, and messages …" as one rule counts under "A5 + messages" only), so a footnote may add up to more than its row (⁴: 498 for 432 snippets).

## <a id="my-the-totals"></a>The totals

ShellSpawn differs from at least one shell in 1,918 = 6 + 1,912 snippets (6 where dash = bash, 1,912 where dash ≠ bash). They fall into three groups, 1,857 + 53 + 8 = 1,918 (the fourth of `main`, awaiting A12, is empty here):

- legalized by rulings: 1,857;
- chance: 53;
- not legalized: 8 (the 7 of section 11, and `test 2>&1 > cow`).

(`main`'s runs of 2026-12-01: 1,884 = 1,724 + 66 + 52 + 42 of 40,409. The runs of 2026-11-22, counted with [X87](../pspawn-known-issues.md#my-x87) fixed, as section 11: 1,813 = 1,658 + 66 + 48 + 41; before that fix: 1,638, 88, 48 and 39.)

The rulings, by how many snippets' records name each, whatever the snippet's group (as in section 11). A snippet may need more than one ruling, so these counts add up to more than 1,857. Three count snippets outside the legalized group too: A5 1,309 = 1,303 legalized + 5 chance + 1 not legalized; builtin-vs-coreutils 148 = 147 + 1 chance (`echo $(date) "1" | tee -a log.csv`, a race); rule E 16 = 15 + 1 not legalized. (On `main`, its runs of 2026-12-01, since R3: A5 1,310 = 1,302 + 2 awaiting A12 + 5 chance + 1 not legalized; G16 232 = 166 + 66 awaiting A12.) (On 2026-11-17 also builtin-vs-coreutils, 128 = 127 + 1 chance: `echo $(date) "0" | tee -a log.csv`, legalized now, section 11.) What each ruling says: [section 11 of `large-subset-environment.md`](large-subset-environment.md#my-section-11).

| Ruling | Snippets |
|---|---|
| A5 | 1,309 |
| G16 | 232 |
| builtin-vs-coreutils | 148 |
| D7 | 111 |
| B2 | 69 |
| $0 | 41 |
| R3 (2026-12-03) | 31 |
| A4 | 18 |
| rule E | 16 |
| messages | 11 |
| R2 (2026-12-01) | 2 |
| Q2 | 2 |
| A5 + messages | 1 |
| D7 and A5 | 1 |
| the runner | 1 |
