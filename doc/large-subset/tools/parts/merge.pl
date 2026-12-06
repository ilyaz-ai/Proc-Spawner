#!/usr/bin/perl
# merge.pl: the parts' runs (parts.mk, PW/pNN) joined into one corpus directory, as one unsplit corpus-all would
# have left them, for the central step (corpus-threeway, corpus-builtins, the reports: large-subset-rereport.sh).
# Usage: perl merge.pl [-n] samples.jsonl CORPUS PARTDIR[=SUBDIR,...]...
# PARTDIR=SUBDIR,...: only those subdirectories of it (a job's env/ or endmodes/, not its own run/).
# Every directory holding run-K.jsonl (a runner's OUTDIR) gets, under CORPUS at the same relative path, each run-K.jsonl
# made of the parts' lines, sorted in the order of samples.jsonl (the order in which the unsplit run's worker K runs
# them); a sample in two parts is an error.  The other files of such a directory (env.txt, programs.txt, setup.txt,
# calls.txt, end.txt) and every other file outside the run directories: copied from the first part that has it; where the
# parts' copies differ, listed (calls.txt names the SHA-256 of large-subset-provenance.tsv, which each part marked from its
# own run: expected).  The shared inputs (parts.mk's PINPUTS, links in a part) are skipped, links or not.  builtins.jsonl
# (each part's answers of corpus-builtins, which central.sh reuses): the parts' lines, each distinct line once.  -n: only list.
use strict; use warnings; use JSON::PP; use File::Find; use File::Path 'make_path'; use File::Copy 'copy'; use Digest::SHA;
my $DRY = @ARGV && $ARGV[0] eq '-n' ? shift : 0;
my ($SJ, $OUT, @P) = @ARGV; @P or die "usage: $0 [-n] samples.jsonl CORPUS PARTDIR...\n";
my %ord; { open my $in, '<', $SJ or die "$SJ: $!"; my $i = 0; while (<$in>) { $ord{decode_json($_)->{id}} = $i++ } }
my (%runs, %files);   # relative run file => [parts' paths]; relative other file => [paths]
for my $arg (@P) { my ($p, $only) = split /=/, $arg, 2; $p =~ s{/+\z}{};
  my @sub = defined $only ? map { "$p/$_" } split /,/, $only : ($p);
  find({ no_chdir => 1, wanted => sub { return if -l $_ || !-f _; (my $r = $_) =~ s{^\Q$p\E/}{};
    return if $r =~ m{(?:^|/|\.)done\z};   # the stamps (.done, calls.done, ...)
    return if $r =~ m{^records/};   # the part's records, of its samples only (central.sh makes them again)
    return if $r =~ m{^(?:corpora|samples\.jsonl|large-scan\.jsonl|samples\.tsv|drops\.tsv|parse\.txt)(?:/|\z)};   # the shared inputs (links; unpacked by some tar as files holding the link's target)
    push @{ ($r =~ m{(^|/)run-\d+\.jsonl\z} ? \%runs : \%files)->{$r} }, $_ } }, grep -d, @sub) }
my ($nl, %seen, @dup) = (0);
for my $r (sort keys %runs) { my @l;
  for my $f (@{$runs{$r}}) { open my $in, '<', $f or die "$f: $!"; while (my $l = <$in>) { my $id = eval { decode_json($l)->{id} };
      defined $id or die "$f: a line that is no record\n"; push @dup, "$r $id" if $seen{"$r\0$id"}++; push @l, [$ord{$id} // 1e9, $l] } }
  @l = map $_->[1], sort { $a->[0] <=> $b->[0] } @l; $nl += @l;
  next if $DRY; make_path($OUT . '/' . ($r =~ s{/?[^/]*\z}{}r)); open my $o, '>', "$OUT/$r" or die; print $o @l; close $o }
my $diff = 0;
for my $r (grep m{(?:^|/)builtins\.jsonl\z}, sort keys %files) { my @f = @{delete $files{$r}}; my (%u, @l);   # joined
  for my $f (@f) { open my $in, '<', $f or die "$f: $!"; push @l, grep !$u{$_}++, <$in> }
  printf "joined: %s (%d parts, %d lines)\n", $r, scalar @f, scalar @l; next if $DRY;
  make_path($OUT . '/' . ($r =~ s{/?[^/]*\z}{}r)); open my $o, '>', "$OUT/$r" or die; print $o @l; close $o }
for my $r (sort keys %files) { my @f = @{$files{$r}}; my %h; push @{ $h{Digest::SHA->new(256)->addfile($_)->hexdigest} }, $_ for @f;
  if (keys %h > 1) { $diff++; printf "differs in the parts (%d versions): %s\n", scalar(keys %h), $r }
  next if $DRY; make_path($OUT . '/' . ($r =~ s{/?[^/]*\z}{}r)); copy($f[0], "$OUT/$r") or die "$r: $!" }
printf "%d run files, %d records, %d other files (%d differ), %d samples in two parts\n", scalar(keys %runs), $nl, scalar(keys %files), $diff, scalar @dup;
print "  twice: $_\n" for @dup[0 .. ($#dup < 9 ? $#dup : 9)];
exit(@dup ? 1 : 0);
