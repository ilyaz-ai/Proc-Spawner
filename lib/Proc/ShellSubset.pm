package Proc::ShellSubset;  # Parser for the Bourne-shell subset of doc/parsers/shell-subset-spec.md
our $VERSION = '0.16';
use strict; use warnings; use Proc::ShellSubset::Small;
no warnings 'recursion';   # commands nested 100 deep are no cause for a warning of Perl's

# Proc::ShellSubset::parse($string, %opt): what it returns (the tree, or the error hash { error, pos, last, tree }), every
# option and the format of the tree are described in the POD at the end, and only there (FUNCTIONS, parse; THE TREE).  A
# new option or a new kind of node gets its entry there.
#
# The code is Proc::ShellSubset::Small's, and what the options add to it: for the time of a parse, middle() fills that
# module's %ALSO (which its command, redir, simple and xc call), wraps three of its word handlers (%DO), its
# shell, pipeline and name, and its '$' (%EX).  Proc::ShellSubset::Large adds its own in the same way, inside middle().
#
# POSIX.1-2024 marks (D7): as in Proc::ShellSubset::Small, which says how to read them and holds those of its own code; here
# are those of what the options add.
#
# (The tree: List, AndOr, Pipeline, Command, Redir, Word, Part, as the POD's section THE TREE defines them.)

sub parse {
  my $s = shift; local %Proc::ShellSubset::Small::O = @_;
  Proc::ShellSubset::Small::middle(sub { Proc::ShellSubset::Small::parse($s) }) }
{ no warnings q{once}; *BI = \%Proc::ShellSubset::Small::BI }   # (read by Proc::ShellSpawn)

package    # hidden from the PAUSE indexer: the module Proc::ShellSubset::Small lives in lib/Proc/ShellSubset/Small.pm
  Proc::ShellSubset::Small;   # what the options add runs inside Proc::ShellSubset::Small, with its variables
use List::Util qw(pairvalues);
our ($M, @OPEN, $ATT, $LAST, @S, $X, $P, %ALSO, %KW, %BI, %SH, $NM, $END, $B, $BN, %UPTO, %DO, %EX);
our (%O, $LOOP, $FORALL, $P24);   # options; depth of the loops around the current command in its shell;
    # Proc::ShellSubset::Large: 'for NAME' loops over "$@"; POSIX.1-2024's ';&', which dash 0.5.12 lacks (D7)
@UPTO{'then', 'elif|else|fi', 'fi', 'do', 'done'} = map qr/\G(?=(?:$_)$END)/, 'then', 'elif|else|fi', 'fi', 'do', 'done';
$UPTO{';;'} = qr/\G(?=;;|esac$END)/;   # where the lists of the compound commands end; a case item's [XCU 2.10 case_item]

my ($o_shell, $o_pipeline, $o_name, $o_dollar, $o_ti, $o_lit, $o_bad) = (\&shell, \&pipeline, \&name, \&dollar, @DO{qw(ti lit bad)});
sub middle {   # runs $_[0] with what the options add put into Proc::ShellSubset::Small
  my $run = shift; no warnings 'redefine';
  local %ALSO = (command => \&compound, fd => \&fdmulti, builtin => \&builtin, xc => \&xc_compound, $O{assign} ? (set => \&set) : ());
  local (*shell, *pipeline, *name) = (\&m_shell, \&m_pipeline, \&m_name);
  local @DO{qw(ti lit bad)} = (\&m_ti, \&m_lit, \&m_bad); local $EX{'$'} = \&m_dollar;
  $run->() }

sub m_shell {   # the loops around a shell of its own don't count [XCU 2.13; break]; around the whole string: options check, empty
  local $LOOP = 0; my $all = !@OPEN;
  if ($all && $O{check}) { my $why = $O{check}->($_); E($why, 0) if $why }
  my $l = $o_shell->(@_);
  E('empty command', 0) if $all && !@$l && !$O{empty};   # [XCU 2.10 program: linebreak alone: option empty]
  $l }

