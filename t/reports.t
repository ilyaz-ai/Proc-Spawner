#!/usr/bin/perl
# The corpus report tools of doc/large-subset/tools/ on small records made here: no shell run, no root.  X104 (post-0.14):
# since D7 ShellSpawn runs the program kill from command -p's PATH, past the runner's recorder, so a -q run's rec no
# longer shows it; large-subset-matchreport.pl and large-subset-threeway.pl take the calls b_kill hands to the program
# from the builtins log (kill_program, the same in both), and builtin-vs-coreutils finds them again.
use strict; use warnings; use Test::More; use File::Temp 'tempdir'; use JSON::PP;
my $T = 'doc/large-subset/tools';
-f "$T/large-subset-matchreport.pl" or plan skip_all => 'no report tools here';
my $d = tempdir(CLEANUP => 1); mkdir "$d/$_" for qw(run q);
my $j = JSON::PP->new->canonical;
sub put { my ($f, @r) = @_; open my $o, '>', $f or die "$f: $!"; print $o map $j->encode($_) . "\n", @r; close $o }
sub res { { status => $_[0], out => '', err => '', rec => '', files => '', files_nomsg => '' } }
# id, text, the call as the builtins log has it; in each, dash ends with 2, bash and ShellSpawn with 1 (as bash)
my @S = (['T:prog', 'kill -HUP x1', "kill\037-HUP\037x1"],           # a word that is no process ID: the program
         ['T:dollar', 'kill -TERM $$ 4242', "kill\037-TERM\0374242"],   # $$ among the IDs: b_kill's own
         ['T:k0', 'kill -9', "kill\037-9"],                              # a signal, no ID (K0): b_kill's own
         ['T:list', 'kill -l 9', "kill\037-l\0379"]);                    # kill -l: the program
put("$d/run/run-0.jsonl", map +{ id => $_->[0], text => $_->[1], dash => res(2), bash => res(1), shellspawn => res(1) }, @S);
put("$d/q/run-0.jsonl", map +{ id => $_->[0], text => $_->[1],
  shellspawn => { %{res(1)}, builtins => "Proc::ShellSpawn::Large::b_kill\035\035$_->[2]\n" } }, @S);
put("$d/calls.jsonl", map +{ call => [split /\037/, $_->[2]], dash => res(2), bash => res(1), program => res(1), shellspawn => res(1) }, @S);
{ open my $o, '>', "$d/prov.tsv" or die; print $o map "$_->[0]\tA:program\n", @S; close $o }
my $out = `$^X $T/large-subset-matchreport.pl -prov $d/prov.tsv -o $d/match.tsv -calls $d/calls.jsonl -q base=$d/q -run base=$d/run 2>&1`;
is $?, 0, 'large-subset-matchreport.pl ran' or diag $out;
my %why = map { my @c = split /\t/; ($c[0] => $c[7]) } grep !/^#/, do { open my $i, '<', "$d/match.tsv" or die; <$i> };
like $why{'T:prog'} // '', qr/^builtin-vs-coreutils/, 'kill handed to the program, from the builtins log: builtin-vs-coreutils (X104)';
like $why{'T:list'} // '', qr/^builtin-vs-coreutils/, 'kill -l: the program, builtin-vs-coreutils (X104)';
is $why{'T:dollar'}, 'none', 'kill with $$ among the IDs: the shell\'s own, no call of the program';
is $why{'T:k0'}, 'none', 'kill with a signal and no ID (K0): the shell\'s own, no call of the program';
my @k = map { open my $i, '<', "$T/$_" or die "$_: $!"; local $/; my $s = <$i>; $s =~ /^(sub kill_program \{.*?\n)(?=\S)/ms ? $1 : '' }
  qw(large-subset-matchreport.pl large-subset-threeway.pl);
ok $k[0] ne '' && ($k[0] =~ s/Same in \S+//r) eq ($k[1] =~ s/Same in \S+//r), 'kill_program: the same in the match and the three-way tools';

# -posix (post-0.16): one more column in -o, what POSIX.1-2024 says of the matter of each rule found, from the list given:
# the first line that fits the snippet (by its ID, by its text, or every snippet) and the start of the rule
{ open my $o, '>', "$d/posix.tsv" or die; print $o "# WHO, RULE, VERDICT, POSIX\n", "T:k0\tnone\tsays; by the snippet\t-\n",
    "text:-HUP\tbuiltin-vs-coreutils\topen\t-\n", "*\tbuiltin-vs-coreutils\tno matter of POSIX\t-\n"; close $o }
$out = `$^X $T/large-subset-matchreport.pl -prov $d/prov.tsv -posix $d/posix.tsv -o $d/match.tsv -calls $d/calls.jsonl -q base=$d/q -run base=$d/run 2>&1`;
is $?, 0, 'large-subset-matchreport.pl -posix ran' or diag $out;
my %px = map { chomp; my @c = split /\t/, $_, -1; ($c[0] => $c[11]) } grep !/^#/, do { open my $i, '<', "$d/match.tsv" or die; <$i> };
is $px{'T:prog'}, 'open', '-posix: a line for the snippets whose text matches, before the line for every snippet';
is $px{'T:list'}, 'no matter of POSIX', '-posix: the line for every snippet with the rule';
is $px{'T:k0'}, 'says; by the snippet', '-posix: a line for one snippet';
is $px{'T:dollar'}, 'not read', '-posix: a rule that no line fits';
like $out, qr/^\| open +\| +1 \|$/m, '-posix: the table of the verdicts in the report';
# the list shipped: four columns, a verdict of the three kinds, a pattern that compiles
{ my @bad; open my $i, '<', "$T/large-subset-match-posix.tsv" or die "large-subset-match-posix.tsv: $!";
  while (<$i>) { next if /^#/ || !/\S/; chomp; my @c = split /\t/, $_, -1;
    push @bad, $. unless @c == 4 && $c[2] =~ /^(?:open|no matter of POSIX|says; \S.*)\z/ && length $c[3] && ($c[0] !~ /^text:(.*)/s || eval { qr/$1/ }) }
  ok !@bad, 'large-subset-match-posix.tsv: every line has WHO, RULE, a verdict and the sentence' or diag "lines @bad" }
done_testing;
