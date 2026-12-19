package Proc::ShellSpawn::Large;
our $VERSION = '0.16';
# EXPERIMENTAL, awaiting approval: what Proc::ShellSpawn needs to run Proc::ShellSubset::Large trees
# (doc/large-subset/large-subset-spec.md, sections 4 and 5), as handlers named in Proc::ShellSpawn's tables:
#   x_NAME(CONTEXT, NODE, TAIL, K)         command nodes { func | export | readonly | local | exec => ... }
#   b_NAME(CONTEXT, ARGV, ENV, K, DATA)    builtins, and call() for functions
# Each calls K exactly once, or ends the shell (Proc::ShellSpawn::leave or Proc::ShellSpawn::fail), and never waits.
# POSIX.1-2024 (D7): [XCU s] specified, done; [XCU s unspec|impl-def: RULE] open, RULE decides; [not POSIX: X]; [≠POSIX s] departs
use strict; use warnings; use feature 'current_sub';
no warnings 'newline';   # a name that ends in a newline is a file's name as any other: no warning of Perl's (X129)
no warnings 'recursion';   # commands nested 100 deep, or a function that calls itself so often, are no cause for a warning of Perl's (X125)
use POSIX ();
use Scalar::Util qw(weaken);
use Proc::ShellSpawn;

# JU3 (post-0.12, the user, 2026-11-15): the shell layer's functions are called through the alias ProcSS (Proc::ShellSpawn
# sets it), not imported; lines longer than 132 columns because of it stay unwrapped (the user's word, an exception to JQ1)
#
# The parts: what the handlers share (the status and the errors of what is outside the subset, a text parsed and run);
# texts that only the run can parse (a builtin left to sh, the rest after an alias definition, a builtin named as a
# function is), and a command that the parser left as refused (its option defer); functions (x_func, call, b_return); the declarations export, readonly, local; exec with redirections
# only; the builtins by name: command, dot, eval, getopts, pwd, set, shift, test, umask, unset; those of signals and
# jobs: kill, trap (with the running of its actions), wait.

our $UNSUPPORTED = 248;   # A4: the status when something outside the subset shows up at run time (250 - 2: sh's syntax error
                          # status, moved out of the common range; doc/large-subset/large-subset-spec.md, section 5) [not POSIX: A4]
sub unsupported {   # A4: something outside the subset, found at run time [not POSIX: A4]
  my ($c, $what) = @_; ProcSS::put($c, 2, "Proc::ShellSubset::Large: $what is not supported\n", sub { ProcSS::leave($c, $UNSUPPORTED) }) }
sub sfail {   # a special builtin's error: the shell ends (ProcSS::fail), unless 'command' ran the builtin (b_command's viacmd:
  # its continuation): then the message and the status, and the shell goes on [XCU 2.8.1 note 1]
  my ($c, $st, $text) = @_; my $k = $c->{viacmd} or return ProcSS::fail($c, $st, $text);
  ProcSS::msg($c, $text, ProcSS::done($k, $st)) }
sub parse_text {   # TEXT read by the run's own parser (@opt: its options): the tree; or, outside the subset, undef after
  my ($c, $text, $what, @opt) = @_;   # ending the shell (A4), $what naming the text in the message
  my $t = $c->{sh}{parse}->($text, @opt);
  ref $t eq 'ARRAY' ? $t : do { unsupported($c, $what); undef } }
sub aliases { my $al = $_[0]{sh}{alias}; %$al ? (aliases => { %$al }) : () }   # the parser's option: the aliases defined so far
sub run_text {   # eval, ., trap actions: parse with the large grammar and run in this shell [XCU 2.15 eval, dot; trap: as eval]
  my ($c, $text, $what, $k) = @_; my $sh = $c->{sh};
  # [XCU 2.15 eval, dot unspec: the whole text parsed, then run (A4)]
  # The text of eval and of a trap has no lines in the script: its commands get none (nolineno), so $LINENO stays the line
  # of the command that runs the text [XCU 2.5.3 LINENO: "the current sequential line number ... within a script"] (G8)
  my @opt = $what =~ /^the text of '\. / ? () : (nolineno => 1); my @tops;
  my $t = parse_text($c, $text, $what, aliases($c), @opt, tops => \@tops) // return;
  return $k->(0) unless @$t;   # [XCU 2.15 eval, dot: no command: status 0]
  # (special builtins in the text: their errors end the shell; srclist: the text of this list, for x_list)
  $c = { %$c, held => 0, srclist => srclist($sh, $t, $text, \@tops, 0, \@opt) }; delete $c->{viacmd};
  $sh->{intext}++; ProcSS::x_list($c, $t, undef, sub { $sh->{intext}--; $k->(@_) }) }
