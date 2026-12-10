package Proc::ShellSpawn::Programs;
# echo, printf, test and [ (and true, false) as GNU coreutils 9.4 does them, inside the Perl process (X21; the user,
# 2026-11-08).  The subset runs them as programs, and their behaviour is part of the subset's meaning
# (large-subset-state.md, section 2), so these follow coreutils, not the shells' builtins; POSIX.1-2024 first (D7).
# Each function takes (ARGV, ENV, OPT) and returns (STDOUT, STDERR, STATUS, ORDER): the POD at the end describes them, and
# only it.
# Differences known (doc/pspawn-known-issues.md, X21): --help and --version print a short text (echo's are operands: D7);
# printf's floating conversions use Perl's double (coreutils: long double); %q follows gnulib's fixed rule (decision IP2).
# Integers go through Perl's own sprintf, so a perl with 64-bit integers is assumed (ivsize 8: Strawberry, Linux).
# POSIX.1-2024 (D7): [XCU u] as specified; [XCU u unspec|impl-def: RULE] RULE decides; [not POSIX: who]; [≠POSIX XCU u] departs
use strict; use warnings;
no warnings 'newline';   # a name that ends in a newline is a file's name as any other: no warning of Perl's (X129)
no warnings 'recursion';   # commands nested 100 deep, or a function that calls itself so often, are no cause for a warning of Perl's (X125)
use POSIX (); use File::Spec ();   # (Math::BigInt: loaded when a number needs it, X89; big)
our $VERSION = '0.16';

my ($IMAX, $IMIN, $UMAX);   # intmax_t's and uintmax_t's limits, as Math::BigInt (big)
sub big {   # Math::BigInt->new(@_), with the module and the limits above loaded at first use (X89, post-0.14: loading them
  # took 20 ms of the first command run inside Perl, also when no number needed them)
  unless ($UMAX) { require Math::BigInt; $IMAX = Math::BigInt->new('9223372036854775807'); $IMIN = -$IMAX - 1;
                   $UMAX = Math::BigInt->new('18446744073709551615') }
  @_ ? Math::BigInt->new(@_) : undef }
my %CESC = ("\a" => 'a', "\b" => 'b', "\f" => 'f', "\n" => 'n', "\r" => 'r', "\t" => 't', "\013" => 'v');
my $UTF8 = qr/[\xc2-\xdf][\x80-\xbf]|\xe0[\xa0-\xbf][\x80-\xbf]|[\xe1-\xec\xee\xef][\x80-\xbf]{2}|\xed[\x80-\x9f][\x80-\xbf]
             |\xf0[\x90-\xbf][\x80-\xbf]{2}|[\xf1-\xf3][\x80-\xbf]{3}|\xf4[\x80-\x8f][\x80-\xbf]{2}/x;   # one valid character
