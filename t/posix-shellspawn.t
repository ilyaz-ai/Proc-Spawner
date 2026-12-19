# Proc::ShellSpawn where POSIX.1-2024 specifies what dash, bash --posix or an older ruling did otherwise (D7: POSIX first).
# Each string goes to t/try.pl in a file (TRY_FILE), as in t/programs.t, and runs in a fresh directory of its own; its
# output (stdout and stderr) and status are compared.  Each test names its item and the POSIX section.
use strict; use warnings;
use Test::More; use File::Temp 'tempdir'; use Cwd qw(abs_path getcwd);
my $try = abs_path('t/try.pl'); my $top = getcwd(); my $WIN = $^O eq 'MSWin32';
my $dir = tempdir(CLEANUP => 1); my $n = 0;
sub fresh { my $d = "$dir/" . ++$n; mkdir $d or die "$d: $!"; $d }
sub run_sh {   # TEXT in the directory D (a fresh one if not given), %ENV with ENV's changes: "OUTPUT|STATUS"
  my ($s, %o) = @_; my $d = $o{dir} // fresh(); my $f = "$dir/cmd$n"; open my $h, '>:raw', $f or die "$f: $!"; print $h $s; close $h;
  local %ENV = %ENV; $ENV{$_} = $o{env}{$_} for keys %{$o{env} // {}};
  local $ENV{TRY_FILE} = $f; chdir $d or die "$d: $!";
  my $got = `"$^X" "$try" 2>&1`; my $st = $? >> 8; chdir $top or die; "$got|$st" }
sub is_sh { my ($s, $want, $name, %o) = @_; is run_sh($s, %o), $want, "$name: " . ($s =~ s/\n/|/gr) }
sub touch { my $f = shift; open my $h, '>', $f or die "$f: $!"; print $h @_; close $h }

# K1: cd (logically) through dot-dot: the component before it must be a directory
{ my $d = fresh(); mkdir "$d/d"; touch("$d/f");
  is_sh('cd nosuch/..; echo "st=$?"', "sh: cd: can't cd to nosuch/..\nst=2\n|0", 'K1 (XCU cd 8.b.i)', dir => $d);
  is_sh('cd f/..; echo "st=$?"', "sh: cd: can't cd to f/..\nst=2\n|0", 'K1 (XCU cd 8.b.i)', dir => $d);
  is_sh('cd d/../d/./ && echo "${PWD##*/}"', "d\n|0", 'K1 (XCU cd 8.b.i, 8.a)', dir => $d) }

# K2, item 9: a file on PATH that is not executable, or a directory, is not found (127), also by exec
SKIP: { skip 'no execute bit on Windows', 2 if $WIN;
  my $d = fresh(); mkdir "$d/d"; touch("$d/d/prog", "echo hi\n"); chmod 0644, "$d/d/prog";
  is_sh('PATH=$PWD/d:$PATH; prog; echo "st=$?"; (exec prog); echo "st=$?"',
        "sh: prog: Permission denied\nst=127\nsh: exec: prog: Permission denied\nst=127\n|0", 'K2 (XCU 2.9.1.4 1.e.ii; 2.9.1.6 1.b; XBD 8.3 PATH)', dir => $d);
  $d = fresh(); mkdir "$d/d"; mkdir "$d/d/prog";
  is_sh('PATH=$PWD/d:$PATH; prog; echo "st=$?"; (exec prog); echo "st=$?"',
        "sh: prog: Permission denied\nst=127\nsh: exec: prog: Permission denied\nst=127\n|0", 'item 9 (XCU 2.9.1.6 1.b; XBD 8.3 PATH)', dir => $d) }

# item 1: the words first, then the redirections, then the settings; with a special builtin or no command name the
# settings may come before the redirections (kept so); with no command name the settings are made in the shell
is_sh('x=$(echo a >&2) true $(echo b >&2) >$(echo c >&2)/dev/null', "b\nc\na\n|0", 'item 1 (XCU 2.9.1.1 steps 2, 3, 4)');
is_sh('f() { :; }; x=$(echo a >&2) f $(echo b >&2) >$(echo c >&2)/dev/null', "b\nc\na\n|0", 'item 1 (XCU 2.9.1.1), a function');
is_sh('x=$(echo a >&2) : $(echo b >&2) >$(echo c >&2)/dev/null', "b\na\nc\n|0", 'item 1 (XCU 2.9.1.1: 3 and 4 may be reversed), a special builtin');
is_sh('x=$(echo a >&2)$(echo A) $(echo b >&2) >$(echo c >&2)/dev/null; echo "x=$x"', "b\na\nc\nx=A\n|0", 'item 1 (XCU 2.9.1.1, 2.9.1.2), no command name');
is_sh('e=; x=1 $e; echo "x=$x $?"; y=1 $(exit 3); echo "y=$y $?"', "x=1 0\ny=1 3\n|0", 'item 1 (XCU 2.9.1.2, 2.9.1.3), no command name');

# item 2: a setting of a readonly variable before any command is a variable assignment error: the shell exits
is_sh('readonly r=1; r=2 true; echo no', "sh: r: is read only\n|2", 'item 2 (XCU 2.9.1.2; 2.8.1)');
is_sh('readonly r=1; (r=2 true; echo no); echo "st=$?"', "sh: r: is read only\nst=2\n|0", 'item 2 (XCU 2.9.1.2; 2.8.1), in a subshell');
is_sh('readonly r=1; r=2 true 2>/dev/null; echo no', "|2", 'item 2 (XCU 2.9.1.2; 2.8.1), the message through the redirections');
is_sh('readonly r=1; e=; r=2 $e; echo no', "sh: r: is read only\n|2", 'item 2 (XCU 2.9.1.2; 2.8.1), no command name');

# item 3: set -e does not apply to a compound command (not a subshell) whose status came from a failure while -e was ignored
for (['{ false && true; }; echo x1', "x1\n|0"], ['if true; then false && true; fi; echo x2', "x2\n|0"],
     ['for i in 1; do false && true; done; echo x3', "x3\n|0"], ['case a in a) false && true;; esac; echo x4', "x4\n|0"],
     ['i=0; while [ $i -lt 1 ]; do i=1; false && true; done; echo x5', "x5\n|0"], ['{ ! true; }; echo x6', "x6\n|0"],
     ['{ { false || ! true; }; }; echo x7', "x7\n|0"], ['(false && true); echo no', "|1"], ['f() { false && true; }; f; echo no', "|1"],
     ['{ false && true; false; }; echo no', "|1"], ['true | { false && true; }; echo no', "|1"],
     ['false && true; { :; } >nosuchdir/x; echo no', "sh: cannot create nosuchdir/x: Directory nonexistent\n|2"]) {
  is_sh("set -e; $_->[0]", $_->[1], 'item 3 (XCU set -e)') }

# item 4: set -u: $! with no background job, a name in $(( )) (not one only assigned, nor one in a side not taken)
is_sh('set -u; echo "[$!]"; echo no', "sh: !: parameter not set\n|2", 'item 4 (XCU set -u; 2.5.2 !)');
is_sh('set -u; echo $((x + 1)); echo no', "sh: x: parameter not set\n|2", 'item 4 (XCU set -u; 2.6.4)');
is_sh('set -u; echo $(($x + 1)); echo no', "sh: x: parameter not set\n|2", 'item 4 (XCU set -u; 2.6.4), $x (the command no longer runs)');
is_sh('set -u; echo $((x += 1)); echo no', "sh: x: parameter not set\n|2", 'item 4 (XCU set -u; 2.6.4), x op=');
is_sh('set -u; echo $((1 || x)) $((0 ? x : 2)) $((x = 3)) $x', "1 2 3 3\n|0", 'item 4 (XCU set -u; 2.6.4), not read');

# item 5: a variable whose value is a constant (hexadecimal, octal) has that value in $(( )), as $(($x))
is_sh('x=0x10; y=010; z=-0x1f; w=" +011 "; echo $((x)) $(($x)) $((y)) $(($y)) $((z)) $(($z)) $((w)) $((x *= 2)) $x',
      "16 16 8 8 -31 -31 9 32 32\n|0", 'item 5 (XCU 2.6.4)');
is_sh('x=09; echo $((x)); echo no', qq{sh: arithmetic expression: x: not a number: "x"\n|2}, 'item 5 (XCU 2.6.4: not recognized)');
is_sh('x=08; echo $(($x + 1)); echo no', qq{sh: arithmetic expression: syntax error: "\$x + 1"\n|2}, 'item 5 (XCU 2.6.4: 08 is no constant)');

# X101: $(( ))'s bitwise operators ~ & | ^ act on the integers, also those of decimal constants and of variables (they took
# their text as strings: $((12 & 10)) gave 10, $((~5)) a byte) [XCU 2.6.4: C's operators on signed long]
is_sh('x=12; echo $((12 & 10)) $((12 | 3)) $((12 ^ 10)) $((~5)) $((x & 10)) $((-(~5))) $((x ^= 5)) $x $((x |= 0x10)) $((~0))',
      "8 15 6 -6 8 6 9 9 25 -1\n|0", 'X101 (XCU 2.6.4), as dash and bash');

# item 6: an expansion error in a here-document ends the shell, as any expansion error (X50 before: the redirection failed)
is_sh("set -u; read v <<E\n\$x\nE\necho no", "sh: x: parameter not set\n|2", 'item 6 (XCU 2.8.1; set -u)');
is_sh("(read v <<E\n\${x:?boom}\nE\necho no); echo \"st=\$?\"", "sh: x: boom\nst=2\n|0", 'item 6 (XCU 2.8.1; 2.6.2 ?), in a subshell');
is_sh("read v 2>/dev/null <<E\n\$((1/0))\nE\necho no", "|2", 'item 6 (XCU 2.8.1; 2.6.4), the message through the redirections before');

# item 7: "$@" with no parameters gives one empty field when a part of the word outside its double-quotes is a quoted null
is_sh(q{set -- "$@"''; echo $#; set --; set -- "$@"""; echo $#; set --; set -- "$x""$@"; echo $#; set --; set -- "$@"; echo $#; set -- "$@""$@"; echo $#},
      "1\n1\n1\n0\n0\n|0", 'item 7 (XCU 2.5.2 @)');
is_sh(q{for i in "$@"''; do echo "[$i]"; done; set -- $x"$@"; echo $#}, "[]\n0\n|0", 'item 7 (XCU 2.5.2 @: an unquoted empty part is no quoted null)');
is_sh(q{set -- ''"$@"; echo $#}, "1\n|0", 'item 7 (XCU 2.5.2 @), a quoted null before (the parser keeps it apart since D7)');

# item 10, item 11: cd with an empty operand fails; cd -e (from an expansion: the literal form is outside the subset)
is_sh('cd ""; echo "st=$?"; x=; cd "$x"; echo "st=$?"', "sh: cd: null directory\nst=1\nsh: cd: null directory\nst=1\n|0", 'item 10 (XCU cd OPERANDS)');
{ my $d = fresh(); mkdir "$d/d";
  is_sh('x="-P -e"; cd $x d; echo "st=$? ${PWD##*/}"; x=-eL; cd $x ..; x=-Le; cd $x d; echo "st=$? ${PWD##*/}"', "st=0 d\nst=0 d\n|0", 'item 11 (XCU cd OPTIONS; XBD 12.2)', dir => $d);
  is_sh('x=-ex; cd $x d; echo "st=$?"', "sh: cd: Illegal option -x\nst=2\n|0", 'item 11 (XCU cd OPTIONS)', dir => $d) }

# item 12: cd with OLDPWD or PWD readonly fails as a regular builtin: a message, status 2 (as dash), the shell goes on
{ my $d = fresh(); mkdir "$d/d"; touch("$d/d/inside");
  is_sh('readonly OLDPWD; cd d; echo "st=$?"; test -f inside || echo stayed', "sh: cd: OLDPWD: is read only\nst=2\nstayed\n|0", 'item 12 (XBD 8.1; XCU 2.15)', dir => $d);
  is_sh('readonly PWD; cd d; echo "st=$?"; test -f inside && echo moved; case $PWD in */d) echo changed;; *) echo kept;; esac',
        "sh: cd: PWD: is read only\nst=2\nmoved\nkept\n|0", 'item 12 (XBD 8.1; XCU 2.15)', dir => $d);
  is_sh('readonly PWD; (cd d; echo "in=$?"); echo "st=$?"', "sh: cd: PWD: is read only\nin=2\nst=0\n|0", 'item 12 (XBD 8.1; XCU 2.15), in a subshell', dir => $d) }

# item 13: read's -- and -d DELIM (from expansions: the parser takes -r and -p only); a readonly name: the ones before it set
is_sh('x=--; echo "a b" | { read $x v w; echo "st=$? [$v] [$w]"; }', "st=0 [a] [b]\n|0", 'item 13 (XCU read OPTIONS; XBD 12.2 G10)');
is_sh('x="-d :"; printf "a b:c" | { read $x v w; echo "st=$? [$v] [$w]"; }', "st=0 [a] [b]\n|0", 'item 13 (XCU read -d)');
is_sh(q{x=-rd:; printf 'a\\\\b:c' | { read $x v; echo "st=$? [$v]"; }}, "st=0 [a\\b]\n|0", 'item 13 (XCU read -d; XBD 12.2 G5)');
is_sh(q{x="-d :"; printf 'a\\\\:b\\\\\nc:d' | { read $x v; echo "st=$? [$v]"; }}, "st=0 [a:bc]\n|0", 'item 13 (XCU read -d: a backslash before DELIM, newline)');
is_sh(q{x="-d :"; printf 'a b\nc:d' | { read $x v w; echo "st=$? [$v] [$w]"; }}, "st=0 [a] [b\nc]\n|0", 'item 13 (XCU read -d: a newline is an IFS blank)');
is_sh(q{x=-d; y=; printf 'a b\0c' | { read $x "$y" v; echo "st=$? [$v]"; }}, "st=0 [a b]\n|0", 'item 13 (XCU read -d: the null string is NUL)');
is_sh(q{x="-d ab"; read $x v </dev/null; echo no}, "Proc::ShellSubset::Large: 'read -d' with a delimiter of more than one byte is not supported\n|248",
      'item 13 (XCU read -d: unspecified: A4)');
is_sh('readonly w; echo "a b c" | { read u w v; echo "st=$? [$u] [$v]"; }', "sh: read: w: is read only\nst=2 [a] []\n|0", 'item 13 (XCU read: names before the error set)');

# item 14: exit with no operand ending a trap action: $? from before the action (not in a subshell of it)
is_sh('trap "false; exit" EXIT; true', "|0", 'item 14 (XCU exit)');
is_sh(q{trap 'false; (exit); echo "sub=$?"; exit' EXIT; (exit 5)}, "sub=1\n|5", 'item 14 (XCU exit: a subshell ends no trap action)');
is_sh(q{f() { false; exit; }; trap f EXIT; (exit 4)}, "|4", 'item 14 (XCU exit: in a function the action calls)');

# item 15: PWD from the environment only if absolute, the current directory, and without . or .. components
{ my $d = fresh(); my $phys = do { chdir $d or die; my $p = getcwd(); chdir $top or die; $p };
  is run_sh('echo "$PWD"', dir => $d, env => { PWD => "$d/." }), "$phys\n|0", 'item 15 (XCU 2.5.3 PWD): a . component';
  is run_sh('echo "$PWD"', dir => $d, env => { PWD => "$d/../$n" }), "$phys\n|0", 'item 15 (XCU 2.5.3 PWD): a .. component';
  is run_sh('echo "$PWD"', dir => $d, env => { PWD => $d }), "$d\n|0", 'item 15 (XCU 2.5.3 PWD): taken' }

# item 17: set -C: the existence check and the creation are one step (O_EXCL): a dangling symbolic link is not followed
{ my $d = fresh();
  is_sh('set -C; echo a > f; echo b > f; echo "st=$?"; echo c >| f; read v < f; echo "$v"; echo d > /dev/null; echo "st=$?"',
        "sh: cannot create f: File exists\nst=2\nc\nst=0\n|0", 'item 17 (XCU 2.7.2; set -C)', dir => $d);
  SKIP: { skip 'no symbolic links here', 1 unless eval { symlink 'target', "$d/l" };
    is_sh('set -C; echo a > l; echo "st=$?"; test -e target || echo no-target', "sh: cannot create l: File exists\nst=2\nno-target\n|0",
          'item 17 (XCU 2.7.2: atomic, as O_CREAT|O_EXCL)', dir => $d) } }

# item 18: sh as Perl (SH1): a command_file not found is 127; the options of set, also with +, and -o, +o
{ my %e = (env => { PROC_SHELLSPAWN_SH => 'perl' });
  like run_sh('sh nosuch; echo "st=$?"', %e), qr/\Ash: 0: cannot open nosuch: [^\n]*\nst=127\n\|0\z/, 'item 18 (XCU sh EXIT STATUS 127)';
  is_sh(q{sh +e -c 'echo "hi $#"' n a b; sh -o errexit -c 'false; echo no'; echo "st=$?"; sh -e +o errexit -c 'false; echo yes'},
        "hi 2\nst=1\nyes\n|0", 'item 18 (XCU sh OPTIONS; set)', %e);
  is_sh(q{sh -o nounset -c 'echo $u'; echo "st=$?"; sh -C +C -c 'echo a > f; echo b > f; read v < f; echo "$v"'}, "sh: u: parameter not set\nst=2\nb\n|0",
        'item 18 (XCU sh OPTIONS; set -u, -C)', %e);
  is_sh(q{sh -v -c 'echo hi'; echo "st=$?"; sh +o monitor -c 'echo hi'; echo "st=$?"},
        "Proc::ShellSubset::Large: 'sh -v' is not supported\nst=248\nProc::ShellSubset::Large: 'sh +o monitor' is not supported\nst=248\n|0",
        'item 18 (XCU sh OPTIONS: what the subset lacks: A4)', %e);
  is_sh(q{sh -x -c 'echo hi' 2>&1; echo "st=$?"; sh -x +o xtrace -c 'echo ho'; sh -n -c 'echo no'; echo "st=$?"; sh -ho pipefail -c 'false | true; echo $?'},
        "+ echo hi\nhi\nst=0\nho\nst=0\n1\n|0", 'item 18 (XCU sh OPTIONS: -x, -n, -h, -o pipefail, as set takes them)', %e);
  is_sh(q{sh -o bogus -c 'echo hi'; echo "st=$?"}, "sh: Illegal option -o bogus\nst=2\n|0", 'item 18 (XCU sh OPTIONS: an unknown name)', %e) }

# H: the remembered paths of commands (hash) are cleared when PATH changes: assigned (even to its value), unset
SKIP: { skip 'no ls on PATH', 4 unless grep -x "$_/ls", split /:/, $ENV{PATH} // '';
  is_sh('hash ls; PATH=/nonexistent; hash; echo "[end]"', "[end]\n|0", 'H (XCU hash; 2.9.1.4 1.e.i)');
  is_sh('hash ls; PATH=$PATH; hash; echo "[end]"', "[end]\n|0", 'H (XCU hash; 2.9.1.4 1.e.i: an assignment)');
  is_sh('hash ls; unset PATH; hash; echo "[end]"', "[end]\n|0", 'H (XCU hash: unset)');
  is_sh('hash ls; p=$(hash); (unset PATH; hash; echo "[in]"); [ "$(hash)" = "$p" ] && echo kept', "[in]\nkept\n|0", 'H (XCU hash: a subshell its own)') }

# item 19: exit, break and continue run by command: their errors do not end the shell (XCU 2.8.1, note 1: "If it is executed via
# the command utility, the shell shall not exit"); run directly, they still do (the table: "Special built-in utility error")
is_sh('c=exit; command $c x; echo "after $?"', "sh: exit: Illegal number: x\nafter 2\n|0", 'item 19 (XCU 2.8.1 note 1), exit');
is_sh('c=break; for i in 1 2; do command $c 0; echo "in $i $?"; done; echo after', "sh: break: Illegal number: 0\nin 1 2\nsh: break: Illegal number: 0\nin 2 2\nafter\n|0",
      'item 19 (XCU 2.8.1 note 1), break');
is_sh('c=continue; for i in 1; do command $c x; echo "in $?"; done; echo after', "sh: continue: Illegal number: x\nin 2\nafter\n|0",
      'item 19 (XCU 2.8.1 note 1), continue');
is_sh('c=exit; command $c 3; echo no', "|3", 'item 19 (XCU 2.8.1 note 1: no error, exit runs)');
is_sh('c=break; for i in 1 2; do echo "i$i"; command $c; done; echo "after $?"', "i1\nafter 0\n|0", 'item 19 (XCU 2.8.1 note 1: no error, break runs)');
is_sh('c=exit; $c x; echo no', "sh: exit: Illegal number: x\n|2", 'item 19 (XCU 2.8.1: run directly, the shell exits), exit');
is_sh('c=break; for i in 1; do $c 0; echo no; done; echo no', "sh: break: Illegal number: 0\n|2", 'item 19 (XCU 2.8.1: run directly, the shell exits), break');

# item 20: characters, not bytes, where the shell's LC_CTYPE (LC_ALL, else LC_CTYPE, else LANG, as its variables have them
# now) names UTF-8: ${#x} (XCU 2.6.2 "the length in characters"), the patterns of case and of ${x#p} and its like (XCU 2.14.1
# "?: A <question-mark> is a pattern that shall match any character"; a bracket expression: one character) and pathname
# expansion (XCU 2.14.3); a byte outside any UTF-8 sequence is a character of its own.  The matches come in the order of
# LC_COLLATE (XCU 2.14.3 "sorted according to the collating sequence in effect in the current locale").  What bash --posix
# 5.2 did in C.utf8 and en_US.UTF-8 on 2026-12-04 (dash 0.5.12 counts bytes in every locale; dash 0.5.13.6 counts characters).  The locale is known by its name,
# so C.UTF-8 need not be installed for these; the order needs a locale that is.
{ my %u = (env => { LC_ALL => 'C.UTF-8' }); my $w = 'item 20 (XCU 2.6.2; 2.14.1; 2.14.3)';
  my ($e, $ya, $ni, $hon, $go) = ("\xc3\xa9", "\xd1\x8f", "\xe6\x97\xa5", "\xe6\x9c\xac", "\xe8\xaa\x9e");   # é я 日 本 語
  is_sh("x=h${e}llo; echo \${#x}", "5\n|0", "$w, the length", %u);
  is_sh("x=$ni$hon$go; echo \${#x} \${x#?} \${x%?} \${x##*$hon} \${x%%$hon*}", "3 $hon$go $ni$hon $go $ni\n|0", "$w, the length and the trimming", %u);
  is_sh("x=a${e}b; echo \${x#a?} \${x%?b} \${x#*$e} \${x%$e*}; y=$e$e; echo \${y#[$e]} \${y%%[$e]*}X", "b a b a\n$e X\n|0", "$w, the trimming", %u);
  is_sh(q{x=$(printf 'a\377b'); echo ${#x}; y=$(printf '\303'); echo ${#y}; case $y in ?) echo one;; *) echo other;; esac}, "3\n1\none\n|0",
        "$w, a byte of no character is one character", %u);
  is_sh("case $e in ?) echo one;; ??) echo two;; esac; case $e in [[:alpha:]]) echo alpha;; *) echo not;; esac", "one\nalpha\n|0", "$w, case: ? and a class", %u);
  is_sh("case $e in [\xc3\xa0-\xc3\xbc]) echo range;; *) echo no;; esac; case $e in [!a]) echo neg;; *) echo no;; esac; case $e$e in [$e]?) echo set;; *) echo no;; esac",
        "range\nneg\nset\n|0", "$w, case: bracket expressions", %u);
  is_sh("x=h${e}llo; echo \${#x}; LC_ALL=C; echo \${#x}; case $e in ?) echo one;; ??) echo two;; esac", "5\n6\ntwo\n|0", "$w, LC_ALL=C in the script: bytes again", %u);
  is_sh("x=h${e}llo; echo \${#x}; LC_CTYPE=C.UTF-8; echo \${#x}; LC_ALL=C; echo \${#x}; LC_ALL=; LANG=xx_XX.utf8 LC_CTYPE=; echo \${#x}", "6\n5\n6\n5\n|0",
        "$w, LC_ALL, then LC_CTYPE, then LANG (an empty value: not set)", env => { LC_ALL => '', LC_CTYPE => '', LANG => 'C' });
  # IFS: each of its characters is a delimiter (XCU 2.6.5 "each character in the IFS"), "$*" joins with the first one (XCU
  # 2.5.2 "the first character of the IFS variable"), read splits as field splitting does (XCU read).  As bash, but for a
  # blank next to such a delimiter and a backslash before it in read's input, where bash 5.2.21 takes the character apart
  # (X111); there the same as with a delimiter of one byte
  is_sh("IFS=$e; x=a${e}b$e${e}c; set -- \$x; echo \"\$#|\$1|\$2|\$3|\$4\"; IFS=:$e; y=a:b${e}c\xc3\xa8d; echo \$y", "4|a|b||c\na b c\xc3\xa8d\n|0", "$w, field splitting at an IFS character of two bytes", %u);
  is_sh("IFS='$e '; x='a $e b  c $e'; set -- \$x; echo \"\$#|\$1|\$2|\$3\"", "3|a|b|c\n|0", "$w, field splitting: IFS blanks around such a character belong to the delimiter", %u);
  is_sh("set -- a b c; IFS=$e:; echo \"\$*\"; x=\"\$*\"; echo \${#x}", "a${e}b${e}c\n5\n|0", "$w, \"\$*\" joined by the first character of IFS", %u);
  is_sh("x=a${e}b${e}c; IFS=$e; set -- \$x; echo \$#; LC_ALL=C; set -- \$x; echo \$#", "3\n5\n|0", "$w, field splitting in the C locale: each byte of IFS", %u);
  is_sh("printf 'x${e}y${e}z\\n' | { IFS=$e read a b; echo \"\$a|\$b\"; }; printf 'x${e}y$e\\n' | { IFS=$e read a b; echo \"\$a|\$b\"; }; printf 'x $e y\\n' | { IFS='$e ' read -r a b c; echo \"\$a|\$b|\$c\"; }",
        "x|y${e}z\nx|y\nx|y|\n|0", "$w, read: IFS", %u);
  is_sh("printf 'x\\\\${e}y${e}z\\n' | { IFS=$e read a b; echo \"\$a|\$b\"; }", "x${e}y|z\n|0", "$w, read: a backslash protects the whole character", %u);
  SKIP: { skip 'file names of other bytes: not on Windows', 6 if $WIN;
    my $d = fresh(); touch("$d/$_") for 'a', 'ab', 'zz', $ya, "${ya}a", $ni; mkdir "$d/d1"; touch("$d/d1/$ya"); touch("$d/d1/yy");
    is_sh('echo ?; echo ??; echo ?a', "a $ya $ni\nab d1 zz ${ya}a\n${ya}a\n|0", "$w, pathname expansion: ?", %u, dir => $d);
    is_sh("echo [$ya]*; echo [!a-z]*; echo [[:alpha:]]a", "$ya ${ya}a\n$ya ${ya}a $ni\n${ya}a\n|0", "$w, pathname expansion: bracket expressions", %u, dir => $d);
    is_sh('echo d?/?; echo ./?; echo */[!y]*', "d1/$ya\n./a ./$ya ./$ni\nd1/$ya\n|0", "$w, pathname expansion: in a directory", %u, dir => $d);
    is_sh("echo \\$ya?; echo '?'; echo no?${ya}[a]; set -f; echo ?", "${ya}a\n?\nno?${ya}[a]\n?\n|0", "$w, pathname expansion: quoted, no match, set -f", %u, dir => $d);
    is_sh('echo ?; echo ??', "a\nab d1 zz $ya\n|0", "$w, pathname expansion in the C locale: bytes", env => { LC_ALL => 'C' }, dir => $d);
    SKIP: {   # a locale whose order is not the bytes' (a before B), as t/posix-large.t finds one (LOCPATH is heeded)
      require POSIX; my $old = POSIX::setlocale(POSIX::LC_COLLATE());
      my ($loc) = grep { defined POSIX::setlocale(POSIX::LC_COLLATE(), $_) && POSIX::strcoll('a', 'B') < 0 }
        qw(en_US.UTF-8 en_US.utf8 de_DE.UTF-8 de_DE.utf8 fr_FR.UTF-8 en_GB.UTF-8);
      POSIX::setlocale(POSIX::LC_COLLATE(), $old) if defined $old;
      skip 'no locale here collates a before B', 1 unless $loc;
      my $c = fresh(); touch("$c/$_") for qw(a B c Z);
      is_sh("echo *; LC_COLLATE=C; echo *; LC_COLLATE=$loc; echo *; LC_ALL=C; echo *; LC_ALL=nosuch_locale; echo *", "a B c Z\nB Z a c\na B c Z\nB Z a c\nB Z a c\n|0",
            "$w, the order of the matches: LC_COLLATE's (a locale not installed: bytes)", env => { LC_ALL => '', LC_COLLATE => $loc, LANG => 'C' }, dir => $c) } } }

# X121: a trap set by a signal's number is that signal's trap, whichever of its names sends it (6 is ABRT; Perl's list has
# it as IOT too, and the table of numbers gave that name)
SKIP: { skip 'signals sent to the shell itself: not on Windows', 3 if $WIN;
  is_sh(q{trap 'echo got' 6; kill -ABRT $$; echo after}, "got\nafter\n|0", 'X121 (a trap set by number, the signal sent by name)');
  is_sh(q{n=6; trap 'echo got' $n; kill -s ABRT $$; echo after}, "got\nafter\n|0", 'X121 (the number from an expansion)');
  is_sh(q{trap 'echo got' ABRT; kill -6 $$; echo after}, "got\nafter\n|0", 'X121 (a trap set by name, the signal sent by number)') }

# X139, decided 2026-12-16 (D10): as POSIX, not as dash.  XBD 9.3.5: in a bracket expression [.x.] is the character x, also
# as the end of a range; [=x=] is x and its equivalents (x alone in the POSIX locale and in C.UTF-8)
is_sh(q{for s in a - ']' b '[' .; do case $s in [[=a=]]|[[.-.]]|[[.].]]|[a[.[.]]) printf y;; *) printf n;; esac; done; echo}, "yyynyn\n|0", 'X139 ([=a=], [.-.], [.].], [.[.] in case patterns)');
is_sh(q{for s in b c d; do case $s in [[.a.]-[.c.]]) printf y;; *) printf n;; esac; case $s in [![=b=]]) printf y;; *) printf n;; esac; done; echo}, "ynyyny\n|0", 'X139 (a collating symbol as the end of a range; a class in a non-matching list)');
is_sh(q{x='a]b'; y=aXb; echo "${x#*[[.].]]}|${x%%[[.].]]*}|${y%[[=X=]]*}|${y#*[[.X.]]}"}, "b|a|a|b\n|0", 'X139 (in the patterns of ${x#...} and ${x%...})');
is_sh(q{case 'a]' in [[."]".][=a=]]"]") echo y;; *) echo n;; esac; p='[[.a.][=b=]]'; case b in $p) echo y;; *) echo n;; esac}, "y\ny\n|0", 'X139 (a quoted character in a collating symbol; a pattern from an expansion)');
is_sh(q{touch fa fb f- 'f]'; echo f[[=a=]] f[[.b.]] f[[.-.][.].]] f[![.a.][=b=]]}, "fa fb f- f] f- f]\n|0", 'X139 (pathname expansion)');
is_sh(q{touch fa 'fé'; echo f[[.é.]] f[[=é=]]}, "fé fé\n|0", 'X139 (a character of two bytes, in a UTF-8 locale)', env => { LC_ALL => 'C.UTF-8' });
is_sh(q{case é in [[.é.]]) echo y;; *) echo n;; esac}, "n\n|0", 'X139 (the same in the POSIX locale: two bytes are no collating element)', env => { LC_ALL => 'C' });
# XCU 2.14.1: "A <left-square-bracket> that does not introduce a valid bracket expression shall match the character itself";
# XBD 9.3.5: "[.", "[=" and "[:" "shall be followed by a valid expression and the matching terminating sequence", and "If
# the string is not a collating element in the current locale, the expression is invalid" (dash and bash read these otherwise)
is_sh(q{for s in '[z]' z '[.]' 'z]'; do case $s in [[.zz.]]) printf y;; *) printf n;; esac; done; for s in '[a' a '[=' =; do case $s in [[=a]) printf y;; *) printf n;; esac; done; echo}, "ynynynyn\n|0", 'X139 (no collating element; an unfinished [=: the [ is itself)');
is_sh(q{for s in '[a.' '[' . ; do case $s in [a[.b]) printf y;; *) printf n;; esac; done; for s in '[:' : '[a'; do case $s in [[:a]) printf y;; *) printf n;; esac; done; echo}, "ynnyny\n|0", 'X139 (an unfinished [. or [:)');
# X140. XBD 9.3.5: a range whose end comes before its start: "unspecified whether the expression matches nothing, or is
# treated as invalid"; as both shells, it matches nothing (case took the whole pattern as its text)
is_sh(q{for s in c 1 . '[c1-.]'; do case $s in [c1-.]) printf y;; *) printf n;; esac; done; for s in b a - '['; do case $s in [a-[a-c]) printf y;; *) printf n;; esac; done; echo}, "ynnnyynn\n|0", 'X140 (an empty range beside other members)');
is_sh(q{case x in [b-a]) echo y;; *) echo n;; esac; case x in [!b-a]) echo y;; *) echo n;; esac; touch c; echo [c1-.] [b-a]}, "n\ny\nc [b-a]\n|0", 'X140 (nothing but an empty range; pathname expansion)');
# X141. XBD 9.3.5: a ] right after the [ (or the !) is a member, so "[]" and "[!]" alone are no bracket expressions
is_sh(q{for s in '[]' ']' '[]x' '['; do case $s in []*) printf y;; *) printf n;; esac; case $s in [!]) printf y;; *) printf n;; esac; done; echo}, "ynnnynnn\n|0", 'X141 ([]* and [!] in case)');
is_sh(q{touch '[' ']' '[]x' a; echo []* []? [!] [!]a]}, "[]x []x [!] [\n|0", 'X141 (pathname expansion in a UTF-8 locale)', env => { LC_ALL => 'C.UTF-8' });
# X142. XCU 2.5.2 @, *: "initially producing one field for each positional parameter that is set"; with an empty IFS
# nothing is split, and the parameters stay apart (they were joined into one field)
is_sh(q{set -- a b; IFS=; echo $*; set -- $*; echo $#; set -- 'a b' '' c; set -- $@; echo "$# $1"; set -- x$*y; echo "$# $1 $2"; x=$*; echo "$x"}, "a b\n2\n2 a b\n2 xa b cy\nxa bcy\n|0", 'X142 (unquoted $* and $@ with an empty IFS)');
is_sh(q{set -- a.x 'b c.x'; IFS=; set -- ${@%.x}; echo "$# $2"; set --; set -- $*; echo $#; set -- 'p*'; touch p1 p2; echo $@}, "2 b c\n0\np1 p2\n|0", 'X142 (${@%p}; no parameters; a pattern in a parameter)');
# X143. XCU set -e: "The -e setting shall be ignored when executing the compound list following the while, until, if, or
# elif reserved word, a pipeline beginning with the ! reserved word, or any command of an AND-OR list other than the
# last": also in a subshell, a pipeline's element and a command substitution made there
is_sh(q{set -e; (false; echo one) || echo "or $?"; if (false; echo two); then echo then; fi; ! (false; echo three); echo "end $?"}, "one\ntwo\nthen\nthree\nend 1\n|0", 'X143 (a subshell before ||, as a condition, after !)');
is_sh(q{set -e; x=$(false; echo four) || echo or; echo "[$x]"; if { false; echo five; } | cat; then echo then; fi; (false; echo six) && echo and}, "[four]\nfive\nthen\nsix\nand\n|0", 'X143 (a command substitution, a pipeline, a subshell before &&)');
is_sh(q{set -e; f() { (false; echo seven); echo f2; }; f || echo or; echo "$(false; echo no)"; (false; echo no) | cat; echo "still $?"; (false; echo no); echo no}, "seven\nf2\n\nstill 0\n|1", 'X143 (where -e is not ignored it ends the subshell, and the shell after it)');
# X144. XCU 2.15 return: "shall cause the shell to stop executing the current function or dot script": in a subshell made
# inside one, that ends the subshell with the status, as in both shells (it was refused as outside a function)
is_sh(q{f() { (return 4); echo "in $?"; }; f; g() { echo a | return 3; echo "pipe $?"; }; g; h() { x=$(return 5; echo no); echo "cs $? [$x]"; }; h}, "in 4\npipe 3\ncs 5 []\n|0", 'X144 (return in a subshell, a pipeline element, a command substitution of a function)');
{ my $d = fresh(); touch("$d/s", qq{(return 8); echo "in-dot \$?"\n});
  is_sh(q{. ./s; f() { ( (return 6); echo "inner $?" ); }; f}, "in-dot 8\ninner 6\n|0", 'X144 (in a dot script; two subshells deep)', dir => $d) }
# X145. XCU cd 8.c: "replacing three or more leading <slash> characters with a single <slash>": exactly two stay
is_sh(q{cd //; pwd; echo "$PWD"; cd tmp; pwd; cd ..; pwd; cd ///tmp; pwd; cd //tmp/..; pwd; cd //./tmp; pwd; cd -P //; pwd}, "//\n//\n//tmp\n//\n/tmp\n//\n//tmp\n/\n|0", 'X145 (cd with two slashes in front)');

# Decided 2026-12-18 (D12): what dash 0.5.12 and bash --posix 5.2.21 run alike is run so (these forms were refused).
# The expected outputs are those of both shells.
# break and continue with no loop around them, or with one only around the call of the function they are in, do nothing,
# status 0 (XCU break: "If there is no enclosing loop, the behavior is unspecified"); from the text of eval, of a dot
# script and of a trap's action they reach the loop that is being run
is_sh(q{break; echo "a $?"; false; continue 2; echo "b $?"; (break; echo c); echo x | break; echo "d $?"}, "a 0\nb 0\nc\nd 0\n|0", 'D12 (break, continue: no loop)');
is_sh(q{f() { break; echo "f $?"; }; g() { b=continue; $b; echo "g $?"; }; for i in 1 2; do f; g; eval break; echo no; done; echo end}, "f 0\ng 0\nend\n|0",
      'D12, X150 (break in a function that a loop calls: nothing; in the text of eval: the loop ends)');
is_sh(q{for i in 1 2; do echo x | break; break | cat; echo "i=$i"; done; for i in 1 2; do x=$(break; echo no); echo "[$x]"; done}, "i=1\ni=2\n[]\n[]\n|0",
      "D12 (break in a pipeline's element, in a command substitution: it ends that shell)");
SKIP: { skip 'signals', 1 if $WIN;
  is_sh(q{trap "break" USR1; for i in 1 2 3; do kill -USR1 $$; echo no; done; echo "end $?"; trap "continue" USR1; for i in 1 2; do kill -USR1 $$; echo no; done; echo end2},
        "end 0\nend2\n|0", "D12 (break and continue in a trap's action act on the loop that the action interrupted)") }
is_sh(q{echo break > f; for i in 1 2; do . ./f; echo no; done; echo end; alias x=echo; echo "alias $?"}, "end\nalias 0\n|0", 'D12 (break in a dot script; then no longer in its text)');
# exec with no operands: XCU exec: "If exec is specified with no operands, ... exit status 0"; redirections and the settings before it stay
is_sh(q{exec; echo "a $?"; false; exec; echo "b $?"; x=1 exec; echo "c $x $?"; y=2 exec 3>&1; echo "d $y" >&3; (exec); echo "e $?"}, "a 0\nb 0\nc 1 0\nd 2\ne 0\n|0", 'D12 (exec alone)');
# exit and return: decimal, leading zeros and a '+' allowed
is_sh(q{(exit 07); echo $?; (exit 010); echo $?; (exit +7); echo $?; (exit 0256); echo $?; f() { return 010; }; f; echo $?; f() { return +07; }; f; echo $?; exit 00000000000000000000000000009},
      "7\n10\n7\n0\n10\n7\n|9", 'D12 (exit, return: zeros in front, a +)');
# XCU 2.7.4: "The delimiter shall be the word itself": a '$' in it is no expansion
is_sh(qq{x=E; cat <<\$x\nb \$x\nE\n\$x\ncat <<"\${x}"\nc \$x\n\${x}\ncat <<a\$\nd\na\$\n}, "b E\nE\nc \$x\nd\n|0", 'D12 (a $ in the delimiter of a here-document)');
# XCU 2.6.1: a tilde-prefix with a quoted character is no tilde-prefix; a login name that is not portable, or that no user
# has: unspecified, the word stays as written in both shells
is_sh(q{u=root; echo ~"root" ~\root ~$u ~a+b ~nosuchuser/x ~~ ~a@b; p=~"root":~nosuchuser:~a=b; echo "$p"}, "~root ~root ~root ~a+b ~nosuchuser/x ~~ ~a\@b\n~root:~nosuchuser:~a=b\n|0", 'D12 (~ before a quote, an expansion, a name that no user has)');
# a control character is a character of a word as any other
is_sh("x=a\rb\001; echo \${#x}; case \$x in a?b?) echo match;; esac; y=\177\014\013; echo \${#y}", "4\nmatch\n3\n|0", 'D12 (control characters outside quotes)');
# PS4 is '+ ' in both shells; a text may set PS2, HOSTTYPE, MACHTYPE, OSTYPE, OPTERR, SHLVL; BASH_ENV and READLINE_LINE are ordinary variables
{ local $ENV{PS4}; delete $ENV{PS4};
  is_sh(q{echo "[$PS4]"; unset PS4; echo "[${PS4-unset}]"; PS2=a HOSTTYPE=b; PS2=c; MACHTYPE=d OSTYPE=e OPTERR=0 SHLVL=9; BASH_ENV=f READLINE_LINE=g; echo "$BASH_ENV$READLINE_LINE"},
        "[+ ]\n[unset]\nfg\n|0", 'D12 (PS4; the names a text may set)');
  is_sh(q{echo "[$PS4]"}, "[zz]\n|0", 'D12 (PS4 from the environment)', env => { PS4 => 'zz' }) }
# PS1 and PS2 start with the values that POSIX gives them [XCU 2.5.3: "The default value shall be "$ ""; "> "], as in dash
# (bash, not interactive, has neither); set lists them; a text reads them through eval, as an Autoconf configure does
{ local @ENV{qw(PS1 PS2)}; delete @ENV{qw(PS1 PS2)};
  is_sh(q{echo "[$PS1][$PS2]"; set | grep -c '^PS[124]='; PS1=a; for v in PS1 PS2; do eval "x=\$$v"; echo "$x"; done}, '[$ ][> ]' . "\n3\na\n> \n|0",
        'PS1 and PS2: the defaults of POSIX') }
# XCU 2.6: where fields are split, a word with an unquoted '{', then an unquoted ',' or a '..' with a character on each
# side, then an unquoted '}' "may be subject to an additional implementation-defined form of expansion" (bash has one,
# dash none: refused); any other '{' is text.  No fields are split in a setting's value, in a redirection's target, in the
# value that export or readonly gives a name (XCU 2.9.1.1: "no field splitting"), in the word and the patterns of case:
# there every '{' is text
is_sh(q~v=x; echo {${v}} a{${v}}b {$v} x_${v}=\${${v}+set} {1..} {..} {"a,b"} {'a,b'} {a\,b} {$(echo a,b)} {{a}} {a}} {{a} { {} a{ a}~,
      q~{x} a{x}b {x} x_x=${x+set} {1..} {..} {a,b} {a,b} {a,b} {a,b} {{a}} {a}} {{a} { {} a{ a}~ . "\n|0", 'D12, X148 (a { that is text)');
is_sh(q{x={a,b}; echo "$x"; case {a,b} in {a,b}) echo m;; esac; case a in {a,b}) echo m;; *) echo n;; esac; v=x; x=1; eval y_${v}=\${${v}+set}; echo "$y_x"}, "{a,b}\nm\nn\nset\n|0",
      'D12 (braces in a setting, in case; the form of Autoconf: eval x_${v}=\${${v}+set})');
is_sh(q~export z={a,b}; readonly r=a{1..3}; echo "$z $r"; echo x >f{1..2}; echo f*~, "{a,b} a{1..3}\nf{1..2}\n|0", 'D12 (braces where no fields are split: text, as POSIX and dash; bash expands them)');
is_sh(q~f() { local l={a,b} m=x{1..3}y; echo "$l $m"; }; f~, "{a,b} x{1..3}y\n|0", 'braces in the value of local: text, as in the value of export and as dash; bash expands them');
is_sh(q~echo a; echo {1..3}~, "outside the subset: a word with '{', then ',' or '..', then '}' (XCU 2.6: an expansion of the shell's own may apply: bash has one, dash none) at 13\n|255", 'D12 (a word that an implementation may expand: refused)');
# '{', '}', ',' and a '^' that is not the first are members of a bracket expression as any other character
is_sh(q~touch a '{' ',' ab '}' '^'; echo [{a] [a,] [,a] [}] [{}] [,] [a^] [}{]* [!{}]~, "a { , a , a } { } , ^ a { } , ^ a\n|0", 'D12 ({ } , ^ in a bracket expression: pathname expansion)', env => { LC_ALL => 'C' });
is_sh(q~case '{' in [{a]) echo m1;; esac; case , in [a,]) echo m2;; esac; case '}' in [}a]) echo m3;; esac; case ^ in [a^]) echo m4;; esac; x='a{b'; echo ${x%[{]*} ${x#*[{,]}~, "m1\nm2\nm3\nm4\na b\n|0",
      'D12 ({ } , ^ in a bracket expression: case, ${x%p})');
# XCU 2.6.4: "all tokens in the expression shall undergo parameter expansion, command substitution, and quote removal"
is_sh(q{echo $(( ${x:-1} + 1 )) $(( ${#HOME} > 0 )); x=5; echo $(( ${x%5}1 + 1 )) $(( ${x+2} * 3 )) $(( ${x:+$x} + ${y:-2} )) $(( ${x#4} )) $(( ${y:=7} + y )); set -- 3 4; echo $(( $1 + ${2:-9} )) $(( ${3:-9} )); x=2; echo $(( ${x:-1}${x:-1} )) $(( -${x:-1} )) $(( (${x:-1}) * 2 ))},
      "2 1\n2 6 7 5 14\n7 9\n22 -2 4\n|0", 'D12 (${x:-w}, ${x%p}, ${x+w}, ${x:=w} inside $(( )))', env => { HOME => '/h' });
# XCU command: -p changes the search for a program, a builtin after it is the builtin; a declaration utility after
# command is one still; XCU 2.8.1 note 1: a special builtin's error does not end the shell when command runs it
is_sh(q{command -p cd /; pwd; command export a=1; echo "[$a]"; command readonly r=2; echo "[$r]"; command -p export b=3; echo "[$b]"; b='x y'; command export a=$b; echo "[$a]"}, "/\n[1]\n[2]\n[3]\n[x y]\n|0",
      'D12 (command -p before a builtin; command before export and readonly)');
is_sh(q{readonly r=1; { command export r=2; } 2>/dev/null; echo "on $? $r"; { command readonly r=3; } 2>/dev/null; echo "on $? $r"}, "on 2 1\non 2 1\n|0", 'D12 (command export of a readonly name: status 2, as dash; the shell goes on)');
is_sh(q{command -p eval 'echo ev'; command -p : ; echo "st=$?"; command -p umask 022; umask; command -p type cd >/dev/null; echo "t=$?"; command -p set -- a b; echo "$#"; command -p shift; echo "$1"; command -p pwd >/dev/null; echo "p=$?"; command -p test a = a; echo "t=$?"; command command echo x; command -p command echo y; command -p; echo "e=$?"},
      "ev\nst=0\n0022\nt=0\n2\nb\np=0\nt=0\nx\ny\ne=0\n|0", 'D12 (command -p before special and regular builtins; command command)');
is_sh(q{f() { echo fun; }; command -p f 2>/dev/null; echo "st=$?"; for i in 1 2; do command break; echo no; done; echo "end $?"; command continue; echo "c $?"; g() { command return 3; echo no; }; g; echo "r=$?"; command -p exit 4},
      "st=127\nend 0\nc 0\nr=3\n|4", 'D12 (command -p does not run a function; command before break, continue, return, exit)');
# an argument of export or readonly that does not begin with a written NAME is a word as any other: split, no ~ after '='
is_sh(q{v=a; y='p q'; export $v=$y; echo "[$a] [${q-unset}]"; HOME=/h; export $v=~/q; echo "[$a]"; unset a; v='a b'; export $v; echo "[${a-u}] [${b-u}]"; v=a; export "$v"=1 ${v}b=2 "${v}c=3 4"; echo "[$a] [$ab] [$ac]"; v=; export $v a=5; echo "st=$? [$a]"},
      "[p] [unset]\n[~/q]\n[u] [u]\n[1] [2] [3 4]\nst=0 [5]\n|0", 'D12 (export $v=value: the word split, its fields the names)');
is_sh(q{v=a; touch a=x a=y; export $v=*; echo "[$a]"; y='p q'; readonly $v=$y; echo "[$a]"}, "[y]\n[p]\n|0", 'D12 (export $v=*: pathname expansion; readonly $v=value)');
is_sh(q{v=; export $v; echo no}, "Proc::ShellSubset::Large: 'export' without arguments (it lists) is not supported\n|248", 'D12 (export of words that give nothing: it would list, outside the subset)');
# '>&' and '<&' before a word with an expansion: one digit or '-' when it runs is as if written (XCU 2.7.5, 2.7.6); for
# anything else dash has "Bad fd number" and bash writes a file, so the shell stops there (outside the subset)
is_sh(q{exec 3>f; n=3; echo to3 >&$n; exec 3>&-; cat f; echo in <f >g; n=0; cat <&$n <g; m=-; echo gone >&$m 2>/dev/null; echo "st=$?"; n=1; echo quoted >&"$n" 2>&${n}},
      "to3\nin\nst=1\nquoted\n|0", 'D12 (>&$n, <&$n, >&"$n": a digit or - when it runs)');
is_sh(q{n=f; echo before; echo x >&$n; echo no}, "before\nProc::ShellSubset::Large: '>&' before 'f', which is neither one digit nor '-', is not supported\n|248", 'D12 (>&$n: another word stops the shell)');
is_sh(q{n=10; exec 3>f; echo x 3>&- >&$n; echo no}, "Proc::ShellSubset::Large: '>&' before '10', which is neither one digit nor '-', is not supported\n|248", 'D12 (>&$n: two digits stop the shell: dash takes one)');
# CDPATH may be emptied and unset
is_sh(q{mkdir -p d e; CDPATH=; cd e; echo "${PWD##*/}"; cd ..; unset CDPATH; cd d; echo "${PWD##*/}"}, "e\nd\n|0", 'D12 (CDPATH=, unset CDPATH)');
is_sh(q{cd /; pwd}, "/\n|0", 'D12 (cd with an empty CDPATH in the environment)', env => { CDPATH => '' });
# D17 (decided 2026-12-19): cd searches through CDPATH [XCU cd 5], and writes the directory that it found that way
is_sh(q{cd /; pwd}, "/\n|0", 'D17 (cd with a CDPATH in the environment, an operand with a slash in front: no search)', env => { CDPATH => '/x' });
is_sh(q{mkdir -p a/b c/d; t=$PWD; r() { pwd | sed "s,^$t/,,"; cd "$t"; }; CDPATH=$t/a:$t/c; cd b >out; sed "s,^$t/,," "$t/out"; r; cd d >/dev/null; r; CDPATH=:$t/c; cd a; r; CDPATH=$t/c; cd ./a; r; x=1 CDPATH=$t/a cd b >/dev/null; r; echo "[$CDPATH]" | sed "s,$t/,,"; cd nosuch; echo "st=$?"},
      "a/b\na/b\nc/d\na\na\na/b\n[c]\nsh: cd: can't cd to nosuch\nst=2\n|0", 'D17 (cd through CDPATH: the first directory that has the operand; an empty one is this directory; ./a: no search)');
# XCU 2.6.3: inside `...` a backslash before $, ` or \ is gone before the text is read: also from a here-document there
is_sh(qq{x=`cat <<E\na \$HOME \\\$HOME \\\\\\\\ b\nE\n`; echo "[\$x]"; x=`cat <<'E'\nc \$HOME \\\$HOME\nE\n`; echo "[\$x]"; x=`cat <<\\E\nd \$HOME\nE\n`; echo "[\$x]"; x=`cat <<\\\\E\ne \$HOME\nE\n`; echo "[\$x]"},
      "[a /h /h \\ b]\n[c \$HOME \$HOME]\n[d \$HOME]\n[e \$HOME]\n|0", 'D12 (here-documents inside backquotes)', env => { HOME => '/h' });
is_sh(qq{x=`cat <<-E; echo mid\n\tf\n\tE\necho end`; echo "[\$x]"; x=`cat <<E\ng \\`echo in\\` \$(echo par) h\\\ni\nE\n`; echo "[\$x]"; echo `cat <<E\none\nE\n` `cat <<F\ntwo\nF\n`},
      "[f\nmid\nend]\n[g in par hi]\none two\n|0", 'D12 (here-documents inside backquotes: <<-, a command after it, an escaped backquote in the body, two of them)');
is_sh(qq{f() { x=`cat <<E\nin f \$1\nE\n`; echo "[\$x]"; cat <<F\nsecond \$1\nF\n}; f A}, "[in f A]\nsecond A\n|0", 'D12 (a here-document inside backquotes, then one outside)');
# $@ where it is not split, in a setting's value or a here-document (XCU 2.5.2: unspecified): dash joins the parameters
# with the first character of IFS, bash with a space; the same with fewer than two parameters or an IFS that begins with
# a space or is unset, and then it is done; otherwise the shell stops there (outside the subset)
is_sh(qq{set -- a 'b c'; x=\$@; y="p \$@ s"; z=\${1+"\$@"}; echo "[\$x] [\$y] [\$z]"; cat <<E\n<\$@> <\${1+"\$@"}>\nE\nIFS=:; set -- one; x=\$@; echo "[\$x]"; set --; x=\$@; echo "[\$x]"; unset IFS; set -- a b; x=\$@; echo "[\$x]"},
      "[a b c] [p a b c s] [a b c]\n<a b c> <a b c>\n[one]\n[]\n[a b]\n|0", 'D12 ($@ in a value and in a here-document, where both shells give the same)');
# X155: "$@" in the word of an unquoted ${NAME+word} among a command's words: one field a parameter [XCU 2.5.2 @]
is_sh(q{set -- 'a b' c; printf '<%s>' ${1+"$@"} ${u-x"$@"y} ${u:-"p $@ s"}; echo; for i in ${1:+"$@"}; do printf '[%s]' "$i"; done; echo; set --; f() { echo $#; }; f ${u-"$@"} x${u-"$@"}y},
      "<a b><c><xa b><cy><p a b><c s>\n[a b][c]\n1\n|0", 'X155 ("$@" in the word of an unquoted ${...}: one field a parameter)');
is_sh(qq{set -- a b; IFS=:; echo before\nx=\$@; echo no}, "before\nProc::ShellSubset::Large: line 2: '\$\@' where it is not split, with two or more parameters and an IFS that does not begin with a space (dash joins with IFS, bash with spaces) is not supported\n|248",
      'D12 ($@ in a value, two parameters and IFS=: : the shell stops)');
is_sh(q{set -- A B; f() { local l=$@; echo "[$l]"; }; f x y; export e=$@; readonly r="$@"; echo "[$e] [$r]"}, "[x y]\n[A B] [A B]\n|0", 'D12 ($@ in the value of local, export, readonly)');
# ulimit that sets a limit acts on the shell itself, which is this Perl process: refused unless PROC_SHELLSPAWN_REFLEXIVE
# is process; then the limit is the process's, and a subshell's limit is kept for the subshell alone
SKIP: { skip 'no resource limits', 4 if $WIN;
  is_sh(q{echo a; ulimit -c 0; echo no}, "outside the subset: 'ulimit' that sets a limit (it would limit the process that runs this: the option reflexive) at 8\n|255", 'D12 (ulimit that sets a limit: refused by default)');
  my %p = (env => { PROC_SHELLSPAWN_REFLEXIVE => 'process' });
  is_sh(q{ulimit -S -c 0; ulimit -c; ulimit -c 0; ulimit -H -c; sh -c 'ulimit -c'; ulimit -S -c 1 2>/dev/null; echo "st=$?"}, "0\n0\n0\nst=2\n|0", 'D12 (ulimit -c 0 with REFLEXIVE=process: set, given to the programs; a soft limit above the hard one: status 2)', %p);
  is_sh(q{ulimit -S -f 9; (ulimit -S -f 5; ulimit -f; sh -c 'ulimit -f'); ulimit -f; x=$(ulimit -S -f 3; ulimit -f); echo "[$x]"; ulimit -f}, "5\n5\n9\n[3]\n9\n|0", "D12 (a subshell's soft limit is its own, and its programs')", %p);
  SKIP: { skip 'root may lower a hard limit for a child', 1 unless $>;
    is_sh(q{(ulimit -c 0; echo no); echo "st=$?"}, "Proc::ShellSubset::Large: 'ulimit' lowering a hard limit in a subshell is not supported\nst=248\n|0", 'D12 (a hard limit lowered in a subshell: that shell stops)', %p) } }

# D14 (decided 2026-12-19): $! of a background job that has started no process is a process ID all the same, a process
# made for the job, and wait with it gives the job's status (known issue X2: until then $! was empty, and wait gave 0)
# [XCU 2.5.2 !: "the decimal process ID associated with the most recent asynchronous AND-OR list"; 2.9.3.1; wait]
is_sh(q{: & case $! in *[!0-9]*|'') echo "no ID: [$!]";; *) echo ID;; esac}, "ID\n|0", 'D14 ($! of a job of builtins: a process ID)');
is_sh(q{(exit 7) & wait $!; echo "st=$?"; false & wait $!; echo "st=$?"; f() { return 5; }; f & wait $!; echo "st=$?"}, "st=7\nst=1\nst=5\n|0",
      "D14 (wait \$! of a job of builtins: the job's status)");
is_sh(q{(exit 3) & a=$!; (exit 4) & b=$!; [ "$a" != "$b" ] && echo two; wait $b; echo "b=$?"; wait $a; echo "a=$?"}, "two\nb=4\na=3\n|0",
      'D14 (two such jobs: two IDs, each its own status)');
is_sh(q{: & a=$!; b=$!; [ "$a" = "$b" ] && echo same; jobs -p > out; read p < out; [ "$a" = "$p" ] && echo "jobs -p too"}, "same\njobs -p too\n|0",
      'D14 ($! read twice, and jobs -p: the same ID)');
SKIP: { skip 'needs kill -0 and sleep', 1 if $WIN;
  is_sh(q{{ sleep 0.3 & wait; echo in; } & p=$!; kill -0 $p && echo alive; wait $p; echo "st=$?"}, "alive\nin\nst=0\n|0",
        'D14 (a job that waits for a job of its own: its ID is of a process that lives while the job runs)') }

# $LINENO in a text that has no lines in the script (eval's, a trap's action): the line of the command that runs the text
# [XCU 2.5.3 LINENO: "the current sequential line number ... within a script or function before it executes each command"].
# bash --posix: the same for a text of one line; it counts on inside a text of several lines, and from 1 in a trap's action
is_sh(qq{:\neval 'echo "<\$LINENO>"'\nt='echo "<\$LINENO>"'\n:\neval "\$t"\nf() { eval "\$t"; }\n:\nf}, "<2>\n<5>\n<6>\n|0", 'LINENO in the text of eval');
is_sh(qq{:\neval 'echo "<\$LINENO>"\necho "<\$LINENO>"'\n:\neval 'g() { echo "<\$LINENO>"; }'\n:\ng}, "<2>\n<2>\n<7>\n|0",
  'LINENO in a text of two lines, and in a function that such a text defines');
is_sh(qq{trap 'echo "<\$LINENO>"' EXIT\n:\n(for v in LINENO HOME; do eval "x=\\\$\$v"; done; echo ok)}, "ok\n<3>\n|0",
  'LINENO in a trap action; read through eval in a loop over names, as an Autoconf configure does');

# A name that POSIX does not know is a variable as any other: the value that the environment or the text gave it [XCU
# 2.5.3: "Variables shall be initialized from the environment ... and can be given new values with variable assignment
# commands"], as in dash; bash --posix prints [6][a random number][its user ID], and a random number for the 7
{ local @ENV{qw(RANDOM UID POSIXLY_CORRECT)}; delete @ENV{qw(RANDOM UID POSIXLY_CORRECT)};
  is_sh(q{echo "[$SHLVL][$RANDOM][${UID-unset}]"; RANDOM=7; echo $RANDOM; unset SHLVL; echo "[${SHLVL-unset}]"; POSIXLY_CORRECT=1; export POSIXLY_CORRECT; env | grep -c "^POSIXLY_CORRECT=1$"},
        "[5][][unset]\n7\n[unset]\n1\n|0", 'names that bash sets: ordinary variables', env => { SHLVL => 5 });
  is_sh(q{for v in `(set) 2>&1 | sed -n 's/^\([a-zA-Z_][a-zA-Z0-9_]*\)=.*/\1/p'`; do eval "x=\$$v" || exit 1; done; echo all}, "all\n|0",
        'every variable that set lists can be read through eval, as an Autoconf configure does', env => { SHLVL => 5, _ => '/usr/bin/env', HOSTNAME => 'h' }) }

done_testing;
