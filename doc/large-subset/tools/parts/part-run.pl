#!/usr/bin/perl
# part-run.pl: stands in for doc/corpus.mk's CRUN (unshare -n perl large-subset-runcompare.pl) when the corpus is run in
# parts, one part of the samples per make (make CRUN='perl part-run.pl PART.ids' ...).  For each invocation it
#  - runs only the samples of the part: -only becomes the command's own selection (if any) intersected with PART.ids;
#    an empty intersection: the runner is not started, its OUTDIR gets empty run-K.jsonl (what the runner would leave;
#    the runner's own files env.txt, programs.txt, ... are missing there); with PART_RUN_EMPTY=1 the runner runs on the
#    id __none__ instead (an empty -only would mean every sample);
#  - gives each sample the worker (BASE/wK, user rcK) the unsplit run would give it: unless the command names its own
#    -workers-from, a directory of run-K.jsonl lines {"id":...} is made from the whole selection of the command (the
#    accepted samples of samples.tsv, in the order of samples.jsonl, within -only and -setup), the K of a sample being
#    its index there modulo -j (the runner's own rule for a fresh run, but over every sample, not the part's alone);
#  - holds an exclusive lock (/var/lock/corpus-runner.lock) while the runner runs: two runners in one container share
#    BASE/dist, BASE/bin, BASE/real, BASE/quiet, which each removes and makes again at its start, and the users
#    rc0..rc3, whose processes each kills after every sample.  So make -j N is safe; the runs still go one at a time.
# Prints one line to stderr per invocation: part, OUTDIR, samples of the selection, of the part, seconds.
use strict; use warnings; use JSON::PP; use Fcntl ':flock'; use File::Path 'make_path'; use Cwd 'abs_path';
my $PART = shift // die "usage: $0 PART.ids RUNCOMPARE-ARGS...\n";
my $RC = $ENV{PART_RUNCOMPARE} // 'doc/large-subset/tools/large-subset-runcompare.pl';
my @a = @ARGV;
my %val = map +($_ => 1), qw(j n only env base run shells workers-from standin setup after end programs calls);
my (%o, @pos, @rest);   # options as given (last wins), positional arguments; @rest: the argument list minus -only
for (my $i = 0; $i < @a; $i++) {
  if ($a[$i] =~ /^--?([a-z][a-z-]*)$/ && $val{$1}) { $o{$1} = $a[$i + 1]; push @rest, $a[$i], $a[$i + 1] unless $1 eq 'only'; $i++ }
  elsif ($a[$i] =~ /^--?q$/) { $o{q} = 1; push @rest, $a[$i] }
  else { push @pos, $a[$i]; push @rest, $a[$i] } }
@pos == 3 or die "$0: expected samples.jsonl samples.tsv OUTDIR, got @pos\n";
my ($SJ, $ST, $OUT) = @pos; my $J = $o{j} // 4;
sub ids { my $s = shift; return undef unless defined $s;
  my @i = $s =~ /^\@(.*)/s ? do { open my $in, '<', $1 or die "$1: $!"; map { /^([^#\t\n][^\t\n]*)/ ? $1 : () } <$in> } : split /,/, $s;
  +{ map +($_ => 1), grep length, @i } }
my $only = ids($o{only}); my $part = ids("\@$PART");
my $setup; if (defined $o{setup}) { open my $in, '<', $o{setup} or die "$o{setup}: $!"; $setup = { map { (decode_json($_)->{id} => 1) } <$in> } }
my %acc; { open my $in, '<', $ST or die "$ST: $!"; my $h = <$in>; chomp $h; my @h = split /\t/, $h; my %c; @c{@h} = 0 .. $#h;
  while (<$in>) { chomp; my @f = split /\t/, $_, -1; $acc{$f[$c{id}]} = 1 if $f[$c{large}] } }
my @sel; { open my $in, '<', $SJ or die "$SJ: $!";
  while (<$in>) { my $id = /^\{"id":"([^"\\]*)"/ ? $1 : decode_json($_)->{id};   # (decode_json for every line: 2 s a call)
    push @sel, $id if $acc{$id} && (!$only || $only->{$id}) && (!$setup || $setup->{$id}) } }
my @mine = grep $part->{$_}, @sel;
my $pdir = abs_path($PART) =~ s{[^/]*\z}{}r; make_path("$pdir/sel");
(my $tag = abs_path($OUT) // $OUT) =~ s{[^\w.-]+}{_}g;
my $of = "$pdir/sel/$tag.ids"; open my $f, '>', $of or die "$of: $!"; print $f map "$_\n", @mine ? @mine : '__none__'; close $f;
my @wf;
if (!defined $o{'workers-from'} && @mine) { my $d = "$pdir/sel/$tag.workers"; make_path($d); unlink glob "$d/run-*.jsonl";
  my @fh; for my $k (0 .. $J - 1) { open $fh[$k], '>', "$d/run-$k.jsonl" or die }
  for my $i (0 .. $#sel) { next unless $part->{$sel[$i]}; print { $fh[$i % $J] } encode_json({ id => $sel[$i] }), "\n" }
  close $_ for @fh; @wf = ('-workers-from', $d) }
if (!@mine && !$ENV{PART_RUN_EMPTY}) {   # nothing of the part to run: the runner would only write its empty run-K.jsonl (2 to 3 s)
  make_path($OUT); for my $k (0 .. $J - 1) { open my $e, '>>', "$OUT/run-$k.jsonl" or die "$OUT: $!"; close $e }
  printf STDERR "part-run: %s %s: 0 of %d selected, skipped\n", $PART, $OUT, scalar @sel; exit 0 }
open my $lk, '>', '/var/lock/corpus-runner.lock' or die "lock: $!"; flock $lk, LOCK_EX or die "flock: $!";
my $t = time;
my $rc = system('unshare', '-n', $^X, $RC, @wf, '-only', "\@$of", @rest);
printf STDERR "part-run: %s %s: %d of %d selected, %d s, status %d\n", $PART, $OUT, scalar @mine, scalar @sel, time - $t, $rc >> 8;
close $lk; exit($rc == -1 ? 127 : $rc >> 8 || ($rc & 127 ? 128 + ($rc & 127) : 0));
