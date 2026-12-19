package Proc::ShellSpawn::Builtins;   # builtins run by the large subset: one function per builtin (B1-B3 of "Shell Corpus Gaps")
our $VERSION = '0.16';
use strict; use warnings; use feature 'current_sub';
no warnings 'newline';   # a name that ends in a newline is a file's name as any other: no warning of Perl's (X129)
no warnings 'recursion';   # commands nested 100 deep, or a function that calls itself so often, are no cause for a warning of Perl's (X125)
use Proc::ShellSpawn;
# JU3 (post-0.12, the user, 2026-11-15): the shell layer's functions are called through the alias ProcSS (Proc::ShellSpawn
# sets it), not imported; lines longer than 132 columns because of it stay unwrapped (the user's word, an exception to JQ1)
# POSIX.1-2024 (D7): [XCU u] as specified; [XCU u unspec|impl-def: RULE] RULE decides; [not POSIX: who]; [≠POSIX XCU u] departs
#
# The parts: the table of the names; what the handlers share (report, unsupported, sq); then a sub b_NAME for each
# builtin, in three groups, by name in each: B1, the aliases (alias, unalias); B2, the builtins of an interactive shell
# (one sub for all); B3, those done as dash does them (bg and fg, hash, jobs, times, type, ulimit).

# A builtin counts as implemented when its entry is here; Proc::ShellSpawn looks command names up in
# @Proc::ShellSpawn::CMDS, where this table comes first.  Each handler: NAME->(CONTEXT, ARGV, ENV, K), calls K once.
# alias unalias jobs fg bg hash type ulimit: [XCU 1.7] intrinsic, found without PATH; times: [XCU 2.15] special
my @B2 = qw(history fc bind help compopt logout);   # B2: interactive only; they do nothing here (unless 'dash')
our %CMD = ((map +($_ => [__PACKAGE__ . "::b_$_"]), qw(alias unalias jobs fg bg hash type times ulimit)),
            (map +($_ => [__PACKAGE__ . '::b_interactive']), @B2));
unshift @Proc::ShellSpawn::CMDS, \%CMD;

# ------------------------------------------------------------------ what the handlers share
sub report {   # what a builtin says, in order, then status ST: [1, TEXT] goes to the standard output, [2, MESSAGE] is a
               #   message of the shell's, each written before the next one
  my ($c, $k, $st, @say) = @_;
  ProcSS::loop_async(sub { my $next = shift; my $o = shift @say or return $k->($st);
    $o->[0] == 1 ? ProcSS::put($c, 1, $o->[1], $next) : ProcSS::msg($c, $o->[1], $next) }) }
sub unsupported {   # A4: something outside the subset, found at run time (the module that has it is loaded only here:
                    #   this one may run without it)
  require Proc::ShellSpawn::Large; Proc::ShellSpawn::Large::unsupported(@_) }
