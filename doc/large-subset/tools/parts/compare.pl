#!/usr/bin/perl
# compare.pl: two corpus directories' runs compared record by record (e.g. one merged from parts, one run unsplit).
# Usage: perl compare.pl DIR_A DIR_B
# For every run directory (holding run-K.jsonl) under either: the samples in A only, in B only, in another worker
# (the K of run-K.jsonl), and with another record (the decoded JSON differs); per directory one line, then up to 5 ids
# with the fields that differ.
use strict; use warnings; use JSON::PP; use File::Find;
my ($A, $B) = @ARGV; defined $B or die "usage: $0 DIR_A DIR_B\n";
sub load { my $d = shift; my %r;
  find({ no_chdir => 1, wanted => sub { return unless -f $_ && m{/run-(\d+)\.jsonl\z}; my $k = $1; (my $rel = $File::Find::dir) =~ s{^\Q$d\E/?}{};
    open my $in, '<', $_ or die; while (<$in>) { my $j = decode_json($_); $r{$rel}{$j->{id}} = [$k, $j] } } }, $d); \%r }
my $SORT = $ENV{SORTLOG};   # SORTLOG=1: the log fields (rec, builtins) compared as sorted lines (pipelines log in the order of timing)
sub norm { my $j = shift; return $j unless $SORT; for my $sh (grep ref $j->{$_} eq q(HASH), keys %$j) { for my $f (qw(rec builtins)) { $j->{$sh}{$f} = join "\n", sort split /\n/, $j->{$sh}{$f} if defined $j->{$sh}{$f} } } $j }
my ($ra, $rb) = (load($A), load($B)); my $c = JSON::PP->new->canonical; my $bad = 0;
my %dirs = map +($_ => 1), keys %$ra, keys %$rb;
for my $d (sort keys %dirs) { my ($x, $y) = ($ra->{$d} // {}, $rb->{$d} // {}); my (@oa, @ob, @wk, @df);
  for my $id (sort keys %{{ %$x, %$y }}) {
    if (!$y->{$id}) { push @oa, $id; next } if (!$x->{$id}) { push @ob, $id; next }
    push @wk, $id if $x->{$id}[0] != $y->{$id}[0];
    my ($p, $q) = (norm($x->{$id}[1]), norm($y->{$id}[1]));
    if ($c->encode($p) ne $c->encode($q)) { my @f;
      for my $k (sort keys %{{ %$p, %$q }}) { my ($u, $v) = map { defined $_ ? $c->allow_nonref->encode($_) : '' } $p->{$k}, $q->{$k};
        next if $u eq $v;
        if (ref $p->{$k} eq 'HASH' && ref $q->{$k} eq 'HASH') { push @f, map "$k.$_", grep { ($c->encode([$p->{$k}{$_}]) ne $c->encode([$q->{$k}{$_}])) } sort keys %{{ %{$p->{$k}}, %{$q->{$k}} }} }
        else { push @f, $k } }
      push @df, "$id: @f" } }
  my $n = keys %{{ %$x, %$y }}; $bad++ if @oa || @ob || @wk || @df;
  printf "%-32s %5d samples: %s\n", $d || '.', $n, (@oa || @ob || @wk || @df) ? sprintf('only A %d, only B %d, other worker %d, other record %d', scalar @oa, scalar @ob, scalar @wk, scalar @df) : 'same';
  print "    $_\n" for (map("only A: $_", @oa[0 .. ($#oa < 2 ? $#oa : 2)]), map("only B: $_", @ob[0 .. ($#ob < 2 ? $#ob : 2)]), map("worker: $_", @wk[0 .. ($#wk < 2 ? $#wk : 2)]), @df[0 .. ($#df < 4 ? $#df : 4)]) }
exit($bad ? 1 : 0);
