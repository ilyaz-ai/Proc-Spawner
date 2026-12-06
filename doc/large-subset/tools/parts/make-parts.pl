#!/usr/bin/perl
# make-parts.pl: cut the corpus samples the large parser accepts (the ones large-subset-runcompare.pl runs) into P parts.
# Usage: perl make-parts.pl samples.jsonl samples.tsv P OUTDIR     -> OUTDIR/pNN.ids (NN = 01 .. P), one id a line
# The k-th accepted sample (in the order of samples.jsonl, from 0) goes to part int(k / 4) mod P + 1: blocks of four
# neighbours, dealt round, so that each part has samples of every source and an even share of each worker of the
# unsplit run (the runner gives the k-th sample to worker k mod 4).
use strict; use warnings; use JSON::PP; use File::Path 'make_path';
my ($SJ, $ST, $P, $OUT) = @ARGV; defined $OUT && $P =~ /^\d+$/ && $P > 0 or die "usage: $0 samples.jsonl samples.tsv P OUTDIR\n";
my %acc; { open my $in, '<', $ST or die "$ST: $!"; my $h = <$in>; chomp $h; my @h = split /\t/, $h; my %c; @c{@h} = 0 .. $#h;
  while (<$in>) { chomp; my @f = split /\t/, $_, -1; $acc{$f[$c{id}]} = 1 if $f[$c{large}] } }
make_path($OUT); my $w = length $P < 2 ? 2 : length $P; my @fh;
for my $p (1 .. $P) { open $fh[$p], '>', sprintf("%s/p%0*d.ids", $OUT, $w, $p) or die }
my ($k, @n) = (0); open my $in, '<', $SJ or die "$SJ: $!";
while (<$in>) { my $id = decode_json($_)->{id}; next unless $acc{$id}; my $p = int($k / 4) % $P + 1; print { $fh[$p] } "$id\n"; $n[$p]++; $k++ }
close $_ for grep defined, @fh;
printf "%d samples in %d parts, %d to %d each\n", $k, $P, (sort { $a <=> $b } map $_ // 0, @n[1 .. $P])[0, -1];