sub m_pipeline {   # each element of a longer pipeline is a subshell: break/continue can't reach the loop
  my $p = shift; $o_pipeline->($p); local $OPEN[@OPEN] = $p;
  my ($q, @c) = (pos, grep ref, @$p);
  @c > 1 and ($_->{argv} && $_->{argv}[0] // q{}) =~ /^(?:break|continue)\z/ and E("'$_->{argv}[0]' in a pipeline", $q) for @c }
    # [XCU break: no enclosing loop in a pipeline's subshell: unspec: refused; 2.9.2: each command a subshell: impl-def]

sub kw { /\G$BN/gc; /\G$_[0]$END/gc }   # a reserved word, after blanks and newlines [XCU 2.4; 2.10.2 r1, r4, r6]
sub part {   # a list up to one of the words in $t, into a new array pushed onto @$to; must not be empty
  my ($to, $t, $what, $p) = @_; push @$to, my $l = []; list($t, $l); @$l or E("empty $what", $p); $l }   # [XCU 2.10 compound_list]
sub body {   # a loop's 'do' list up to 'done', one loop deeper for break and continue
  my ($c, $p) = @_; local $LOOP = $LOOP + 1;
  list('done', $c->{do}); @{$c->{do}} or E('empty loop body', $p); kw('done') }
sub vname {   # a variable the string sets: by assignment (C5), for or read
  my ($n, $p) = @_; E("assignment to '$n'", $p) if $n =~ /^(?:HOME|CDPATH|PPID)\z/; name($n, $p) }   # PPID: read-only in bash
  # [subset: refused (HOME, CDPATH: ~ and cd are decided here); XCU 2.5.3 PPID: an assignment: unspec: refused]

sub compound {   # $ALSO{command}: if, while, until, for, case (each with its option); pushes the node onto @$pl
  my ($pl, $p) = @_; my $c;
  if ($O{if} && /\Gif$END/gc) {
    push @$pl, $c = { if => my $arms = [] };
    do { part($arms, 'then', 'condition', $p); kw('then'); part($arms, 'elif|else|fi', "'then' part", $p) } while kw('elif');   # [XCU 2.9.4.4]
    part($arms, 'fi', "'else' part", $p) if kw('else');
    kw('fi') }
  elsif ($O{while} && /\G(while|until)$END/gc) {
    push @$pl, $c = { $1 => my $cond = [], do => [] };
    list('do', $cond); @$cond or E('empty condition', $p); kw('do'); body($c, $p) }   # [XCU 2.9.4.5, 2.9.4.6]
  elsif ($O{for} && /\Gfor$END/gc) {
    /\G$B/gc; my $q = pos; /\G($NM)$END/gc or E("'for' needs a variable name", $q);   # [XCU 2.9.4.2; 2.10 for_clause, r5, r6]
    push @$pl, $c = { for => vname("$1", $q), in => my $in = [], do => [] };
    my $nl = /\G$B\n/; if (kw('in')) { { local $OPEN[@OPEN] = $in; push @$in, word('a') while /\G$B/gc, !/\G(?=[;\n]|\z)/ }
                    /\G$B[;\n]/gc or U() }
    else { $FORALL or E("'for' without 'in' (it would loop over \$@)", pos);   # for NAME: as for NAME in "$@" [XCU 2.9.4.2]
           push @$in, ['', ['"$', '@']]; $nl ? /\G$BN/gc : /\G$B[;\n]/gc }   # for NAME, newline, ';': a syntax error
    kw('do') or U(); body($c, $p) }
  elsif ($O{case} && /\Gcase$END/gc) {
    push @$pl, $c = { case => '', in => my $in = [] }; local $OPEN[@OPEN] = $in;
    /\G$B/gc; $c->{case} = word('a'); kw('in') or U();
    until (kw('esac')) {
      /\G\(/gc; push @$in, my $pat = [];
      { local $OPEN[@OPEN] = $pat; do { /\G$B/gc; push @$pat, word('a') } while /\G$B\|/gc }
      /\G$B\)/gc or U(); push @$in, my $l = []; list(';;', $l);
      push @{$c->{fall}}, @$in / 2 - 1 if $P24 && /\G;&/gc; /\G;;/gc } }   # [XCU 2.9.4.3; 2.10 case_clause, r4; ;&: P24]
  $c }

sub fdmulti {   # $ALSO{fd} [XCU 2.7: n has one or more digits; the largest: impl-def, at least 9: option fdmulti (dash: one digit)]
  my ($n, $p) = @_; E('multi-digit descriptor', $p) if length $n > 1 && !$O{fdmulti} }

sub set {   # $ALSO{set}: only settings (option assign, C5) [XCU 2.9.1.2]
  my ($c, $env, $np) = @_; vname(@$_) for @$np; %$c = (set => $env); $c }

sub builtin {   # $ALSO{builtin}: true for the builtins that the options take, their arguments checked
  my ($av, $ap, $env, $r) = @_; my $n = $$av[0];
  if ($n =~ /^(?:break|continue)\z/ && $LOOP) {                       # inside a loop (options while, for)
    E("unsupported '$n' form", $$ap[0]) if @$env || @$r || @$av > 2   # [XCU 2.15 break: n a positive decimal integer; more than
      || @$av == 2 && $$av[1] !~ /^[1-9][0-9]*\z/;                    #   the loops: the outermost (D7)]
    return 1 }
  return 0 unless $n eq 'read' && $O{read};                           # read [-r] NAME... (option read) [XCU read; -d: the large grammar's]
  my $i = ($$av[1] // '') eq '-r' ? 2 : 1;
  $i <= $#$av or E("'read' without a variable name", $$ap[0]);
  for my $j ($i .. $#$av) { $$av[$j] =~ /^$NM\z/ or E("unsupported 'read' argument", $$ap[$j]); vname($$av[$j], $$ap[$j]) }
  1 }

sub xc_compound {   # $ALSO{xc}: a loop's condition and body, and an if's conditions, are followed by more of the loop or if
  my ($x, $last) = @_;
  if (my $arms = $x->{if}) { xc($arms->[$_], $_ % 2 || @$arms % 2 && $_ == $#$arms ? $last : 0) for 0 .. $#$arms }
  xc($x->{$_}, 0) for grep $x->{$_}, qw(while until do);
  if (exists $x->{case}) { xc($_, $last) for pairvalues @{$x->{in}} } }

sub m_ti {   # ~ after the NAME= of an argument is read as in a setting (option tilde_args) [XCU 2.6.1; 2.9.1.1 2: declaration
             #   utilities (the large grammar's export, readonly); other arguments: not POSIX]; none starts a brace alternative
  E('~ in a brace alternative', $P) if $X eq 'b' && !@S;
  return $o_ti->(@_) unless $X eq 'a' && $O{tilde_args} && @S && $S[0][0] eq 'u' && $S[0][1] =~ /^$NM=/;
  local $X = 'e';
  return $o_ti->(@_) unless @S == 1 && $S[0][1] =~ /^$NM=\z/;   # right after NAME=: as at the start of a setting's value
  my @name = splice @S; $o_ti->(@_); unshift @S, @name }

sub m_lit {   # ^ refused (option nocaret, C3) [XCU 2.2: may need quoting]; a brace alternative ends at a ','
  my $t = shift;
  if ($X eq 'b' && (my $i = index $t, ',') >= 0) { pos = $P + $i; $t = substr $t, 0, $i }
  E("unquoted '^'", $P + $-[0]) if $O{nocaret} && $t =~ /\^/;
  $o_lit->($t) }

sub m_bad {   # a '{' not followed by '}': brace expansion (option brace) [XCU 2.6: impl-def: bash's]
  return $o_bad->(@_) unless $_[0] eq '{' && $O{brace} && $X eq 'a';
  E('brace expansion right after $NAME', $P)   # X3: bash expands braces in the text, so $x{a,b} is $xa $xb there
    if @S && $S[-1][0] eq 'x' && substr($_, 0, $P) =~ /\$$NM\z/;
  if (/\G(-?[0-9]+|[A-Za-z])\.\.(-?[0-9]+|[A-Za-z])\}/gc) {
    my ($f, $t) = ($1, $2);
    E('mixed brace sequence', $P) if $f =~ /[0-9]/ xor $t =~ /[0-9]/;
    return push @S, [x => ['{..', $f, $t]] }
  my @alt; do { push @alt, alternative() } while /\G,/gc;
  /\G\}/gc && @alt > 1 or E('unsupported brace form', $P);
  push @S, [x => ['{', @alt]] }

sub alternative {   # a brace alternative: a word that ends at ',' or '}' too, and may be empty
  local $X = 'b'; my $p0 = pos; local $ATT = $ATT // $#OPEN;
  my @s = pieces(qr/(?=[,}])|$END/);
  return [["'", '']] if @s && !grep $$_[0] ne 'q' || length $$_[1], @s;   # X3: {a,""}: an empty word that stays
  parts($p0, @s) }

sub m_dollar {   # after '$': also ${x:-w}, ${x-w}, ${x:+w}, ${x+w}, ${#x} (option param_ops, C7) [XCU 2.6.2]
  my ($q, $p) = @_;
  if ($O{param_ops}) {
    return [$q . '${#', name("$1", $p)] if /\G\{#($NM)\}/gc;
    if (/\G\{($NM)(:?[-+])/gc) {
      my ($n, $op, @w) = ($1, $2); name($n, $p);
      until (/\G\}/gc) {
        if    (/\G([^"'\\~*?\[{}\$`\n]+)/gc) { push @w, $1 }
        elsif (/\G([\$`])/gc) { my $x = $1;   # \" in `...` inside "${...}": " in bash, \" in dash (U3)
          E('\\" in backquotes inside "${...}"', pos() - 1) if $x eq '`' && $q && /\G((?:[^`\\]|\\.)*)/s && $1 =~ /\\"/;   # [XCU 2.2.3:
                                                                                                                       #   unspec: refused]
          push @w, $EX{$x}->($q, pos() - 1) }
        else  { E(/\G\z/ ? "unterminated '\${'" : "unsupported character in '\${$n$op...}'", pos) } }
      return [$q . '${', $n, $op, mkword(@w)] } }
  $o_dollar->($q, $p) }

sub m_name {   # $PWD refused (option nopwd)
  E("shell-set variable '$_[0]'", $_[1]) if $_[0] eq 'PWD' && $O{nopwd};
  $o_name->(@_) }

1;
__END__

=head1 NAME

Proc::ShellSubset - parse a Bourne-shell subset into a tree (EXPERIMENTAL)

=head1 SYNOPSIS

  use Proc::ShellSubset;
  my $t = Proc::ShellSubset::parse('ls -l | wc -l > out', if => 1, while => 1);
  if (ref $t eq 'ARRAY') { ... }                        # the tree
  else { warn "$t->{error} at $t->{pos}\n" }            # outside the subset

=head1 DESCRIPTION

C<parse> reads a shell command string and returns its parse tree, a
structure of Perl arrays and hashes.  It takes only a part of the shell
language, its I<subset>; for a string outside the subset it returns the
reason instead, so that the caller can give the string to F</bin/sh>.  It
runs nothing and changes nothing.

The module is part of the distribution Proc-Spawner, whose
L<Proc::ShellSpawn> runs the trees: C<Proc::ShellSpawn::run($tree)>, or
C<run($string)>, which calls a parser itself (L<Proc::ShellSpawn/run> says
what it returns).

The subset is meant for the command strings that programs give to
C<system>.  A string that it takes does the same in dash and in bash; three
options, each off by default, take strings for which that does not hold, and
read them as bash does: C<brace>, C<tilde_args> and C<fdmulti>.
L<Proc::ShellSubset::Small> is the same grammar with its options fixed;
L<Proc::ShellSubset::Large> takes much more.  (Both of these have
C<fdmulti> on.)  This module loads L<Proc::ShellSubset::Small> and runs its
code, with the code of the options added to it.  Nothing is exported.

=head1 FUNCTIONS

=head2 parse

  my $tree_or_error = Proc::ShellSubset::parse($string, %options);

Returns an array reference, the tree (L</THE TREE>), if the string is in the
subset.  The string is taken as Perl has it, character by character; only
ASCII characters have a meaning to the parser.  Otherwise it returns a hash
reference with four keys; it does not die for a string that it refuses.

=over 4

=item C<error>

The reason, in words: C<keyword 'if'>, C<unsupported parameter form>.  The
words are for a person to read; they may change, and are no code for a
program to test.

=item C<pos>

The position in the string (counted in characters, from 0) where parsing
failed.

=item C<last>

The position after the last C<;>, C<&> or newline that is not inside a
compound command: up to there the string was read as whole commands.  It is
0 when the first command already fails.

=item C<tree>

The tree of the part that was parsed.  The hash C<< { ERROR => 1 } >> stands
in the place of the piece (a word, a command) at which the parser stopped.
A command with C<exec> in a place where C<exec> is not
taken keeps its hash, with C<< ERROR => 1 >> added to it.  If parsing failed
before an C<exec> was checked, that command has C<exec> set to the position
of the word instead of to 1.  The position may be 0; so in the tree of a
refused string, test the key C<exec> with C<exists>, not for truth.

=back

The options.  Each is off unless the caller gives it a true value.  An
option of another name is ignored.

=over 4

=item C<if>

Takes C<if>, with C<elif> and C<else>.

=item C<while>

Takes C<while> and C<until>, with C<break> and C<continue> inside them.

=item C<for>

Takes C<for NAME in WORDS>, with C<break> and C<continue> inside it.

=item C<case>

Takes C<case>.

=item C<read>

Takes the command C<read [-r] NAME...>.

=item C<assign>

Takes a command that only sets variables (C<x=1>).

=item C<param_ops>

Takes C<${x:-w}>, C<${x-w}>, C<${x:+w}>, C<${x+w}> and C<${#x}>.

=item C<brace>

Takes bash's brace expansion (C<{a,b}>, C<{1..3}>) and puts it into the tree.

=item C<tilde_args>

Reads a C<~> after C<NAME=> in an argument (C<make PREFIX=~/x>) as the home
directory, as bash does; without the option it is an ordinary character.

=item C<fdmulti>

Takes descriptor numbers of two or more digits (C<< 10>f >>).  dash and bash
read such a word differently, so without the option it is refused.

=item C<empty>

Takes a string that has no command (empty, blank, or only a comment), and
returns an empty tree, C<[]>.  Without the option such a string is refused
(C<empty command>).

=item C<nocaret>

Refuses an unquoted C<^>, which the original Bourne shell reads as C<|>.

=item C<nopwd>

Refuses C<$PWD>.

=item C<< check => CODE >>

C<< CODE->($string) >> is called before parsing; if it returns a true value,
the string is refused with that value, a text, as the reason (C<pos> and
C<last> are then 0, and C<tree> is empty).

=back

=head1 THE SUBSET

In outline; the rules in full are in F<doc/parsers/shell-subset-spec.md>,
sections 2 to 7.

Taken: simple commands with settings in front and with the redirections
C<< < >>, C<< > >>, C<<< >> >>>, C<< <> >>, C<< >| >>, C<< <& >> and C<< >& >>; pipelines,
also negated with C<!>; lists with C<&&>, C<||>, C<;>, C<&> and newlines;
subshells C<( )> and groups C<{ }>; comments; quoting with C<'>, C<"> and
C<\>; C<$NAME>, C<${NAME}>, C<$?> and C<$!>; arithmetic C<$(( ))>; command
substitution; C<~> and C<~user>; the patterns C<*>, C<?> and C<[...]>; C<cd>
with one directory, C<:>, C<exit> with a number, and C<exec PROGRAM> as the
last command, where no command of the string could run after it; and what
the options add.

Arithmetic has parentheses, the operators C<+ - * / % E<lt>E<lt> E<gt>E<gt>
E<lt> E<lt>= E<gt> E<gt>= == != & ^ | && || ! ~ ?:>, numbers in decimal, octal
(C<017>) and hexadecimal (C<0x1f>), and the names of variables; it has no
assignments, no C<++> and no C<-->.

Refused, among others: function definitions; here-documents; the positional
parameters (C<$1>, C<$@>, C<$#>, C<$$>); the other forms of C<${...}>; the
shell's built-in commands other than those above (C<export>, C<set>,
C<eval>, C<trap> and so on); the names of variables that a shell sets itself
(C<IFS>, C<PPID>, C<LINENO>, C<RANDOM>, ...); what only bash has (C<[[ ]]>,
arrays, C<< <( ) >>, C<< &> >>, C<$'...'>); and every construct that dash and bash
run differently.

Whether a string is taken also depends on the environment of the process
(C<%ENV>) at the moment of the call, since the shells' behaviour does.  C<cd> is refused while
C<CDPATH> is set.  C<~>, and C<cd> without a directory, are refused when
C<HOME> is not set.  C<$PATH>, C<$SHELL>, C<$TERM> and C<$HOSTNAME> are
refused when the variable is not in the environment: each shell then gives
it a default of its own.

=head1 THE TREE

The tree is made of array references, hash references and strings.  In the
description below, C<|> separates alternatives, and C<...> means "more of
the same".  The keys C<argv>, C<env> and C<redir> of a hash are present only
when their value is not empty.  The C<'&'> of an AndOr and the C<'!'> of a
Pipeline are present only where the text below says so.

  List     = [ AndOr, ... ]
  AndOr    = [ Pipeline, '&&' | '||', Pipeline, ..., '&' ]
  Pipeline = [ '!', Command, ... ]
  Command  = { argv => [Word, ...], env => [NAME, Word, ...], redir => [Redir, ...], exec => 1 }
           | { sub => List, redir => [...] }
           | { group => List, redir => [...] }
           | { cd => Word }
           | { set => [NAME, Word, NAME, Word, ...] }
           | { if => [Cond, Then, Cond, Then, ..., Else], redir => [...] }
           | { while => Cond, do => List, redir => [...] }
           | { until => Cond, do => List, redir => [...] }
           | { for => NAME, in => [Word, ...], do => List, redir => [...] }
           | { case => Word, in => [[Word, ...], List, [Word, ...], List, ...], redir => [...] }
  Cond, Then, Else = List
  Redir    = [ FD, OP, Word ]
  Word     = 'literal text' | [ Part, ... ]
  Part     = 'literal text'
           | [ '$', NAME ]
           | [ '$((', 'expression' ]
           | [ '$(', List ]
           | [ '${', NAME, OP, Word ] | [ '${#', NAME ]
           | [ '~', 'user' ]
           | [ '*', 'pattern text' ]
           | [ '{', Word, Word, ... ] | [ '{..', FROM, TO ]

=over 4

=item List

The commands of a string, of a subshell or of a part of a compound command:
one and-or chain for each C<;>, C<&> or newline.

=item AndOr

Pipelines joined by C<&&> and C<||>, which stand between them as strings.
The last element is the string C<'&'> if, and only if, the chain runs in the
background.

=item Pipeline

Its commands, in order.  The first element is the string C<'!'> if, and only
if, the pipeline is negated.

=item Command

A simple command has C<argv>, its words; C<< argv->[0] >>, the command's name,
is always a plain string.  C<env> has the settings in front of it, names and
values in turn.  C<< exec => 1 >> marks a command that was written after
C<exec>.

C<sub> is a subshell C<( )>, C<group> is C<{ }>.  C<cd> has the directory;
it is C<undef> for C<cd> alone.  C<set> is a command of assignments only
(option C<assign>).  In C<if>, the conditions and the branches are Lists, and
a last element without a partner is the C<else> branch.  In C<case>, each
list of patterns is followed by the List to run.  C<break>, C<continue> and
C<read> are simple commands.

=item Redir

FD is the descriptor's number, also when the string does not write one: 0
for C<< < >>, C<< <& >> and C<< <> >>, and 1 for the others.  OP is the operator as
written (C<< < >>, C<< > >>, C<<< >> >>>, C<< <> >>, C<< >| >>, C<< <& >>, C<< >& >>).  After
C<< <& >> and C<< >& >> the third element is a digit or C<-> as a string.

=item Word

A word that is only literal text is a string, with its quotes removed.
Otherwise it is a list of Parts, which the executor expands and joins (by
the rules of F<doc/parsers/shell-subset-spec.md>, section 5).

=item Part

C<< ['$', NAME] >> is C<$NAME>; NAME may also be C<?> or C<!>.  C<< ['$((', TEXT] >>
is arithmetic, with the expression as text.  C<< ['$(', List] >> is a command
substitution (backquotes too).  C<< ['${', NAME, OP, Word] >> is
C<${NAME:-word}> and the like, with OP one of C<:->, C<->, C<:+>, C<+>.
C<< ['${#', NAME] >> is C<${#NAME}>.  Each of these five has a twin for use
inside double quotes, with C<"> in front of its first element: C<'"$'>,
C<'"$(('>, C<'"$('>, C<'"${'> and C<'"${#'>.
C<< ['~', USER] >> is a tilde, with the empty string for C<~> alone.
C<< ['*', TEXT] >> is text with unquoted pattern characters.  The last two are
brace expansion (option C<brace>).

=back

For example, C<< ls -l "$HOME" | wc -l > out >> gives

  [ [ [ { argv => ['ls', '-l', ['', ['"$', 'HOME']]] },
        { argv => ['wc', '-l'], redir => [[1, '>', 'out']] } ] ] ]

that is: a List of one AndOr, which has one Pipeline, which has two
Commands.  The third word of C<ls> is a list of two Parts: the literal text
between the opening quote and the expansion, which is empty here, and the
expansion.

L<Proc::ShellSubset::Large> adds to the tree; see its page.

=head1 POSIX CONFORMANCE

The grammar is a subset of the shell language of POSIX.1-2024 (XCU, the
volume Shell & Utilities, chapter 2).  A string outside it is refused, so
that the caller can give it to F</bin/sh>; a refusal is not counted as a
departure from POSIX.  Where POSIX.1-2024 decides how a text is read, the
parser reads it so; where it leaves that open, the author's rulings decide.

The comments in the code cite the standard at each choice: C<[XCU 2.x]>
marks what is done as specified; C<[XCU x unspec: NAME]> and
C<[XCU x impl-def: NAME]> what the standard leaves open, with the project's
name for the ruling that decided it; C<[subset: refused]> what is specified
but outside this grammar; C<[not POSIX: who]> an extension.  What a review of
the parsers against POSIX.1-2024 found and fixed is listed under the number
X100 in F<doc/pspawn-known-issues.md>.

Two options, off by default, bring in bash's ways: C<brace> (brace
expansion, which XCU 2.6 allows as an implementation-defined expansion) and
C<tilde_args>, which departs (XCU 2.6.1 expands C<~> after C<NAME=> only in
assignments).
Every known departure of the distribution with the default settings, the
settings and options that conform or depart, and what the claim rests on:
L<README.md, "POSIX conformance"|https://metacpan.org/dist/Proc-Spawner/view/README.md#my-posix-conformance>.

=head1 SEE ALSO

L<Proc::ShellSubset::Small>, L<Proc::ShellSubset::Large>, L<Proc::ShellSpawn>;
F<doc/parsers/shell-subset-spec.md>, the rules and the tree in full;
F<doc/README.md>, the map of the documents.

=cut