sub sq {   # as dash quotes values in listings: in '...', a run of quotes in "..." between two such: 'a'"'"'b'; a leading
           #   quote gives ''"'"..., and after a last quote nothing follows
  my $v = shift; my $q = "'" . $v =~ s/('+)/'"$1"'/gr . "'";
  $q =~ s/"''\z/"/r }

# ------------------------------------------------------------------ B1: alias, unalias
# The parser expands aliases in the lines after their definition; here the table is kept for eval and '.' texts.
sub b_alias {   # alias [--] [NAME | NAME=VALUE]...; no operand: every alias
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my $al = $c->{sh}{alias};
  # In the text of eval or '.' (D17): the texts read after it have the alias, and the lines after the command that ran
  # the text are read again (agen: ProcSS::x_list).  Until post-0.16: outside the subset (A4)
  $c->{sh}{agen}++ if $c->{sh}{intext} && grep /=/, @a;
  shift @a if @a && $a[0] eq '--';   # [XCU 1.4] a first "--" discarded (OPTIONS None); then nothing: the listing
  # [XCU alias STDOUT] "%s=%s\n", quoted for reinput; the order: unspec, B1 sorts (dash: hash order)
  return ProcSS::put($c, 1, join('', map "$_=" . sq($al->{$_}) . "\n", sort keys %$al), ProcSS::done($k, 0)) unless @a;
  my ($out, $err) = ('', '');
  for (@a) {
    if (/^([^=]+)=(.*)\z/s) { $al->{$1} = $2 }
    elsif (exists $al->{$_}) { $out .= "$_=" . sq($al->{$_}) . "\n" }
    else { $err .= "alias: $_ not found\n" } }   # [XCU alias] >0
  ProcSS::put($c, 1, $out, sub { ProcSS::put($c, 2, $err, ProcSS::done($k, $err ne '' ? 1 : 0)) }) }
sub b_unalias {   # unalias -a; unalias [--] NAME...
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my $al = $c->{sh}{alias};
  $c->{sh}{agen}++ if $c->{sh}{intext};   # (as for alias: the lines after the command are read again)
  if (@a && $a[0] eq '-a') { %$al = (); return $k->(0) }   # [XCU unalias -a] (the operands after it: ignored, as dash)
  shift @a if @a && $a[0] eq '--';   # [XBD 12.2 G10] "--" ends the options (the parser refuses it);
                                     #   no operand left: [XCU unalias unspec: A5] status 0, as dash
  my $err = '';
  for (@a) { exists $al->{$_} ? delete $al->{$_} : ($err .= "unalias: $_ not found\n") }   # [XCU unalias] >0
  ProcSS::put($c, 2, $err, ProcSS::done($k, $err ne '' ? 1 : 0)) }

# ------------------------------------------------------------------ B2: interactive-only builtins
sub b_interactive {   # history, fc, bind, help, compopt, logout with any words: nothing (the default), or as dash, which
  # has none of them: a program by that name, or not found
  # history bind help logout: [XCU 2.9.1.4 unspec: B2]; compopt: [XCU 1.7 impl-def: B2]
  # fc: [XCU fc unspec (no history in sh -c): B2]; 'dash': [XCU 1.7] fc intrinsic, never looked up in PATH: not found
  # (dash has no fc; fc is optional, [XCU fc] UP), as type says
  my ($c, $argv, $env, $k) = @_;
  return $k->(0) unless $c->{sh}{interactive} eq 'dash';
  return ProcSS::msg($c, "$argv->[0]: not found", ProcSS::done($k, 127)) if $argv->[0] eq 'fc';   # [XCU 2.9.1.4 1.d, e]
  ProcSS::spawn($c, $c->{map}, $argv, $env, $k) }

# ------------------------------------------------------------------ B3: as dash: bg and fg, hash, jobs, times, type, ulimit
# The names that type and hash know as builtins and keywords
my %DASHBI = map +($_ => 1), qw(. : [ alias bg break cd chdir command continue echo eval exec exit export false fg getopts hash
  jobs kill local printf pwd read readonly return set shift test times trap true type ulimit umask unalias unset wait);
my %DASHKW = map +($_ => 1), qw(! { } case do done elif else esac fi for if in then until while);
my %B2 = map +($_ => 1), @B2;

sub b_bg {   # bg [--] [JOB]..., fg [--] [JOB]: [XCU bg fg] no job control: error
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv;
  shift @a if @a && $a[0] eq '--';   # [XCU 1.4] a first "--" discarded (OPTIONS None)
  my $j = $a[0];
  ProcSS::msg($c, defined $j ? "$argv->[0]: job $j not created under job control" : "$argv->[0]: No current job",
              ProcSS::done($k, 2)) }
*b_fg = \&b_bg;

sub b_hash {   # hash -r; hash [--] [NAME]...; no operand: the remembered paths, a line each [XCU hash]
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my $h = $c->{sh}{hash};
  if (@a && $a[0] eq '-r') { %$h = (); return $k->(0) }   # [XCU hash -r] (the operands after it: ignored, as dash)
  shift @a if @a && $a[0] eq '--';   # [XBD 12.2 G10] "--" ends the options (the parser refuses it); none left: the listing
  # [XCU hash STDOUT] format unspec: B3; [XCU hash] the list emptied when PATH changes (Proc::ShellSpawn's path_hash);
  # [XCU hash] built-ins never reported, also one that ran as a program and was remembered (pwd, test outside %INPROC)
  my $dash = $c->{sh}{interactive} eq 'dash'; my $bi = sub { $DASHBI{$_[0]} || $B2{$_[0]} && !$dash };   # as type names them
  return ProcSS::put($c, 1, join('', map $bi->($_) ? () : "$h->{$_}\n", sort keys %$h), ProcSS::done($k, 0)) unless @a;
  my @bad;
  # [XCU hash] built-ins (B2's names too, unless 'dash': as type says) and functions neither recorded nor reported; a name
  # with '/': [XCU hash unspec: A5]; 'dash': fc not found, never looked up in PATH ([XCU 1.7] intrinsic, as type and
  # b_interactive)
  for (@a) {
    next if $bi->($_) || $c->{sh}{cmd}{$_};
    push(@bad, "$_: not found"), next if $_ eq 'fc' && $dash;
    my ($p, undef, undef, $e) = ProcSS::find_cmd($c, $_, ProcSS::var($c, 'PATH'));
    if (defined $p) { $h->{$_} = $p unless ProcSS::has_dir($_) } else { push @bad, "$_: " . ProcSS::not_found($e) } }   # (X72)
  # one message per name not found, each after the one before; [XCU hash unspec: A5] an error
  report($c, $k, @bad ? 1 : 0, map +[2, "hash: $_"], @bad) }

sub b_jobs {   # jobs [-l | -p]... [--] [%N | %% | %+ | %-]...
  # dash's format in sh -c: "[N] + Running", padded to column 33, without the command's text; -l adds the
  # process ID, -p prints it alone.  In a pipeline element or $( ) the shell's jobs are listed too, as bash does (rule E)
  # Operands %N, %%, %+, %- (post-0.04) list those jobs, in that order; one that does not exist: dash's message, status 2.
  # A job that has ended and was not reported yet: "Done", or "Done(N)" for status N, or, when a signal ended its last
  # command's process, the system's description of the signal ("Terminated", as both shells; D7), once; then it leaves
  # this shell's list (in a pipeline element or $( ), only that shell's copy), and wait no longer knows its process ID,
  # as dash.  -p prints its process ID and keeps it (dash: no status reported).  A job's number: the lowest one free when
  # the shell's jobs are first listed after it started (dash's slots: a number freed by a report is used again), then kept.
  # [XCU jobs STDOUT] "[%d] %c %s %s\n"; [≠POSIX XCU jobs] <command> left out (B3: dash in sh -c)
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my $sh = $c->{sh}; my $f = '';
  $f .= $1 while @a && $a[0] =~ /^-([lp]+)\z/ && shift @a;   # [XCU jobs] -l -p, grouped (XBD 12.2 G5)
  shift @a if @a && $a[0] eq '--';   # [XBD 12.2 G10] "--" ends the options (the parser refuses it)
  my @j = (@{$sh->{ljobs} // []}, @{$sh->{jobl}}); my ($st, %gone) = 0;
  my %used = map +($_->{num} => 1), grep defined $_->{num}, @j;   # [XCU jobs] <job-number> unspec: A5 (dash's slots)
  for (grep !defined $_->{num}, @j) { my $n = 1; $n++ while $used{$n}; $used{$_->{num} = $n} = 1 }
  my $line = sub {   # the line of the job at index I
    my $i = shift; my $j = $j[$i];
    my $pid = $f =~ /[lp]/ ? ProcSS::job_pid($c, $j) // $j->{pids}[0] // 0 : 0;   # (a job without a process gets one: job_pid)
    return "$pid\n" if $f =~ /p/;
    $gone{$j} = 1 if defined $j->{st};   # [XCU jobs] its termination status reported: the job and its process ID removed
    my $h = sprintf "[%d] %s %s", $j->{num}, $i == $#j ? '+' : $i == $#j - 1 ? '-' : ' ', $f =~ /l/ ? "$pid " : '';
    # [XCU jobs] <current> + -; <state> Running, Done, Done(code); terminated by a signal: "visibly distinct" and naming
    # the signal, the format unspecified: strsignal's text, as both shells (A5); where there is no strsignal (Windows),
    # "Signal N"
    my $state = !defined $j->{st} ? 'Running' : !$j->{sig} ? ($j->{st} ? "Done($j->{st})" : 'Done')
      : (Proc::Spawner::__strsignal($j->{sig}))[0] // "Signal $j->{sig}";
    sprintf "%s%-*s\n", $h, 33 - length $h, $state };
  my @say = @a ? () : map +[1, $line->($_)], 0 .. $#j;   # [XCU jobs] the running ones, and those ended, not yet reported
  for (@a) {   # [XCU jobs] job_id (XBD 3.182): %N %% %+ %-
    my ($n) = /^%([0-9]+)\z/;
    my ($i) = defined $n ? grep($j[$_]{num} == $n, 0 .. $#j) : $_ eq '%-' ? $#j - 1 : /^%[%+]\z/ ? $#j : undef;
    if (defined $i && $i >= 0 && !$gone{$j[$i]}) { push @say, [1, $line->($i)] }
    else { push @say, [2, "jobs: No such job: $_"]; $st = 2 } }   # [XCU jobs] >0 (B3: 2)
  for my $l (grep defined, $sh->{ljobs}, $sh->{jobl}) { @$l = grep !$gone{$_}, @$l }
  report($c, $k, $st, @say) }

sub b_times {   # times: the shell's own and its children's user and system time [XCU times]
  my ($c, $argv, $env, $k) = @_; my @t = times;
  my $f = sub { my $s = shift; sprintf '%dm%.6fs', int($s / 60), $s - 60 * int($s / 60) };   # [XCU times] "%dm%fs"
  my $lines = join(' ', map $f->($_), @t[0, 1]) . "\n" . join(' ', map $f->($_), @t[2, 3]) . "\n";
  ProcSS::put($c, 1, $lines, ProcSS::done($k, 0)) }

sub b_type {   # type [--] NAME...: what each name is, a line each, in the operands' order; a name not found is a message
               #   on fd 2 between them [XCU type]
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my $sh = $c->{sh}; my ($st, @say) = 0;
  shift @a if @a && $a[0] eq '--';   # [XCU 1.4] a first "--" discarded (OPTIONS None; the parser refuses it)
  my $dash = $sh->{interactive} eq 'dash';
  my $is = sub { @say && $say[-1][0] == 1 ? ($say[-1][1] .= $_[0]) : push @say, [1, $_[0]] };   # (the lines in one write)
  my $nf = sub { push @say, [2, "$_[0]: not found"]; $st = 127 };   # [XCU 1.4] a diagnostic, on stderr; [XCU type] >0 (A5: 127)
  for my $n (@a) {
    if ($DASHKW{$n}) { $is->("$n is a shell keyword\n") }   # [XCU type STDOUT] format unspec: B3
    elsif (exists $sh->{alias}{$n}) { $is->("$n is an alias for $sh->{alias}{$n}\n") }
    elsif ($sh->{cmd}{$n}) { $is->("$n is a shell function\n") }
    elsif ($Proc::ShellSpawn::SPECIAL{$n}) { $is->("$n is a special shell builtin\n") }
    elsif ($DASHBI{$n} || $B2{$n} && !$dash) { $is->("$n is a shell builtin\n") }   # [XCU type] B2's names: built-ins, as they run
    elsif ($n eq 'fc' && $dash) { $nf->($n) }   # 'dash': [XCU 1.7] fc intrinsic: no PATH search; dash has none (b_interactive)
    # [XCU type; hash] a remembered path: the list is emptied when PATH changes (Proc::ShellSpawn's path_hash)
    elsif (!ProcSS::has_dir($n) && $sh->{hash}{$n}) { $is->("$n is a tracked alias for $sh->{hash}{$n}\n") }
    else {
      my ($p) = ProcSS::has_dir($n) ? (-x ProcSS::path_in($c, $n) && !-d _ ? $n : undef)
        : ProcSS::find_cmd($c, $n, ProcSS::var($c, 'PATH'));
      defined $p ? $is->("$n is $p\n") : $nf->($n) } }
  report($c, $k, $st, @say) }

# ulimit: dash's letters and units; a limit is set only as $Proc::ShellSpawn::REFLEXIVE allows; read: the limits of this Perl process, from getrlimit (Proc::Spawner's
# XSUB; post-0.08: before, /proc/self/limits or a shell's ulimit).  POSIX units: blocks of 512 bytes for -f and -c,
# KiB for -s -d -m -l -v.
# [XCU ulimit] -f, -S by default; units; "%1d\n", "unlimited\n"; -m -l: [not POSIX: dash]; -t: XSI
my %UL = (   # the option's letter => the resource's name, the bytes (or seconds, or files) of one unit
  c => ['CORE', 512], d => ['DATA', 1024], f => ['FSIZE', 512], l => ['MEMLOCK', 1024], m => ['RSS', 1024], n => ['NOFILE', 1],
  s => ['STACK', 1024], t => ['CPU', 1], v => ['AS', 1024]);
sub b_ulimit {   # ulimit [-H | -S | -c | -d | -f | -l | -m | -n | -s | -t | -v]... [--] [LIMIT]
  my ($c, $argv, $env, $k) = @_; my (undef, @a) = @$argv; my ($which, $r, $all) = ('', 'f');
  # -H and -S both: [XCU ulimit unspec: A5] the last one counts, as dash; the resource: the last letter, as dash;
  # -a, other letters, more than one operand: the parser refuses them (B3), so here too
  while (@a && $a[0] =~ /^-(.+)\z/s) {
    my $o = $1; shift @a; last if $o eq '-';   # [XBD 12.2 G10] "--" ends the options
    for (split //, $o) {
      if (/^[HS]\z/) { $which = $_ } elsif ($UL{$_}) { $r = $_ } elsif ($_ eq 'a') { $all = 1 }
      else { return unsupported($c, "'ulimit -$_'") } } }
  my ($name, $div) = @{$UL{$r}};
  my %res = defined &Proc::Spawner::__rlimits ? Proc::Spawner::__rlimits() : ();   # (none on Windows)
  my $rl = $c->{sh}{rlimit} //= {};   # the limits that the text set, in this shell or in the one that it was made in
  if ($all) {   # -a (D17): every limit that is known here, a line each, in dash's words [XCU ulimit -a: the format of a
    return unsupported($c, "'ulimit -a' with a limit") if @a;   # line unspecified]
    my @lab = (t => 'time(seconds)', f => 'file(blocks)', d => 'data(kbytes)', s => 'stack(kbytes)', c => 'coredump(blocks)',
               m => 'memory(kbytes)', l => 'locked memory(kbytes)', n => 'nofiles', v => 'vmemory(kbytes)');
    my $say = '';
    while (my ($o, $lab) = splice @lab, 0, 2) {
      my ($nm, $dv) = @{$UL{$o}};
      my @v = $rl->{$nm} ? @{$rl->{$nm}} : defined $res{$nm} ? Proc::Spawner::__getrlimit($res{$nm}) : () or next;
      my $v = $v[$which eq 'H' ? 1 : 0];
      $say .= sprintf "%-20s %s\n", $lab, $v eq 'unlimited' ? $v : int($v / $dv) }
    return ProcSS::put($c, 1, $say, ProcSS::done($k, 0)) }
  my @v = $rl->{$name} ? @{$rl->{$name}} : defined $res{$name} ? Proc::Spawner::__getrlimit($res{$name}) : ();
  return unsupported($c, "'ulimit -$r'") unless @v;
  if (@a) {   # a limit to set: an action on the shell itself ($Proc::ShellSpawn::REFLEXIVE)
    my $mode = $Proc::ShellSpawn::REFLEXIVE // '';
    return unsupported($c, "'ulimit' setting a limit") unless $mode eq 'process';
    return unsupported($c, "'ulimit' with the limit '$a[0]'") if @a > 1 || $a[0] !~ /\A(?:[0-9]+|unlimited)\z/;   # (as the parser)
    my $new = $a[0] eq 'unlimited' ? $a[0] : $a[0] * $div;
    # -S: the soft limit; -H: the hard one; neither: both, as both shells [XCU ulimit: -H, -S; neither: unspec, as both]
    my ($soft, $hard) = ($which eq 'H' ? $v[0] : $new, $which eq 'S' ? $v[1] : $new);
    my $n = sub { $_[0] eq 'unlimited' ? 9**9**9 : $_[0] };
    # refused as the system refuses it: a soft limit above the hard one; a hard one raised by another than root.  Status 2,
    # as dash (bash: 1)
    my $err = $n->($soft) > $n->($hard) ? 'Invalid argument' : $n->($hard) > $n->($v[1]) && $> ? 'Operation not permitted' : '';
    if (!$err && !$c->{sh}{main}) {   # the string's own shell is this process
      Proc::Spawner::__setrlimit($res{$name}, $soft, $hard) or $err = "$!" }
    return ProcSS::msg($c, "ulimit: error setting limit ($err)", ProcSS::done($k, 2)) if $err;
    # A subshell is this process too: its limit is only kept, and spawn gives it to each program that the subshell
    # starts.  A lower hard limit cannot be given so where posix_spawn starts them (no way back for this process)
    return unsupported($c, "'ulimit' lowering a hard limit in a subshell")
      if $c->{sh}{main} && $n->($hard) < $n->($v[1]) && $> && $Proc::Spawner::PRIMITIVE ne 'fork';
    $rl->{$name} = [$soft, $hard]; return $k->(0) }
  my $v = $v[$which eq 'H' ? 1 : 0];
  ProcSS::put($c, 1, ($v eq 'unlimited' ? $v : int($v / $div)) . "\n", ProcSS::done($k, 0)) }   # [XCU ulimit STDOUT]

1;
__END__

=head1 NAME

Proc::ShellSpawn::Builtins - built-in commands of Proc::ShellSpawn: alias, the job commands, and those of an interactive shell (EXPERIMENTAL)

=head1 SYNOPSIS

  use Proc::ShellSubset::Large;
  use Proc::ShellSpawn;            # loads this module
  # type and jobs write to the standard output of the Perl process
  my ($status) = Proc::ShellSpawn::run('type ls; sleep 1 & jobs');

=head1 DESCRIPTION

This module is not for direct use: L<Proc::ShellSpawn>, which runs shell
command strings (its function C<run>), loads it.  Each of its built-in
commands is one function.  A command counts as built in when the module's
table C<%Proc::ShellSpawn::Builtins::CMD> has an entry for its name: the
name, and as its value an array reference that holds the full name of the
function (C<< mycmd => ['My::Module::mycmd'] >>).  The module puts that table
first in C<@Proc::ShellSpawn::CMDS>, the list of tables in which
L<Proc::ShellSpawn> looks command names up.  Another module can add its own
table the same way:

  unshift @Proc::ShellSpawn::CMDS, \%mine;

The first table that has a name wins, so such a table can add commands and
replace these.  How a command's function is called is described in
F<doc/pspawn-extensions.md>.

The commands need the parser L<Proc::ShellSubset::Large>; C<run> uses the
largest parser that the program has loaded.  The two smaller parsers,
L<Proc::ShellSubset> and L<Proc::ShellSubset::Small>, refuse a string that
names one of these commands: C<run> then runs nothing, and returns the list
C<(undef, $error)>.

=over 4

=item C<alias>, C<unalias>

An alias holds from the line after its definition on, as in dash and bash
(a shell reads a whole line before it runs it).  The parser
L<Proc::ShellSubset::Large> itself puts the alias's value in place of its
name there.  What is left to these two commands is to keep the table of
aliases, for the text of C<eval> and of C<.>, which is parsed later, and to
print it.  The listing is sorted by name (dash lists in the order of its
hash table, bash sorted).  An alias may be defined or removed inside the
text of C<eval>, of C<.> and of a trap's action too (decided 2026-12-19;
until then that stopped the shell with the status 248).  The texts that are
read after it have the change.  The lines after the command that ran the
text were parsed before, without the change; so L<Proc::ShellSpawn> reads
the rest of the text around again, from the next command that starts a line,
with the aliases as they are then.

=item C<jobs>, C<bg>, C<fg>, C<hash>, C<type>, C<times>, C<ulimit>

They do what dash 0.5.12 does in C<sh -c>, the messages and statuses
included, except where POSIX.1-2024 specifies otherwise:

=over 4

=item *

a first argument C<--> is discarded (C<alias>, C<type>, C<bg>, C<fg>) or
ends the options (C<unalias>, C<hash>, C<jobs>, C<ulimit>);

=item *

C<type> writes "not found" to the standard error, with status 127.

=back

A job is a command list that the string started with C<&>.  Its programs
are ordinary processes, which run while the string goes on.  There is no
job control, as there is none in C<sh -c>: C<bg> and C<fg> only give dash's
message for that case, and status 2.

C<jobs> reports a job that has ended once, as C<Done> (it ended with status
0) or C<Done(N)> (with status N), in a line such as C<[1] - Done(3)>; the job
then leaves the list, and C<wait> no longer knows its process ID.  A new job
gets the lowest number that is free.  In both it does as dash.  C<wait>
(L<Proc::ShellSpawn::Large>) takes the job IDs C<%N>, C<%%>, C<%+> and
C<< %- >> with these numbers (decided 2026-12-19); the forms C<%string> and
C<%?string> are outside the subset.

C<ulimit> reports a limit, or with C<-a> every limit that is known here, a
line each, in dash's words (C<-a>: decided 2026-12-19).  A string that sets
a limit is refused by the parser, since that would change the limits of the
Perl process, unless the setting C<PROC_SHELLSPAWN_REFLEXIVE> allows it
(L<Proc::ShellSpawn/ENVIRONMENT>).  Of C<-H>
and C<-S> the last one given counts, as in dash.

=item C<history>, C<fc>, C<bind>, C<help>, C<compopt>, C<logout>

They have a meaning only in an interactive shell.  By default (the option
C<interactive> of L<Proc::ShellSpawn/run> is C<nop>) all six do nothing and
return 0, as bash mostly does, and C<type> calls them built in.  With
C<< interactive => 'dash' >> they
do what dash does, which has none of them: a program of that name is run if
C<PATH> has one, and otherwise the result is "not found", status 127.  With
that option C<fc> is the exception: POSIX never looks it up in C<PATH>, so it
is always "not found", 127.  The parser, L<Proc::ShellSubset::Large/parse>,
takes the same option; with its value C<reject> it refuses the six.

=back

=head1 POSIX CONFORMANCE

Where POSIX.1-2024 specifies what these commands do, they do that; where it
leaves the choice open, they mostly do as dash.  The comments in the code
cite the sections.

One departure is left, in C<jobs> (XCU jobs): it leaves out a job's command,
as dash does in C<sh -c>.  (A job that a signal ended is shown by the
system's description of the signal, C<Terminated> for SIGTERM, as dash and
bash show it; where the system has none, on Windows, by C<Signal N>.)

That the commands of an interactive shell do nothing is within what POSIX
allows.  It leaves C<history>, C<bind>, C<help> and C<logout> unspecified
(XCU 2.9.1.4, step 1.b).  C<fc> acts on the commands entered to an
interactive shell.  C<compopt>, which POSIX does not name, is run here
without a search of C<PATH>; XCU 1.7 leaves such further commands to the
implementation.

Every known departure of the distribution with the default settings, the
settings and options that conform or depart, and what the claim rests on:
L<README.md, "POSIX conformance"|https://metacpan.org/dist/Proc-Spawner/view/README.md#my-posix-conformance>.

=head1 SEE ALSO

L<Proc::ShellSpawn>, L<Proc::ShellSpawn::Large>;
F<doc/large-subset/large-subset-spec.md>, the table "Builtins": which forms
of each command are taken.

=cut
