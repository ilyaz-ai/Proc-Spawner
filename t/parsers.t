# The parsers' own tests (t/parser/*.pl): accepted or rejected as expected, and some whole trees.
use strict; use warnings; use Test::More;
for (['shell-subset-tests.pl'], ['shell-subset-corpus-tests.pl'], ['large-subset-tests.pl'], ['large-subset-tests.pl', '-s']) {
  my ($s, @a) = @$_; my $out = qx{$^X t/parser/$s @a 2>&1};
  like $out, qr/^0 of [1-9][0-9]* unexpected$/m, "t/parser/$s @a" or diag $out }
done_testing;
