#!/usr/bin/perl
# join-prov.pl: large-subset-provenance.tsv with the CALLS marks of every part (corpus-calls, which each part ran on its
# own base run: its PW/pNN/records/large-subset-provenance.tsv marks its samples' rows and leaves the others bare), as
# corpus-calls on the joined base run would make it, without reading that run.
# Usage: perl join-prov.pl PREP.tsv OUT.tsv PART-PROVENANCE.tsv...     (PREP.tsv: prep's, no marks)
# A row is taken from the part whose copy differs from PREP.tsv there; two parts that differ there both is an error.
use strict; use warnings;
my ($P, $OUT, @F) = @ARGV; @F or die "usage: $0 PREP.tsv OUT.tsv PART-PROVENANCE.tsv...\n";
open my $in, '<:raw', $P or die "$P: $!"; my @base = <$in>; close $in;
my @rows = @base; my %from;
for my $f (@F) { open my $p, '<:raw', $f or die "$f: $!"; my @l = <$p>; close $p;
  @l == @base or die "$f: " . scalar(@l) . " lines, $P " . scalar(@base) . "\n";
  for my $i (0 .. $#l) { next if $l[$i] eq $base[$i];
    my ($id) = $l[$i] =~ /^([^\t]*)/; (my $bid) = $base[$i] =~ /^([^\t]*)/; $id eq $bid or die "$f, line " . ($i + 1) . ": $id, not $bid\n";
    die "$id: marked by $from{$i} and by $f\n" if defined $from{$i} && $rows[$i] ne $l[$i];
    $rows[$i] = $l[$i]; $from{$i} = $f } }
open my $o, '>:raw', "$OUT.new" or die; print $o @rows; close $o; rename "$OUT.new", $OUT or die "$OUT: $!";
printf STDERR "%d rows marked, from %d parts\n", scalar(keys %from), scalar(@F);
