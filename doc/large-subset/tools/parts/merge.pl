#!/usr/bin/perl
# merge.pl: the jobs' runs (parts.mk, PW/JOB) joined into one corpus directory, as one unsplit corpus-all would have left
# them, for the central step (central.mk).
# Usage: perl merge.pl [-n] samples.jsonl CORPUS JOBDIR[=SUBDIR,...]...     all at once
#        perl merge.pl -a samples.jsonl CORPUS JOBDIR[=SUBDIR,...]...     added to what CORPUS holds (a job as it arrives)
#        perl merge.pl -check CORPUS                                       no sample twice in a run directory
# JOBDIR=SUBDIR,...: only those subdirectories of it (an env-variants job's env/, an endmodes job's endmodes/: not its
# own run/).  Every directory holding run-K.jsonl (a runner's OUTDIR) gets, under CORPUS at the same relative path, each
# run-K.jsonl made of the jobs' lines: all at once, sorted in the order of samples.jsonl (the order in which the unsplit
# run's worker K runs them; a sample in two jobs is an error); with -a, appended (the tools read records by their id,
# not by their place).  The other files of such a directory (env.txt, programs.txt, setup.txt, calls.txt, end.txt) and
# every other file outside the run directories: copied unless CORPUS has it; where the copies differ, listed (calls.txt
# names the SHA-256 of large-subset-provenance.tsv, which each part marked from its own run: expected).  Skipped: the
# stamps, the jobs' records/ (of their samples only), the shared inputs (parts.mk's PINPUTS, links or the files some tar
# makes of them).  builtins.jsonl (each part's answers of corpus-builtins, which central.mk reuses): the lines of all,
# each distinct line once.  -n: only list.
use strict; use warnings; use JSON::PP; use File::Find; use File::Path 'make_path'; use File::Copy 'copy'; use Digest::SHA;
my $MODE = @ARGV && $ARGV[0] =~ /^-(n|a|check)\z/ ? (shift, $1)[1] : '';
if ($MODE eq 'check') { my $C = shift // die "usage: $0 -check CORPUS\n"; my ($n, $bad) = (0, 0);
  find({ no_chdir => 1, wanted => sub { return unless -d $_; my @g = glob "$_/run-*.jsonl"; return unless @g; my %seen;
    for my $f (@g) { open my $in, '<', $f or die; while (my $l = <$in>) { my ($id) = $l =~ /"id":"((?:[^"\\]|\\.)*)"/; $n++;
        $bad++, print "twice: $_ $id\n" if $seen{$id}++ } } } }, $C);
  print "$n records, $bad twice\n"; exit($bad ? 1 : 0) }
my ($SJ, $OUT, @P) = @ARGV; @P or die "usage: $0 [-n|-a] samples.jsonl CORPUS JOBDIR...\n";
my %ord; unless ($MODE eq 'a') { open my $in, '<', $SJ or die "$SJ: $!"; my $i = 0; while (<$in>) { my ($id) = /^\{"id":"([^"\\]*)"/; $id //= decode_json($_)->{id}; $ord{$id} = $i++ } }
my (%runs, %files);   # relative run file => [jobs' paths]; relative other file => [paths]
for my $arg (@P) { my ($p, $only) = split /=/, $arg, 2; $p =~ s{/+\z}{};
  my @sub = defined $only ? map { "$p/$_" } split /,/, $only : ($p);
  find({ no_chdir => 1, wanted => sub { return if -l $_ || !-f _; (my $r = $_) =~ s{^\Q$p\E/}{};
    return if $r =~ m{(?:^|/|\.)done\z};   # the stamps (.done, calls.done, .job-done, ...)
    return if $r =~ m{^records/};          # the job's records, of its samples only (central.mk makes them again)
    return if $r =~ m{^(?:corpora|samples\.jsonl|large-scan\.jsonl|samples\.tsv|drops\.tsv|parse\.txt)(?:/|\z)};   # the shared inputs
    push @{ ($r =~ m{(^|/)run-\d+\.jsonl\z} ? \%runs : \%files)->{$r} }, $_ } }, grep -d, @sub) }
my $dir = sub { make_path($OUT . '/' . ($_[0] =~ s{/?[^/]*\z}{}r)) };
my ($nl, %seen, @dup) = (0);
for my $r (sort keys %runs) { my @l;
  for my $f (@{$runs{$r}}) { open my $in, '<', $f or die "$f: $!"; while (my $l = <$in>) {
      my ($id) = $l =~ /"id":"((?:[^"\\]|\\.)*)"/; defined $id or die "$f: a line that is no record\n";
      push @dup, "$r $id" if $seen{"$r\0$id"}++; push @l, [$ord{$id} // 1e9, $l] } }
  $nl += @l; next if $MODE eq 'n'; $dir->($r);
  if ($MODE eq 'a') { open my $o, '>>', "$OUT/$r" or die; print $o map $_->[1], @l; close $o }
  else { open my $o, '>', "$OUT/$r" or die; print $o map $_->[1], sort { $a->[0] <=> $b->[0] } @l; close $o } }
for my $r (grep m{(?:^|/)builtins\.jsonl\z}, sort keys %files) { my @f = @{delete $files{$r}}; my (%u, @l);   # joined
  if ($MODE eq 'a' && open my $in, '<', "$OUT/$r") { $u{$_}++ for <$in> }
  for my $f (@f) { open my $in, '<', $f or die "$f: $!"; push @l, grep !$u{$_}++, <$in> }
  printf "joined: %s (%d jobs, %d new lines)\n", $r, scalar @f, scalar @l; next if $MODE eq 'n';
  $dir->($r); open my $o, $MODE eq 'a' ? '>>' : '>', "$OUT/$r" or die; print $o @l; close $o }
my $diff = 0;
for my $r (sort keys %files) { my @f = @{$files{$r}}; push @f, "$OUT/$r" if $MODE eq 'a' && -f "$OUT/$r";
  my %h; push @{ $h{Digest::SHA->new(256)->addfile($_)->hexdigest} }, $_ for @f;
  if (keys %h > 1) { $diff++; printf "differs (%d versions): %s\n", scalar(keys %h), $r }
  next if $MODE eq 'n' || -f "$OUT/$r" && $MODE eq 'a'; $dir->($r); copy($f[0], "$OUT/$r") or die "$r: $!" }
printf "%d run files, %d records, %d other files (%d differ), %d samples twice\n", scalar(keys %runs), $nl, scalar(keys %files), $diff, scalar @dup;
print "  twice: $_\n" for @dup[0 .. ($#dup < 9 ? $#dup : 9)];
exit(@dup ? 1 : 0);
