# The batteries (t/batteries/), each string run by dash and by Proc::ShellSpawn (t/try.pl), compared like compare.pl.  A difference
# fails unless t/dash-known.txt lists it.  Skipped without dash.  Runs in a temporary directory, and /tmp in a string means
# that directory's own tmp/, so that test runs at the same time do not remove each other's files.  Where a string turns
# process IDs into N (tr 0-9 N), the number of digits is not compared: dash's and Perl's process IDs may differ in length.
use strict; use warnings;
use Test::More; use Cwd 'abs_path'; use File::Temp 'tempdir'; use File::Copy 'copy';
grep -x "$_/dash", split /:/, $ENV{PATH} // '' or plan skip_all => 'no dash in PATH';
use Proc::Spawner;   # the shell layer needs chdir in the child: posix_spawn's extension, or done around the call (0.07)
my $p = Proc::Spawner::spawn('/bin/true', ['true'], undef, [[chdir => '/']], {}) or plan skip_all => "no posix_spawn chdir in this libc: $!";
waitpid $p, 0;
$ENV{PROC_SHELLSPAWN_ECHO} = 'dash';   # ShellSpawn with dash's echo (EC1; the default is coreutils' echo, checked by t/programs.t)
my $top = abs_path('.'); my %known;
open my $k, '<', 't/dash-known.txt' or die "t/dash-known.txt: $!";
while (<$k>) { next if /^#/; chomp; my ($f, $why, $c) = split /\t/, $_, 3; $known{"$f\t$c"} = $why }
my $coll = (grep defined && length, @ENV{qw(LC_ALL LC_COLLATE LANG)})[0] // 'C';   # LOCALE entries: only where names do not sort as bytes
my $Cloc = $coll =~ /^(?:C|POSIX|C\.UTF-?8)\z/i;   # (C.UTF-8: by code point, which is the bytes' order)
# X118, decided 2026-12-08 (D9, stopgap): in sigenv.txt the SigIgn lines are compared without the signals the C library
# keeps for itself, from 32 up to its SIGRTMIN, those without a name of their own (Linux; GNU C library: 32 and 33), which
# its posix_spawn may leave ignored in the child (2.36) and fork does not
use Config; use POSIX ();
my @libsig = do { my @n = split ' ', $Config{sig_name}; my @v = split ' ', $Config{sig_num}; my %name; @name{@v} = @n;
  my $rtmin = eval { POSIX::SIGRTMIN() } // 0; grep +($name{$_} // "NUM$_") =~ /^NUM/, 32 .. $rtmin - 1 };
sub sigign_without_libsig {   # a SigIgn line's mask (hexadecimal) with @libsig's bits cleared
  my $h = shift; my @d = map hex, reverse split //, $h;
  for (@libsig) { my $i = int(($_ - 1) / 4); $d[$i] &= ~(1 << (($_ - 1) % 4)) if $i < @d }
  join '', map sprintf('%x', $_), reverse @d }
note 'sigenv.txt: SigIgn compared without the C library\'s own signals: ' . (join(' ', @libsig) || 'none');
my $proc = -d '/proc/self/fd' && -r '/proc/self/status';   # fdbattery (t/fds) and sigenv read Linux's /proc (RT #182479)
my @files = map "$_.txt", qw(largebattery battery), $proc ? qw(fdbattery sigenv) : (),
  qw(t1 t2 t3 pspawn-d2 pspawn-l10 large-subset-b13 large-subset-p6 large-subset-e large-subset-post04 echo);
diag 'no Linux /proc: fdbattery.txt and sigenv.txt left out' unless $proc;
my @lines = map { my $f = $_; open my $in, '<', "t/batteries/$f" or die "$f: $!"; [$f, grep length, map { chomp; $_ } <$in>] } @files;
my $dir = tempdir(CLEANUP => 1); mkdir "$dir/tmp" or die "$dir/tmp: $!"; copy('t/fds', "$dir/fds") && chmod 0755, "$dir/fds"; chdir $dir or die;
for (@lines) {
  my ($file, @l) = @$_; my ($same, @bad) = 0;
  for my $line (@l) {
    (my $c = $line) =~ s/\@N/\n/g; $c =~ s/\@T/\t/g; $c =~ s{/tmp\b}{$dir/tmp}g; local $ENV{CMD} = $c;
    my $d = qx{timeout 10 dash -c "\$CMD" 2>&1 </dev/null; echo "<\$?>"};
    my $p = qx{timeout 10 $^X -I$top/blib/arch $top/t/try.pl "\$CMD" 2>&1 </dev/null; echo "<\$?>"};
    s/^dash: \d+: //mg for $d; s/^sh: //mg for $p;
    s/N+/N/g for $line =~ /tr 0-9 N/ ? ($d, $p) : ();
    s/^(SigIgn:\s*)([0-9a-f]+)$/$1 . sigign_without_libsig($2)/gme for $file eq 'sigenv.txt' ? ($d, $p) : ();   # (D9)
    my $why = $known{"$file\t$line"}; undef $why if $why && $why =~ /^LOCALE/ && $Cloc;
    if ($d eq $p) { $same++; note "$file: agrees now: $line ($why)" if $why && $why !~ /^FLAKY/; next }
    push @bad, "$line\n  dash: " . ($d =~ s/\n/|/gr) . "\n  ShellSpawn: " . ($p =~ s/\n/|/gr) unless $why }
  ok !@bad, "$file: $same of " . @l . " agree with dash, the rest known" or diag join "\n", @bad }
{ # X6: with no PATH in the environment both shells search a default one, and ShellSpawn searches dash's
  my ($dash) = grep -x, map "$_/dash", split /:/, $ENV{PATH};
  my $perl = $^X =~ m{/} ? $^X : (grep -x, map "$_/$^X", split /:/, $ENV{PATH})[0];
  delete local $ENV{PATH}; my @bad;
  my @s = ('ls -d /; echo st=$?', 'command -v ls >/dev/null; echo st=$?', '(ls -d /) | cat; x=$(ls -d /); echo "[$x]"',
           'no-such-cmd-x; echo st=$?', 'ls -d / & wait; echo st=$?');
  for my $c (@s) {
    local $ENV{CMD} = $c;
    my $d = qx{$dash -c "\$CMD" 2>&1 </dev/null; echo "<\$?>"};
    my $p = qx{$perl -I$top/blib/arch $top/t/try.pl "\$CMD" 2>&1 </dev/null; echo "<\$?>"};
    s/^\S*dash: \d+: //mg for $d; s/^sh: //mg for $p;
    push @bad, "$c\n  dash: " . ($d =~ s/\n/|/gr) . "\n  ShellSpawn: " . ($p =~ s/\n/|/gr) if $d ne $p }
  ok !@bad, scalar(@s) . ' strings without PATH in the environment: as dash (X6)' or diag join "\n", @bad }
chdir $top; done_testing;