sub utf8_locale { my ($env, @cat) = @_; (grep $_, map $env->{$_}, 'LC_ALL', @cat, 'LANG')[0] // '' }
sub is_utf8 { utf8_locale(@_) =~ /utf-?8/i }
sub printable { my ($c, $u) = @_;   # a character (one byte, or a valid UTF-8 sequence in a UTF-8 locale)
  return $c =~ /\A[\x20-\x7e]\z/ if length $c == 1; return 0 unless $u; utf8::decode($c); $c =~ /\A\p{Print}\z/ }
sub chars { my ($s, $u) = @_; $u ? $s =~ /$UTF8|./gs : split //, $s }
sub c_esc { my ($s, $t) = @_;   # bytes that cannot be printed: each as C's escape from the table %$t, else in octal
  join '', map $t->{$_} ? "\\$t->{$_}" : sprintf('\\%03o', ord), split //, $s }

# "The same file?" is Proc::ShellSpawn's files_eq (the user, 2026-11-14: who uses whom decides the place), loaded only
# when test -ef or pwd -L asks: everything else here runs without that module
sub files_eq { require Proc::ShellSpawn; Proc::ShellSpawn::files_eq(@_) }

sub q_ { my ($env, $s) = @_;   # coreutils' quote(): 'x' in the C locale, curly quotes in a UTF-8 one; inside, a backslash
  # doubled, control characters as C escapes, what the locale cannot print in octal, and (C locale) \' for '
  my $u = is_utf8($env, 'LC_MESSAGES');
  my $t = join '',
    map { printable($_, $u) ? ($_ eq '\\' ? '\\\\' : $_ eq "'" && !$u ? "\\'" : $_) : c_esc($_, \%CESC) } chars($s, $u);
  $u ? "\xe2\x80\x98$t\xe2\x80\x99" : "'$t'" }

# ------------------------------------------------------------------ echo
# OPT's echo (Proc::ShellSpawn: PROC_SHELLSPAWN_ECHO; decision EC1, the user, 2026-11-09) picks whose echo this is:
#   coreutils (the default): coreutils 9.4's; POSIXLY_CORRECT in ENV changes it (escapes always, options only a first -n)
#   dash: dash 0.5.12's builtin: escapes always (not \x), options only a first -n; POSIXLY_CORRECT changes nothing
#   bash: bash 5.2's builtin (xpg_echo off, as bash --posix starts): options -n -e -E, escapes with -e (also \E, \u, \U)
# [XCU echo impl-def: R-program, EC1] a first -n -e -E, backslashes; XSI's rules: not the default
our @ECHO = qw(coreutils dash bash);
sub echo {
  my ($argv, $env, $opt) = @_; $env //= {}; my $style = ($opt && $opt->{echo}) || 'coreutils';
  grep $_ eq $style, @ECHO or die "PROC_SHELLSPAWN_ECHO: '$style' is none of @ECHO\n";
  my (undef, @a) = @$argv;
  my $mode = $style eq 'coreutils' ? 'echo' : $style;   # (whose escapes: esc)
  # coreutils' with POSIXLY_CORRECT in ENV, and dash's: escapes always, and no option but a first -n
  my $posix = $style eq 'coreutils' && defined $env->{POSIXLY_CORRECT};   # [XCU 1.4 unspec (no POSIX variable): R-program]
  my ($nl, $esc) = (1, $posix || $style eq 'dash');
  if ($style eq 'dash') { $nl = 0, shift @a if @a && $a[0] eq '-n' }   # [XCU echo impl-def: EC1]
  elsif (!$posix || @a && $a[0] eq '-n') {   # --help, --version: operands [XCU echo] "shall not support any options"
    # coreutils' and bash's options: every first word -[eEn]+, the last of -e and -E counts
    # [XCU echo impl-def: R-program (coreutils), EC1 (bash)]
    while (@a && $a[0] =~ /^-([eEn]+)\z/) {
      shift @a; for (split //, $1) { $_ eq 'n' ? ($nl = 0) : ($esc = $_ eq 'e' || $posix) } } }
  my $out = join ' ', @a;   # [XCU echo STDOUT] single spaces, a newline; "--" a string
  if ($esc) { ($out, my $stop) = esc($out, $mode, $env); return ($out, '', 0) if $stop }   # \c: nothing more, not the newline
  ($out . ($nl ? "\n" : ''), '', 0) }

# The backslash escapes of echo -e and printf's %b (MODE 'echo' or 'b'), or of printf's format ('fmt'); of dash's and
# bash's builtin echo (MODE 'dash', 'bash').  Returns (TEXT, STOP, ERROR): STOP after \c, ERROR for printf's "missing
# hexadecimal number" and "invalid universal character name".  ENV: the command's environment, for \u and \U (the locale).
# [XCU printf] format: XBD 5's escapes, \ddd; %b: those, \0ddd, \c; else [XCU printf unspec: R-program]
# echo: XSI's list [XCU echo impl-def: R-program]; \e \E \x \u \U: [not POSIX: coreutils, bash]
my %SIMPLE = (a => "\a", b => "\b", e => "\e", f => "\f", n => "\n", r => "\r", t => "\t", v => "\013", '\\' => '\\');
sub esc {
  my ($s, $mode, $env) = @_; my $o = ''; my $printf = $mode eq 'b' || $mode eq 'fmt';
  my $oct = $mode eq 'fmt' ? qr/([0-7]{1,3})/ : $mode eq 'bash' ? qr/0([0-7]{0,3})/   # bash: \1 stays as it is
          : qr/0([0-7]{0,3})|([1-7][0-7]{0,2})/;   # echo, dash and %b: \0NNN or \NNN; \NNN: [XCU printf unspec: R-program]
  while ($s =~ /\G(?:([^\\]+)|\\)/gc) {
    if (defined $1) { $o .= $1; next }
    if ($s =~ /\G$oct/gc) { $o .= chr(oct('0' . ($1 // $2)) & 255) }
    elsif ($s =~ /\G([abefnrtv\\])/gc) { $o .= $SIMPLE{$1} }
    elsif ($s =~ /\Gc/gc) { return ($o, 1) }   # \c: [XCU printf %b], [XCU echo] XSI
    elsif ($mode eq 'bash' && $s =~ /\GE/gc) { $o .= "\e" }
    elsif ($mode ne 'dash' && $s =~ /\Gx([0-9A-Fa-f]{1,2})/gc) { $o .= chr hex $1 }
    elsif ($mode eq 'bash' && $s =~ /\G(?:u([0-9A-Fa-f]{1,4})|U([0-9A-Fa-f]{1,8}))/gc) { $o .= bash_unichar(hex($1 // $2), $env) }
    elsif ($printf && $s =~ /\G(?:(u)([0-9A-Fa-f]{4})|(U)([0-9A-Fa-f]{8}))/gc) {
      my ($k, $h) = defined $1 ? ($1, $2) : ($3, $4); my $v = hex $h;
      return ($o, 0, "invalid universal character name \\$k\L$h") if $v >= 0xd800 && $v <= 0xdfff;   # (coreutils: \%c%0*x)
      $o .= unichar($v, $env) }
    elsif ($printf && $s =~ /\G[xuU]/gc) { return ($o, 0, 'missing hexadecimal number in escape') }
    elsif ($mode eq 'fmt' && $s =~ /\G"/gc) { $o .= '"' }
    else { $o .= '\\' }   # anything else (and a final backslash): the backslash as it is; [XCU printf unspec: R-program]
  }
  ($o, 0) }

sub bash_unichar {   # bash 5.2's \u and \U in echo -e (u32cconv): ASCII as it is; in a UTF-8 locale (LC_CTYPE) the
  # character in UTF-8's old form up to 6 bytes (surrogates too), else the escape \uXXXX or \UXXXXXXXX; above 0x7FFFFFFF
  # nothing (checked against bash 5.2.21 in C and C.UTF-8)
  my ($v, $env) = @_;
  return '' if $v > 0x7fffffff; return chr $v if $v < 0x80;
  return sprintf($v <= 0xffff ? '\\u%04X' : '\\U%08X', $v) unless is_utf8($env, 'LC_CTYPE');
  my $c = chr $v; utf8::encode($c); $c }   # (Perl's own encoder writes that old form; utf8::encode is built in: no module)

sub unichar {   # gnulib's print_unicode_char, as coreutils 9.4's printf uses it (X37): ASCII as it is; another character
  # encoded where the locale can (here: a UTF-8 locale), else (the C locale) the escape \uXXXX or \UXXXXXXXX, as above
  # U+10FFFF everywhere.  (A legacy locale such as ISO-8859-1, which coreutils would convert to by iconv, gets the escape.)
  my ($v, $env) = @_;
  return chr $v if $v < 0x80;
  if ($v <= 0x10ffff && is_utf8($env // {}, 'LC_CTYPE')) { my $c = chr $v; utf8::encode($c); return $c }
  sprintf $v < 0x10000 ? '\u%04X' : '\U%08X', $v }

# ------------------------------------------------------------------ printf
# coreutils' printf.c: the flags each conversion takes (' and I not with a A c e E o s x X, # not with c d i s u, 0 not
# with c s, a precision not with c); %q takes nothing between % and the letter, %b (D7) what %s takes but a length.
# [XCU printf] OPTIONS None: a first "--" discarded; --help, --version: [not POSIX: coreutils] (XCU 1.4)
my %NOT = ("'" => 'aAceEosxX', I => 'aAceEosxX', '#' => 'cdisu', 0 => 'cs');
my $INT_MAX = 2147483647;   # the largest width and precision of the C library's printf(3) (an int's limit)
sub printf {
  my ($argv, $env) = @_; $env //= {};
  my ($name, @a) = @$argv;
  if (my @i = info('printf', @a)) { return @i }   # [not POSIX: coreutils]
  shift @a if @a && $a[0] eq '--';   # [XCU 1.4] "--" discarded; -v: the format (Q2)
  return ('', "$name: missing operand\nTry '$name --help' for more information.\n", 1) unless @a;
  my $fmt = shift @a;
  if (defined(my $o = printf_now($fmt, \@a))) { return ($o, '', 0) }   # (X89)
  my ($out, $err, $bad, $flushed, $over, @seq) = ('', '', 0, 0, 0);   # $over: a conversion was too wide for printf(3)
  my $msg = sub { push @seq, [1, substr $out, $flushed], [2, "$name: $_[0]\n"]; $flushed = length $out; $err .= "$name: $_[0]\n" };
  my $warn = sub { $msg->(q_($env, $_[0]) . ": $_[1]"); $bad = 1 };
  my $done = sub { my $st = $_[0] // $bad; $msg->('write error'), $st = 1 if $over;   # (as coreutils, when it ends)
                   ($out, $err, $st, [@seq, [1, substr $out, $flushed]]) };
  my $num = sub {   # an argument as a number, with coreutils' messages; KIND i (intmax_t), u (uintmax_t), f (double)
    my ($s, $kind) = @_;
    return 0 if !defined $s || $s eq '';
    # [XCU printf] 'c: "the numeric value in the underlying codeset of the character" (a UTF-8 LC_CTYPE: its code point;
    # an invalid sequence: its first byte); more after it: not "completely converted" [XCU printf], an error (its EXAMPLES:
    # "a diagnostic message is generated and the exit status is non-zero"; XCU 1.4 STDERR)
    if ($s =~ /^\s*['"](?=.)/s) {
      my $r = substr $s, $+[0]; my ($c) = is_utf8($env, 'LC_CTYPE') && $r =~ /^($UTF8)/ ? $1 : $r =~ /^(.)/s;
      $warn->($s, 'value not completely converted') if length $r > length $c; utf8::decode($c) if length $c > 1; return ord $c }
    if ($kind eq 'f') {   # [XCU printf] as if by strtod() (under ENV's LC_NUMERIC)
      my ($v, $left) = numeric($env, sub { POSIX::strtod($s) }); $left //= length $s;
      $warn->($s, $left == length $s ? 'expected a numeric value' : 'value not completely converted') if $left;
      return $left == length $s ? 0 : $v }
    # [XCU printf] C integer constants, a sign; blanks before: [not POSIX: coreutils]
    my ($sign, $body, $rest) = $s =~ /^\s*([-+]?)(0[xX][0-9A-Fa-f]+|0[0-7]*|[1-9][0-9]*)(.*)\z/s
      or do { $warn->($s, 'expected a numeric value'); return 0 };
    if (length $body <= ($body =~ /^0[xX]/ ? 17 : 18)) {   # X89 (post-0.14): Perl's own integer where it holds the value
      no warnings 'portable'; my $v = $body =~ /^0[xX]/ ? hex $body : $body =~ /^0./ ? oct $body : 0 + $body; $v = 0 - $v if $sign eq '-';
      unless ($kind eq 'u' && $v < 0) { $warn->($s, 'value not completely converted') if length $rest; return "$v" } }
    my $from = $body =~ /^0[xX]/ ? 'from_hex' : $body =~ /^0./ ? 'from_oct' : 'new';
    big(); my $v = Math::BigInt->$from($body);
    $v->bneg if $sign eq '-';
    my ($lo, $hi) = $kind eq 'u' ? (-$UMAX, $UMAX) : ($IMIN, $IMAX);   # (strtoumax: -N is 2**64 - N)
    if ($v < $lo || $v > $hi) { $warn->($s, 'Numerical result out of range'); $v = $kind eq 'u' || $v > 0 ? $hi : $lo }
    elsif (length $rest) { $warn->($s, 'value not completely converted') }   # [XCU printf] a message, >0, the value so far
    $v += $UMAX + 1 if $v < 0 && $kind eq 'u';
    "$v" };
  # [XCU printf] %n$: the nth operand; on reuse "the nth argument operand following the highest numbered argument operand
  # consumed by the previous use"; one missing: a diagnostic, status 1 (POSIX's "should"), then "" or 0 as unnumbered
  my ($used, $i, $base, $numbered, $radix) = (undef, 0, 0);   # $i: the next unnumbered operand; $numbered: 1 %n$, 0 not
  while (1) {
    my ($took, $high) = (0, 0);
    while ($fmt =~ /\G(?:([^%\\]+)|\\(0?[0-7]{1,3}|x[0-9A-Fa-f]{0,2}|u[0-9A-Fa-f]{0,4}|U[0-9A-Fa-f]{0,8}|.?)|%(%)
                       |%(?:([0-9]+)\$)?([-+ #0'I]*)(\*|[0-9]*)(?:\.(\*|[0-9]*))?([lLhjtz]*)(.?))/gcsx) {
      my ($text, $e, $pct, $n, $fl, $w, $p, $len, $cv, $from) = ($1, $2, $3, $4, $5, $6, $7, $8, $9, $-[0]);
      if (defined $text) { $out .= $text; next }
      if (defined $pct) { $out .= '%'; next }   # [XCU printf] %% also with %n$
      if (defined $e) {
        my ($t, $stop, $error) = esc("\\$e", 'fmt', $env); $out .= $t;
        if ($error) { $msg->($error); return $done->(1) }
        return $done->() if $stop; next }
      # invalid: [XCU printf unspec: R-program]; %b takes flags, a width, a precision as %s does [XCU printf %b], %q nothing
      # [XCU printf] numbered and unnumbered (also *) mixed, %0$: unspecified: refused as invalid
      my $as = $cv eq 'b' ? 's' : $cv;
      my $invalid = $cv eq 'q' ? "$fl$w$len" ne '' || defined $p
        : $cv eq 'b' && $len ne '' || $as !~ /^[aAcdeEfFgGiosuxX]\z/ || grep(index($NOT{$_} // "", $as) >= 0, split //, $fl)
          || defined $p && $cv eq 'c';
      $invalid ||= defined $n ? $n == 0 || $w eq '*' || ($p // '') eq '*' || defined $numbered && !$numbered : $numbered;
      my $refuse = sub { $msg->(substr($fmt, $from, pos($fmt) - $from) . ": invalid conversion specification"); $done->(1) };   # (as written)
      return $refuse->() if $invalid && (defined $n || $numbered);
      # A width or a precision that an int does not hold (X133), as coreutils with the GNU C library: from an operand,
      # printf ends there ("invalid field width", "invalid precision"; a negative precision: none); written in the format,
      # or the width -2**31 from an operand: printf(3) fails, so the conversion takes its operand and gives nothing, and
      # printf says "write error" when it ends, status 1.  [XCU printf unspec: R-program]
      if ($w eq '*') { my $s = $a[$i++]; $w = 0 + $num->($s, 'i'); $took++;
        if ($w < -$INT_MAX - 1 || $w > $INT_MAX) { $msg->('invalid field width: ' . q_($env, $s)); return $done->(1) }
        $fl .= '-', $w = -$w if $w < 0 }
      if (defined $p && $p eq '*') { my $s = $a[$i++]; $p = 0 + $num->($s, 'i'); $took++;
        if ($p > $INT_MAX) { $msg->('invalid precision: ' . q_($env, $s)); return $done->(1) }
        undef $p if $p < 0 }
      return $refuse->() if $invalid;   # (after the operands of * and what is said of them, as coreutils: X135)
      $used = 1; $numbered = defined $n ? 1 : 0;
      my $toobig = ($w || 0) > $INT_MAX || ($p || 0) > $INT_MAX;
      ($w, $p, $over) = ('', undef, 1) if $toobig;   # (what the conversion gives is dropped below)
      my $arg;
      if (defined $n) { $high = $n if $n > $high; $arg = $a[$base + $n - 1];
        $msg->(substr($fmt, $from, pos($fmt) - $from) . ": missing operand " . ($base + $n)), $bad = 1 unless defined $arg }
      else { $arg = $a[$i++]; $took++ if defined $arg }   # [XCU printf] none: "" or 0
      $fl =~ tr/'I//d;   # (grouping, the locale's digits: none in the C locale); I: [not POSIX: coreutils]
      my $spec = "%$fl$w" . (defined $p ? ".$p" : ''); my $t = '';   # $t: what this conversion gives
      if ($cv eq 'q') { $t = shell_quote($arg, $env) if defined $arg }   # (no argument: nothing); [not POSIX: coreutils]
      elsif ($cv eq 'b') {
        my ($body, $stop, $error) = esc($arg // '', 'b', $env);
        if ($error) { $out .= $body; $msg->($error); return $done->(1) }   # what came before the bad escape, as coreutils
        $t = sprintf "${spec}s", $body;
        if ($stop) { $out .= $t unless $toobig; return $done->() } }   # [XCU printf %b] \c ends all (after a precision too: unspec)
      elsif ($cv eq 's') { $t = sprintf "${spec}s", $arg // '' }
      # [XCU printf %c] the first byte; for "": [XCU printf unspec: R-program] (a NUL)
      elsif ($cv eq 'c') { my $c = substr $arg // '', 0, 1; $t = sprintf "${spec}s", length $c ? $c : "\0" }   # (none: a NUL)
      elsif ($cv =~ /[di]/) { $t = sprintf "${spec}d", $num->($arg, 'i') }   # [XCU printf]
      elsif ($cv =~ /[ouxX]/) { $t = sprintf "$spec$cv", $num->($arg, 'u') }
      else { $radix //= numeric($env, sub { $_[0] });   # [XCU printf] LC_NUMERIC: the radix of e E f g G (here a A F too)
        $t = float($spec, $fl, $w, $p, $cv, $num->($arg, 'f'), $arg) =~ s/\./$radix/r }
      $out .= $t unless $toobig }
    if ($numbered) { last unless $high && $base + $high < @a; $base += $high }   # [XCU printf] the format reused
    else { last unless $i < @a && $took }
    pos $fmt = 0 }
  # no conversion took an operand, operands left: [XCU printf unspec: R-program]
  $msg->("warning: ignoring excess arguments, starting with " . q_($env, $a[$i])) if $i < @a && !$used;
  $done->() }

# X89 (post-0.14): the common case at once, by one call of Perl's sprintf, which gives what the code above gives for it: a
# format of text, the escapes \\ \a \b \f \n \r \t \v \", %%, and %s (flag -), %d and %i (flags - + space 0) with a width and
# a precision in digits, used once (no more operands than conversions), each operand of %d or %i a decimal integer of at
# most 18 digits (or empty: 0).  The output, or undef: the general way (another conversion or escape, %n$ or *, a
# format reused, a number with blanks, octal, hexadecimal, 'c, invalid or larger).  Each format is read once.
my %NOW; my $NOWN = 0;   # format => [Perl's format, the conversions' kinds], or 0: not this case
sub printf_now {
  my ($fmt, $a) = @_;
  my $f = $NOW{$fmt} // do {
    %NOW = (), $NOWN = 0 if ++$NOWN > 500;   # (formats made at run time: a bounded cache)
    my ($pf, @k) = ('');
    while ($fmt =~ /\G(?:([^%\\]+)|\\([abfnrtv\\"])|(%%)|%([-+ 0]*)([0-9]*)((?:\.[0-9]*)?)([sdi]))/gc) {
      if (defined $1) { $pf .= $1 } elsif (defined $2) { $pf .= $2 eq '"' ? '"' : $SIMPLE{$2} } elsif (defined $3) { $pf .= '%%' }
      else { my ($fl, $w, $p, $cv) = ($4, $5, $6, $7);   # (a width or precision beyond an int: the general way, X133)
             if ($cv eq 's' && $fl =~ /[^-]/ or length $w > 9 or length $p > 10) { undef $pf; last }
             $pf .= "%$fl$w$p" . ($cv eq 's' ? 's' : 'd'); push @k, $cv eq 's' ? 's' : 'd' } }
    $NOW{$fmt} = defined $pf && (pos($fmt) // 0) == length $fmt ? [$pf, \@k] : 0 };   # (all of it read)
  $f or return;
  my $k = $f->[1]; return if @$a > @$k || !@$k && @$a;
  my @v;
  for my $i (0 .. $#$k) {
    my $v = $a->[$i];
    if ($k->[$i] eq 'd') { $v = 0 if !defined $v || $v eq ''; $v =~ /^[-+]?(?:0|[1-9][0-9]{0,17})\z/ or return; $v += 0 }
    push @v, $v // '' }
  sprintf $f->[0], @v }

sub numeric {   # CODE's results, run with LC_NUMERIC set to ENV's locale (POSIX::strtod heeds it) and given its radix
  # character (Perl's own sprintf writes '.'); an unknown locale: C.  In the C locale nothing changes.
  my ($env, $code) = @_; my $loc = (grep defined && length, map $env->{$_}, qw(LC_ALL LC_NUMERIC LANG))[0] // 'C';
  my $old = POSIX::setlocale(POSIX::LC_NUMERIC()); my $set = !defined $old || $old ne $loc;
  $set &&= defined POSIX::setlocale(POSIX::LC_NUMERIC(), $loc) || POSIX::setlocale(POSIX::LC_NUMERIC(), 'C');
  my $dp = POSIX::localeconv()->{decimal_point} // '.'; utf8::encode($dp) if utf8::is_utf8($dp); my @r = $code->($dp);
  POSIX::setlocale(POSIX::LC_NUMERIC(), $old) if $set && defined $old; wantarray ? @r : $r[0] }

sub float {   # a floating conversion: Perl's sprintf, but inf and nan as glibc writes them, and an integer below 2**64
  my ($spec, $fl, $w, $p, $cv, $v, $arg) = @_;   # under %f exact, as coreutils' long double has it (a double rounds)
  # [XCU printf] LC_NUMERIC: the caller puts its radix for the '.'; a A e E f F g G need not be: [XCU printf]
  my $sign = $fl =~ /\+/ ? '+' : $fl =~ / / ? ' ' : '';
  if ($v != $v || abs $v == 9**9**9) {
    my $t = ($v < 0 ? '-' : $sign) . ($v != $v ? 'nan' : 'inf');
    return pad($fl =~ tr/0//dr, $w, $cv =~ /[EFGA]/ ? uc $t : $t) }
  if ($cv =~ /[fF]/ && defined $arg && $arg =~ /^\s*([-+]?)0*([0-9]{16,20})\s*\z/ && do { my $b = big($2); $b <= $UMAX }) {
    my ($minus, $digits) = ($1, $2); my $prec = $p // 6; $prec ||= 0;   # (kept: the match of # below takes $1 and $2, X134)
    return pad($fl, $w, ($minus eq '-' ? '-' : $sign) . $digits . ($prec || $fl =~ /#/ ? '.' . '0' x $prec : '')) }
  sprintf "$spec$cv", $v }
sub pad { my ($fl, $w, $t) = @_;   # a number's text in WIDTH, by the flags - and 0 (zeros after the sign)
  my $n = ($w || 0) - length $t; return $t if $n <= 0;
  $fl =~ /-/ ? $t . ' ' x $n : $fl =~ /0/ ? $t =~ s/^([-+ ]?)/$1 . '0' x $n/er : ' ' x $n . $t }

# %q: gnulib's quotearg in shell_escape_quoting_style, as coreutils' printf, with gnulib's later fix (decision IP2): a
# word needing no quotes as it is; else in '...', a ' as '\'', what must be escaped (controls; what the locale cannot
# print, byte by byte in octal) in $'...' runs; a word whose only trouble is a ' (and spaces, #, ~ in front) in "...".
# %q: [not POSIX: coreutils]
my %QESC = (%CESC, "\0" => '0');
sub shell_quote {
  my ($w, $env) = @_; my $u = is_utf8($env // {}, 'LC_CTYPE');
  my @c = chars($w, $u); my $plain = !grep !printable($_, $u), @c;
  return $w if $w ne '' && $plain && $w !~ /[\\?'\s!"\$&()*;<=>\[^`|]|^[#~]|^[{}]\z/;
  return qq{"$w"} if $plain && $w =~ /'/ && $w !~ /[\\?!"\$&()*;<=>\[^`|{}]|.[#~]/s;
  my ($q, $dollar) = ("'", 0);
  for (@c) {
    if (!printable($_, $u)) { $q .= q{'$'} unless $dollar; $dollar = 1; $q .= c_esc($_, \%QESC) }
    elsif ($_ eq "'") { $q .= q{'\''}; $dollar = 0 }
    else { $q .= "''" if $dollar; $dollar = 0; $q .= $_ } }
  "$q'" }

# ------------------------------------------------------------------ test and [
# What coreutils 9.4's test takes.  With 1 to 4 words: POSIX's rules for that number of arguments.  With more, and where
# those rules decide nothing: coreutils' expression, with -o, -a, !, ( ) and -l STRING, a string's length as an integer.
# The words are read from the left, and each primary is evaluated as soon as it is read: which message a wrong
# expression gets, and what a ( without its ) reads, follow from the order of the decisions below, which is coreutils'.
# The parts: what one run keeps; the primaries (their tables); test; the rules by the number of words; the expression;
# the operands (an integer, a file's name, its time, the locale's order).
# [XCU test] 0 to 4 arguments by their number; where it says unspecified, and >4: [XCU test unspec: R-program]
# -G -k -N -O: [XCU test impl-def: R-program] (of the form -operator)

# What one run keeps
our @W;        # the words not read yet
our $LAST;     # the last word of all, which "missing argument after" names
our $BEYOND;   # of [: its ], which stands past the last word, where coreutils' messages still see it ("')' expected,
               #   found ']'")
our $CMDENV;   # the command's environment: the locale of the messages' quotes and of < and >
our $OPT;      # OPT: cwd, isatty, fd

# The unary primaries of a file, OP => code(FILE), true or false.  FILE is what target() finds for the operand: a name,
# or a handle on the command's descriptor (X124); Perl's file tests take either.  The file is the one that a name leads
# to through symbolic links (but for -h and -L), and one that is not there gives false.
# Where Perl has an operator of the same letter and meaning, it is used.
my %OF_FILE = (
  '-b' => sub { -b $_[0] },   '-c' => sub { -c $_[0] },   '-d' => sub { -d $_[0] },
  '-e' => sub { -e $_[0] },   '-f' => sub { -f $_[0] },   '-g' => sub { -g $_[0] },
  '-G' => sub { my @s = stat $_[0] or return 0; $s[5] == (split ' ', $))[0] },   # the effective group's
  '-h' => sub { -l $_[0] },   '-L' => sub { -l $_[0] },                      # [XCU test -h -L] not followed
  '-k' => sub { -k $_[0] },
  '-N' => sub { my @s = stat_hires($_[0]) or return 0; $s[9] > $s[8] },         # modified after it was last read
  '-O' => sub { my @s = stat $_[0] or return 0; $s[4] == $> },                     # the effective user's
  '-p' => sub { -p $_[0] },
  '-r' => sub { -r $_[0] },   '-w' => sub { -w $_[0] },   '-x' => sub { -x $_[0] },   # (by the mode bits)
  '-s' => sub { -s $_[0] },                                                        # a size above 0
  '-S' => sub { -S $_[0] },
  '-u' => sub { -u $_[0] },
);
# The unary primaries, OP => code(OPERAND), true or false: of a string, of a descriptor's number, and those of a file.
# For the last, target() finds the file from the operand; where it finds none (a name such as /dev/fd/7 that the
# command has no descriptor for, X124), the primary is false, and for -h and -L it may give the answer itself.
my %UNARY = (
  '-n' => sub { length shift },    # [XCU test -n]
  '-t' => \&is_tty,
  '-z' => sub { !length shift },   # [XCU test -z]
  (map { my ($test, $nofollow) = ($OF_FILE{$_}, $_ eq '-h' || $_ eq '-L');
         ($_ => sub { my ($how, $t) = target(shift, $nofollow) or return 0; $how eq 'link' ? $t : $test->($t) }) }
     keys %OF_FILE),
);

# The binary primaries, OP => code(LEFT, RIGHT), true or false.  Those of two integers are made from %INTEGER: int_of
# gives each word's value, the left one first, and dies for a word that is no integer.
my %INTEGER = (
  '-eq' => sub { $_[0] == $_[1] },   '-ne' => sub { $_[0] != $_[1] },
  '-lt' => sub { $_[0] <  $_[1] },   '-le' => sub { $_[0] <= $_[1] },
  '-gt' => sub { $_[0] >  $_[1] },   '-ge' => sub { $_[0] >= $_[1] },
);
my %BINARY = (
  '='   => sub { $_[0] eq $_[1] },                           # [XCU test]
  '=='  => sub { $_[0] eq $_[1] },                           # [not POSIX: coreutils]
  '!='  => sub { $_[0] ne $_[1] },                           # [XCU test]
  '<'   => sub { collate(@_, $CMDENV) < 0 },                 # [XCU test] < > "in the current locale"
  '>'   => sub { collate(@_, $CMDENV) > 0 },
  '-ef' => sub { my ($x, $y) = map looked_at($_), @_; defined $x && defined $y && files_eq($x, $y) },   # [XCU test -ef]
  '-nt' => sub { newer(map looked_at($_), @_) },                  # [XCU test -nt -ot]
  '-ot' => sub { newer(map looked_at($_), reverse @_) },
  (map { my $cmp = $INTEGER{$_}; ($_ => sub { $cmp->(map int_of($_), @_) }) } keys %INTEGER),   # [XCU test]
);

sub test {
  my ($argv, $env, $opt) = @_;
  my ($name, @a) = @$argv; my $br = $name =~ m{(?:^|/)\[\z};   # [XCU test] [ by its name
  if ($br) {
    if (my @i = info('[', @a)) { return @i }   # [not POSIX: coreutils] (no ])
    return ('', "$name: missing " . q_($env // {}, ']') . "\n", 2) unless @a && pop(@a) eq ']' }   # [XCU test] >1
  local @W = @a;
  local $LAST = $a[-1];
  local $BEYOND = $br ? ']' : undef;
  local $CMDENV = $env // {};
  local $OPT = $opt // {};
  my $true = eval {
    my $v = @W ? posix(scalar @W) : 0;   # [XCU test] 0 arguments: false
    die "extra argument " . q_($CMDENV, $W[0]) . "\n" if @W;
    $v ? 1 : 0 };
  defined $true ? ('', '', $true ? 0 : 1) : ('', "$name: $@", 2) }   # [XCU test] 0 true, 1 false, >1 error

sub missing { die "missing argument after " . q_($CMDENV, $LAST) . "\n" }
sub peek { @W ? $W[0] : missing() }   # the next word, not read yet; none: the error
sub dash1 { $_[0] =~ /^-.\z/s }   # a word that has the form of a unary primary

# The N words in front by POSIX's rules for N arguments, read.  $1 to $4 are the standard's names for them.
sub posix {
  my $n = shift;
  if ($n == 1) { return length shift @W }                                      # [XCU test] 1: $1 is not null
  if ($n == 2) {
    return negated(1) if $W[0] eq '!';                                         # [XCU test] 2: $1 is !
    return unary()    if $UNARY{$W[0]};                                        # [XCU test] 2: $1 is a unary primary
    die q_($CMDENV, $W[0]) . ": unary operator expected\n" if dash1($W[0]);    # [XCU test unspec: R-program]
    missing() }                                                                #   (coreutils' message for two other words)
  if ($n == 3) {
    return binary()   if $BINARY{$W[1]};                                       # [XCU test] 3: $2 is a binary primary: first
    return negated(2) if $W[0] eq '!';                                         # [XCU test] 3: $1 is !
    return inside(1)  if $W[0] eq '(' && $W[2] eq ')';                         # [XCU test unspec: R-program]
    return expr()     if $W[1] eq '-a' || $W[1] eq '-o';                       # gone in 2024: [XCU test unspec: R-program]
    die q_($CMDENV, $W[1]) . ": binary operator expected\n" }                  # [XCU test unspec: R-program]
  if ($n == 4) {
    return negated(3) if $W[0] eq '!';                                         # [XCU test] 4: $1 is !
    return inside(2)  if $W[0] eq '(' && $W[3] eq ')' }                        # [XCU test unspec: R-program]
  expr() }                                                                     # >4: [XCU test unspec: R-program]
sub negated { my $n = shift; shift @W; !posix($n) }                            # ! before N words
sub inside { my $n = shift; shift @W; my $v = posix($n); shift @W; $v }        # ( and ) around N words

# coreutils' expression: TERM [-a TERM]... [-o TERM [-a TERM]...]...; every term is evaluated, also where the value is
# known without it
sub expr { my $v = and_(); while (@W && $W[0] eq '-o') { shift @W; my $r = and_(); $v ||= $r } $v }
sub and_ { my $v = term(); while (@W && $W[0] eq '-a') { shift @W; my $r = term(); $v &&= $r } $v }
sub term {   # [!]... before one of: ( WORDS ); [-l] WORD OP WORD; -OP WORD; WORD
  my $not = 0;
  while (peek() eq '!') { shift @W; $not = !$not }
  my $v;
  if ($W[0] eq '(') {
    shift @W; peek();
    # the words up to a ) that is at most 4 words on: by the rules for that number; no such ): all the words left
    my ($close) = grep $W[$_] eq ')', 1 .. ($#W < 4 ? $#W : 4);
    $v = posix($close // scalar @W);
    my $at = @W ? $W[0] : $BEYOND;
    die q_($CMDENV, ')') . " expected" . (defined $at ? ", found " . q_($CMDENV, $at) : '') . "\n" unless defined $at && $at eq ')';
    shift @W }
  elsif (@W >= 4 && $W[0] eq '-l' && $BINARY{$W[2]}) { shift @W; $v = binary(1) }   # -l: [not POSIX: coreutils]
  elsif (@W >= 3 && $BINARY{$W[1]}) { $v = binary() }
  elsif (dash1($W[0])) { $UNARY{$W[0]} or die q_($CMDENV, $W[0]) . ": unary operator expected\n"; $v = unary() }
  else { $v = length shift @W }
  $not ? !$v : $v }
sub unary { my $op = shift @W; peek(); $UNARY{$op}->(shift @W) }   # -OP WORD
sub binary {   # WORD OP WORD.  -l STRING in the place of a word is STRING's length, for an integer operator only; -ef, -nt
               #   and -ot refuse it, the others take the words as they are.  The left -l is read already (LEFT_L); a
               #   right one counts when a word follows it, and that word is read whatever the operator
  my $left_l = shift;
  my ($x, $op, $y) = splice @W, 0, 3;
  my $right = $y eq '-l' && @W ? shift @W : undef;
  die "$op does not accept -l\n" if ($left_l || defined $right) && $op =~ /^-(?:ef|nt|ot)\z/;   # (X127)
  if ($INTEGER{$op}) { $x = length $x if $left_l; $y = length $right if defined $right }
  $BINARY{$op}->($x, $y) }

# The operands
sub int_of { my $s = shift;   # an integer of test: blanks around, a sign, digits (any length); else [XCU test unspec: R-program]
  # (X89, post-0.14: Perl's own integer where it holds the value, up to 18 digits; a Math::BigInt beyond)
  $s =~ /^[ \t]*([-+]?)0*([0-9]+)[ \t]*\z/ or die "invalid integer " . q_($CMDENV, $s) . "\n";
  length $2 <= 18 ? ($1 eq '-' ? 0 - $2 : 0 + $2) : big("$1$2") }
sub is_tty { my $s = shift;   # -t: is the descriptor of that number a terminal?  [XCU test -t] "False if file_descriptor
  # is not a valid file descriptor number" (abc, -1, beyond an int: false)
  my ($d) = $s =~ /^[ \t]*([-+]?[0-9]+)[ \t]*\z/ or return 0;
  $d = $d =~ /^[-+]?0*[0-9]{1,18}\z/ ? 0 + $d : big($d);
  $d >= 0 && $d <= 2147483647 && ($OPT->{isatty} ? $OPT->{isatty}->("$d") : POSIX::isatty("$d")) }
sub path { my $f = shift; defined $OPT->{cwd} && length $f && !File::Spec->file_name_is_absolute($f) ? "$OPT->{cwd}/$f" : $f }
# X124 (post-0.16): a name that names a descriptor of the process that looks at it (/dev/stdin, /dev/fd/N, ...) is
# looked at as the program would see it: the command's descriptor, which OPT's fd gives (the descriptor of this process
# that holds it; undef: the command has none such), not this process's own.  Which names do so is the system's affair,
# found once by trying (fd_dirs); on Windows, as in Cygwin, MSYS2 and Git for Windows, whose programs stand in there.
my @FDDIR = ('/dev/fd', '/proc/self/fd', '/proc/thread-self/fd');
my $FDDIRS;   # { DIR => [ENTRIES_ARE_LINKS] } for the DIRs of @FDDIR whose entry N is descriptor N of the looking process
sub fd_dirs {   # (a pipe's descriptor K: DIR/K is the pipe; Linux: with /proc mounted; elsewhere maybe none)
  return $FDDIRS if $FDDIRS;
  return $FDDIRS = { map +($_ => [1]), @FDDIR } if $^O eq 'MSWin32';   # (Cygwin's are links)
  my %d; if (pipe my $r, my $w) {
    my ($k, @p) = (fileno $r, stat $r);
    for my $d (@FDDIR) { my @s = stat "$d/$k"; $d{$d} = [-l "$d/$k" ? 1 : 0] if @s && $s[0] == $p[0] && $s[1] == $p[1] } }
  $FDDIRS = \%d }
sub fd_named {   # the descriptor that the name $f names in the looking process, the rest of the name after it, and
  # the directory that holds it (undef for /dev/stdin, /dev/stdout, /dev/stderr); () if it names none on this system.
  # /dev/stdin and the like do so where they are a link into such a directory (Linux: /proc/self/fd/0; macOS and
  # FreeBSD: fd/0, so with FreeBSD's fdescfs only); on Windows always
  my $f = shift; my $dirs = fd_dirs();
  if ($f =~ m{\A/+dev/+std(in|out|err)(/.*)?\z}s) {
    my ($n, $rest) = ({ in => 0, out => 1, err => 2 }->{$1}, $2 // '');
    return ($n, $rest, undef) if $^O eq 'MSWin32';
    my ($t, $i) = ("/dev/std$1", 0);   # the link's target, followed (at most 8 links)
    while ($i++ < 8 and defined(my $l = readlink $t)) {
      $t = $l =~ m{^/} ? $l : ($t =~ s{[^/]*\z}{}r) . $l;
      for my $d (keys %$dirs) { return ($1, $rest, undef) if $t =~ m{\A\Q$d\E/+(0|[1-9][0-9]*)\z} } }
    return () }
  for my $d (sort keys %$dirs) {
    (my $p = $d) =~ s{/}{/+}g;
    return ($1, $2 // '', $d) if $f =~ m{\A/*$p/+(0|[1-9][0-9]*)(/.*)?\z}s }
  () }
sub target {   # what test looks at for the operand $f ($nofollow: for -h and -L): (path => NAME); (fd => HANDLE, a
  # duplicate of the command's descriptor: Perl's file tests on it, as on a name); (link => TRUE OR FALSE); or (): no
  # such file
  my ($f, $nofollow) = @_; $f = path($f);
  my ($n, $rest, $dir) = $OPT->{fd} ? fd_named($f) : () or return (path => $f);
  my $d = $OPT->{fd}->($n);
  if ($rest eq '') {
    if ($nofollow) {   # /dev/stdin itself: the link there, as for any process; DIR/N: an entry while N is open
      return defined $dir ? (link => defined $d && fd_dirs()->{$dir}[0]) : $^O eq 'MSWin32' ? (link => 1) : (path => $f) }
    defined $d or return (); open my $h, '<&', $d or return (); return (fd => $h) }
  # a name under the descriptor (a directory): through a directory of this process's own (none on Windows)
  defined $d && $^O ne 'MSWin32' or return ();
  ($dir) = grep defined, $dir, (sort keys %{fd_dirs()})[0]; defined $dir ? (path => "$dir/$d$rest") : () }
sub looked_at { my ($how, $t) = target(shift); $how ? $t : undef }   # a binary primary's file: a name, a handle (X124), or undef
sub stat_hires {   # stat, the times with their fractions where Time::HiRes gives them (X128: -N compared whole seconds)
  my @s = eval { require Time::HiRes; Time::HiRes::stat($_[0]) }; @s ? @s : stat $_[0] }
sub mtime { my $f = shift; defined $f or return undef; my @s = stat_hires($f); @s ? $s[9] : undef }   # (undef: no such file, X124)
sub newer {   # is the file A there, and B not there or modified before A?  [XCU test -nt -ot]
  my ($new, $old) = map mtime($_), @_;
  defined $new && (!defined $old || $new > $old) }
sub collate {   # S1 against S2 by ENV's LC_COLLATE (strcoll: <0, 0, >0); an unknown locale: C (bytes) [XCU test < >]
  my ($x, $y, $env) = @_; my $loc = (grep defined && length, map $env->{$_}, qw(LC_ALL LC_COLLATE LANG))[0] // 'C';
  my $old = POSIX::setlocale(POSIX::LC_COLLATE()); my $set = !defined $old || $old ne $loc;
  $set &&= defined POSIX::setlocale(POSIX::LC_COLLATE(), $loc) || POSIX::setlocale(POSIX::LC_COLLATE(), 'C');
  my $r = POSIX::strcoll($x, $y); POSIX::setlocale(POSIX::LC_COLLATE(), $old) if $set && defined $old; $r }

# ------------------------------------------------------------------ pwd
# As coreutils 9.4: -L, -P, --logical, --physical (abbreviated too), the last counts; options also after operands,
# unless POSIXLY_CORRECT; operands only draw a warning.  By POSIX (D7), not as coreutils: -L the default (coreutils: -P
# unless POSIXLY_CORRECT), and a directory gone is an error.  -L prints PWD from ENV if
# it is absolute, has no . or .. component and is the directory (same device and inode); else, and for -P, the
# directory with symbolic links resolved.  OPT: { cwd => DIR }, the directory (default: Perl's).
# [XCU pwd] -L, -P, the last counts; long options, options after operands: [not POSIX: coreutils]
my @PWDLONG = qw(logical physical help version);   # (coreutils' order, for its messages)
my %PWDLONG = (logical => 'L', physical => 'P', help => 'help', version => 'version');
sub pwd {
  my ($argv, $env, $opt) = @_; $env //= {}; $opt //= {};
  my ($name, @a) = @$argv; my $posix = defined $env->{POSIXLY_CORRECT};
  # [XCU pwd] "If neither -L nor -P is specified, the pwd utility shall behave as if -L had been specified."
  my ($logical, @ops, $err) = (1); my $try = "Try '$name --help' for more information.\n";
  while (@a) {
    my $w = shift @a;
    if ($w eq '--') { push @ops, @a; last }   # [XBD 12.2] G10
    if ($w =~ /^--([^=]*)(=?)/) {
      my $arg = $2; my @m = grep /^\Q$1\E/, @PWDLONG;
      return ('', "$name: option '$w' is ambiguous; possibilities:" . join('', map " '--$_'", @m) . "\n$try", 1) if @m > 1;
      @m == 1 or return ('', "$name: unrecognized option '$w'\n$try", 1);
      return ('', "$name: option '--$m[0]' doesn't allow an argument\n$try", 1) if $arg;
      my $o = $PWDLONG{$m[0]};
      return info('pwd', "--$o") if length $o > 1;
      $logical = $o eq 'L'; next }
    if ($w =~ /^-(.+)/s) {
      for my $l (split //, $1) {
        $l =~ /^[LP]\z/ or return ('', "$name: invalid option -- '$l'\n$try", 1);
        $logical = $l eq 'L' } next }   # [XCU pwd] the last counts
    push @ops, $w; if ($posix) { push @ops, @a; last } }
  $err = "$name: ignoring non-option arguments\n" if @ops;   # [XCU pwd unspec (OPERANDS None): R-program]
  my $dir = $opt->{cwd} // '.';
  my $wd = $env->{PWD};
  my $ok = $logical && defined $wd && File::Spec->file_name_is_absolute($wd)   # [XCU pwd -L]
    && ($^O eq 'MSWin32' ? $wd =~ s{^[/\\]{2}[^/\\]+}{}r : $wd) !~ m{[/\\]\.\.?(?:[/\\]|\z)}   # (a UNC server, as '.',
      # is no . or ..)
    && files_eq($wd, $dir);
  require Cwd; $wd = -d $dir ? Cwd::abs_path($dir) : undef unless $ok;
  # [XCU pwd] CONSEQUENCES OF ERRORS (the directory gone): "no output shall be written to standard output, a diagnostic
  # message shall be written to standard error, and the exit status shall be non-zero" (the message: coreutils')
  return ('', ($err // '') . "$name: couldn't find directory entry in '..' with matching i-node\n", 1) unless defined $wd;
  ("$wd\n", $err // '', 0) }

sub info {   # NAME's result when --help or --version is its only argument: (TEXT, '', 0); else nothing; [not POSIX: coreutils]
  my ($n, @a) = @_; @a == 1 && $a[0] =~ /^--(help|version)\z/ or return;
  ($1 eq 'help' ? help($n) : version($n), '', 0) }
sub help { my $n = shift; "Usage: $n ...\n(in the Perl process: Proc::ShellSpawn::Programs, after GNU coreutils 9.4's $n)\n" }
sub version { my $n = shift; "$n (Proc::ShellSpawn::Programs $VERSION, after GNU coreutils 9.4)\n" }
sub true { ('', '', 0) }   # [XCU true]
sub false { ('', '', 1) }   # [XCU false] 1 to 125

1;

__END__

=head1 NAME

Proc::ShellSpawn::Programs - echo, printf, test, [, pwd, true and false as GNU coreutils 9.4 does them, inside the Perl process (EXPERIMENTAL)

=head1 SYNOPSIS

  use Proc::ShellSpawn::Programs;
  my ($out, $err, $status) =
    Proc::ShellSpawn::Programs::printf(['printf', '%s|%5.2f\n', 'x', 3.14159], { LC_ALL => 'C' });
  # $out is "x| 3.14\n", $err is '', $status is 0

  ($out, $err, $status) = Proc::ShellSpawn::Programs::test(['test', '-d', '/tmp'], {});
  # $status is 0 if /tmp is a directory, 1 if not, 2 for a wrong expression (with a message in $err)

=head1 DESCRIPTION

Each function does the work of the program of the same name without
starting a process, and returns what the program would write and its exit
status.  It writes nothing itself and reads nothing: the caller does with
the text what it wants.  The model is GNU coreutils 9.4, not the built-in
commands of dash or bash.

The module is part of the distribution Proc-Spawner.  There
L<Proc::ShellSpawn>, which runs shell command strings, calls these functions
in place of the programs, unless the environment variable
C<PROC_SHELLSPAWN_INPROC> says otherwise (L<Proc::ShellSpawn/ENVIRONMENT>).
Nothing is exported.

=head1 FUNCTIONS

=head2 echo, printf, test, pwd, true, false

  my ($stdout, $stderr, $status) = Proc::ShellSpawn::Programs::echo(\@argv, \%env, \%opt);

All six are called in this way; C<\%env> and C<\%opt> may be left out.
C<test> also does the work of C<[>, when C<< $argv[0] >> is C<[> or ends in
C</[>.  None of them dies for a wrong command line: as the program would,
it returns a message for the standard error and a status (C<test> 2, the
others 1).

=over 4

=item C<\@argv>

The command's words.  The first is the command's name as it was written;
the messages name the command by it, as coreutils does.

=item C<\%env>

The command's environment, a hash; without it the environment is empty
(C<%ENV> is not read).  Of it are read: C<POSIXLY_CORRECT> (C<echo>,
C<pwd>); the locale, from C<LC_ALL>, C<LC_CTYPE>, C<LC_MESSAGES>, C<LC_NUMERIC>,
C<LC_COLLATE> and C<LANG> (whether it is UTF-8, for the quotes in messages
and for C<printf>'s C<%q>; the decimal point; the order of strings); and
C<PWD> (C<pwd>).

=item C<\%opt>

C<< cwd => DIR >>: the command's directory: C<test> takes relative file names
from it, and C<pwd> reports it.  Default: the Perl process's.  The Perl
process does not change its own directory.
C<< isatty => CODE >>: called as C<< CODE->(FD) >>, with a descriptor's number,
for C<test -t FD>; it returns true for a terminal.  So the caller can answer
for the command's descriptor; without it the answer is for the Perl
process's descriptor of that number.
C<< fd => CODE >>: called as C<< CODE->(FD) >>, with a descriptor's number,
when C<test> looks at a file whose name names descriptor FD of the process
that looks: C</dev/stdin>, C</dev/stdout>, C</dev/stderr>, C</dev/fd/FD>,
C</proc/self/fd/FD>, C</proc/thread-self/fd/FD>, or a name under one of them.
It returns the descriptor of the Perl process that holds what the command has
as FD, or C<undef> if the command has no such descriptor (then there is no
such file).  So C<test -d /dev/stdin> answers for the command's standard
input, as the program would for its own; without C<fd> the answer is for the
Perl process's.  The file is looked at through a duplicate of that descriptor
(a name under it, through F</dev/fd/N> or the like of the Perl process).
Which of these names name a descriptor is the system's affair, and is found
once, by trying: a directory such as F</dev/fd> does if its entry N is the
looking process's descriptor N (on Linux: where F</proc> is mounted), and
C</dev/stdin> and the like do if they are links into such a directory.
Where a name names none (no F</proc>, a F</dev/fd> of device nodes), it is
looked at as it is, as the program would.  On Windows all of them name
descriptors, as in Cygwin, MSYS2 and Git for Windows, whose programs stand in
for coreutils' there.  C<-h> and C<-L> on C</dev/stdin> itself look at that
name, the same for every process (on Windows: a link, as there).
C<< echo => 'coreutils' | 'dash' | 'bash' >>: whose C<echo> to be:
C<coreutils> (the default), which heeds C<POSIXLY_CORRECT>; or the built-in
command of dash 0.5.12 or of bash 5.2.21, which do not.

=back

They return a list of three: the text for the standard output, the text
for the standard error, and the exit status.  C<printf> may return a fourth
element: the same text as a list of C<[FD, TEXT]> pieces, FD being 1 or 2,
in the order in which coreutils writes them, for a caller that sends both to
one place.  It may be absent when there is nothing for the standard error.
The words of C<\@argv> and the texts returned are strings of bytes.

=head2 help, version

  my $text = Proc::ShellSpawn::Programs::help('printf');
  my $text = Proc::ShellSpawn::Programs::version('printf');

The short texts that C<printf>, C<test>, C<[> and C<pwd> give for C<--help>
and for C<--version>; the argument is the command's name.

=head1 DIFFERENCES FROM COREUTILS

Where POSIX.1-2024 specifies something that coreutils 9.4 does otherwise,
these functions follow POSIX:

=over 4

=item *

C<echo --help> and C<echo --version> write their operand;

=item *

for a number, C<printf> takes an argument that starts with a quote (C<'c> or
C<"c>): it gives the code point of the character C<c> in a UTF-8 locale, and
further characters after C<c> are an error; C<printf> takes C<%n$>, and C<%b>
with flags, a width and a precision, both of which coreutils 9.4 refuses,
and it heeds C<LC_NUMERIC>; its status stays 1 after a C<\c> when an operand
before it was no number (coreutils 9.4 ends with 0 there);

=item *

C<test> has C<< < >> and C<< > >>, which the program of coreutils does not know;
they compare two strings by C<LC_COLLATE>.  And C<-t> with something that is
no descriptor number is false;

=item *

C<pwd> is C<pwd -L> by default (in coreutils: C<pwd -P>), and fails when the
directory is gone.

=back

The other known differences are listed under the number X21 in
F<doc/pspawn-known-issues.md>.  Among them: C<--help> and C<--version> print a
short text of their own, and C<true> and C<false> ignore them; C<printf>
computes with Perl's floating-point numbers (a C<double>, where coreutils
has a C<long double>); integers need a Perl with 64-bit integers.  C<printf>
ignores the flag C<I> (with it the GNU C library 2.39 writes no digits for
C<%If> in the C locale).  And C<printf> makes its whole output in memory
before any of it is written: a width or a precision in the hundreds of
millions, which the program writes as it goes, can exhaust the memory of the
Perl process (known issue X136 in F<doc/pspawn-known-issues.md>).

=head1 POSIX CONFORMANCE

Where POSIX.1-2024 specifies what coreutils 9.4 does otherwise, these
functions follow POSIX (above).  Where POSIX leaves the choice to the
implementation, they do as coreutils 9.4 does, and C<echo> as the option
C<echo> says.

All three C<echo>s conform: they differ only where XCU echo (the page of
C<echo> in the standard's volume Shell & Utilities) makes the results
implementation-defined, that is, for a first operand C<-n>, C<-e>, C<-E> or a
combination of these letters, and for a backslash in any operand.  None is
the C<echo> of XSI, an option of POSIX that is not claimed here.  XSI
settles these cases: there C<echo> always takes the backslash escapes, such
as C<\n> and C<\c>, and prints C<-n> as text.  On Linux the C library claims
XSI (C<getconf _XOPEN_UNIX> prints 1), but the system's own F</bin/echo>,
from coreutils, does not follow XSI's C<echo>; the default here,
C<coreutils>, does as that program does.

Extensions, as in coreutils: C<printf --help> and C<[ --help> (with no
closing C<]>), and C<--version> likewise, print a short text.  This is
permitted.  For a utility whose OPTIONS section reads "None", as C<printf>'s
does, XCU 1.4 says that the implementation "need not support any options";
it also has such a utility discard a first C<-->, so a string that means the
text C<--help> writes C<printf -- --help>.  The OPTIONS section of C<test>
reads "No options shall be supported": C<test --help>, and C<[ --help ]>
with its closing C<]>, take C<--help> as a string, here too.  A C<[> without
the closing C<]> is outside POSIX (XCU test: "the application shall ensure
that the closing square bracket is a separate argument"), so the standard
does not say what C<[ --help> does.  C<echo --help> and C<echo --version>
write their operand, as XCU echo requires ("Implementations shall not
support any options").  Other
extensions, such as C<test>'s C<==>, C<printf>'s C<%q> and C<pwd>'s long
options, are marked C<[not POSIX: coreutils]> in the code.

L<Proc::ShellSpawn> runs these functions whatever C<PATH> holds, also when
C<PATH> has another program of the name or none.  That departs from XCU
2.9.1.4; its setting C<PROC_SHELLSPAWN_INPROC> turns it off.
Every known departure of the distribution with the default settings, the
settings and options that conform or depart, and what the claim rests on:
L<README.md, "POSIX conformance"|https://metacpan.org/dist/Proc-Spawner/view/README.md#my-posix-conformance>.

=head1 SEE ALSO

L<Proc::ShellSpawn>.

=cut