sub srclist {   # what x_list needs to read the rest of a text again: the list, its text, where its top-level commands start
  my ($sh, $t, $text, $tops, $lineoff, $opt) = @_;   # (the parser's option tops), the lines before it, the parser's options
  @$tops == @$t ? { list => $t, src => $text, tops => $tops, gen => $sh->{agen} // 0, lineoff => $lineoff, opt => $opt } : undef }
sub reread {   # D17: the text of the list $m from its top-level command number $i on, read again with the aliases as they
  # are now (one changed in the text of eval or '.' since the list was read), and run in the list's place; $st: the status
  # so far.  A form outside the subset there: A4 [XCU 2.3.1]
  my ($c, $m, $i, $tail, $k, $st) = @_; my $sh = $c->{sh}; my $off = $m->{tops}[$i]; my @tops;
  my $src = substr $m->{src}, $off; my $lo = $m->{lineoff} + (substr($m->{src}, 0, $off) =~ tr/\n//);
  my $t = parse_text($c, $src, "a command after an alias definition", aliases($c), @{$m->{opt}}, lineoff => $lo, tops => \@tops) // return;
  return $k->($st) unless @$t;
  ProcSS::x_list({ %$c, held => 0, srclist => srclist($sh, $t, $src, \@tops, $lo, $m->{opt}) }, $t, $tail, $k) }
sub b_unsupported { my ($c, $argv) = @_; unsupported($c, "'$argv->[0]'") }   # a builtin left to sh, named at run time
sub x_rest {   # P1 (post2-0.04): the rest of the text after a line with an alias definition known only when it ran: parsed now,
  # with the aliases defined by now, as both shells read a text one complete command at a time; a form outside the subset: A4
  # [XCU 2.3.1: an alias change takes effect by the next complete_command]
  my ($c, $x, $tail, $k) = @_; my $sh = $c->{sh};
  my @tops;
  my $t = parse_text($c, $x->{rest}, "a command after an alias definition", aliases($c), lineoff => $x->{lineoff}, tops => \@tops) // return;
  return $k->($sh->{q}) unless @$t;
  ProcSS::x_list({ %$c, held => 0, srclist => srclist($sh, $t, $x->{rest}, \@tops, $x->{lineoff}, []) }, $t, $tail, $k) }
sub x_refused {   # the parser's option defer: a command outside the subset that the parser read past is reached: A4, with
  # the reason and, where the parser counted lines, the line of the refusal [not POSIX: A4]
  my ($c, $x) = @_; unsupported($c, (defined $x->{lineno} ? "line $x->{lineno}: " : '') . $x->{refused}) }
sub p_at {   # the Part ['$@', LINE]: $@ where it is not split, in a setting's value or a here-document.  dash joins the
  # parameters by IFS's first character there, bash by a space: the same with fewer than two parameters, or with an IFS
  # that begins with a space (or is unset); otherwise outside the subset [XCU 2.5.2 @: no field splitting: unspec: A4]
  my ($c, $x, $k) = @_; my $a = $c->{sh}{args};
  return unsupported($c, (defined $x->[1] ? "line $x->[1]: " : '')
    . "'\$\@' where it is not split, with two or more parameters and an IFS that does not begin with a space (dash joins with IFS, bash with spaces)")
    if @$a > 1 && ProcSS::ifs1($c) ne ' ';
  $k->(join ' ', @$a) }
sub b_late {   # 3A (post-0.04): a command whose name the text also defines as a function, which is not defined (yet):
  # parsed again from its expanded words, quoted, so that the builtin's own checks apply as they would have at parse time
  # [XCU 2.9.1.4 c-e: no function (yet): the builtin]
  my ($c, $argv, $env, $k) = @_; my $q = sub { (my $w = shift) =~ s/'/'\\''/g; "'$w'" };
  my $text = join ' ', (map "$_=" . $q->($env->{$_}), sort keys %$env), map $q->($_), @$argv;
  my $t = parse_text($c, $text, "'$argv->[0]' in this form") // return;   # (no aliases: every word is quoted)
  ProcSS::x_list($c, $t, undef, $k) }

# ------------------------------------------------------------------ functions
# [XCU 2.9.5: a definition: status 0; functions apart from variables]
sub x_func { my ($c, $x, $tail, $k) = @_; $c->{sh}{cmd}{$x->{func}} = ['Proc::ShellSpawn::Large::call', $x->{body}]; $k->(0) }
sub call {   # NAME ARGS...: the body in this shell, with its own positional parameters and frame [XCU 2.9.5]
  my ($c, $argv, $env, $k, $body) = @_; my $sh = $c->{sh};
  my ($old, %saved) = $sh->{args};   # settings before the call: for its duration, exported (dash) [XCU 2.9.1.2 unspec: A5]
  # [XCU 2.9.1.2: a readonly name: an assignment error, exits (2.8.1)]
  for (sort keys %$env) { $saved{$_} = [exists $sh->{vars}{$_}, $sh->{vars}{$_}, $sh->{exp}{$_}];
                          ProcSS::setvar($c, $_, $env->{$_}) or return; $sh->{exp}{$_} = 1 }
  $sh->{args} = [@$argv[1 .. $#$argv]];   # [XCU 2.9.5: $1... and $# set; $0 unchanged]
  my $saved = \%saved; my $intext = $sh->{intext};   # (a return from eval or trap text inside: no longer in that text)
  # [XCU 2.9.5: $1... restored; 2.9.1.2 unspec (settings kept?): A5]
  my $ret = sub { my $st = shift; restore($sh, $saved); $sh->{args} = $old; $sh->{intext} = $intext; ProcSS::defer($k, $st) };
  # [XCU 2.15 break unspec (a loop outside the function): it does nothing there, as both shells: loops, outloops]
  # A frame: saved (local's, undef in a dot script outside a function), ret (return's continuation), nloops (loops of
  # the context outside it: return releases only those after them), trapq (a trap action's frame: $? before the action)
  ProcSS::x_cmd({ %$c, loops => [], outloops => 0, tabandon => undef, held => 0,
                  frame => { saved => $saved, ret => $ret, nloops => 0 } }, $body, undef, $ret) }
sub restore {   # put back variables a function changed with local, or settings before its call
  my ($sh, $saved) = @_;
  for my $n (keys %$saved) { my ($had, $v, $exp) = @{delete $saved->{$n}};
    if ($had) { $sh->{vars}{$n} = $v } else { delete $sh->{vars}{$n} }
    if ($exp) { $sh->{exp}{$n} = 1 } else { delete $sh->{exp}{$n} } } }
sub b_return {   # return [N] [XCU 2.15 return]
  my ($c, $argv, $env, $k) = @_; my $fr = $c->{frame};
  my $st = $argv->[1] // ($fr ? $fr->{trapq} : $c->{trapq}) // $c->{sh}{q};   # ending a trap action: $? before it
  # [XCU 2.15 return EXIT STATUS: ending a trap action, $? before the action]
  return sfail($c, 2, "return: Illegal number: $st")   # NV1 (X42): known only at run time, as the shells
    if defined $argv->[1] && !ProcSS::ok_num($st, 0);   # [XCU 2.15 return unspec (not unsigned): NV1]
  $st += 0;   # [XCU 2.15 return unspec (>255): kept, A5]
  # [XCU 2.15 return: ends the function or dot script (b_dot's frame)]
  # [XCU 2.15 return unspec (eval or trap text, no function): A5]
  $fr or return $c->{sh}{intext} || $c->{inframe} ? ProcSS::leave($c, $st)   # outside a function or dot script, in eval or
    # trap text: as exit; in a subshell made inside a function or dot script: the subshell ends, as in both shells (X144)
    : $c->{cond} ? ProcSS::msg($c, "return: can only `return' from a function or sourced script", ProcSS::done($k, 2))   # X48:
    : sfail($c, 2, "return: can only `return' from a function or sourced script");   # tested (&&, ||, !, if,
    # while): status 2, the shell goes on; else the shell ends, status 2: both as bash --posix (rule E)
    # [XCU 2.15 return unspec (outside a function): returnout]
  my $l = $c->{loops};   # the loops inside the function or dot script end with it
  ProcSS::release_ctx($c); ProcSS::drop_loops(@$l[($fr->{nloops} // 0) .. $#$l]); $fr->{ret}->($st) }   # [XCU 2.9.5]

# ------------------------------------------------------------------ declarations
sub declare {   # export, readonly, local: [NAME, Word or undef, ...]; $each->(NAME) after the value is set.  A NAME that is a
  # Word: an argument written with no NAME in front (export $v=value; parser item P4), expanded as any word; each field
  # it gives is NAME or NAME=VALUE (both shells split it, and expand no ~ in it)
  my ($c, $list, $k, $each, $what) = @_; my @l = @$list; my @pairs; push @pairs, [splice @l, 0, 2] while @l;
  return declare_list($c, $what, $k) if @pairs == 1 && !ref $pairs[0][0] && $pairs[0][0] eq '-p';   # export -p (D17)
  my @log;   # NAME or NAME=VALUE as set, for $Proc::ShellSpawn::ONBUILTIN (measurement)
  my $n = 0;   # how many names there were
  my $set = sub { my ($m, $v) = @_; $n++;   # the value, if there is one, then $each: 1, or 0 after the shell has ended
    # [XCU 2.8.1; export, readonly EXIT STATUS: a readonly name]
    if (defined $v) { push @log, "$m=$v"; ProcSS::setvar($c, $m, $v) or return 0 } else { push @log, $m }
    $each->($m); 1 };
  ProcSS::each_async(\@pairs, sub { my ($p, $next) = @_; my ($m, $w) = @$p;
    return ProcSS::expand_list($c, [$m], 'argv', sub {
      return declare_list($c, $what, $k) if @pairs == 1 && @{$_[0]} == 1 && $_[0][0] eq '-p';   # (-p from an expansion)
      for my $f (@{$_[0]}) { my ($name, $v) = split /=/, $f, 2;
        # post-0.04: the old test let every name pass.  What is no name that a text may set, an option ('-p', '--'):
        # outside the subset [XCU 2.15 export, readonly (12.2 G10): '--' known only now: A4]
        Proc::ShellSubset::settable($name // '') or return unsupported($c, "the name '" . ($name // '') . "' in '$what'");
        $set->($name, $v) or return }
      $next->() }) if ref $m;
    return $set->($m) && $next->() unless defined $w;
    ProcSS::expand_str($c, $w, sub { $set->($m, shift) and $next->() }) },
    sub { return unsupported($c, "'$what' without arguments (it lists)") unless $n;   # every word gave nothing
          $Proc::ShellSpawn::ONBUILTIN->("x_$what", [$what, @log], {}) if $what && $Proc::ShellSpawn::ONBUILTIN;
          $c->{sh}{opt}{x} ? ProcSS::xtrace($c, join(' ', $what, @log), ProcSS::done($k, 0)) : $k->(0) }) }
sub declare_list {   # export -p, readonly -p (D17): the names that have the attribute, a line each, in the order of the
  # collation, as commands that the shell can read again [XCU 2.15 export: "export %s=%s\n", <name>, <value>, and
  # "export %s\n" for a name that is not set]
  my ($c, $what, $k) = @_; my $sh = $c->{sh}; my $h = $what eq 'export' ? $sh->{exp} : $sh->{ro};
  ProcSS::put($c, 1, join('', map "$what $_" . (defined $sh->{vars}{$_} ? '=' . Proc::ShellSpawn::Builtins::sq($sh->{vars}{$_}) : '') . "\n",
    ProcSS::by_collation($c, grep /^[A-Za-z_][A-Za-z_0-9]*\z/ && $h->{$_}, keys %$h)), ProcSS::done($k, 0)) }
sub declare_ctx {   # the context of a declaration: after 'command' (the node's viacmd) the error of a readonly name does not
  my ($c, $x, $k) = @_; $x->{viacmd} ? { %$c, held => 0, viacmd => $k } : $c }   # end the shell [XCU 2.8.1 note 1]
# [XCU 2.15 export: the export attribute; =word sets the value]
sub x_export   { my ($c, $x, $tail, $k) = @_; declare(declare_ctx($c, $x, $k), $x->{export}, $k, sub { $c->{sh}{exp}{$_[0]} = 1 }, 'export') }
# [XCU 2.15 readonly: the readonly attribute; =word sets the value]
sub x_readonly { my ($c, $x, $tail, $k) = @_; declare(declare_ctx($c, $x, $k), $x->{readonly}, $k, sub { $c->{sh}{ro}{$_[0]} = 1 }, 'readonly') }
sub b_declare_run {   # export or readonly named by an expansion ($e a=1; D17): the builtin, its arguments expanded as any
  # words already; each is NAME or NAME=VALUE [XCU 2.9.1.1: "It is unspecified whether assignment context will be used if
  # the command name would only become recognized as a declaration utility after word expansions"]
  my ($c, $argv, $env, $k) = @_; my ($n, @a) = @$argv;
  ($n eq 'export' ? \&x_export : \&x_readonly)->($c, { $n => [map +([["'", $_]], undef), @a] }, undef, $k) }
sub x_local {   # [XCU 2.9.1.4 b unspec (local): A5]
  my ($c, $x, $tail, $k) = @_; my $saved = $c->{frame} && $c->{frame}{saved};   # (a dot script's: its function's, if any)
  return ProcSS::fail($c, 2, "local: not in a function") unless $saved;   # A5 (reached only dynamically) [not POSIX: dash]
  my $sh = $c->{sh}; my %l = @{$x->{local}};
  $saved->{$_} //= [exists $sh->{vars}{$_}, $sh->{vars}{$_}, $sh->{exp}{$_}] for keys %l;
  declare($c, $x->{local}, $k, sub {}, 'local') }

# ------------------------------------------------------------------ exec with redirections only: for the rest of the shell
sub x_exec {   # [XCU 2.15 exec: no operand: redirections in this shell]
  my ($c, $x, $tail, $k) = @_;
  ProcSS::redirect($c, $x->{redir} // [], sub {
    my ($m, $opened) = @_ or return $x->{viacmd} ? $k->(2) : ProcSS::leave($c, 2);   # a special builtin: a failed redirection
    # ends the shell; after 'command' the shell goes on, with the status 2 (D17) [XCU 2.8.1 note 1]
    # [XCU 2.8.1; XCU 2.15 exec EXIT STATUS: 1-125]
    ProcSS::keep_map($c, $m, $opened); $k->(0) }) }   # [XCU 2.15 exec: status 0]

# ------------------------------------------------------------------ builtins, by name
our $DEFPATH = '/bin:/usr/bin';   # command -p: the system's (glibc's confstr _CS_PATH: what "getconf PATH" prints), as bash
                                  #   has it; dash has /usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# [XCU command -p impl-def: glibc's _CS_PATH, as bash]
my %ASPROG = map +($_ => 1), qw(echo printf test [ true false pwd);   # run here also without PATH (IP1, P5): command -v
# writes the path that PATH gives, else the name (as for a builtin found without PATH) [XCU command -v]
# [≠POSIX XCU 2.9.1.4 1.e: IP1, A28]
my %INTRINSIC = map +($_ => 1),   # [XCU 1.7]
  qw(alias bg cd command fc fg getopts hash jobs kill read type ulimit umask unalias wait);
my %RESERVED = map +($_ => 1), qw(! { } case do done elif else esac fi for if in then until while);   # [XCU 2.4]
sub b_command {   # command; command -v NAME; command [-p] NAME [ARG]... [XCU command]
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my %o;
  # The options: -p, -v, -V, also grouped; '--' ends them (D17) [XBD 12.2 G5, G10].  An option that command has not, in
  # any of the words before the name: its message, as dash words it, and the status 127; the shell goes on.  Until
  # post-0.16: outside the subset (A4) [XCU 1.4 OPTIONS: "when given an option unrecognized by the implementation ... exit
  # with an exit status that indicates an error occurred"; XCU command EXIT STATUS: "127 An error occurred in the command
  # utility"; dash, bash: status 2]
  while (@a && $a[0] =~ /^-(.+)\z/s) {
    my $l = $1; shift @a; last if $l eq '-';
    return ProcSS::msg($c, "command: Illegal option -$1", ProcSS::done($k, 127)) if $l =~ /([^pvV])/;
    $o{$_} = 1 for split //, $l }
  if ($o{v} || $o{V}) {   # [XCU command -v, -V]; with -p the search goes through the default path
    return unsupported($c, "'command -" . ($o{V} ? 'V' : 'v') . "' with " . @a . " names") if @a != 1;   # X53: as the parser
    my $n = $a[0]; my $sh = $c->{sh}; my $path = $o{p} ? $DEFPATH : ProcSS::var($c, 'PATH');
    # -V: what the name is, in type's words (dash's) [XCU command -V: the format unspecified]
    return ProcSS::handler('Proc::ShellSpawn::Builtins::b_type')->(
      $o{p} ? { %$c, sh => { %$sh, vars => { %{$sh->{vars}}, PATH => $DEFPATH } } } : $c, ['type', '--', $n], $env, $k) if $o{V};
    return ProcSS::put($c, 1, "$n\n", ProcSS::done($k, 0)) if $RESERVED{$n};   # [XCU command -v: reserved words: names]
    return ProcSS::put($c, 1, "alias $n=" . Proc::ShellSpawn::Builtins::sq($sh->{alias}{$n}) . "\n", ProcSS::done($k, 0))
      if exists $sh->{alias}{$n};   # quoted as the alias builtin lists it [XCU command -v: an alias as its definition]
    return ProcSS::put($c, 1, "$n\n", ProcSS::done($k, 0))   # [XCU command -v: functions, builtins: names]
      if $sh->{cmd}{$n} || $Proc::ShellSpawn::SPECIAL{$n} || $INTRINSIC{$n} || $Proc::ShellSubset::BI{$n}
        || !$ASPROG{$n} && (ProcSS::cmd_of($n) // ['unsupported'])->[0] !~ /unsupported/;
    my ($p) = ProcSS::find_cmd($c, $n, $path);   # a name with a '/': only a file that would run
    undef $p if defined $p && ProcSS::has_dir($n) && !(-f ProcSS::path_in($c, $p) && -x _);
    if (defined $p) { $p = ProcSS::path_in($c, $p); 1 while $p =~ s{/\.(?=/|\z)}{} }   # absolute, without its '.' components
    $p //= $n if $ASPROG{$n} || $Proc::ShellSpawn::INPROC{$n};   # run inside this process, no file: its name, as a builtin
    return $k->(127) unless defined $p;   # [XCU command -v: not found: no output, >0; 127: cmdv (A5)]
    return ProcSS::put($c, 1, "$p\n", ProcSS::done($k, 0)) }   # [XCU command -v: absolute pathnames]
  return $k->(0) unless @a;   # [XCU command unspec (no name): as both shells]
  # command -p NAME ... (parser item P4): a program is looked up in a default PATH, and run with the PATH it has; a
  # builtin is the builtin, as without -p (both shells) [XCU command -p]
  my $path = $o{p} ? $DEFPATH : undef;
  # export, readonly: declarations, which the parser reads; made by an expansion: outside the subset
  return unsupported($c, "'command $a[0]'") if $a[0] =~ /^(?:export|readonly|local)\z/;
  return b_late($c, \@a, $env, $k) if $Proc::ShellSubset::REGBI{$a[0]};   # a builtin, not a function: its checks, then it (3A)
  # [XCU command: no function lookup]
  my $e = ProcSS::cmd_of($a[0]);
  if ($e && !($path && $e->[0] =~ /b_test\z/)) {   # a builtin, not a function (after -p, test and [ are the programs); a
    $c->{viacmd} = $k if $Proc::ShellSpawn::SPECIAL{$a[0]};   # special builtin's error (sfail) does not end the shell
    return ProcSS::handler($e->[0])->($c, \@a, $env, $k, $e->[1]) }   # [XCU 2.8.1 note 1]
  ProcSS::spawn($c, $c->{map}, \@a, $env, $k, $path) }   # [XCU command]

sub b_dot {   # . [--] FILE [ARG]... [XCU 2.15 dot]
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv;
  if (@a && $a[0] =~ /^-(.)/) {   # options (only from expansions: the parser wants one operand): none but '--', as dash
    return sfail($c, 2, ".: Illegal option -$1") unless shift(@a) eq '--' }   # [XCU 2.15 dot (12.2 G10); 2.8.1]
  my $f = $a[0] // '';
  # [XCU 2.15 dot: PATH searched, need not be executable; XBD 8.3: '' is .]
  my ($p) = ProcSS::has_dir($f) ? $f : grep -f ProcSS::path_in($c, $_), map +($_ eq '' ? '.' : $_) . "/$f",
    ProcSS::path_list(ProcSS::var($c, 'PATH'));
  $p = ProcSS::path_in($c, $p) if defined $p;
  open my $fh, '<', $p // '' or return sfail($c, 2, ".: cannot open $f: No such file");
  # [XCU 2.15 dot: no readable file: the shell aborts]
  my $text = -d $fh ? do { $! = POSIX::EISDIR(); undef } : do { local $/; <$fh> };   # (X39: in list context an empty file,
  # or a directory, gave no argument at all; a directory: also where read(2) would give its bytes; an empty file: '')
  defined $text or return sfail($c, 2, ".: cannot read $f: $!");   # [XCU 2.8.1 note 4: a special built-in utility error]
  my ($sh, $fr) = ($c->{sh}, $c->{frame}); my $intext = $sh->{intext};   # its own frame: return ends the text, not the
  my $dot = { saved => $fr && $fr->{saved}, nloops => scalar @{$c->{loops}},   # shell or the function [XCU 2.15 return]
              ret => sub { $sh->{intext} = $intext; ProcSS::defer($k, shift) } };
  my $run = sub { run_text({ %$c, held => 0, frame => $dot }, $text, "the text of '. $f'", $k) };   # [XCU 2.15 dot: the status
  # of the last command].  set -v (D17): the text that is read, written to standard error; as a whole, since it is read
  # as a whole (dash: a line at a time, between the commands' own output) [XCU 2.15 set -v: "its input ... as it is read"]
  $sh->{opt}{v} ? ProcSS::put($c, 2, $text, $run) : $run->() }

# [XCU 2.15 eval: the arguments joined with <space>s]
sub b_eval { my ($c, $argv, $env, $k) = @_; run_text($c, join(' ', @$argv[1 .. $#$argv]), "'eval' text", $k) }

sub b_getopts {   # OPTSTRING NAME [ARGS]: as dash, also OPTIND inside grouped options (A5) [XCU getopts]
  my ($c, $argv, $env, $k) = @_; my (undef, $os, $name, @a) = @$argv; my $sh = $c->{sh};
  @a = @{$sh->{args}} unless @$argv > 3;   # [XCU getopts: "$@" unless params]
  my $silent = $os =~ s/^://;   # [XCU getopts: leading ':': silent]
  my $ind = ProcSS::var($c, 'OPTIND'); $ind = 1 if $ind !~ /^[1-9][0-9]*\z/;   # [XCU getopts unspec (OPTIND changed): A5]
  my $off = ($sh->{optlast} // 0) eq $ind ? $sh->{optoff} // 0 : 0;   # [XCU getopts: OPTIND unspec here: A5]
  $ind = 1, $off = 0 if $ind > @a + 1;   # past the end of these arguments: dash starts over (L7) [XCU getopts unspec: A5]
  my $set = sub { my ($v, $st, @arg) = @_;   # @arg undef: OPTARG unset (rule E: POSIX, as bash; dash keeps it, L8) [XCU getopts]
    # a name that cannot be set (not a name; readonly: it, OPTIND, or OPTARG when it changes): an error of getopts, not of
    # the shell: dash's message, status 2, nothing set, the shell goes on [XCU getopts: an error setting them: >1]
    my ($ro) = grep $sh->{ro}{$_}, $name, 'OPTIND', @arg ? 'OPTARG' : ();
    return ProcSS::msg($c, "getopts: $name: bad variable name", ProcSS::done($k, 2)) if $name !~ /^[A-Za-z_][A-Za-z0-9_]*\z/;
    return ProcSS::msg($c, "getopts: $ro: is read only", ProcSS::done($k, 2)) if defined $ro;
    ProcSS::setvar($c, $name, $v) && ProcSS::setvar($c, OPTIND => $ind) or return;
    !@arg ? () : defined $arg[0] ? ProcSS::setvar($c, OPTARG => $arg[0]) || return : delete $sh->{vars}{OPTARG};
    @$sh{qw(optlast optoff)} = ($ind, $off); $k->($st) };
  my $warn = sub { ProcSS::put($c, 2, ProcSS::var($c, '0') . ": $_[0]\n", $_[1]) };   # dash's texts, after $0 (sh by default)
  my $cur;
  if ($off) { $cur = $a[$ind - 2] }
  else {
    $cur = $a[$ind - 1];
    return $set->('?', 1, undef) if !defined $cur || $cur !~ /^-./;   # [XCU getopts: end: '?', status 1]
    $ind++; return $set->('?', 1, undef) if $cur eq '--';   # [XCU getopts: '--']
    $off = 1 }
  my $ch = substr $cur, $off++, 1; my $last = $off >= length $cur; $off = 0 if $last;
  my $i = index $os, $ch;
  if ($ch eq ':' or $i < 0) {   # [XCU getopts: ':' is no option]
    return $silent ? $set->('?', 0, $ch) : $warn->("Illegal option -$ch", sub { $set->('?', 0, undef) }) }
  # [XCU getopts STDERR: $0 named]
  return $set->($ch, 0, undef) unless substr($os, $i + 1, 1) eq ':';   # POSIX: OPTARG unset (rule E; dash: empty) [XCU getopts]
  unless ($last) { my $arg = substr $cur, $off; $off = 0; return $set->($ch, 0, $arg) }   # [XCU getopts: the rest is the argument]
  return $set->($ch, 0, $a[$ind++ - 1]) if defined $a[$ind - 1];
  # [XCU getopts: a missing argument: ':' or '?', status 0]
  $silent ? $set->(':', 0, $ch) : $warn->("No arg for -$ch option", sub { $set->('?', 0, undef) }) }

sub b_pwd {   # X23 (the user's choice C, post2-0.03): the program, as '/bin/pwd -L', with PWD set to the shell's own
  # directory, so that it prints what both shells print (the directory as reached, also through symbolic links);
  # operands are dropped, as both shells ignore them (the program would warn); options as given, the last counts
  # [XCU pwd: -L default, the last option counts; operands unspec: both]
  # [≠POSIX XCU 2.9.1.4 e: run without a PATH search]
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my @o;
  while (@a && $a[0] =~ /^-/) { my $o = shift @a; last if $o eq '--'; push @o, $o }
  ProcSS::spawn($c, $c->{map}, ['pwd', '-L', @o], { %$env, PWD => $c->{sh}{cwd} }, $k) }   # [XCU pwd -L]

my %OPT = (errexit => 'e', nounset => 'u', noglob => 'f', noclobber => 'C', allexport => 'a', notify => 'b',
  ignoreeof => 'ignoreeof', nolog => 'nolog', xtrace => 'x', verbose => 'v', noexec => 'n', pipefail => 'pipefail', vi => 'vi',
  monitor => 'm');   # notify, ignoreeof, nolog, vi, and +m do nothing here (P6); monitor can only be off
  # [XCU 2.15 set: ignoreeof: interactive only; nolog [OB]: may do nothing; -m: job control: A4]
my @OPTLIST = qw(errexit noglob ignoreeof monitor noexec xtrace verbose vi noclobber allexport notify nounset nolog pipefail);
  # the options as set -o lists them: dash's order, and pipefail, which dash 0.5.12 has not
sub b_set {   # set [-abCefu | +abCefmu | -o NAME | +o NAME]... [--] [ARG]... [XCU 2.15 set]
  my ($c, $argv, $env, $k) = @_; my @a = @$argv[1 .. $#$argv]; my $o = $c->{sh}{opt}; my $ops;
  # set without arguments: the names and values of all the shell's variables, a line a variable, in the order of the shell's
  # LC_COLLATE, each value quoted as dash quotes it (sq), so that the shell can read the line again.  Until post-0.16: outside
  # the subset (A4) [XCU 2.15 set: "shall write the names and values of all shell variables in the collation sequence of
  # the current locale"; "%s=%s\n"; "suitable for reinput to the shell"]
  return ProcSS::put($c, 1, join('', map "$_=" . Proc::ShellSpawn::Builtins::sq($c->{sh}{vars}{$_}) . "\n",
    ProcSS::by_collation($c, grep /^[A-Za-z_][A-Za-z_0-9]*\z/ && defined $c->{sh}{vars}{$_}, keys %{$c->{sh}{vars}})),
    ProcSS::done($k, 0)) unless @a;
  while (@a) {
    my $x = $a[0];
    if ($x eq '--') { shift @a; $ops = 1; last }   # [XCU 2.15 set: '--']
    # X132: '-' or '+' alone, which both shells read as the end of the options: the parser refuses it in the text, so here
    # too (A4); it was taken as an operand [XCU 2.15 set unspec ('-' first): A4]
    return unsupported($c, "'set $x'") if $x eq '-' || $x eq '+';
    last unless $x =~ /^([-+])(.+)/; shift @a; my ($sg, $f) = ($1, $2); my $on = $sg eq '-';
    return sfail($c, 2, "set: Illegal option -o history")   # B2: as dash, when the caller asked for dash's interactive builtins
      if $f eq 'o' && ($a[0] // '') eq 'history' && $c->{sh}{interactive} eq 'dash';
      # [not POSIX: B2]
    for my $l (split //, $f) {   # the letters, also grouped (-eu); an 'o' among them takes the next word as its name
      if ($l eq 'o') {   # NV1 (X43): a name known only at run time [XCU 2.15 set -o]
        unless (@a) {   # no name: the options listed (D17), in dash's format [XCU 2.15 set: -o "in an unspecified format";
          # +o "in a format that is suitable for reinput to the shell"]
          return ProcSS::put($c, 1, $on ? join('', "Current option settings\n", map sprintf("%-16s%s\n", $_, $o->{$OPT{$_}} ? 'on' : 'off'), @OPTLIST)
            : join('', map "set " . ($o->{$OPT{$_}} ? '-' : '+') . "o $_\n", @OPTLIST), ProcSS::done($k, 0)) }
        my $n = shift @a;   # [XCU 2.15 set -o vi (UP); emacs, history: not POSIX: bash]
        return unsupported($c, "'set -o monitor'") if $n eq 'monitor' && $on;   # job control: A4, as the parser has it
        exists $OPT{$n} || $n =~ /^(?:emacs|history)\z/ or return sfail($c, 2, "set: Illegal option -o $n");   # [XCU 2.8.1]
        my $l = $OPT{$n} // ''; $on ? ($o->{$l} = 1) : delete $o->{$l}; next }
      # -x, -v, -n (D17: ProcSS::xtrace, b_dot, x_cmd); -h: nothing to do; -b, +m: no job control here [XCU 2.15 set]
      if ($l =~ /^[eufCabxvnh]\z/ || $l eq 'm' && !$on) { $on ? ($o->{$l} = 1) : delete $o->{$l}; next }
      return unsupported($c, "'set -m'") if $l eq 'm';   # job control: A4, as the parser has it [XCU 2.15 set -m: A4]
      return sfail($c, 2, "set: Illegal option $sg$l") } }   # [XCU 2.8.1]
  $c->{sh}{args} = [@a] if $ops || @a;   # [XCU 2.15 set: operands replace all of $1...]
  $k->(0) }

sub b_shift {   # shift [N] [XCU 2.15 shift]
  my ($c, $argv, $env, $k) = @_; my $n = $argv->[1] // 1; my $a = $c->{sh}{args};
  return sfail($c, 2, "shift: Illegal number: $n") unless ProcSS::ok_num($n, 0);   # NV1 (X46): -1, x1 at run time
  # [XCU 2.15 shift: n invalid: the shell may exit; A5: it does]
  $n += 0;
  return sfail($c, 2, "shift: can't shift that many") if $n > @$a;   # [XCU 2.15 shift: n > $#: may exit; A5]
  splice @$a, 0, $n; $k->(0) }   # [XCU 2.15 shift; n = 0: no change]

sub b_test {   # rule F (post3-0.04): 's1 < s2', 's1 > s2' (also after '!'), which the program refuses, compared here by the
  # collation of the command's locale (LC_ALL, LC_COLLATE, LANG of its environment, as the in-process test of Programs.pm
  # sees them), with the same function, so that both agree (D7; until then by bytes, as both shells; the same in the C
  # locale); every other form: the program, as before (P5) [XCU test: "s1 collates before s2 in the current locale"]
  my ($c, $argv, $env, $k) = @_; my ($n, @a) = @$argv;
  if ($n eq '[') { return ProcSS::spawn($c, $c->{map}, $argv, $env, $k) unless @a && $a[-1] eq ']'; pop @a }
  my $not = @a == 4 && $a[0] eq '!' and shift @a;   # [XCU test: 4 arguments]
  return ProcSS::spawn($c, $c->{map}, $argv, $env, $k) unless @a == 3 && $a[1] =~ /^[<>]\z/;   # [XCU test: 3 arguments]
  require Proc::ShellSpawn::Programs; tie my %v, 'Proc::ShellSpawn::CmdEnv', $c, $env;   # (as spawn gives it to inproc)
  my $r = Proc::ShellSpawn::Programs::collate($a[0], $a[2], \%v) * ($a[1] eq '<' ? -1 : 1) > 0; $r = !$r if $not;
  $k->($r ? 0 : 1) }   # [XCU test EXIT STATUS]

my %WHO = (u => 0700, g => 070, o => 07, a => 0777);   # the bits that a clause's "who" names
my %PERM = (r => 0444, w => 0222, x => 0111, s => 0, t => 0);   # a permission's bits, for every who (X: see below)
my %COPY = (u => 6, g => 3, o => 0);   # where the three bits of u, g or o stand, for a clause that copies them
my %BIT = (r => 4, w => 2, x => 1);
sub umask_sym {   # the mask that the symbolic mode $m (chmod's grammar: [ugoa]*, then +, - or = with r w x X s t, or one
  # of u g o to copy) makes of mask $u, or undef if $m is none; each clause and action in turn, on the permissions the mask
  # leaves; no who: a, as both shells; s, t: no permission bits, nothing (as dash) [XCU umask: chmod's symbolic_mode]
  my ($m, $u) = @_; my $p = ~$u & 0777; my $x0 = $p & 0111;   # X: x where some x was there before (chmod)
  for my $cl (split /,/, $m, -1) {
    my ($who, $acts) = $cl =~ /^([ugoa]*)((?:[-+=](?:[ugo]|[rwxXst]*))+)\z/ or return undef;
    my $w = 0; $w |= $WHO{$_} for split //, $who || 'a';
    while ($acts =~ /([-+=])([ugo]|[rwxXst]*)/g) {
      my ($op, $perm) = ($1, $2); my $b = 0;
      if (exists $COPY{$perm}) { $b = (($p >> $COPY{$perm}) & 7) * 0111 }   # g=u: u's bits now
      else { $b |= $_ eq 'X' ? ($x0 ? 0111 : 0) : $PERM{$_} for split //, $perm }
      $b &= $w;
      $p = $op eq '+' ? $p | $b : $op eq '-' ? $p & ~$b : ($p & ~$w) | $b } }   # [XCU umask: + clears mask bits, - sets them]
  ~$p & 0777 }
sub b_umask {   # umask [-S]... [--] [MASK]: MASK in octal, or symbolic (umask_sym) [XCU umask]
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my $S;
  while (@a && $a[0] =~ /^-./) {   # -S and '--' read first: '-w' needs '--' before it [XCU umask (12.2 G10); -S]
    my $o = shift @a; last if $o eq '--';
    return ProcSS::msg($c, "umask: Illegal option -$1", ProcSS::done($k, 2)) if $o =~ /^-S*([^S])/;   # as dash [XCU umask: >0]
    $S = 1 }
  my ($u, $m) = ($c->{sh}{umask}, $a[0]);
  unless (defined $m) {   # no mask: the mask, reusable [XCU umask STDOUT]
    return ProcSS::put($c, 1, sprintf("%04o\n", $u), ProcSS::done($k, 0)) unless $S;   # [XCU umask: format unspec: %04o, as both]
    my @w = map { my $b = 7 & ~($u >> $_); join '', grep $b & $BIT{$_}, qw(r w x) } 6, 3, 0;
    return ProcSS::put($c, 1, "u=$w[0],g=$w[1],o=$w[2]\n", ProcSS::done($k, 0)) }   # umask -S (parser item P4) [XCU umask -S]
  # a mask: no output, even with -S; an invalid one: dash's message, status 2, the mask unchanged [XCU umask STDOUT, EXIT STATUS]
  # (operands after the first: as both shells, ignored; bits above 0777: as dash, dropped) [XCU umask unspec: A5]
  my $new = $m =~ /^[0-9]/ ? ($m =~ /^[0-7]+\z/ ? oct(substr $m, -3) & 0777 : undef) : umask_sym($m, $u);
  defined $new or return ProcSS::msg($c, "umask: Illegal " . ($m =~ /^[0-9]/ ? 'number' : 'mode') . ": $m", ProcSS::done($k, 2));
  $c->{sh}{umask} = $new; $k->(0) }   # [XCU umask: octal: those bits]

sub b_unset {   # unset [-f | -v]... [--] [NAME]... [XCU 2.15 unset]
  my ($c, $argv, $env, $k) = @_; my (undef, @n) = @$argv; my $sh = $c->{sh};
  my $f = 'v';   # options, as dash reads them (from expansions; the parser takes only -f or -v): -f, -v, grouped or not, the
  while (@n && $n[0] =~ /^-./) {   # last counts; '--' ends them [XCU 2.15 unset (12.2 G5, G10); -f with -v: A5]
    my $o = shift @n; last if $o eq '--';
    return sfail($c, 2, "unset: Illegal option -$1") if $o =~ /^-[fv]*([^fv])/;   # [XCU 2.8.1]
    $f = substr $o, -1 }
  for (@n) {
    if ($f eq 'f') { delete $sh->{cmd}{$_}; next }   # [XCU 2.15 unset -f]
    # X35 (the user, 2026-11-08: as dash): a word that is not a name, from an expansion (a literal one the parser
    # rejects), stops the shell with status 2, as any error of a special builtin; the names before it are already unset [XCU 2.8.1]
    return sfail($c, 2, "unset: $_: bad variable name") unless /^[A-Za-z_][A-Za-z0-9_]*\z/;
    return sfail($c, 2, "unset: $_: is read only") if $sh->{ro}{$_};   # [XCU 2.15 unset: readonly; 2.8.1]
    delete $sh->{vars}{$_}; delete $sh->{exp}{$_} }   # [XCU 2.15 unset; no option: unspec, A5]
  $k->(0) }

# ------------------------------------------------------------------ signals and jobs: kill, trap, wait
our %SIGNUM; *SIGNUM = \%Proc::Spawner::SIGNUM;   # signal names => numbers: Proc::Spawner's table (JH3, part e)
my %SIGNAME = (%Proc::Spawner::SIGNAME, 0 => 'EXIT');   # numbers => names: its table too, and 0 as the shells have it
# [XCU 2.15 trap: 0 is EXIT; numbers: XSI; any case: an extension]
my %STDSIG = map +($_ => 1), qw(ABRT ALRM BUS CHLD CONT FPE HUP ILL INT KILL PIPE QUIT SEGV STOP SYS TERM TRAP TSTP TTIN TTOU
  URG USR1 USR2 VTALRM WINCH XCPU XFSZ);   # names a condition may have where Perl has no such signal (Windows: USR1, ...)
sub b_kill {   # kill [-s NAME | -NAME | -N] [--] ID...: with $$ among the IDs the shell takes the signal itself (F9); every
  # other form goes to the program kill [XCU kill]
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my $sh = $c->{sh};
  # JH4, part c (the user, 2026-11-14: way A, provisionally; X63): the options are read once: -s NAME, or one word of a
  # dash with letters and digits that does not start with -l; then a '--'.  $s: the signal; @ids: the process IDs
  # [XCU kill: -s NAME, -N, -NAME (XSI), '--'; a negative first: a signal]
  my ($s, @ids) = ('TERM', @a);
  if (@ids && $ids[0] eq '-s') { shift @ids; $s = shift @ids }
  elsif (@ids && $ids[0] =~ /^-([0-9A-Za-z]+)\z/ && $ids[0] !~ /^-l/) { $s = $1; shift @ids }
  my $dd = @ids && $ids[0] eq '--' ? shift @ids : undef;
  # K0 (the user, 2026-11-05): a signal (-N, -NAME, -s NAME), maybe '--', and no process ID: as both shells, status 2,
  # with dash's text (the program kill: status 1, a long usage text).  'kill -s' alone: the program [XCU kill: >0]
  return ProcSS::msg($c, "kill: Usage: kill [-s sigspec | -signum | -sigspec] [pid | job]... or\nkill -l [exitstatus]", ProcSS::done($k, 2))
    if !@ids && "@a" ne '-s';
  if (defined $s) { $s = $SIGNAME{$s} // $s if $s =~ /^[0-9]+\z/; $s =~ s/^SIG// }   # [XCU kill -s 0]
  # The shell takes the signal itself only when the signal is one that exists (0 is EXIT here), every word left is a
  # number (a process ID, or a group's with '-') and $$ is among them.  Every other form goes to the program kill as
  # written: it refuses what is no signal or no process ID, and the shell goes on
  # kill is intrinsic: the program is looked up in command -p's PATH, not the shell's (where that has none, as on Windows
  # without @BIN: the shell's, as before) [XCU 1.7: no PATH search; kill (job IDs "if supported"): R-program]
  my $look = (ProcSS::find_cmd($c, 'kill', $DEFPATH))[0] ? $DEFPATH : undef;
  return ProcSS::spawn($c, $c->{map}, $argv, $env, $k, $look)
    unless defined $s && ($s eq 'EXIT' || $SIGNUM{$s}) && !grep(!/^-?[0-9]+\z/, @ids) && grep $_ eq $sh->{pid}, @ids;
  my $harmless = $s =~ /^(?:CHLD|CLD|URG|WINCH|CONT)\z/;   # post4-0.04: by default these do nothing to the shell (0 is EXIT here)
  # [XBD <signal.h> default actions: not in these texts]
  my @other = grep $_ ne $sh->{pid}, @ids;
  my $m = $sh->{main} // $sh;   # $$ is the main shell, also in a subshell: its trap counts (L6) [XCU 2.5.2]
  my $self = sub {
    my $st = shift // 0;   # X131: what the program kill said of the other IDs is kill's status [XCU kill EXIT STATUS]
    my $t = $m->{trap}{$s};
    return ProcSS::defer($k, $st) if $s eq 'EXIT' || $harmless && !defined $t;   # kill -0 $$ only tests; as both shells, status 0
    return ProcSS::defer($k, $st) if defined $t && $t eq '';            # ignored [XCU 2.15 trap]
    return ProcSS::defer($k, $st) if $Proc::ShellSpawn::IGN0{$s};       # X49: ignored on entry, so no trap: nothing, as both shells
    return do { $sh->{q} = $st; run_trap($c, $s, sub { ProcSS::defer($k, $st) }) }   # the action as after kill, status 0, as both
      if defined $t && $m == $sh;   # shells [XCU 2.15 trap; 2.12: after the foreground command]
    if (defined $t) { my $h = $m->{tsub}{$s}; $h->($s) if $h; return ProcSS::defer($k, $st) }   # as a real signal:
                                                                                      # the trap runs in the main shell
    $m->{trap}{EXIT} = '' if exists $m->{trap}{EXIT};         # a death by the signal runs no EXIT trap [XCU 2.15 trap unspec: A5]
    $Proc::ShellSpawn::SIGNALLED = $s;                                 # the caller may die by it too (try.pl does)
    $sh->{die}->(128 + ($SIGNUM{$s} // 15)) };                 # the whole string ends, as sh -c would [XCU 2.8.2 impl-def: both]
  return $self->() unless @other;
  ProcSS::spawn($c, $c->{map}, ['kill', "-$s", (defined $dd ? '--' : ()), @other], $env, sub { $self->(shift) }, $look) }

sub b_trap {   # trap [--] [ACTION] CONDITION...: names in any case, or numbers (P6); KILL and STOP cannot be caught: nothing
  # to do, status 0, as both shells
  # [XCU 2.15 trap: KILL, STOP: undefined: as both shells]
  my ($c, $argv, $env, $k) = @_; my (undef, @sigs) = @$argv; my $sh = $c->{sh};
  my $p;
  if (@sigs && $sigs[0] =~ /^-./) {   # options: -p; '--' ends them; another: an error [XCU 2.15 trap (12.2 G10)]
    my $o = shift @sigs;
    if ($o eq '-p') { $p = 1; shift @sigs if @sigs && $sigs[0] eq '--' }
    elsif ($o ne '--') { return sfail($c, 2, "trap: Illegal option " . substr $o, 0, 2) } }
  if ($p || !@sigs) {   # the list (D17): the conditions that are not in their default state, by their numbers; with -p the
    # conditions named, or all of them, one in its default state with the action '-' [XCU 2.15 trap: "trap -- %s %s ...\n",
    # <action>, <condition>; KILL, STOP with -p: unspecified, left out]
    my @all = ('EXIT', sort { $SIGNUM{$a} <=> $SIGNUM{$b} } grep !/^(?:KILL|STOP)\z/ && exists $SIGNUM{$_}, keys %STDSIG);
    my @want = @sigs ? map +(/^[0-9]+\z/ ? $SIGNAME{$_ + 0} // $_ : uc), @sigs : @all;
    if (my ($bad) = grep $_ ne 'EXIT' && !$STDSIG{$_}, @want) { return ProcSS::msg($c, "trap: $bad: bad trap", ProcSS::done($k, 1)) }
    # In a subshell, until a trap command with operands has run there: the traps as they were when the subshell was
    # entered (x=$(trap), trap | cat) [XCU 2.15 trap: "the commands that were associated with each condition immediately
    # before the subshell environment was entered"; dash 0.5.12 lists none there]
    my $tr = $sh->{trapsaved} // $sh->{trap};
    return ProcSS::put($c, 1, join('', map {
      my $a = exists $tr->{$_} ? $tr->{$_} : $Proc::ShellSpawn::IGN0{$_} ? '' : undef;
      defined $a ? "trap -- " . Proc::ShellSpawn::Builtins::sq($a) . " $_\n" : $p ? "trap -- - $_\n" : () } @want), ProcSS::done($k, 0)) }
  delete $sh->{trapsaved};   # (the list is this shell's own from here on)
  my $act = $sigs[0] =~ /^[0-9]+\z/ ? '-' : shift @sigs;   # a number first: every operand a condition, reset
  # [XCU 2.15 trap: an unsigned decimal integer first: all operands are conditions, reset]
  for my $o (@sigs) {
    my $s = $o =~ /^[0-9]+\z/ ? $SIGNAME{$o + 0} // '' : uc $o;
    # an invalid name or number: a warning, status 1, the shell goes on; the conditions after it are left alone, as dash
    # [XCU 2.15 trap: invalid: a warning, status >0, no error; the rest unspec: A5]
    return ProcSS::msg($c, "trap: $o: bad trap", ProcSS::done($k, 1))
      unless $s eq 'EXIT' || $STDSIG{$s} || exists $SIGNUM{$s} && $s ne 'ZERO';
    next if $s eq 'KILL' || $s eq 'STOP';
    next if $Proc::ShellSpawn::IGN0{$s};   # X49: ignored on entry: cannot be trapped or reset (POSIX; both shells)
    # [XCU 2.15 trap: ignored on entry: cannot be trapped or reset]
    if ($act eq '-') { delete $sh->{trap}{$s} } else { $sh->{trap}{$s} = $act }   # [XCU 2.15 trap: '-' default, '' ignore]
    next if $s eq 'EXIT';   # [XCU 2.15 trap: EXIT at exit]
    next if $sh->{main};   # X51: a subshell runs in this process; a signal sent to it ($$, the group) is the main shell's,
                           #   as in dash, where the subshell is another process (its trap: recorded, for 'trap' and its programs)
    my $w = $sh; weaken $w;   # (the shell, weakly: the context of 'trap' may be gone, as one in a loop is after it)
    my $h = $sh->{tsub}{$s} = sub { return unless $w; push @{$w->{pend}}, $s; $w->{intr}->($s) if $w->{intr} };   # X51: run
                           #   by the list, before its next command (X19): after the foreground command, as POSIX and both
                           #   shells; a wait in progress returns at once (b_wait's intr) [XCU 2.12]
    next unless exists $SIGNUM{$s};   # a signal Perl does not have here (Windows: USR1, ...): only kill ... $$ sends it
    $Proc::ShellSpawn::TRAPSAVE{$s} //= $SIG{$s} // 'DEFAULT';
    $SIG{$s} = $act eq '-' ? $Proc::ShellSpawn::TRAPSAVE{$s} : $act eq '' ? 'IGNORE' : $h }   # queued: the action runs before the
  # main shell's next command (X19: as dash, before what follows the command; X51: not while the command still runs) [XCU 2.12]
  $k->(0) }   # [XCU 2.15 trap EXIT STATUS]
sub run_pending {   # the actions of the signals caught since the last time, in order; then $k (and every other waiter)
  # [XCU 2.12 unspec (order of several pending traps): as caught]
  my ($c, $k) = @_; my $sh = $c->{sh};
  push @{$sh->{twait}}, $k if $k; return if $sh->{tbusy}; $sh->{tbusy} = 1;
  my $abandon = sub { $sh->{tbusy} = 0; $sh->{twait} = [] };   # a return in an action: what waited for it is abandoned
  sub { my $p = $sh->{pend};                                   # (the rest of the function or dot script); the actions
    return run_trap($c, shift @$p, __SUB__, $abandon) if $p && @$p;   # still pending run before the next command
    $sh->{tbusy} = 0; my @w = @{$sh->{twait} // []}; $sh->{twait} = []; $_->() for @w }->() }
sub run_trap {   # a trap's action; $? is kept [XCU 2.15 trap: $? kept; as eval]; $abandon->() before a return in it ends
  # the function or dot script the action interrupted (run_pending's: what waited for the action is dropped)
  my ($c, $s, $k, $abandon) = @_; my $sh = $c->{sh}; my $a = $sh->{trap}{$s}; my $q = $sh->{q};
  return $k && $k->(0) unless defined $a && $a ne '';
  # The loops that the action interrupted are its loops too: break and continue in it act on them, as in both shells;
  # what waited for the action is then dropped (b_break calls tabandon with the loop it goes to)
  my $outer = $c->{loops};
  my $tc = { %$c, held => 0, intrap => 1, trapq => $q,
             tabandon => $abandon && sub { my $to = shift; $abandon->() if grep $_ == $to, @$outer } };
  if (my $fr = $c->{frame}) {   # return in the action ends it and the function or dot script it interrupted, with that
    my $l = $c->{loops};        # one's loops [XCU 2.15 return; 2.9.5]
    $tc->{frame} = { saved => $fr->{saved}, nloops => 0, trapq => $q, ret => sub {
      $abandon->() if $abandon; ProcSS::drop_loops(@$l[($fr->{nloops} // 0) .. $#$l]); $fr->{ret}->(@_) } } }
  run_text($tc, $a, "the action of 'trap'", sub { $sh->{q} = $q; $k->(0) if $k }) }

sub b_wait {   # wait [PID]... [XCU wait]
  my ($c, $argv, $env, $k) = @_; my (undef, @pid) = @$argv; my $sh = $c->{sh}; my $jl = $sh->{jobl};
  shift @pid if @pid && $pid[0] eq '--';   # [XCU 1.4: a first "--" discarded]
  # A job ID is the job (D17, X156): %N, %%, %+, %-, as jobs has them, with its numbers [XCU wait OPERANDS; XBD 3.182].
  # Another form of one (%string), known only now: outside the subset, as in the text (A4)
  if (my ($bad) = grep /^%/ && !/^%(?:[1-9][0-9]*|[%+-])\z/, @pid) { return unsupported($c, "'wait $bad'") }
  my @all = (@{$sh->{ljobs} // []}, @$jl); my %mine = map +($_ => 1), @$jl;
  if (grep /^%/, @pid) {   # the numbers, given as jobs gives them: the lowest one free
    my %used = map +($_->{num} => 1), grep defined $_->{num}, @all;
    for (grep !defined $_->{num}, @all) { my $n = 1; $n++ while $used{$n}; $used{$_->{num} = $n} = 1 } }
  my $job = sub { my $p = shift;
    return (grep +($_->{first} // '') eq $p, @$jl)[0] unless $p =~ /^%(.*)/;
    my ($j) = $1 eq '-' ? (@all > 1 ? $all[-2] : ()) : $1 =~ /^[%+]\z/ ? ($all[-1] // ()) : grep $_->{num} == $1, @all;
    $j && $mine{$j} ? $j : undef };
  # the jobs of the operands, all of them (undef: not known, as if it ended with 127); none: every known job [XCU wait]
  my @j = @pid ? map $job->($_), @pid : @$jl;
  # a job ID that names no job: a message, as dash words it; then as an unknown process: 127 [XCU wait EXIT STATUS]
  my ($nf) = grep $pid[$_] =~ /^%/ && !$j[$_], 0 .. $#pid;
  my $go = sub {
    my $over = 0;
    my $end = sub {   # all have ended: no longer known (nor listed by jobs); the status of the last operand's [XCU wait]
      $over = 1; delete $sh->{intr}; my %w = map +($_ => 1), grep defined, @j; @$jl = grep !$w{$_}, @$jl;
      ProcSS::defer($k, !@pid ? 0 : $j[-1] ? $j[-1]{st} : 127) };   # [XCU wait EXIT STATUS: unknown: 127]
    my @left = grep defined && !defined $_->{st}, @j; my $n = @left;
    return $end->() unless $n;
    $sh->{intr} = sub {   # a signal with a trap (b_trap's handler): wait returns at once, status 128 + its number; then
      return if $over; $over = 1; delete $sh->{intr};   # its action runs (x_list, before the next command); the jobs stay
      ProcSS::defer($k, 128 + ($SIGNUM{$_[0]} // 15)) } unless $sh->{main};   # known [XCU 2.12]
    push @{$_->{waiters}}, sub { $end->() unless $over || --$n } for @left };
  defined $nf ? ProcSS::msg($c, "wait: No such job: $pid[$nf]", $go) : $go->() }

1;

__END__

=head1 NAME

Proc::ShellSpawn::Large - the part of Proc::ShellSpawn that runs what only the parser Proc::ShellSubset::Large takes (EXPERIMENTAL)

=head1 SYNOPSIS

  use Proc::ShellSubset::Large;
  use Proc::ShellSpawn;            # loads this module when it is needed
  my ($status) = Proc::ShellSpawn::run('f() { echo "$#"; }; f a b');

=head1 DESCRIPTION

This module is not for direct use.  L<Proc::ShellSpawn>, which runs shell
command strings, loads it when a string needs it, and calls its functions by
name, through its tables of commands (C<@Proc::ShellSpawn::CMDS>).  Three
parsers can read the strings: L<Proc::ShellSubset::Small>,
L<Proc::ShellSubset> and L<Proc::ShellSubset::Large>; L<Proc::ShellSpawn>
uses the largest that the program has loaded.  This module has the code for
what the parse trees of the largest hold beyond those of the two smaller
ones:

=over 4

=item *

function definitions and calls;

=item *

C<export>, C<readonly> and C<local>, with the lists of C<export -p> and
C<readonly -p>;

=item *

C<exec> with redirections and no command (C<< exec >log >>): the redirections
then hold for the rest of the string;

=item *

the built-in commands C<.>, C<command>, C<eval>, C<getopts>, C<return>,
C<set>, C<shift>, C<trap>, C<umask>, C<unset> and C<wait>;

=item *

the rest of a text read again, with the aliases as they are then, after an
alias was defined or removed in the text of C<eval>, of a dot script or of a
trap's action (decided 2026-12-19; until then such an C<alias> stopped the
shell);

=item *

a part of three commands that are otherwise programs.  A C<kill> whose
target is C<$$>, the shell itself, is done here; every other C<kill> runs
the program.  Of C<test> and C<[>, the comparisons C<< s1 < s2 >> and
C<< s1 > s2 >>, which the programs of coreutils do not know, are done here, by
the order of the command's locale (C<LC_COLLATE>), as the functions of
L<Proc::ShellSpawn::Programs> do them.  Every other form goes on to those
functions or to the program.  For C<pwd> the variable C<PWD> is given the
shell's own directory here, and the rest goes on likewise.

=back

The other built-in commands are in L<Proc::ShellSpawn::Builtins>.  What each
does: F<doc/large-subset/large-subset-spec.md>, sections 3 and 5.

=head1 VARIABLES

=over 4

=item C<$Proc::ShellSpawn::Large::UNSUPPORTED>

248: the exit status with which the shell stops when something outside the
subset shows up only while the string runs (the text of C<eval> that the
parser refuses, say; with the parser's option C<defer>, also a command of the
string that the parser read past).  The message on the standard error is
C<Proc::ShellSubset::Large: ... is not supported>, and it is what
C<Proc::ShellSpawn::run> then returns.  (sh gives the status 2 for a syntax
error; since 2 is common among commands, 248 was chosen, a number that
commands rarely use.)  A program may change the variable.

=item C<$Proc::ShellSpawn::Large::DEFPATH>

C</bin:/usr/bin>: the directories that C<command -p> searches, also with
C<-v> and C<-V>; it has no other use.  It is the value that C<getconf PATH>
prints with glibc (decided 2026-12-19; until then it was C</usr/bin:/bin>).
A program may change it.

=back

=head1 SEE ALSO

L<Proc::ShellSpawn>, L<Proc::ShellSpawn::Builtins>, L<Proc::ShellSubset::Large>.

=cut
