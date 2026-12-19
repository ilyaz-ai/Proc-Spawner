# The option defer of Proc::ShellSubset::Large: a command that the parser can read but does not take is no reason to
# refuse the string; the tree has the node of the refusal in the command's place, and the shell stops there, with the
# status 248, if it gets there.  First what the parser returns, then what Proc::ShellSpawn does with it.  No program
# is run (echo and printf run inside Perl); each string's output goes to files in a temporary directory.
use strict; use warnings;
use Test::More; use File::Temp 'tempdir'; use Cwd 'getcwd';
use Proc::ShellSubset::Large; use Proc::ShellSpawn;
my @o = map +($_ => 1), qw(assign param_ops if while for case read empty);
sub plain { Proc::ShellSubset::Large::parse($_[0], @o) }
sub defer { Proc::ShellSubset::Large::parse($_[0], @o, defer => 1, @_[1 .. $#_]) }
sub nodes { my $t = shift; ref $t eq 'ARRAY' ? [map [@$_{qw(refused lineno)}], Proc::ShellSubset::Large::deferred($t)] : "refused: $t->{error}" }

# 1. the trees
is_deeply defer('echo a; echo $RANDOM; echo b'),
  [[[{ argv => ['echo', 'a'] }]], [[{ refused => "shell-set variable 'RANDOM'", pos => 13, lineno => 1 }]], [[{ argv => ['echo', 'b'] }]]],
  'a refused command between two others: its node, with the reason, the position and the line';
is_deeply defer("if x; then\n y=\$RANDOM z \$(q \$BASH_ENV; r) >&\$4\nfi; w"),
  [[[{ if => [[[[{ argv => ['x'] }]]], [[[{ refused => "shell-set variable 'RANDOM'", pos => 14, lineno => 2 }]]]] }]], [[{ argv => ['w'] }]]],
  'a command with three refusals: one node, of the first; the text after it is read';
is_deeply defer('echo $(echo a; echo $RANDOM) b'),
  [[[{ argv => ['echo', [['$(', [[[{ argv => ['echo', 'a'] }]], [[{ refused => "shell-set variable 'RANDOM'", pos => 20, lineno => 1 }]]]]], 'b'] }]]],
  'a refusal inside $( ): the command inside is refused, not the one around it';
is_deeply defer('f() { set -o posix; }; f'),
  [[[{ func => 'f', body => { group => [[[{ refused => "unsupported 'set -o' form", pos => 6, lineno => 1 }]]] } }]], [[{ argv => ['f'] }]]],
  'a refusal in a function: the command in its body';
is_deeply defer('[ a \< b -a c ]; echo b'),
  [[[{ refused => "'<' between two operands in '[' or 'test' (both shells compare strings, the program [ refuses; option test_lt_gt)" }]],
   [[{ argv => ['echo', 'b'] }]]], 'a refusal found in the tree after the parse: a node without a position';
is_deeply defer('echo $LINENO; echo $RANDOM', lineoff => 4)->[1][0][0], { refused => "shell-set variable 'RANDOM'", pos => 19, lineno => 5, line => 5 },
  'the lines count from the option lineoff; a command of a text with $LINENO keeps its line';
is_deeply defer('echo $RANDOM', nolineno => 1), [[[{ refused => "shell-set variable 'RANDOM'", pos => 5 }]]], 'with nolineno: no line';

# 2. each refusal that is read past: [the string, the reasons and lines of its nodes]; the same string is refused without
#    the option, for the first of these reasons
for (['x=$MACHTYPE; : ${BASH_VERSION+y}', [["shell-set variable 'MACHTYPE'", 1], ["shell-set variable 'BASH_VERSION'", 1]]],
     ['CDPATH=x; PPID=1 cmd; for LINENO in a; do :; done; LINENO=', [["assignment to 'CDPATH'", 1], ["assignment to 'PPID'", 1], ["assignment to 'LINENO'", 1], ["assignment to 'LINENO'", 1]]],
     ["echo >\$@\necho \"\${u-\$@}\"\nx=\${y%\$@}",
      [map ["'\$\@' where it is not split (dash joins with IFS, bash with blanks)", $_], 1, 2, 3]],
     ['case $@ in a) ;; esac', [["'\$\@' as the word of 'case'", 1]]],
     ['echo $-; echo "${-}"', [['unsupported parameter form', 1], ['unsupported parameter form', 1]]],
     ['echo >&f; echo 2>&10 x; echo <&a', [map ["'$_' takes one digit or '-' (another word: dash refuses it, bash writes a file)", 1], '>&', '>&', '<&']],
     ['echo {a,b}; echo x{1..$n}y; : a{},b}', [map ['a word with \'{\', then \',\' or \'..\', then \'}\' (XCU 2.6: an expansion of the shell\'s own may apply: bash has one, dash none)', 1], 1 .. 3]],
     ['echo $(( $* + 1 )) $(( ${x:-1} )); echo $(( x++ )) $(( 1 + ))', [['bad arithmetic expression', 1], ['bad arithmetic expression', 1]]],
     ['x=${1:=a}' . "\ncat <<E\n" . '`echo \"a\"`' . "\nE", [["assignment to '\$1'", 1], ['\\" in backquotes here (dash and bash differ)', 3]]],
     ['a+=b c; <f; let x=1; shopt -s y', [["'a+='", 1], ['an input redirection without a command (bash: $(<file) reads the file)', 1], ["builtin 'let'", 1], ["builtin 'shopt'", 1]]],
     ['exec -a x y; break 0; while :; do continue 0; done', [["unsupported 'exec' form", 1], ["unsupported 'break' form", 1], ["unsupported 'continue' form", 1]]],
     ['echo ~+; x=~-0; echo ~root:x', [["'~+' (bash: a directory that it keeps; dash: a login name)", 1], ["'~-0' (bash: a directory that it keeps; dash: a login name)", 1],
        ["'~NAME:' in an argument (bash ends the login name at the ':', dash at a '/')", 1]]],
     ['read -n 1 x; read -d; read; read a.b; read -d ab x', [["unsupported 'read' option", 1], ["'read -d' without its argument", 1], ["'read' without a variable name", 1],
        ["unsupported 'read' argument", 1], ["'read -d' with a delimiter of more than one byte", 1]]],
     ['export -p; readonly; local x=1; f() { local x; }; x=1 export y', [["unsupported 'export' argument", 1],
        ["'readonly' without arguments, or quoted", 1], ["'local' outside a function", 1], ["'local NAME' without a value", 1], ["settings or redirections on 'export'", 1]]],
     ['cd -x; x=1 cd /', [['unsupported cd form', 1], ['unsupported cd form', 1]]],
     ['set; set -o posix; (set -x); trap; kill -SIGINT 1; alias "!x=y"; exit -1; wait %1', [["'set' without arguments (it lists)", 1], ["unsupported 'set -o' form", 1],
        ["unsupported 'set' option '-x'", 1], ["'trap' without operands (it lists)", 1], ["a 'SIG' signal name for 'kill' (both shells refuse it)", 1], ["unsupported 'alias' argument", 1],
        ["exit status '-1' (dash and bash differ from 2^31 on, and for a '-')", 1], ["unsupported 'wait' argument", 1]]],
     ['set() { :; }; echo ok', [["function named 'set'", 1]]]) {
  my ($s, $want) = @$_; my $p = plain($s);
  is_deeply nodes(defer($s)), $want, "read past: $s";
  is ref $p eq 'HASH' ? $p->{error} : 'taken', $want->[0][0], '... and refused for the first without the option' }
{ my $t = defer(q{if x; then alias '!a'=b; fi} . "\necho c");   # (an alias inside 'if' that is taken: the text from the next line
                                                                #   on is the node rest)
  ok ref $t eq 'ARRAY' && !grep(ref eq 'HASH' && exists $_->{rest}, map @$_, grep ref, map @$_, @$t) && @$t == 2,
    'an alias command left as a refusal does not end the parse at its line' }
{ my $t = defer("cat <<E >&f\nbody \$x\nE\necho after");
  is_deeply [nodes($t), ref $t eq 'ARRAY' && $t->[-1]], [[["'>&' takes one digit or '-' (another word: dash refuses it, bash writes a file)", 1]], [[{ argv => ['echo', 'after'] }]]],
    'the here-document of a refused command is read with it' }
{ my $t = defer("trap 'echo \$RANDOM' EXIT");
  is ref $t, 'ARRAY', 'a trap whose action has a refused command: taken (the action is parsed again when the trap is set)' }

# 3. where the parser cannot read on: the command at the top of the text in which it stopped, and all after it, are one
#    node; what stands before is read as whole commands
for (["echo a; if x; then [[ a ]]; fi; echo c", [[[{ argv => ['echo', 'a'] }]], [[{ refused => "keyword '[['", pos => 19, lineno => 1 }]]]],
     ["echo a\necho b )\necho c", [[[{ argv => ['echo', 'a'] }]], [[{ refused => "unexpected ')'", pos => 14, lineno => 2 }]]]],
     ["echo a\necho `x <(y)`\necho c", [[[{ argv => ['echo', 'a'] }]], [[{ refused => 'process substitution (bash)', pos => 15, lineno => 2 }]]]],
     ["echo a\n\necho 'b", [[[{ argv => ['echo', 'a'] }]], [[{ refused => 'unterminated quote', pos => 13, lineno => 3 }]]]],
     ["x=(1 2); echo c", [[[{ refused => "unexpected '('", pos => 2, lineno => 1 }]]]]) {
  my ($s, $want) = @$_;
  is_deeply defer($s), $want, 'the rest of the text as one node: ' . $s =~ s/\n/\\n/gr }

# 4. what is refused as a whole with the option too: what is known of the whole string only
for (["echo a\0", 'NUL character'], ['-x', 'starts with - or +: sh would read it as options'],
     ["echo a; cat <<\$(x)\nb\n\$(x)", "here-document delimiter with '\$(', an open '\${' or a '\$' before a quote (dash and bash read it differently)"],
     ['f() { local a=1; }; unset a', "unset of 'a', which a function makes local"],
     ['echo a; exec 3<>/dev/tcp/h/80', '/dev/tcp or /dev/udp (bash opens a socket)']) {
  my ($s, $want) = @$_; my $t = defer($s);
  is ref $t eq 'HASH' ? $t->{error} : 'taken', $want, 'refused as a whole: ' . $s =~ s/[\n\0]/ /gr }
{ my $t = Proc::ShellSubset::Large::parse('echo $RANDOM', @o, defer => 1, check => sub { 'refused by the caller' });
  is ref $t eq 'HASH' ? $t->{error} : 'taken', 'refused by the caller', "refused as a whole: by the option check's callback" }
is_deeply [Proc::ShellSubset::Large::deferred(plain('echo a; echo b'))], [], 'deferred: none in a tree without refusals';
is_deeply defer('echo a | cat; x=$HOME'), plain('echo a | cat; x=$HOME'), 'a string that is taken without the option has the same tree with it';

# 5. the run
my $top = getcwd; my $dir = tempdir(CLEANUP => 1); chdir $dir or die "$dir: $!";
my $M = 'Proc::ShellSubset::Large: ';
sub try {   # (STATUS, the output, the messages) of the string with the option; undef and the reason where it is refused
  my $s = shift; unlink 'out.txt', 'err.txt';
  local $Proc::ShellSpawn::PARSE{defer} = 1 unless @_;
  my ($st, $e) = Proc::ShellSpawn::run("exec > out.txt 2> err.txt; $s");
  return (undef, $e->{error}, '') unless defined $st;
  ($st, map { open my $h, '<', $_ or die "$_: $!"; local $/; <$h> // '' } 'out.txt', 'err.txt') }
is_deeply [try('echo a; echo $RANDOM; echo b')], [248, "a\n", "${M}line 1: shell-set variable 'RANDOM' is not supported\n"],
  'a refused command that is reached: the commands before it ran; the status 248 and the message with the line';
is_deeply [try('echo a; echo $RANDOM; echo b', 'no option')], [undef, "shell-set variable 'RANDOM'", ''], '... without the option the string is refused';
is_deeply [try("if false; then echo \$RANDOM; fi\ncase a in b) set -o posix ;; esac; false || echo ok")], [0, "ok\n", ''],
  'refused commands that are not reached: the string runs as if they were not there';
is_deeply [try("f() { echo in; echo \$RANDOM; }\ng() { set; }\necho 1\nf x y\necho 2")], [248, "1\nin\n", "${M}line 1: shell-set variable 'RANDOM' is not supported\n"],
  'in a function: reached when the function is called, not when it is defined';
is_deeply [try('x=$(echo in; echo $RANDOM; echo more); echo "$? [$x]"; (set; echo more); echo $?; set | cat; echo $?')],
  [0, "248 [in]\n248\n0\n", join '', map "${M}line 1: $_ is not supported\n", "shell-set variable 'RANDOM'", ("'set' without arguments (it lists)") x 2],
  'in $( ), in ( ) and in a pipeline: that shell stops with 248, the shell around it goes on';
is_deeply [try(q{eval 'if false; then echo $RANDOM; fi; echo ok'; eval 'echo x; echo $RANDOM; echo y'; echo z})],
  [248, "ok\nx\n", "${M}shell-set variable 'RANDOM' is not supported\n"], 'in the text of eval: the option holds there too; the message has no line';
is_deeply [try("echo a\nif x; then [[ a ]]; fi\necho c")], [248, "a\n", "${M}line 2: keyword '[[' is not supported\n"],
  'where the parser could not read on: the commands before that one ran';
is_deeply [try('echo a; [ a \< b -a c ]; echo b')],
  [248, "a\n", "${M}'<' between two operands in '[' or 'test' (both shells compare strings, the program [ refuses; option test_lt_gt) is not supported\n"],
  'a refusal found in the tree after the parse: reached, without a line';
is_deeply [try(q{trap 'echo t; echo $RANDOM' EXIT; echo body})], [248, "body\nt\n", "${M}shell-set variable 'RANDOM' is not supported\n"], "in a trap's action";

# 6. the switch of the module as sh: PROC_SHELLSPAWN_DEFER
{ my @inc = map "-I$_", grep !ref, @INC;
  my $sh = sub {   # the status of the string run by the module as sh, with the variable set to $v (undef: not set)
    my ($v, $s) = @_; local $ENV{PROC_SHELLSPAWN_DEFER} = $v if defined $v; delete local $ENV{PROC_SHELLSPAWN_DEFER} unless defined $v;
    open my $olderr, '>&', \*STDERR or die; open STDERR, '>', 'sh-err.txt' or die;   # (sh's own message of a refused string)
    system($^X, @inc, '-MProc::ShellSubset::Large', '-MProc::ShellSpawn=sh', '-e0', '--', '-c', "exec > out.txt 2> err.txt; $s");
    open STDERR, '>&', $olderr or die; $? >> 8 };
  my $out = sub { open my $h, '<', 'out.txt' or return ''; local $/; <$h> // '' };
  my $s = 'echo a; case x in y) set -o posix ;; esac; echo b';
  is_deeply [$sh->(1, $s), $out->()], [0, "a\nb\n"], 'as sh, with PROC_SHELLSPAWN_DEFER=1: the string runs';
  unlink 'out.txt'; is_deeply [$sh->(undef, $s), $out->()], [255, ''], '... without it: refused, status 255';
  unlink 'out.txt'; is_deeply [$sh->(0, $s), $out->()], [255, ''], '... with 0: refused';
  isnt $sh->('yes', 'echo a'), 0, 'a value that is neither 0 nor 1: the module does not load' }
chdir $top; done_testing;
