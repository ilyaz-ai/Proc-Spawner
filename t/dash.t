# The batteries (t/batteries/), each string run by dash and by Proc::ShellSpawn (t/try.pl), compared like compare.pl.  A difference
# fails unless t/dash-known.txt lists it.  Skipped without dash.  Runs in a temporary directory.
use strict; use warnings;
use Test::More; use Cwd 'abs_path'; use File::Temp 'tempdir'; use File::Copy 'copy';
grep -x "$_/dash", split /:/, $ENV{PATH} // '' or plan skip_all => 'no dash in PATH';
use Proc::Spawner;   # the shell layer needs posix_spawn's chdir extension
my $p = Proc::Spawner::spawn('/bin/true', ['true'], undef, [[chdir => '/']], {}) or plan skip_all => "no posix_spawn chdir in this libc: $!";
waitpid $p, 0;
my $top = abs_path('.'); my %known;
open my $k, '<', 't/dash-known.txt' or die "t/dash-known.txt: $!";
while (<$k>) { next if /^#/; chomp; my ($f, $why, $c) = split /\t/, $_, 3; $known{"$f\t$c"} = $why }
my @files = map "$_.txt", qw(largebattery battery fdbattery sigenv t1 t2 t3 pspawn-d2 pspawn-l10);
my @lines = map { my $f = $_; open my $in, '<', "t/batteries/$f" or die "$f: $!"; [$f, grep length, map { chomp; $_ } <$in>] } @files;
my $dir = tempdir(CLEANUP => 1); copy('t/fds', "$dir/fds") && chmod 0755, "$dir/fds"; chdir $dir or die;
for (@lines) {
  my ($file, @l) = @$_; my ($same, @bad) = 0;
  for my $line (@l) {
    (my $c = $line) =~ s/\@N/\n/g; $c =~ s/\@T/\t/g; local $ENV{CMD} = $c;
    my $d = qx{timeout 10 dash -c "\$CMD" 2>&1 </dev/null; echo "<\$?>"};
    my $p = qx{timeout 10 $^X -I$top/blib/arch $top/t/try.pl "\$CMD" 2>&1 </dev/null; echo "<\$?>"};
    s/^dash: \d+: //mg for $d; s/^sh: //mg for $p;
    my $why = $known{"$file\t$line"};
    if ($d eq $p) { $same++; note "$file: agrees now: $line ($why)" if $why && $why !~ /^FLAKY/; next }
    push @bad, "$line\n  dash: " . ($d =~ s/\n/|/gr) . "\n  ours: " . ($p =~ s/\n/|/gr) unless $why }
  ok !@bad, "$file: $same of " . @l . " agree with dash, the rest known" or diag join "\n", @bad }
chdir $top; done_testing;
