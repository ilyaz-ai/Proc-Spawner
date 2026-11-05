#!/usr/bin/perl
# large-subset-runreport.pl (post4-0.04, 2026-11-05): compare what dash, bash --posix and Proc::ShellSpawn did with each
# corpus sample (large-subset-runcompare.pl's OUTDIR/run-*.jsonl).
# Usage: perl large-subset-runreport.pl [-l LIST.tsv] [-q QDIR] OUTDIR
#   prints a table per source; -l writes one line per sample where ours differs: id, class, parts, verdict, text excerpt.
#   -q QDIR (large-subset-runcompare.pl -q's output): two tables more, for the samples where a program the subset runs in
#   place of a builtin (echo, printf, test, [, kill, pwd: "coreutils") is involved, and for the others.  Involved: ours
#   handed it a call (QDIR's log; not a call that another program makes, such as xargs kill, the same in every shell), or the name stands where a command does in the text (this catches the calls ours
#   answers itself in place of the program: K0, rule F, kill $$).
#   -x: also the atomic calls of external programs (not the coreutils ones): where dash and bash call the same programs
#   with the same arguments, does ours, call by call (missing calls, extra calls)?
# Before comparing, each shell's own prefix is taken off its messages ("dash: 1: ", "bash: line 1: ", "bash: ",
# "sh: 1: ", "sh: ", also after a path, and for dash and bash also inside a line): the wording after it is still
# compared, but as a multiset of characters, because the shells write a message of a pipeline element in several
# pieces, which mix with the other elements' (dash: "dash: 1: dash: 1: cannot open f: No such filecolumn: not found").
# So a different wording is seen; a different order of the same messages is not.  The parts compared: status, out, err, rec (the programs
# called, with their arguments, sorted: pipeline elements run at once), files (what the run's directory holds afterwards).
# Classes:  same      all three agree
#           msg=dash, msg=bash, msg-own: status, out, rec and files agree in all three, only the messages (err)
#                     differ: ours are worded as dash's, as bash's, or as neither (dash and bash word many alike
#                     messages differently: "not found" / "command not found")
#           OURS      dash and bash agree, ours differs, beyond the messages (the work list for accepted samples)
#           =dash, =bash, neither: dash and bash differ beyond the messages; ours agrees with dash, with bash, or
#                     with neither (messages ignored here)
#           timeout   a shell ran out of time (5 s); not compared
use strict; use warnings; use JSON::PP; use Getopt::Long;
my ($LIST, $QD, $X); GetOptions('l=s' => \$LIST, 'q=s' => \$QD, 'x' => \$X) && @ARGV == 1 or die "usage: $0 [-l LIST.tsv] [-q QDIR] [-x] OUTDIR\n";
my %TOOL = map +($_ => 1), qw(echo printf test [ kill pwd);
my $CMD = qr/(?:^|[;&|({!`]\s*|\$\(\s*|\b(?:then|do|else|elif|command|exec|time|xargs|env)\s+|&&\s*|\|\|\s*)(?:echo|printf|test|\[|kill|pwd)(?=[\s;&|)`]|\z)/m;
my %INV;   # sample id => 1 if a coreutils tool is involved
if ($QD) { for my $f (glob "$QD/run-*.jsonl") { open my $in, '<', $f or die;
  while (<$in>) { my $s = eval { decode_json($_) } or next;
    for (split /\n/, $s->{ours}{rec} // '') { my $who = s/^([^\035\037]*)\035// ? $1 : 'perl';   # the caller (-q logs it)
      $INV{$s->{id}} = 1 if $who =~ /^perl/ && $TOOL{(split /\037/)[0] // ''} } } } }
my @P = qw(status out rec files);   # the messages (err) separately
my %PFX = (dash => qr/(?:\S*\/)?dash: \d+: /, bash => qr/(?:\S*\/)?bash: (?:line \d+: )?/, ours => qr/(?:^|(?<=\n))sh: /);
sub norm { my ($r, $sh) = @_; my %n = %$r;
  $n{err} =~ s/$PFX{$sh}//g;                   # dash and bash: also inside a line, where pipeline elements' messages mixed
  $n{err} = join '', sort split //, $n{err} =~ s/\n//gr;   # so the messages compare as a multiset of characters
  $n{rec} = join "\n", sort split /\n/, $n{rec};   # pipeline elements log in any order
  \%n }
my (%t, %parts, %srcs, @list, $total);
for my $f (glob "$ARGV[0]/run-*.jsonl") {
  open my $in, '<', $f or die;
  while (<$in>) {
    my $s = eval { decode_json($_) } or next; $total++;
    my ($d, $b, $o) = map norm($s->{$_}, $_), qw(dash bash ours);
    my $diff = sub { my ($x, $y) = @_; grep $x->{$_} ne $y->{$_}, @P };
    my $cls; my @dp;
    if (grep { $_->{status} =~ /^(?:124|137)\z/ } $d, $b, $o) { $cls = 'timeout' }
    elsif (!$diff->($d, $b) && !$diff->($d, $o)) {
      $cls = $d->{err} eq $b->{err} && $d->{err} eq $o->{err} ? 'same' : $o->{err} eq $d->{err} ? 'msg=dash'
           : $o->{err} eq $b->{err} ? 'msg=bash' : 'msg-own' }
    elsif (!$diff->($d, $b)) { @dp = $diff->($d, $o); $cls = 'OURS' }
    else { $cls = !$diff->($o, $d) ? '=dash' : !$diff->($o, $b) ? '=bash' : 'neither'; @dp = $diff->($d, $b) }
    $t{$s->{src}}{$cls}++; $t{ALL}{$cls}++; $srcs{$s->{src}} = 1;
    if ($QD) { my $g = $INV{$s->{id}} || ($s->{text} // '') =~ $CMD ? 'coreutils involved' : 'no coreutils'; $t{"$g:$s->{src}"}{$cls}++; $t{"$g:ALL"}{$cls}++ }
    if ($cls =~ /^(?:OURS|neither|msg-own)\z/) {
      $parts{$cls}{join '+', @dp}++;
      (my $x = $s->{text} // '') =~ s/\s+/ /g;
      push @list, join "\t", $s->{id}, $cls, join('+', @dp), $s->{verdict} // '', substr($x, 0, 120) } } }
die "no results in $ARGV[0]\n" unless $total;
my @C = qw(same msg=dash msg=bash msg-own OURS =dash =bash neither timeout);
for my $g ('', $QD ? ('coreutils involved:', 'no coreutils:') : ()) {
  print "\n", $g =~ s/:$//r, ":\n" if $g;
  printf "%-20s %7s %s\n", 'source', 'n', join ' ', map sprintf('%8s', $_), @C;
  for my $src (sort(keys %srcs), 'ALL') { my $n = 0; $n += $_ for values %{$t{"$g$src"} // {}}; next unless $n;
    printf "%-20s %7d %s\n", $src, $n, join ' ', map sprintf('%8d', $t{"$g$src"}{$_} // 0), @C } }
for my $c (qw(OURS neither)) { print "\n$c, by the parts that differ", $c eq 'OURS' ? " (ours against both shells)" : " (dash against bash)", ":\n";
  printf "  %6d  %s\n", $parts{$c}{$_}, $_ for sort { $parts{$c}{$b} <=> $parts{$c}{$a} } keys %{$parts{$c} // {}} }
if ($X) {   # the external calls, call by call
  my %Q = map +($_ => 1), qw(echo printf test [ kill pwd true false); my ($n, $agree, $calls, $ok, $miss, $extra, @odd) = (0) x 6;
  my %ds;   # where dash and bash differ: ours as dash, as bash, as neither
  for my $f (glob "$ARGV[0]/run-*.jsonl") { open my $in, '<', $f or die;
    while (<$in>) { my $s = eval { decode_json($_) } or next;
      next if grep { $s->{$_}{status} =~ /^(?:124|137)\z/ } qw(dash bash ours);
      my %L = map { my $sh = $_; ($sh => [sort grep { length && !$Q{(split /\037/)[0]} } split /\n/, $s->{$sh}{rec} // '']) } qw(dash bash ours);
      next unless grep @{$L{$_}}, qw(dash bash ours); $n++;
      if ("@{$L{dash}}" ne "@{$L{bash}}") { $ds{"@{$L{ours}}" eq "@{$L{dash}}" ? 'as dash' : "@{$L{ours}}" eq "@{$L{bash}}" ? 'as bash' : 'as neither'}++; next }
      $agree++; my (%c, %o); $c{$_}++ for @{$L{dash}}; $o{$_}++ for @{$L{ours}};
      for (keys %c) { my $m = $c{$_} - ($o{$_} // 0); $calls += $c{$_}; $ok += $c{$_} - ($m > 0 ? $m : 0);
        if ($m > 0) { $miss += $m; push @odd, "missing\t$s->{id}\t" . s/\037/ /gr } }
      for (keys %o) { my $x = $o{$_} - ($c{$_} // 0); if ($x > 0) { $extra += $x; push @odd, "extra\t$s->{id}\t" . s/\037/ /gr } } } }
  print "\nExternal calls (not echo, printf, test, [, kill, pwd, true, false), in $n samples that make some:\n",
    "  dash and bash make the same calls in $agree samples: $calls calls; ours makes $ok of them, misses $miss, makes $extra more\n",
    "  dash and bash make different calls in ", $n - $agree, ": ours as dash ", $ds{'as dash'} // 0, ", as bash ", $ds{'as bash'} // 0, ", as neither ", $ds{'as neither'} // 0, "\n";
  print "  $_\n" for @odd }
if ($LIST) { open my $o, '>', $LIST or die; print $o "id\tclass\tparts\tverdict\ttext\n", map "$_\n", sort @list }
