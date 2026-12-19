package Proc::ShellSubset::Large;  # The large subset (doc/large-subset/large-subset-spec.md): Proc::ShellSubset, and where it rejects, a wider grammar
our $VERSION = '0.16';
use strict; use warnings; use Proc::ShellSubset;
no warnings 'recursion';   # commands nested 100 deep are no cause for a warning of Perl's

# Proc::ShellSubset::Large::parse($string, %opt): what it returns, its options and what it adds to the tree are described
# in the POD at the end, and only there (FUNCTIONS, parse; THE TREE).  A new option or a new kind of node gets its entry
# there.
#
# How it is built.  parse() asks Proc::ShellSubset first.  Where that refuses, large() parses the string by the wide
# grammar: the code of Proc::ShellSubset::Small with what Proc::ShellSubset adds to it (its middle()), and with what this
# file puts in the place of some of their subs and table entries for the time of the parse.  Each replacement is a sub
# named l_... (but two subs that only check, xc and dots, are replaced by ones that do nothing).  large() lists every
# replacement, and every table and switch of the two smaller parsers that it sets; it changes nothing else of theirs.
#
# The file, in this order:
#   parse          the two grammars in turn; the check of either tree (treecheck); the refusals left in a tree (deferred)
#   the state      what a parse by the wide grammar keeps: each variable, and what it holds
#   the tables     the builtins by name; the regexes
#   large          before the parse; the replacements; after the parse
#   refusals       the option defer: a refusal that the grammar reads past (R), and the node left for its command
#   commands       the rest of a text (l_andor); function definitions (l_command); the simple command (l_simple)
#   builtins       the forms of break, continue, read, export, readonly, local, cd; the other builtins' arguments (%CHK)
#   redirections   here-documents (l_redir); the pass that takes their bodies out of the text before the parse (hdcut)
#   words          quoted nulls beside "$@"; $'...'; patterns; braces
#   expansions     $NAME, ${...}, $((...))
#   names          the variables that a text may set
#   aliases        an alias's value put into the text; where the parse stops for one known only when it runs
#   lines          the line of a command, for $LINENO
#
# The comments name the rules as the documents do.  doc/large-subset/large-subset-spec.md has F..., B..., P..., D2, Q1,
# R1, 3A, A4, A5 (section 3: what the wide grammar takes; section 5: what is left to run time).
# doc/large-subset/large-subset-logical.md has rule E: where dash and bash differ, the behaviour that is plainly the
# logical one is taken, and a form is refused only where neither is; G... are rows of its list.  D7: what POSIX.1-2024
# specifies is done (README.md, "POSIX conformance").  X with a number is a known issue (doc/pspawn-known-issues.md),
# A28 an item of TODO.md.  POSIX.1-2024 marks: as in Proc::ShellSubset::Small.

my @ALWAYS = qw(if while for case read assign param_ops);   # Proc::ShellSubset's options that are always on here

sub parse {
  my ($s, %o) = @_; delete $o{brace}; @o{@ALWAYS} = (1) x @ALWAYS;
  return { error => '/dev/tcp or /dev/udp (bash opens a socket)', pos => $-[0], last => 0, tree => [] }
    if $s =~ m{[<>]&?[ \t]*["']?/dev/(?:tcp|udp)/};   # before Proc::ShellSubset too, which takes it for a file [not POSIX: bash]
  my $wide = $s =~ /(?:^|[\s;&|(])alias\s/ || %{$o{aliases} // {}};   # B1: only the wide grammar expands aliases [XCU 2.3.1]
  my $t = $wide ? undef : Proc::ShellSubset::parse($s, %o);
  $t = Proc::ShellSubset::Small::large($s, %o) if !$t || ref $t eq 'HASH' && $t->{error} !~ /^starts with - or \+/;
  my $why = ref $t eq 'ARRAY' && Proc::ShellSubset::Small::treecheck($t, \%o);
  $why ? { error => $why, pos => 0, last => 0, tree => [] } : $t }

package    # hidden from the PAUSE indexer: the module Proc::ShellSubset::Small lives in lib/Proc/ShellSubset/Small.pm
  Proc::ShellSubset::Small;   # the wide grammar runs inside Proc::ShellSubset::Small, as Proc::ShellSubset's additions do
use List::Util qw(pairkeys pairvalues);

# The two smaller parsers' variables that are read or set here (their files say what each holds)
our ($M, @OPEN, $LAST, @S, $X, $P, %ALSO, %KW, %BI, %SH, $NM, $END, $B, $BN, $SEP, %UPTO, $BRK, %DO, %EX);   # the small parser's
our (%O, $FORALL, $P24);                                                                                    # Proc::ShellSubset's

# ------------------------------------------------------------------ the state
# What a parse by the wide grammar keeps.  large() makes every one of these local and sets it, except @NUL and $AP,
# which the subs named with them make local; outside a parse they hold nothing.
our $MAP;       # where each character of the text being parsed stood in the caller's string (hdcut took parts out); or undef
our @HD;        # the here-document bodies that hdcut took out and no '<<' has claimed yet (hdcut says what each holds)
our $FUNC;      # how many function bodies are around the command being read
our %LOC;       # the names that some function of the text makes local
our %UNSET;     # the names that an 'unset' of the text names => the position of the first such command
our %FDEF;      # 3A (post-0.04): the builtins' names that the text defines as functions somewhere; a command by such a name
                #   is left to run time, where a function defined by then comes before the builtin [XCU 2.9.1.4 1.c]
our $NOAT;      # true where "$@" would not be split, so that dash joins it with IFS and bash with blanks; 'value' where
                #   that is a setting's value or a here-document, where it is left to the run (l_dollar)
our @NUL;       # the empty quoted pieces ('', "") of the word being read, by their places in @S (l_pieces)
our %SUBST;     # the $( ) and $(( )) of the word being read: where each starts => where it ends (l_pieces, for the braces)
our $WORD0;     # where the word that is read next starts, when that is before its pieces: a declaration's NAME= (declared)
our $INCASE;    # true while the word of a case and its patterns are read: bash expands no brace there (l_compound)
our $AP;        # the position of the command whose arguments %CHK is checking (l_simple)
our $LN;        # G8: whether the text uses $LINENO (never in the text of eval or of a trap: option nolineno)
our $SRC;       #   the caller's string, for the lines and for the rest of a text
our $LOFF;      #   how many lines stand before it in a longer text (option lineoff; P1)
our $NLP;       #   where its newlines are, found once (X30: a command's line is a search, not a count from the start)
our %ALIAS;     # B1: NAME => [[the position from which this holds, VALUE, or undef where an unalias holds], ...]
our @AEXP;      #   the aliases whose value we are inside: [NAME, where the value ends]
our $ANEXT;     #   where the word after an alias's value starts, if that value ended in a blank
our @ASH;       #   how the values moved the text after them: [where the value ends, how much longer than its NAME]
our $CUT;       # P1: the text has an alias definition that is known only when it runs; the parse stops at the next line
our $SLOT;      # the option defer: the refusal that the grammar read past in the command being read: [] while there is none,
                #   then [why, where in the caller's string]; false outside a command, and without the option
our $SOFT;      #   true while a sub of the smaller parsers runs whose refusals can be read past (l_name)

# The subs and handlers that the wide grammar replaces and still calls, as the small parser has them
my ($o_command, $o_andor, $o_redir, $o_word, $o_pieces, $o_E) = (\&command, \&andor, \&redir, \&word, \&pieces, \&E);
my $o_pipeline = \&pipeline;   # (put back in the place of Proc::ShellSubset's: large says why)
my ($o_sq, $o_dq, $o_ex, $o_gl, $o_br) = @DO{qw(sq dq ex gl br)};

# ------------------------------------------------------------------ the tables
# The builtins by name.  A command name in none of the first two is a program, or a function.
my @INTER = qw(bind compopt fc help history logout);   # B2: of use in an interactive shell only: the option interactive
  # says whether they are refused ('reject') or run [XCU fc: impl-def in a non-interactive shell; the others: not POSIX]
my %LBI = map +($_ => 1), qw(builtin caller chdir compgen complete declare dirs disown enable let mapfile popd pushd
  readarray shopt source suspend typeset);   # left to sh: refused
my %OWN = map +($_ => 1), qw(. : alias bg break cd command continue eval exec exit export fg getopts hash jobs local read
  readonly return set shift times trap type ulimit umask unalias unset wait), @INTER;   # run by the executor itself
my %NOFN = map +($_ => 1), qw(alias break continue eval exec exit export local readonly return set shift source times
  trap unalias unset);   # no function may have these names: special builtins [XCU 2.9.5: not a special builtin's], also
  # local (dash) and source (bash); alias, unalias: aliases are a parse-time matter here (B1), so a call must be known
  # to be the builtin
our %REGBI = map +($_ => 1), qw(bg cd fg getopts hash jobs read type ulimit umask wait);   # the regular builtins of %OWN
  # that 'command NAME', and a function of that name that is not defined yet, reach at run time (3A, post-0.04); alias,
  # unalias and command itself are not among them.  (Read by Proc::ShellSpawn.)
my %VIACMD = map +($_ => 1), qw(. : break continue eval exit return set shift times trap unset);   # the special builtins that
  # 'command' may run (D7), each with its own check; export and readonly after it are declarations still (l_simple)
  # [XCU command; 2.8.1 note 1]
my (%CHK, %TREECHK);   # the checks of the builtins' arguments: filled below, in the part on the builtins

my %TS = map +($_ => 1), qw(EXIT HUP INT QUIT ABRT FPE KILL PIPE ALRM TERM USR1 USR2 STOP);   # the conditions of trap [XCU 2.15
  # trap; XSI numbers], named in any case or by their numbers here, 0 for EXIT (P6); KILL and STOP: nothing to do
my %SIGN = (0 => ['EXIT']);   # number => the names of that signal here (a signal may have two: 6 is ABRT and IOT)
{ require Config; my @num = split ' ', $Config::Config{sig_num}; my @name = split ' ', $Config::Config{sig_name};
  push @{$SIGN{$num[$_]}}, $name[$_] for 1 .. $#num }
my %SETO = map +($_ => 1), qw(errexit nounset noglob noclobber allexport ignoreeof notify nolog);   # set -o NAME; the last
  # three do nothing (P6) [XCU 2.15 set -o; pipefail, monitor, vi, ...: subset: refused]

# The variables.  (%SH, the small parser's: the names that the shell sets, which a text may not use.)
my @USABLE = qw(IFS OPTIND OLDPWD PPID PS4);   # of %SH, those that a text may use here: both shells set them alike (PPID:
                                               #   post4-0.03; PS4: '+ ' in both) [XCU 2.5.3]
my %SETOK  = map +($_ => 1), qw(BASH HOSTNAME HOSTTYPE MACHTYPE OPTERR OSTYPE PIPESTATUS PS1 PS2 SHLVL);   # of %SH, those that a
  # text may set, with a value, though it may not read them: before the text sets one, only one of the two shells has a
  # value for it; from then on both have the text's (P3; measured 2026-12-18) [XCU 2.5.3]
my %PLAIN  = map +($_ => 1), qw(BASH_ENV READLINE_ARGUMENT READLINE_LINE READLINE_MARK READLINE_POINT);   # names that the small
  # parser refuses for how they begin, and that neither shell sets while a text runs: ordinary variables
my $NOSET  = qr/^(?:CDPATH|PPID|LINENO)\z/;   # may not be set [XCU 2.5.3: PPID, LINENO: an assignment: unspec: refused];
  # CDPATH: the search of cd through it is not done by Proc::ShellSpawn, so a text may only empty it (CDPATH=) or
  # unset it (l_simple, %CHK's unset) [XCU cd: subset]; HOME may be set (post-0.04), unlike in Proc::ShellSubset

# The regexes
my $PN = qr/$NM|[0-9]+|[?!#\$@*]/;   # what ${...} may name [XCU 2.5.1, 2.5.2; ${-}: subset: refused]
my $DELIM = qr/(?:'[^']*'|"(?:[^"\\]|\\.)*"|\\.|[^ \t\n;&|()<>'"\\`])+/s;   # a here-document delimiter as written [XCU 2.10.2 r3]
my $ARITH = qr{(?(DEFINE)                    # $((...)) with assignments (F10) and positional parameters
  (?<w>   [ \t\n]* )
  (?<num> (?: 0[xX][0-9a-fA-F]+ | 0[0-7]* | [1-9][0-9]* ) (?![0-9A-Za-z_]) )
  (?<v>   \$? [A-Za-z_][A-Za-z0-9_]* | \$\{ (?: [A-Za-z_][A-Za-z0-9_]* | [0-9]+ | [?!#\$] ) \} | \$[0-9?!#\$] )
  (?<atom> (?&w) (?: [-+!~] (?&w) )* (?: (?&num) | (?&v) | \( (?&e) (?&w) \) ) )
  (?<op>  (?&w) (?: << | >> | <= | >= | == | != | && | \|\| | [-+*/%<>&^|] ) )
  (?<c>   (?&atom) (?: (?&op) (?&atom) )* (?: (?&w) \? (?&e) (?&w) : (?&c) )? )
  (?<e>   (?&w) [A-Za-z_][A-Za-z0-9_]* (?&w) (?: << | >> | [-+*/%&^|] )? = (?!=) (?&e) | (?&c) ) )}x;   # [XCU 2.6.4: C's
                                                                                                           #   assignment operators]
my $HDQ = qr/\G(?: (?<bn>\\\n) | \\. | (?<cq>") | \$\(\((?<ar>(?:[^()]++|\((?&ar)\))*)\)\) | (?<op>\$\() | (?<bq>`)
       | [^"\\\$`]+ | . )/sx;   # hdcut's steps through the text: inside "..."
my $HCODE = qr/\G(?: \$'(?:[^'\\]|\\.)*' | '[^']*' | (?<oq>") | (?<bn>\\\n) | \\. | \$\(\((?<ar>(?:[^()]++|\((?&ar)\))*)\)\)
       | (?<![^ \t\n;&|()<>])\#[^\n]* | (?<!<)<<(?!<)(?<t>-?)[ \t]*(?<d>$DELIM) | (?<nl>\n) | (?<op>\$?\() | (?<cl>\))
       | (?<bq>`) | [^'"\\\$#<\n()`]+ | . )/sx;   # and outside it

# ------------------------------------------------------------------ parse: the check of either tree
sub refused { my ($why, $pos, $tree) = @_; { error => $why, pos => $pos, last => 0, tree => $tree // [] } }   # the error hash

sub treecheck {   # the tree $t, parsed by either grammar with the options %$o: why one of its commands is refused, or ''.
                  #   Every command with a literal name that %TREECHK has is checked, unless a function may have that name (fn).
                  #   With the option defer the command becomes the node of its refusal instead, and the answer is ''
  my ($t, $o) = @_; local %O = %{$o // {}}; my @todo = $t;
  while (@todo) {
    my $x = shift @todo;
    if (ref $x eq 'ARRAY') { push @todo, @$x; next }
    next unless ref $x eq 'HASH';
    my $av = $x->{argv};
    if (ref $av eq 'ARRAY' && @$av && !ref $$av[0] && !$x->{fn} and my $chk = $TREECHK{$$av[0]}) {
      my $why = $chk->(@$av[1 .. $#$av]);
      if ($why) { return $why unless $O{defer}; my @line = map +(line => $_), grep defined, $x->{line};
                  %$x = (refused => $why, @line); next } }
    push @todo, map $x->{$_}, sort keys %$x }   # sorted: the first reason found must not depend on Perl's order of a hash
  '' }

sub deferred {   # the nodes { refused => ... } of the tree $t (the option defer), in the order of their places in the string;
                 #   those without a place (treecheck's) last
  my @todo = shift; my @r;
  while (@todo) {
    my $x = shift @todo;
    if (ref $x eq 'ARRAY') { push @todo, @$x; next }
    next unless ref $x eq 'HASH';
    if (exists $x->{refused}) { push @r, $x; next }
    push @todo, map $x->{$_}, sort keys %$x }
  my @at = grep defined $_->{pos}, @r;
  ((sort { $a->{pos} <=> $b->{pos} } @at), grep !defined $_->{pos}, @r) }

# ------------------------------------------------------------------ large: the wide grammar
sub large {   # the string $s parsed by the wide grammar, with the options %o: the tree, or the error hash
  my ($s, %o) = @_; my $check = delete $o{check}; $o{fdmulti} //= 1;   # rule E: as bash [XCU 2.7: one or more digits]

  # Before the parse: the checks of the whole string; then hdcut takes the here-document bodies and the \-newlines out
  return refused('NUL character', $-[0]) if $s =~ /\0/;
  if ($check and my $why = $check->($s)) { return refused($why, 0) }
  my ($t, $map, @hd) = eval { hdcut($s) };
  if (my $e = $@) { die $e unless ref $e; return refused(@$e) }

  # The state
  local ($MAP, @HD) = ($map, @hd); local ($FUNC, $NOAT, %LOC, %UNSET) = 0;
  # 3A: the names with checks of their own that a function may have.  A loose scan: 'NAME()' in a string or a comment is a
  # hit too, which only defers that builtin's checks to run time
  local %FDEF = map +($_ => 1), grep +($OWN{$_} || $LBI{$_} || $CHK{$_} || $TREECHK{$_}) && !$NOFN{$_},
    $s =~ /(?:^|[\s;&|(){}])($NM)[ \t]*\([ \t]*\)/g;
  local ($LN, $SRC, $LOFF, $NLP) = ($s =~ /LINENO/ && !$o{nolineno}, $s, $o{lineoff} // 0);
  local %ALIAS = map +($_ => [[0, $o{aliases}{$_}]]), keys %{$o{aliases} // {}}; local (@AEXP, $ANEXT, @ASH, $CUT);
  local ($SLOT, $SOFT);

  # The smaller parsers' tables and switches, as the wide grammar needs them
  local %O  = %o;
  local %BI = (%LBI, ($o{interactive} // 'nop') eq 'reject' ? (map +($_ => 1), @INTER) : ());   # the builtins refused
  local %SH = %SH; delete @SH{@USABLE};   # (for a trap's action, parsed inside a parse, %SH is that parse's)
  $LN ? delete $SH{LINENO} : ($SH{LINENO} = 1);
  delete $SH{UID} if $s =~ /(?:^|[\s;&|(){}])UID=/;   # G15 (rule E, as dash): an ordinary variable where the text sets it
                                                      #   [not POSIX: bash's UID]
  local ($FORALL, $P24) = (1, 1);   # 'for NAME' without 'in'; ';&' in case, which needs the next two [XCU 2.9.4.3; 2.10 SEMI_AND]
  local $SEP = qr/;(?![;&])|\n/; local $UPTO{';;'} = qr/\G(?=;[;&]|esac$END)/;

  # The parse: the small parser's parse(), with what Proc::ShellSubset adds (middle), and with these replacements
  my $r = middle(sub {
    no warnings 'redefine';
    local (*andor, *command, *simple, *redir) = (\&l_andor, \&l_command, \&l_simple, \&l_redir);
    local (*word, *pieces, *tilde, *arith, *P) = (\&l_word, \&l_pieces, \&l_tilde, \&l_arith, \&l_P);
    local (*name, *vname) = (\&l_name, \&l_vname);
    local (*xc, *dots) = (sub {}, sub { 0 });   # nothing to check: exec may stand anywhere (F3); no pattern is refused
                                                #   for '.' and '..' (rule E)
    local *pipeline = $o_pipeline;              # the small parser's again: break and continue may stand in a pipeline
    local $ALSO{command} = \&l_compound;
    local @DO{qw(sq dq ex gl br bad)} = (\&l_sq, \&l_dq, \&l_ex, \&l_gl, \&l_br, \&l_bad);
    local @EX{'$', '`'} = (\&l_dollar, \&l_bq);
    local *E = \&l_E if $O{defer};             # the smaller parsers' refusals that can be read past go through R
    parse($t) });
  if (ref $r eq 'HASH') {
    $r->{last} = $$map[$r->{last}] if $map;
    return $r unless $o{defer} && @{$r->{tree}};
    # The option defer, where the grammar could not read on.  All before the command at the top of the text in which it
    # stopped was read as whole commands; that command, and with it the rest of the text, is one node of the refusal
    my $t = $r->{tree}; pop @$t if ref pop @$t eq 'HASH';   # the command (after it E's mark, if it stopped between two)
    push @$t, [[refusal({}, $r->{error}, $r->{pos})]];
    return $t }

  # After the parse: what only the whole text shows
  return refused('here-document body not used', $HD[0][2], $r) if @HD && !$CUT;   # a body was taken out for a '<<' that
    # the grammar then read as text [XCU 2.3: an io_here's body: refused when the grammar did not read the << as one]
  my ($n) = sort { $UNSET{$a} <=> $UNSET{$b} || $a cmp $b } grep $LOC{$_}, keys %UNSET;   # the first in the text
  return refused("unset of '$n', which a function makes local", $UNSET{$n}, $r) if defined $n;
  $r }

sub l_P { my $p = shift; my $m = $M // $MAP; $m ? $$m[$p] // $$m[-1] : $p }   # a position in the text -> in the caller's string

# ------------------------------------------------------------------ refusals (the option defer)
# A refusal is made by E where the grammar cannot read on (an error of syntax; a form whose end it does not know), and by
# R where it can: the text is read as the grammar reads it, and only its meaning is not taken.  Without the option the
# two are the same.  With it, R keeps the first refusal of the command being read, and l_command leaves the node of that
# refusal in the command's place: the string is taken, and Proc::ShellSpawn stops the shell when it gets to that node
# [not POSIX: A4].  A compound command is refused as a whole for what is its own (the word of case, its patterns, the
# words of for, its redirections); the commands inside it are refused each for itself.
sub R {   # ($why, $position): a refusal that the grammar can read past
  return $o_E->(@_) unless $SLOT;
  @$SLOT = ($_[0], P($_[1])) unless @$SLOT;
  () }
sub l_E { $SOFT ? R(@_) : $o_E->(@_) }       # E for the time of a parse with the option
sub l_name {   # name: the names of %PLAIN are ordinary; with the option defer a variable that the shell sets is read as any
               #   other name
  return $_[0] if $PLAIN{$_[0]};
  local $SOFT = 1; m_name(@_) }
sub refusal {   # makes the command $c the node of the refusal $why found at $p (in the caller's string)
  my ($c, $why, $p) = @_; my @line = map +(line => $_), grep defined, $c->{line};   # (line: G8, where the command starts)
  %$c = (refused => $why, pos => $p, $O{nolineno} ? () : (lineno => lineat($p)), @line);
  $c }
sub refused_or { my $c = shift; $SLOT && @$SLOT ? refusal($c, @$SLOT) : $c }   # the command as l_command returns it

# ------------------------------------------------------------------ commands
sub l_andor {   # P1: after an alias definition known only when it runs ($CUT), the text from the next line on is parsed when
                #   the tree gets there: one node holds it [XCU 2.3.1: an alias change takes effect no later than the end of
                #   the complete_command: from the next line]
  my $ao = shift;
  return $o_andor->($ao)   # unless we are at the top of the text (@OPEN == 1: only its own list is open; not inside
    unless $CUT && @OPEN == 1 && !$M && $LAST && substr($_, $LAST - 1, 1) eq "\n";   # `...`), at the start of a line
  my $p = opos(pos); pos = length;
  push @$ao, [{ rest => substr($SRC, $p), lineoff => $LOFF + (substr($SRC, 0, $p) =~ tr/\n//) }] }

sub l_command {   # NAME() COMPOUND-COMMAND is a function definition (F1); anything else is the small parser's command
                  #   [XCU 2.9.5; 2.10 function_definition]
  my $pl = shift; my $p = pos; local $INCASE;
  local $SLOT = $O{defer} && [];   # the option defer: this command's refusal, if the grammar reads past one
  unless (/\G($NM)$B\($B\)$BN/gc) {
    my $i = @$pl; $o_command->($pl); my $c = $pl->[$i];
    $c->{line} = lineof($p) if $LN;                                              # G8: the line where the command starts
    R("'\$\@' as the word of 'case'", $p) if exists $c->{case} && at_in($c->{case});   # joined: IFS or blank
    return refused_or($c) }
  my $n = $1; R("function named '$n'", $p) if $KW{$n} || $NOFN{$n};   # [XCU 2.10.2 r8; 2.9.5: not a special builtin]
  /\G(?=[{(]|(?:if|while|until|for|case)$END)/ or E('function body not a compound command', pos);   # [XCU 2.10 function_body]
  my @b; push @$pl, my $c = { func => $n, body => \@b };
  local $FUNC = $FUNC + 1;
  { local $OPEN[@OPEN] = \@b; $o_command->(\@b) }
  $c->{body} = $b[0];
  refused_or($c) }

sub l_compound {   # Proc::ShellSubset's compound commands; the words of a case are marked ($INCASE)
  local $INCASE = /\Gcase$END/; compound(@_) }

sub l_simple {   # a simple command, pushed onto the pipeline @{$_[0]}
  my $pl = shift;
  my (@env, @np, @av, @ap, @r, $kw);   # as in the small parser's simple: the settings, and their names with positions; the
                                       #   words, and their positions; the redirections; the first word as written
  my @dv;                              # what a declaration (export, readonly, local) declares: NAME, Word or undef, ...
  my $via;                             # 'command' stood before the declaration
  if (%ALIAS) { /\G[ \t]*/gc; alias_expand() }   # B1: an alias as the command name [XCU 2.3.1]
  my $p0 = pos;
  push @$pl, my $c = { argv => \@av }; local $OPEN[@OPEN] = \@av;
  while (/\G$B/gc, !/\G(?=[;&|()\n]|\z)/) {
    my $p = pos;
    if (defined $ANEXT && $p >= $ANEXT) { undef $ANEXT; next if alias_expand() }   # the word after an alias ending in a blank
    E("unexpected '$1'", $p) if !@av && /\G([{}])$END/;   # '{' or '}' as a command name: a reserved word, not text (P1) [XCU 2.4]
    E("'{NAME}' before a redirection (bash: a named descriptor)", $p) if /\G\{$NM\}[<>]/;   # exec {fd}>f (P1)
                                                                                              #   [XCU 2.7: impl-def: refused]
    # command [-p] before export or readonly: the declaration itself, and its errors do not end the shell (both shells)
    # [XCU command: a declaration utility after it is one still; 2.8.1 note 1]
    if (@av == 1 && $kw eq 'command' && /\G(?:-p$B)?(?=(?:export|readonly)$END)/gc) {
      (@av, @ap) = (); undef $kw; $via = 1; $p = pos }
    if (my $r = redir()) { push @r, $r }
    elsif (!@av and /\G($NM)(\+?)=/gc) { R("'$1+='", $p) if $2; push @np, ["$1", $p]; push @env, "$1", word('e') }
    elsif (@av && $kw =~ /^(?:export|readonly|local)\z/) { push @dv, declared($kw, $p) }
    else { push @av, word('a'); push @ap, $p; $kw //= substr $_, $p, pos() - $p } }
  # settings may outlast special builtins [XCU 2.9.1.2]; CDPATH= with nothing after it is taken ($NOSET)
  $np[$_][0] eq 'CDPATH' && $env[2 * $_ + 1] eq '' or vname(@{$np[$_]}) for 0 .. $#np;

  if (!@av) {   # no command name: settings, redirections (D2), or both; then redirected first, as dash and POSIX (rule E)
                #   [XCU 2.9.1.1 3, 4: may be reversed]
    @env || @r or E('missing command', $p0);
    # [XCU 2.9.3.1: '&' then '>f'; bash's &>: not POSIX: refused]
    E("'&>' (dash: '&', then a redirection; bash: both outputs)", $p0 - 1)
      if !@env && $p0 && substr($_, $p0 - 1, 2) eq '&>' && substr($_, $p0 - 2, 1) ne '&';
    # [XCU 2.6.3: redirections alone in $( ): unspec: refused]
    R("an input redirection without a command (bash: \$(<file) reads the file)", $p0) if !@env && grep $$_[1] =~ /^</, @r;
    %$c = (@env ? (set => \@env) : (argv => []), @r ? (redir => \@r) : ()); return $c }
  E("keyword '$kw'", $ap[0]) if $KW{$kw};                                        # also when it is a pattern, as [[ is
  E("'NAME[' as a command (bash reads an array)", $ap[0]) if $kw =~ /^$NM\[/;   # [not POSIX: bash's arrays: refused]

  my $n = $av[0];
  if (!ref $n && $n eq 'exec') {                    # exec, anywhere: it ends the shell (F3)
    shift @av; shift @ap;
    if (!@av) {   # exec alone: its redirections stay, and so do the settings before it; neither: nothing happens (both shells)
                  #   [XCU 2.15 exec: no operands; 2.9.1.2]
      %$c = @env ? (argv => [], exec => 1, env => \@env, @r ? (redir => \@r) : ()) : (exec => 1, redir => \@r); return $c }
    R("unsupported 'exec' form", $ap[0]) if !ref $av[0] && ($av[0] =~ /^-/ || $OWN{$av[0]} || $LBI{$av[0]});   # [XCU 2.15
                                                                                         #   exec: a non-built-in utility]
    $c->{exec} = 1 }
  elsif (!ref $n && $FDEF{$n}) { $c->{fn} = 1 }     # 3A: maybe a function; else the builtin, with its checks, at run time
  elsif (!ref $n) {                                 # a literal name (one from an expansion is decided at run time)
    local $AP = $ap[0];
    if    ($n =~ /^(?:break|continue)\z/)       { b_break($n, \@av, \@env, \@r) }
    elsif ($n eq 'read')                         { b_read(\@av, \@ap) }
    elsif ($BI{$n})                              { R("builtin '$n'", $AP) }
    elsif ($n =~ /^(?:export|readonly|local)\z/) { b_declare($c, $n, \@dv, \@env, \@r); $c->{viacmd} = 1 if $via; return $c }
    elsif ($n eq 'cd')                           { return b_cd($c, \@av, \@env, \@r) }
    elsif (my $chk = $CHK{$n})                   { my $why = $chk->(@av[1 .. $#av]); R($why, $AP) if $why }
    alias_def($n, $p0, \@env, \@r, @av[1 .. $#av])   # (a command left as a refusal defines nothing: the shell stops there)
      if $n =~ /^(?:alias|unalias)\z/ && !($SLOT && @$SLOT) }
  $c->{env} = \@env if @env; $c->{redir} = \@r if @r;
  $c }

# ------------------------------------------------------------------ builtins
# Where a command with a literal name is decided.  l_simple, in this order: exec; a name that the text may define as a
# function (%FDEF): left to run time; break, continue, read (b_break, b_read); a builtin left to sh (%BI): refused;
# export, readonly, local (b_declare); cd (b_cd); any other builtin with an entry in %CHK; then an alias or unalias is
# followed (alias_def).  After the parse, by either grammar, treecheck looks once more at the arguments of test, [, kill
# and pwd (%TREECHK).  A name in none of these is a program or a function: nothing of its arguments is checked.
#
# The builtins with a form of their own.  l_simple calls each with what it needs of the command read: the words @$av and
# their positions @$ap, the settings @$env before them, the redirections @$r, the node $c; $AP is the command's position.

sub declared {   # one argument of export, readonly or local ($kw), which starts at $p: (NAME, Word or undef), the value
                 #   not split (F5); or (Word, undef) for an argument of export or readonly that does not begin with a
                 #   written NAME: a word as any other, which gives its names, each maybe with '=' and a value, when it
                 #   runs (P4): split, no ~ after the '=', as both shells [XCU 2.9.1.1 2: declaration utilities, known
                 #   lexically; an argument that is no assignment: expanded as any word; local: not POSIX, as both]
  my ($kw, $p) = @_; local $WORD0 = $p;
  if (!/\G($NM)(?:(=)|$END)/gc) {
    my $array = /\G$NM\[/;   # NAME[...]=: bash's array
    my $w = do { local $O{tilde_args}; word('a') };
    R("unsupported '$kw' argument", $p) if !ref $w || $kw eq 'local' || $array;   # (also a written option, or what is no
    return $w, undef }                                                           #   name: the shells differ)
  my ($n, $eq) = ($1, $2);
  R("'$kw $n' without a value (only one of dash and bash has set it)", $p) if $SETOK{$n} && !$eq;
  (vname($n, $p), $eq ? word('e') : undef) }

sub b_declare {   # export, readonly, local ($n) NAME[=value]...: the node { $n => [NAME, Word or undef, ...] }
  my ($c, $n, $dv, $env, $r) = @_;
  @$dv && !@$env && !@$r or R(@$dv ? "settings or redirections on '$n'" : "'$n' without arguments, or quoted", $AP);
  if ($n eq 'local') {   # [not POSIX: local, as both]
    $FUNC or R("'local' outside a function", $AP);
    R("'local NAME' without a value", $AP) if grep !defined, pairvalues @$dv;
    $LOC{$_} = 1 for grep !ref, pairkeys @$dv }
  %$c = ($n => $dv); $c }

sub b_break {   # break [N], continue [N]: N > the loops: the outermost (D7).  With no loop around it nothing happens, as in
                #   both shells; in a subshell inside a loop it ends the subshell, as dash (rule E): both are the executor's
                #   [XCU break, continue; no enclosing loop: unspec]
  my ($n, $av, $env, $r) = @_;
  R("unsupported '$n' form", $AP) if @$env || @$r || @$av > 2 || @$av == 2 && $$av[1] !~ /^[1-9][0-9]*\z/ }

sub b_read {   # read [-r] [-d DELIM] [-p PROMPT] [--] NAME...: the options grouped as the executor reads them (-p: P6)
               #   [XCU read OPTIONS; XBD 12.2 G5, G10; -p: not POSIX, as both]
  my ($av, $ap) = @_; my $i = 1;
  while (!ref $$av[$i] && ($$av[$i] // '') =~ /^-(.+)\z/s) {
    my $o = $1; $i++; last if $o eq '-';
    $o =~ /^r*(?:([dp])(.*))?\z/s or return R("unsupported 'read' option", $$ap[$i - 1]);
    next unless $1;
    my $v = length $2 ? $2 : $$av[$i++];                         # the option's argument: the rest of the word, or the next
    defined $v or return R("'read -$1' without its argument", $$ap[$i - 2]);
    R("'read -d' with a delimiter of more than one byte", $$ap[$i - 1]) if $1 eq 'd' && !ref $v && length $v > 1 }
  $i <= $#$av or return R("'read' without a variable name", $AP);
  for my $j ($i .. $#$av) {
    my ($w, $p) = ($$av[$j], $$ap[$j]);
    if (ref $w) { R("unsupported 'read' argument", $p) if brackets($w); next }   # a name from an expansion: checked at run
                                                                                 #   time (post-0.04)
    $w =~ /^$NM\z/ or return R("unsupported 'read' argument", $p);
    vname($w, $p) } }

sub b_cd {   # cd [DIR]; cd -L | -P | -e ... [--] [DIR]: a '--' is taken only after an option; the last of -L and -P counts
             #   (P6); -e: no effect here (cd -P fails when it cannot tell the path) [XCU cd OPTIONS -e].  The node
             #   { cd => DIR, ... }
  my ($c, $av, $env, $r) = @_; my ($i, $phys, $dd) = (1, 0, 0);
  while (!ref $$av[$i] && ($$av[$i] // '') =~ /^-[LPe]+\z/) { $phys = $1 eq 'P' if $$av[$i] =~ /.*([LP])/; $i++ }
  if ($i > 1 && !ref $$av[$i] && ($$av[$i] // '') eq '--') { $i++; $dd = 1 }
  my $dir = $$av[$i];
  R('cd while CDPATH has a value (the search through its directories is not done here)', $AP) if length($ENV{CDPATH} // '');
  !@$env && (ref $dir || ($dir // '') !~ /^-./ && ($i == 1 || ($dir // '') ne '-'))
    or R('unsupported cd form', $AP);   # 'cd -' is allowed (F12), but not after options
  # X80: every operand word is kept, for the executor to expand; more than one operand is then an error, as bash (rule E, X54)
  %$c = (cd => $dir, $phys ? (cd_p => 1) : (), $dd ? (cd_dd => 1) : (),
         @$av > $i + 1 ? (cd_more => [@$av[$i + 1 .. $#$av]]) : (), @$r ? (redir => $r) : ());
  $c }

# The other builtins that the executor runs: NAME => the check of its arguments, which gets the Words after the name
# (a string: literal text; a reference: a word with an expansion, checked when it runs) and returns why they are
# refused, or ''.  l_simple calls it for a command with this literal name, 'command' for the names of %VIACMD.
sub dashdash { my $a = shift; @$a && !ref $$a[0] && $$a[0] eq '--' ? shift @$a : '' }   # takes a first '--' off @$a: true if
                                                                                        #   there was one
sub brackets { grep +(ref ? $$_[0] eq '*' && $$_[1] : $_) =~ /[\[\]]/, @{$_[0]} }   # has the Word a [ or ] in its text or in a
                                                                                   #   pattern?  (NAME[...]: bash's array)
%CHK = (
  '.' => sub {   # . [--] FILE [XCU 2.15 dot; XBD 12.2 G10]
    my @a = @_; dashdash(\@a) if @a > 1;
    @a == 1 ? '' : "'.' with other than one argument" },
  alias => sub {   # alias [NAME[=VALUE]]... (B1); a word with an expansion: known when it runs (P1)
                   #   [XBD 3.10: ! % , @ in a name too: refused; '.': impl-def, as both]
    (grep !ref && /=/ && !/^[A-Za-z0-9_.\-]+=/, @_) ? "unsupported 'alias' argument" : '' },
  command => sub {   # command; command -v NAME; command [-p] [NAME ARG...], where NAME is a program, command itself, a
                     #   regular builtin that the executor runs, or a special builtin of %VIACMD (-p: P4; it changes where
                     #   a program is looked for, and nothing for a builtin)
    my @a = @_;
    # an option that command has not, before the name: taken; the run gives its message and the status 127 [XCU 1.4 OPTIONS]
    for (@a) { last if ref || !/^-./ || $_ eq '--'; return '' if substr($_, 1) =~ /[^pvV]/ }
    my $p = @a && !ref $a[0] && $a[0] eq '-p'; shift @a if $p;
    my $n = shift @a // return '';
    return '' if ref $n;                                              # a name from an expansion: decided when it runs
    return $CHK{command}->(@a) if $n eq 'command';
    return @a > 1 || @a && !ref $a[0] && $a[0] !~ /^[1-9][0-9]*\z/ ? "unsupported '$n' form" : ''
      if $n =~ /^(?:break|continue)\z/;
    return $CHK{$n} ? $CHK{$n}->(@a) : '' if $VIACMD{$n};             # a special builtin (D7)
    return "'command -p -v' (the default PATH differs between dash and bash)" if $p && $n eq '-v';
    $n eq '-v' && @a == 1 || $n !~ /^-/ && !$LBI{$n} && (!$OWN{$n} || $REGBI{$n}) ? '' : "unsupported 'command' form" },
  exit => sub {   # exit [N]: N decimal, with up to 9 digits after its zeros, maybe after a '+'; taken modulo 256, as both
                  #   shells (P4).  More digits (dash: an error from 2^31 on), a '-': the shells differ [XCU 2.15 exit: above
                  #   255: undefined]
    @_ > 1 ? "'exit' with more than one operand"
      : !@_ || ref $_[0] || $_[0] =~ /^\+?0*[0-9]{1,9}\z/ ? ''
      : $_[0] =~ /^[-+]?[0-9]+\z/ ? "exit status '$_[0]' (dash and bash differ from 2^31 on, and for a '-')"
      : "'exit' with an operand that is no number" },
  getopts => sub {   # getopts OPTSTRING NAME [ARG...] [XCU getopts]
    @_ >= 2 or return "'getopts' without a variable name";
    my $n = $_[1]; return '' if ref $n;
    $n =~ /^$NM\z/ or return "unsupported 'getopts' name";
    vname($n, $AP); '' },
  hash => sub {   # hash [-r] [NAME...]; hash -- NAME... [XBD 12.2 G10]
    my @a = @_; my $dd = dashdash(\@a);
    (grep ref || /^-/ && ($dd || $_ ne '-r'), @a) ? "unsupported 'hash' form" : '' },
  jobs => sub {   # jobs [-lp]... [--] [%N | %% | %+ | %-]... (B3: as dash; -p, -l: rule E; the job IDs: post-0.04)
                  #   [XBD 12.2 G10]
    my @a = @_; shift @a while @a && !ref $a[0] && $a[0] =~ /^-[lp]+\z/; dashdash(\@a);
    (grep ref || !/^%(?:[1-9][0-9]*|[%+-])\z/, @a) ? "unsupported 'jobs' form" : '' },
  kill => sub {   # Q1: -SIGNAME, -sig..., or SIGNAME after -s or -l: both shells refuse the SIG prefix, so it is refused
                  #   [XCU kill: names without SIG; with it: unspec: refused]
    my $before = '';                                                  # the literal word before this one
    for (grep !ref, @_) {
      return "a 'SIG' signal name for 'kill' (both shells refuse it)" if /^-SIG/i || $before =~ /^-[sl]\z/ && /^SIG/i;
      $before = $_ }
    '' },
  pwd => sub {   # pwd [-L | -P]...: the options that both shells refuse are refused (Q1) [XCU pwd]
    for (@_) { last if ref || !/^-/ || $_ eq '--'; /^-[LP]+\z/ or return "unsupported 'pwd' option (both shells refuse it)" }
    '' },
  return => sub {   # return [N]: N decimal from 0 to 255, maybe after a '+'; outside a function: an error when it runs, as
                    #   bash (rule E) [XCU 2.15 return: unspec: rule E; above 255: undefined: dash keeps the number, bash
                    #   takes it modulo 256]
    @_ > 1 ? "'return' with more than one operand"
      : !@_ || ref $_[0] || $_[0] =~ /^\+?0*[0-9]{1,3}\z/ && $_[0] <= 255 ? ''
      : $_[0] =~ /^[-+]?[0-9]+\z/
        ? "return status '$_[0]' (above 255 dash keeps the number, bash takes it modulo 256; a '-': they differ)"
      : "'return' with an operand that is no number" },
  set => sub {   # set; set [-+eufCab]... [-o NAME | +o NAME]... [--] [ARG...]; -b, +m: they do nothing (P6) [XCU 2.15 set;
                 #   -h -m -n -v -x: subset: refused]
    my @a = @_; @a or return '';   # without arguments: it lists the variables
    while (defined(my $o = shift @a)) {
      return '' if ref $o || $o eq '--' || $o !~ /^[-+]/;             # operands follow
      if ($o =~ /^[-+]o\z/) {
        my $n = shift @a; return '' if ref $n; $n //= '';
        $SETO{$n} || $n =~ /^(?:vi|emacs)\z/ || $n eq 'history' && ($O{interactive} // 'nop') ne 'reject'
          or return "unsupported 'set -o' form" }                     # B2: vi, emacs, history do nothing here
      elsif ($o !~ /^[-+][eufCab]+\z/ && $o ne '+m') { return "unsupported 'set' option '$o'" } }
    '' },
  shift => sub {   # shift [N] [XCU 2.15 shift]
    @_ > 1 || @_ && !ref $_[0] && $_[0] !~ /^[0-9]+\z/ ? "unsupported 'shift' form" : '' },
  times => sub { @_ ? "unsupported 'times' form" : '' },   # [XCU 2.15 times: no operands]
  trap => sub {   # trap [--] ACTION CONDITION...; trap [--] N CONDITION... [XCU 2.15 trap; XBD 12.2 G10]
    my @a = @_; dashdash(\@a);
    @a or return "'trap' without operands (it lists)";
    my $x = $a[0]; return "unsupported 'trap' form" if !ref $x && $x =~ /^-./;   # -p: it lists
    my $reset = !ref $x && $x =~ /^[0-9]+\z/;   # a number first: every operand is a condition, to reset (D7); else an
    shift @a unless $reset;                     #   action, then the conditions (none: nothing to do, D7)
    return 'trap action outside the subset'     # a literal action is parsed when the trap is set: it must be in the subset
      if !ref $x && !$reset && $x =~ /\S/ && $x ne '-' && ref large($x, %O, nolineno => 1) ne 'ARRAY';
    (grep !ref && !trapsig($_), @a) ? "unsupported signal for 'trap'" : '' },
  type => sub {   # type [--] NAME... [XCU 1.4: '--']
    my @a = @_; dashdash(\@a);
    @a && !grep(ref || /^-/, @a) ? '' : "unsupported 'type' form" },
  ulimit => sub {   # ulimit [-H | -S] [-n | -s | -c | -t | -v | -l | -m | -d | -f] [--] [LIMIT]: one limit read (B3); or set
                    #   to LIMIT, a number or 'unlimited', with the option reflexive only: both shells do the same with it,
                    #   but the limit is on the shell itself, which here is the process that runs the tree
    my @a = @_; my ($limits, $set) = (0, 0);
    while (defined(my $w = shift @a)) {
      if (ref $w) { $set = 1 unless @a; next }   # from an expansion: an option; the last word: maybe the limit
      if ($w =~ /^-[HS]*[nsctvlmdf]?[HS]*\z/ && $w ne '-') { $limits++ if $w =~ /[nsctvlmdf]/; next }
      $w = shift @a // last if $w eq '--';
      return "unsupported 'ulimit' form" if @a || !ref $w && $w !~ /^(?:[0-9]+|unlimited)\z/;
      $set = 1 }
    return "unsupported 'ulimit' form" if $limits > 1;
    $set && !$O{reflexive} ? "'ulimit' that sets a limit (it would limit the process that runs this: the option reflexive)" : '' },
  umask => sub {   # umask [-S]... [--] [MASK]: MASK in octal, or chmod's symbolic mode (post4-0.03; D7: all of it, as the
                   #   executor; -S: P4) [XCU umask; chmod symbolic_mode; XBD 12.2 G10]
    my @a = @_;
    while (@a && !ref $a[0] && $a[0] =~ /^-./) {
      my $o = shift @a; last if $o eq '--'; $o =~ /^-S+\z/ or return "unsupported 'umask' form" }
    my $clause = qr/[ugoa]*(?:[-+=](?:[ugo]|[rwxXst]*))+/;
    @a > 1 || @a && !ref $a[0] && $a[0] !~ /^(?:[0-7]{1,4}|$clause(?:,$clause)*)\z/ ? "unsupported 'umask' form" : '' },
  unalias => sub {   # unalias -a; unalias [--] NAME...; unalias -- (A5) [XCU unalias; XBD 12.2 G10]
    my @a = @_; my $dd = dashdash(\@a);
    return '' if !$dd && @a == 1 && !ref $a[0] && $a[0] eq '-a';
    ($dd || @a) && !grep(ref || /^-|=/, @a) ? '' : "unsupported 'unalias' form" },
  unset => sub {   # unset [-v | -f] NAME... [XCU 2.15 unset; -fv, '--': from expansions only, A4 or as dash]
    my @a = @_; my $f = @a && !ref $a[0] && $a[0] =~ /^-[vf]\z/ ? shift @a : '';
    @a or return "'unset' without a name";
    for my $w (@a) {
      if (ref $w) { return "unsupported 'unset' argument" if brackets($w); next }
      $w =~ /^$NM\z/ or return "unsupported 'unset' argument";
      $w eq 'CDPATH' or $UNSET{vname($w, $AP)} //= $AP unless $f eq '-f' }   # (for the check at the end of large; CDPATH: $NOSET)
    '' },
  wait => sub {   # wait [PID...] [XCU wait; job IDs: subset: refused]
    (grep !ref && !/^[0-9]+\z/, @_) ? "unsupported 'wait' argument" : '' },
);

sub trapsig { my $s = shift; grep $TS{$_}, $s =~ /^[0-9]+\z/ ? @{$SIGN{$s} // []} : uc $s }   # is $s a condition that trap takes?

# The checks made on the whole tree too (treecheck), so also where Proc::ShellSubset took the string
my $TOP = qr/^(?:!?=|==|<|>|-(?:eq|ne|lt|le|gt|ge|nt|ot|ef|a|o)|!|\()\z/;   # what may stand before an operand of test
sub c_test {   # test, [: they are the program (coreutils), which decides every form (P5), except a literal < or > between
               #   two operands, which both shells take for a string comparison and the program refuses (R1).
               #   Rule F (the user, 2026-11-03; post3-0.04): 's1 < s2' and 's1 > s2' alone, also after '!', the executor
               #   compares itself (Proc::ShellSpawn::Large::b_test); the other forms with < or > are refused unless the
               #   caller sets the option test_lt_gt
               #   [XCU test: < >: POSIX.1-2024's; compared by the executor without a PATH search: A28]
  my @a = @_; pop @a if @a && !ref $a[-1] && $a[-1] eq ']';
  return '' if $O{test_lt_gt};
  my @o = @a && !ref $a[0] && $a[0] eq '!' ? @a[1 .. $#a] : @a;
  return '' if @o == 3 && !ref $o[1] && $o[1] =~ /^[<>]\z/;
  for my $i (1 .. $#a - 1) {
    next if ref $a[$i] || $a[$i] !~ /^[<>]\z/ || !ref $a[$i - 1] && $a[$i - 1] =~ $TOP;
    return "'$a[$i]' between two operands in '[' or 'test'"
         . ' (both shells compare strings, the program [ refuses; option test_lt_gt)' }
  '' }
%TREECHK = ('[' => \&c_test, test => \&c_test, kill => $CHK{kill}, pwd => $CHK{pwd});

# ------------------------------------------------------------------ redirections
sub l_redir {   # a here-document (F4) [XCU 2.7.4]; any other redirection is the small parser's
  my $p = pos;
  E('here-string (bash)', $p) if /\G[0-9]*<<</;   # [not POSIX: bash, refused]
  # '>&' or '<&' before a word that is neither a digit nor '-', which the small parser's redir refuses where it stands,
  # is read here, with its word.  A word with an expansion (>&$fd) is left to the run: one digit or '-' there is as if
  # written; for anything else dash has "Bad fd number" and bash a file, so the shell stops (A4).  A written word that is
  # none of the two is refused [XCU 2.7.5, 2.7.6: a word that gives digits or '-'; else unspec]
  if (/\G([0-9]*)([<>]&)$B(?![0-9-]$END|[0-9]+[<>])/gc) {
    my ($n, $op, $q) = ($1, $2, pos); fdmulti($n, $p);
    my $w = word('r');
    R("'$op' takes one digit or '-' (another word: dash refuses it, bash writes a file)", $q) unless ref $w || $w =~ /^[0-9-]\z/;
    return [length $n ? 0 + $n : $op eq '<&' ? 0 : 1, $op, $w] }
  /\G([0-9]*)<<-?$B/gc or return $o_redir->();
  my $n = $1;
  E('target followed by a redirection operator (dash: a descriptor)', pos) if /\G[0-9]+[<>]/;   # (as the small parser's redir)
  fdmulti($n, $p);                                                                               # (as the middle parser)
  /\G($DELIM)/gc or E('missing here-document delimiter', pos);
  my $h = shift @HD; $h && $$h[0] eq $1 or E('here-document body not found', $p);   # hdcut took the bodies out, in order
  my $body = $$h[1];                                                                # a string: the delimiter was quoted,
  [length $n ? 0 + $n : 0, '<<', ref $body ? heredoc(@$body) : $body] }             #   the body is literal [XCU 2.7.4]

sub heredoc {   # the Word of a here-document's body $text ($map: its characters' places in the caller's string): as inside
                #   "...", but " is ordinary [XCU 2.7.4]
  local ($_, $M) = @_; local $NOAT = 'value'; local %SUBST; my @s;
  until (/\G\z/gc) {
    next if /\G\\\n/gc;
    if    (/\G(?:([^\\\$`]+)|\\([\$`\\])|(\\))/gc) { push @s, $+ }
    elsif (/\G([\$`])/gc) { my $x = $1; bqdq(pos() - 1) if $x eq '`'; push @s, $EX{$x}->('"', pos() - 1) } }
  mkword(@s) }

sub hdcut {   # the first pass over the caller's string, before the grammar: takes out the here-document bodies, and each
              #   \-newline outside '...' and comments (D2) [XCU 2.3; 2.2.1; 2.7.4].  Returns the string if there was nothing
              #   to take out; else (the text left, the place of each of its characters in the string, the bodies in the
              #   order of their '<<').  A body: [the delimiter as written, the body, the position of its '<<'], where the
              #   body is a string if the delimiter was quoted (literal), else [text, the places of its characters].
              #   Dies with [why, position] where the string is refused.
  my $s = shift; local $_ = $s;
  my ($t, @m) = '';   # the text left, and the place of each of its characters in the string
  my (@hd, $cut);     # the bodies; was a \-newline taken out?
  my $at = 0;         # up to here the string is copied to $t, or left out
  my @pend;           # the '<<' of this line, whose bodies start at its end: [delimiter, '-' of '<<-', position, $depth]
  my $depth = 0;      # how many ( and $( are open
  my $inbq;           # are we inside `...`?  2: inside one that stands in "..."
  my @st;             # the open "...", each a 'q'; and for a $( opened inside one, the depth at which it closes
  my $copy = sub { my $to = shift; $t .= substr $_, $at, $to - $at; push @m, $at .. $to - 1 };
  my $skip = sub { my ($from, $to) = @_; $copy->($from); ($at, $cut) = ($to, 1) };
  while (@st && $st[-1] eq 'q' ? /$HDQ/gc : /$HCODE/gc) {
    if    (defined $+{bn}) { $skip->($-[0], pos) }
    elsif (defined $+{ar}) {                                           # $(( )): only its \-newlines matter
      my ($i, $e) = ($-[0], pos); $skip->($i, $i + 2), $i += 2 while ($i = index $_, "\\\n", $i) >= 0 && $i < $e }
    elsif (defined $+{oq}) { push @st, 'q' }
    elsif (defined $+{cq}) { pop @st }
    elsif (defined $+{d}) {
      my ($d, $tab, $at) = ($+{d}, $+{t}, $-[0]);
      # Inside `...` a backslash before $, ` or \ is gone before the text is read [XCU 2.6.3]: here from the
      # delimiter, in hdbody from the body.  (Inside "`...`" this pass does not read the code: no body is taken out,
      # and the grammar then finds none.)
      $d =~ s/\\([\$`\\])/$1/g if $inbq;
      # The delimiter is the word itself, a '$' in it too [XCU 2.7.4].  But at '$(', and at a '${' that has no '}' of
      # its own, dash ends the word and bash reads on; and $'...' and $"..." are bash's
      die ["here-document delimiter with '\$(', an open '\${' or a '\$' before a quote (dash and bash read it differently)", $at]
        if $d =~ /\$(?:[('"]|\{(?![^{}'"\\\$]*\}))/ || $d =~ /\$\z/ && /\G\(/;
      push @pend, [$d, $tab, $at, $inbq, $depth] }
    elsif (defined $+{op}) { push @st, $depth if @st && $st[-1] eq 'q'; $depth++ }
    elsif (defined $+{cl}) {
      $depth--;
      die ["here-document in a '(' or '\$(' that ends on its line", $pend[-1][2]]   # [XCU 2.3: unspec]
        if @pend && $depth < $pend[-1][4];
      pop @st if @st && $st[-1] ne 'q' && $st[-1] == $depth }
    elsif (defined $+{bq}) { $inbq = $inbq ? 0 : @st && $st[-1] eq 'q' ? 2 : 1 }
    elsif (defined $+{nl} && @pend) {                                  # the end of a line with '<<': their bodies follow
      $copy->(pos);
      for my $h (splice @pend) { push @hd, [$$h[0], hdbody(@$h), $$h[2]] }
      $at = pos } }
  @hd || $cut or return $s;
  my $end = length; $copy->($end); push @m, $end;
  ($t, \@m, @hd) }

sub hdbody {   # reads, at pos, the body of the here-document with the delimiter $raw as written ($tab: '<<-'), whose '<<' is
               #   at $p: the lines up to the one that is the delimiter [XCU 2.7.4].  $inbq: it stands inside `...`
  my ($raw, $tab, $p, $inbq) = @_; my ($body, $cont, @bm) = ('');
  my $lit = $raw =~ /['"\\]/;   # a quoted delimiter: the body is literal
  (my $d = $raw) =~ s{'([^']*)'|"((?:[^"\\]|\\.)*)"|\\(.)}   # the delimiter, its quotes removed
                     {$1 // (defined $2 ? $2 =~ s/\\([\$`"\\])/$1/gr : $3)}gse;
  while (1) {   # a line at a time
    # [XCU 2.7.4: should be an error: refused]
    /\G([^\n]*)(\n?)/gc && ($1 ne '' || $2 ne '') or die ['unterminated here-document', $p];
    my ($line, $nl) = ($1, $2); my @at = $-[1] .. pos() - 1;   # where each character of the line, and its newline, stands
    if ($inbq) {   # inside `...`: a backslash before $, ` or \ is gone before the line is read; a ` without one would end
                   #   the `...` there in one shell and not in another [XCU 2.6.3: undefined]
      my ($u, @u) = ('');
      while ($line =~ /\\([\$`\\])|(.)/sg) {
        die ['here-document inside backquotes with a backquote in its body', $p] if defined $2 && $2 eq '`';
        $u .= $+; push @u, $at[$-[$#-]] }
      ($line, @at) = ($u, @u, $nl ? $at[-1] : ()) }
    if ($tab && !$cont) { $line =~ s/^(\t*)//; splice @at, 0, length $1 }   # <<-: the leading tabs go, but not after a continued
                                                                           #   line [XCU 2.7.4]
    last if !$cont && $line eq $d;   # not right after a continued line; at the string's end no newline is needed [XCU 2.7.4]
    $cont = !$lit && $nl && $line =~ /(?<!\\)(?:\\\\)*\\\z/;   # an unquoted body joins a line ending in \ to the next [XCU 2.7.4]
    $body .= $line . $nl; push @bm, @at }
  $lit ? $body : [$body, [@bm, pos]] }

# ------------------------------------------------------------------ words
sub l_word {   # "$@" is not split in a setting's value (e), in a redirection target (r)
  local $NOAT = $NOAT || ($_[0] eq 'e' ? 'value' : $_[0] eq 'r'); $o_word->(@_) }

sub l_pieces {   # an empty quoted piece beside "$@" stays a part of its own: a quoted null, one empty field when there are
                 #   no parameters [XCU 2.5.2 @].  And a word in which bash would expand a brace is refused: an argument, a
                 #   redirection's target, a declaration; bash expands none in a setting's value, nor in the word and the
                 #   patterns of a case [XCU 2.6: no brace expansion; bash's: impl-def]
  my $p0 = $WORD0 // pos; my $braces = $X eq 'a' ? !$INCASE : $X eq 'r' || defined $WORD0;
  local (@NUL, %SUBST, $WORD0); my @s = $o_pieces->(@_);
  if ($braces and (my $w = substr $_, $p0, pos() - $p0) =~ /\{/) {
    R("unquoted '{' that bash expands (dash: text)", $p0 + $-[0]) if braced($w, $p0) }
  if (grep $$_[0] eq 'x' && is_at($$_[1]) && $$_[1][0] =~ /^"/, @s) { $s[$_] = [x => ["'", '']] for @NUL }
  @s }

# The handlers of a word's pieces (%DO): each is the smaller parsers' handler, and what the wide grammar adds
sub l_sq { $o_sq->(@_); push @NUL, $#S if $S[-1][1] eq '' }      # '...'; '' is an empty quoted piece
sub l_dq { my $i = @S; $o_dq->(@_); push @NUL, $i if $i == $#S }   # "..."; "" too
sub l_ex { $_[0] eq '$' && /\G'/gc ? push @S, [q => dsq($P)] : $o_ex->(@_) }   # $ or `; $'...' is quoted text [XCU 2.2.4]
sub l_gl { $X eq 'r' ? push @S, [q => shift] : $o_gl->(@_) }   # * or ?; P6: in a redirection target, literal text [XCU 2.7]
sub l_br {   # [: in a redirection target, literal text (P6); a plain bracket expression is the small parser's
  return push @S, [q => '['] if $X eq 'r';
  return $o_br->(@_) if $X eq 'e' || /\G$BRK/;
  /\G\^(\]?[^\] \t\n;&|()<>'"\\\$`{}^\/,]*\])/gc ? push @S, [g => "[^$1"]   # [^...] negates (rule E) [XCU 2.14.1 [^: unspec]
    : bracket(\@S, $P) || $o_br->(@_) }                                        # one with quotes, expansions, '/' inside
                                                                               #   (post4-0.04)
sub l_tilde {   # the small parser's tilde, with every login name that both shells read alike: the unquoted text up to $te.
                #   A name that no user has is left to the run, which then leaves the word as written (both shells).  Where
                #   a quote, a backslash, an expansion or a pattern character comes before $te, the '~' is text (both
                #   shells).  Without HOME, '~' is the home in the password file (rule E, as bash), so never refused
                #   [XCU 2.6.1: no portable login name, an unknown one: unspec, as both; HOME unset: unspec: G16]
  my $te = shift;
  /\G([^ \t\n;&|()<>'"\\\$`*?\[{}~\/]*?)$te/gc or return [u => '~'];
  my $n = $1;
  R("'~$n' (bash: a directory that it keeps; dash: a login name)", $P) if $n =~ /^[-+]0*\z/;   # ~+ ~- ~+0 ~-0 (~0: X152)
  R("'~NAME:' in an argument (bash ends the login name at the ':', dash at a '/')", $P) if $n =~ /:/;
  [x => ['~', $n]] }
sub l_bad {   # what the small parser cannot read, and both shells read as text: '{' and '}' (l_pieces looks at the whole word
              #   for the braces that bash expands), a backslash that ends the string, a control character (none is a blank)
  my $c = shift;
  $c =~ /[{}\\\x01-\x1f\x7f]/ ? push @S, [u => $c] : m_bad($c) }

# Whether bash expands a brace in a word: bash 5.2's own rule (its braces.c), which reads the word's text as written.
sub braced {   # the word $w, which starts at $p0 in the text: does bash's brace expansion change it?  (brace_expand)
  my ($w, $p0) = @_; my $base = 0;                     # $base: where the text starts that is looked at
  for (my $i = 0; defined(my $o = gobble($w, $i, '{', $p0, $base)); ) {   # the next '{' that may start one
    my $c = gobble($w, $o + 1, '}', $p0, $base);
    if (!defined $c) { $i = $o + 1; next }             # no '}' for it: text; on with what follows the '{'
    my $in = substr $w, $o + 1, $c - $o - 1;           # between the braces:
    return 1 if $in =~ /^(?:\\.|[^\\,])*,/s;           #   a ',' anywhere, unless after a backslash: alternatives
    return 1 if $in =~ /^(?:[-+]?[0-9]+()|[A-Za-z])\.\.(?:[-+]?[0-9]+()|[A-Za-z])(?:\.\.[-+]?[0-9]+)?\z/   # a sequence: two
      && defined $1 == defined $2;                     #   integers or two letters, maybe an increment (expand_seqterm)
    $i = $base = $c + 1 }                              # neither: text; on with what follows the '}', as a text of its own
  0 }
sub gobble {   # from $i on in $w, the place of the next $want ('{' or '}') that counts for a brace expansion, or undef
               #   (brace_gobbler): outside quotes and backquotes; not inside ${ } or another { }; a '}' only after a ','
               #   or a '..' at its own level; $( ) is passed over (%SUBST has where each ends)
  my ($w, $i, $want, $p0, $base) = @_; my ($quoted, $level, $seps) = ('', 0, $want eq '{');
  while ($i < length $w) {
    my ($c, $d) = (substr($w, $i, 1), substr($w, $i + 1, 1));
    if ($c eq '\\' && $quoted ne "'") { $i += 2; next }
    if ($c eq '$' && $d eq '{' && $quoted ne "'") { $level++ unless $quoted; $i += 2; next }
    if ($quoted) {
      $quoted = '' if $c eq $quoted;
      $i = $quoted eq '"' && $c eq '$' && $d eq '(' ? ($SUBST{$p0 + $i} // $p0 + length $w) - $p0 : $i + 1; next }
    if ($c =~ /["'`]/) { $quoted = $c; $i++; next }
    if ($c eq '$' && $d eq '(') { $i = ($SUBST{$p0 + $i} // $p0 + length $w) - $p0; next }
    if ($c eq $want && !$level && $seps) {
      # not a '{' that is a word of its own, or that starts one with a '}' right after it
      return $i unless $c eq '{' && ($i == $base || substr($w, $i - 1, 1) =~ /[ \t\n]/) && $d =~ /^[ \t\n}]?\z/ }
    if    ($c eq '{') { $level++ }
    elsif ($c eq '}' && $level) { $level-- }
    elsif ($want eq '}' && !$level && ($c eq ',' || $c eq '.' && $d eq '.' && substr($w, $i + 2, 1) ne '}')) { $seps++ }
    $i++ }
  undef }

sub bracket {   # after '[' (post4-0.04): a bracket expression with quoted members, expansions or '/', read as both shells
                #   do: quoted characters are members, not operators; an unquoted expansion's characters are active ($xq:
                #   what the expansions are quoted by, inside "${...}").  Pushes its pieces onto @$s and returns 1; or
                #   returns 0 with pos unchanged, if the word ends first (the '[' is literal then)
  my ($s, $p, $xq) = @_; my $p0 = pos; my @b = [g => '['];
  push @b, [g => $1] if /\G([!^])/gc;
  push @b, [g => ']'] if /\G\]/gc;
  until (/\G\]/gc) {
    my $q = pos;
    if    (/\G(\[:[a-z]+:\])/gc) { push @b, [g => $1] }
    elsif (/\G([^\] \t\n;&|()<>'"\\\$`\[]+|\[)/gc) { push @b, [g => $1] }   # ('{', '}', ',', '^' too: l_pieces has the braces)
    elsif (/\G'([^']*)'/gc) { push @b, [q => $1] }
    elsif (/\G\\([^\n])/gc) { push @b, [q => $1] }
    elsif (/\G"/gc) { push @b, [q => '']; dq(\@b, $q) }
    elsif (/\G([\$`])/gc) { push @b, [x => $EX{$1}->($xq // '', $q)] }
    else { pos = $p0; return 0 } }
  push @$s, @b, [g => ']']; 1 }

sub dsq {   # after "$'" (which starts at $p): the text up to the closing quote, its escapes done [XCU 2.2.4]
  my $p = shift; my $t = '';
  my %c = (q{"} => '"', q{'} => "'", '\\' => '\\',
           a => "\a", b => "\b", e => "\e", f => "\f", n => "\n", r => "\r", t => "\t", v => "\x0b");
  until (/\G'/gc) {
    if    (/\G([^'\\]+)/gc) { $t .= $1 }
    elsif (/\G\\([\\'"abefnrtv])/gc) { $t .= $c{$1} }
    elsif (/\G\\c(\\\\|[A-Za-z\@\[\]^_?])/gc) { $t .= $1 eq '?' ? "\x7f" : chr(ord(uc substr $1, 0, 1) ^ 64) }   # \cX: as stty's ^X
    elsif (/\G\\x([0-9A-Fa-f]{1,2})(?![0-9A-Fa-f])/gc) { $t .= chr hex $1 }   # more than two digits: unspec, refused
    elsif (/\G\\([0-7]{1,3})/gc) { oct $1 < 256 or E("\\$1 in \$'...' does not fit in a byte", pos); $t .= chr oct $1 }
    else  { E(/\G\z/ ? "unterminated \$'" : "unsupported escape in \$'...'", pos) } }   # \ and any other: unspec
  E("NUL in \$'...'", $p) if $t =~ /\0/;   # unspec whether it ends the string
  $t }

# ------------------------------------------------------------------ expansions
sub is_at { my $x = shift; ref $x && $$x[0] =~ /^"?\$\{?\z/ && $$x[1] eq '@' }   # is the Part $@, ${@...}, "$@" or "${@...}"?
sub at_in { my $w = shift; ref $w and grep is_at($_), @$w }   # has the Word a $@? [XCU 2.5.2 @: no field splitting: unspec]
sub at_split {   # $@ only where it is split [XCU 2.5.2 @: unspec]
  my ($n, $p) = @_; R("'\$\@' where it is not split (dash joins with IFS, bash with blanks)", $p) if $n eq '@' && $NOAT }

sub bqdq {   # after '`' inside "${...}" or a here-document: \" there is " in bash, \" in dash [XCU 2.2.3, 2.7.4: unspec: refused]
  my $p = shift; /\G((?:[^`\\]|\\.)*)/s and $1 =~ /\\"/ and R('\\" in backquotes here (dash and bash differ)', $p) }

sub l_bq { local $NOAT; bq(@_) }   # `...`: the small parser's; inside it "$@" is split again

sub l_dollar {   # after '$': $1 $# $@ $* $$ and every ${...} form of POSIX (F1, F2, F9) [XCU 2.6.2; 2.5]; the rest ($( ),
                 #   $(( )), a '$' that starts nothing, the forms refused) is the small parser's dollar
  my ($q, $p) = @_;
  if (/\G(?|\{($PN)\}|($NM|[0-9?!#\$@*]))/gc) {
    # $@ in a setting's value or a here-document is left to the run, as the Part ['$@', its line]: there the two shells
    # do the same unless there are two or more parameters and IFS does not begin with a space [XCU 2.5.2 @: unspec]
    return ['$@', $O{nolineno} ? () : lineat(P($p))] if $1 eq '@' && ($NOAT // '') eq 'value';
    at_split($1, $p); return [$q . '$', name("$1", $p)] }
  return [$q . '${#', name("$1", $p)] if /\G\{#($NM|[0-9]+|[#?!\$])\}/gc;   # also ${##} ${#?} ${#!} ${#$}: both shells (post-0.04)
  # ${N OP word}; not ${##...}, ${#-...}: lengths in sh [XCU 2.6.2: with @ *: unspec, rule E (G4); # with a missing word: ${#}]
  if (!/\G\{#/ && /\G\{($PN)(:?[-+=?]|%%?|##?)/gc) {
    my ($n, $op) = ($1, $2);
    at_split($n, $p);
    $op =~ /=/ ? $n =~ /^$NM\z/ ? vname($n, $p) : R("assignment to '\$$n'", $p) : name($n, $p);   # [XCU 2.6.2 =: variables only]
    local $NOAT = $NOAT || $q || $op =~ /=/; $NOAT = 1 if $NOAT && $op =~ /[%#]/;   # (in a pattern: never left to the run)
    return [$q . '${', $n, $op, pword($q, $op =~ /[%#]/)] }
  if ($SLOT && /\G(?:-|\{-\})/gc) { R('unsupported parameter form', $p); return [$q . '$', '-'] }   # the option defer: $- is
                                                                             #   read [XCU 2.5.2 -: subset: refused]
  my $x = do { local $NOAT; dollar($q, $p) };   # inside $( ) "$@" is split again
  $SUBST{$p} = pos if ref $x && $$x[0] =~ /\(/;  # $( ), $(( )): where it ends (gobble)
  $x }

sub pword {   # the Word of ${NAME OP word}, up to its '}'; $pat: OP is % or #, and the Word is a pattern [XCU 2.6.2; 2.2.3: in
              #   "${...}" ' is ordinary, \ escapes $ ` " \ } newline; " inside: unspec, as both (quotes); the 4 pattern
              #   forms: the outer "..." no effect]
  my ($q, $pat) = @_; my $p0 = pos; my @s;   # the pieces, as the small parser's: [kind, text]
  until (/\G\}/gc) {
    my $p = pos;
    next if /\G\\\n/gc;
    if    (/\G([^"'\\~*?\[{}\$`\n]+)/gc) { push @s, [u => $1] }
    elsif (/\G([\$`])/gc) {
      my $x = $1; bqdq($p) if $x eq '`' && $q;
      push @s, [x => $EX{$x}->($pat ? '' : $q, $p)] }   # X41: in a pattern the outer "..." does not quote an expansion's
                                                        #   characters (POSIX; both shells)
    elsif (/\G\\(.)/sgc) { my $c = $1; push @s, $q && !$pat && $c !~ /[\$`"\\}]/ ? [u => "\\$c"] : [q => $c] }
    elsif (/\G'/gc) { push @s, $q && !$pat ? [u => "'"] : /\G([^']*)'/gc ? [q => $1] : E('unterminated quote', $p) }
    elsif (/\G"/gc) { push @s, [q => '']; dq(\@s, $p) }
    elsif ($pat && /\G([*?])/gc) { push @s, [g => $1] }
    elsif ($pat && /\G\[/gc) {   # a bracket expression: a plain one; one with quotes, expansions inside (post4-0.04; X41:
                                 #   active); or text
      /\G($BRK)/gc ? push @s, [g => "[$1"] : bracket(\@s, $p, '') || push @s, [u => '['] }
    elsif (!$pat && /\G([*?\[])/gc) { push @s, [u => $1] }   # ${x:-a?}: active only where the ${...} is unquoted (post4-0.04)
    else  { E(/\G\z/ ? "unterminated '\${'" : 'unsupported character in a ${...} word', $p) } }   # ~ { }: subset: refused
  return parts($p0, @s) if $pat;   # as a word's pieces (dots() is off here: see large)
  my $k = join '', map $$_[0], @s; my @v;   # else: quoted text in an unquoted ${...} is a Part of its own: not split
  while ($k =~ /(q+)|./g) {
    my @x = splice @s, 0, length($1 // '.');
    if (!defined $1) { push @v, $x[0][1]; next }
    my $t = join '', map $$_[1], @x; push @v, $q ? $t : ["'", $t] }
  mkword(@v) }

sub l_arith {   # after '$((': the expression with assignments, up to its '))'; a variable assigned to must be one that may
                #   be set.  A $( ), `...` or ${...} inside, other than ${NAME}, is expanded first (P2), and must stand for
                #   an operand or a part of one: then the result is the Word of the text and those Parts, else the text
                #   alone [XCU 2.6.4: "all tokens in the expression shall undergo parameter expansion, command substitution"]
  my $p = shift; my ($t, $depth, @w) = ('', 0, '');   # $t: the text as the grammar sees it; @w: text and Parts in turn
  until (!$depth && /\G\)\)/gc) {
    if (/\G([^()\$`]+|[()]|\$(?:\{(?:$NM|[0-9]+|[?!#\$])\}|$NM|[0-9?!#\$]))/gc) {   # text; $NAME, $1, ${#} ... stay text
      $depth += $1 eq '(' ? 1 : $1 eq ')' ? -1 : 0; $depth >= 0 or E('bad arithmetic expression', $p);
      $t .= $1; $w[-1] .= $1 }
    elsif (/\G(?=\$[({]|`)/) {                             # $( ), `...`, and every ${...} but the ${NAME} above
      my $x = /\G\$/gc ? '$' : /\G`/gc && '`';
      push @w, $EX{$x}->('"', pos() - 1), ''; $t .= '1' }   # the grammar sees an operand
    elsif ($SLOT && /\G\$(?=[\@*])/gc) {                   # the option defer: $@, $*: refused, and read as an
      R('bad arithmetic expression', $p); $EX{'$'}->('"', pos() - 1); $t .= '1' }   # expansion
    else { E('bad arithmetic expression', $p) } }
  $t =~ /^((?&e))(?&w)\z$ARITH/ && $t !~ /\+\+|--/ or R('bad arithmetic expression', $p);
  while ($t =~ /\b($NM)(?=[ \t\n]*(?:<<|>>|[-+*\/%&^|])?=(?!=))|\b($NM)/g) { defined $1 ? vname("$1", $p) : name("$2", $p) }
  @w > 1 ? [grep ref || length, @w] : $w[0] }

# ------------------------------------------------------------------ names
sub l_vname {   # a variable that the text sets: NAME, or dies
  my ($n, $p) = @_; R("assignment to '$n'", $p) if $n =~ $NOSET; $SETOK{$n} || $PLAIN{$n} ? $n : name($n, $p) }

sub settable {   # for Proc::ShellSpawn, when it runs (post-0.04): may a text set the variable $n, whose name was not known
                 #   before (read $v, export "$v")?  As l_vname, in a text that sets UID (G15)
  my $n = shift; return 0 unless $n =~ /^$NM\z/;
  local %SH = %SH; delete @SH{@USABLE, 'UID'};
  eval { l_vname($n, 0); 1 } ? 1 : 0 }

# ------------------------------------------------------------------ aliases (B1)
sub alias_at { my ($n, $p) = @_; my $v; for (@{$ALIAS{$n} // []}) { last if $$_[0] > $p; $v = $$_[1] } $v }   # $n's value at $p

sub alias_expand {   # if the word at pos is an alias that holds here, puts its value in its place in the text: 1 if so
                     #   [XCU 2.3.1]
  my $p = pos; @AEXP = grep $$_[1] > $p, @AEXP;
  /\G([A-Za-z0-9_.\-]+)$END/ or return 0; my $n = $1;
  return 0 if grep $$_[0] eq $n, @AEXP;                               # not again inside its own value [XCU 2.3.1]
  my $v = alias_at($n, $p) // return 0;
  E("alias '$n' whose value starts with a keyword", $p) if $v =~ /^[ \t]*(\S+)/ && $KW{$1};   # [subset: refused]
  substr($_, $p, length $n) = $v; pos = $p;
  my $end = $p + length $v; push @AEXP, [$n, $end]; push @ASH, [$end, length($v) - length $n];
  $ANEXT = $v =~ /[ \t]\z/ ? $end : undef;   # [XCU 2.3.1: a value ending in a blank: the next word too]
  1 }

sub alias_def {   # the command alias or unalias ($n) at $p0, with the arguments @a: what it changes holds from the next line
                  #   on, if the command surely runs before that line: if it is a whole command at the top of the text.
                  #   Else, and where an argument has an expansion, it is known only when it runs: the parse stops at the
                  #   next line ($CUT, l_andor).  P1 (the user, 2026-11-03: "go with better aliases")
  my ($n, $p0, $env, $r, @a) = @_;
  return if $n eq 'alias' && !grep ref || /=/, @a;   # it only lists: anywhere
  return $CUT = 1 if grep ref, @a;
  # A whole command at the top: around its words only its pipeline, its and-or list and the text's list are open
  # (@OPEN == 4), no function body, no settings or redirections; a line or a ';' ends before it, and the line or a ';'
  # ends after it
  return $CUT = 1 unless @OPEN == 4 && !$FUNC && !@$env && !@$r && substr($_, 0, $p0) =~ /(?:\A|\n|[^;];)[ \t]*\z/
    && /\G[ \t]*(?:#[^\n]*)?(?:\n|;(?!;)|\z)/;
  my $from = index $_, "\n", pos; $from = length($_) + 1 if $from < 0;
  if ($n eq 'alias') { /^([^=]+)=(.*)\z/s and push @{$ALIAS{$1}}, [$from, $2] for @a }
  else { dashdash(\@a); push @{$ALIAS{$_}}, [$from, undef] for @a && $a[0] eq '-a' ? keys %ALIAS : @a } }

sub opos {   # a position in the text with the aliases' values in it -> in the caller's string
  my $q = shift; $q -= $$_[1] for grep $$_[0] <= $q, @ASH; P($q) }

# ------------------------------------------------------------------ lines (G8)
sub lineof { lineat(opos(shift)) }   # the line of the position $_[0] in the text being parsed
sub lineat {   # the line of the position $q in the caller's string: the lines before this text ($LOFF), and the newlines
               #   before $q in it
  my $q = shift;
  $NLP //= do { my @n; my $i = -1; push @n, $i while ($i = index $SRC, "\n", $i + 1) >= 0; \@n };
  my ($lo, $hi) = (0, scalar @$NLP);   # how many of them are before $q: found by halving
  while ($lo < $hi) { my $mid = ($lo + $hi) >> 1; $NLP->[$mid] < $q ? ($lo = $mid + 1) : ($hi = $mid) }
  $LOFF + 1 + $lo }

# The names by which Proc::ShellSpawn reads these two; and the public name of deferred
{ no warnings 'once'; *Proc::ShellSubset::settable = \&settable; *Proc::ShellSubset::REGBI = \%REGBI;
  *Proc::ShellSubset::Large::deferred = \&deferred }

1;
__END__

=head1 NAME

Proc::ShellSubset::Large - parse as much of POSIX sh as dash and bash run alike (EXPERIMENTAL)

=head1 SYNOPSIS

  use Proc::ShellSubset::Large;
  my $t = Proc::ShellSubset::Large::parse('f() { local x=$1; echo "${x%.c}"; }; for a; do f "$a"; done');
  if (ref $t eq 'ARRAY') { ... }                        # the tree
  else { warn "$t->{error} at $t->{pos}\n" }            # outside the subset

=head1 DESCRIPTION

The largest of the three parsers.  It takes what L<Proc::ShellSubset> takes
with all its options for compound commands on, and a much wider grammar
besides: most of the shell language of POSIX, as far as dash and bash run it
alike, and two forms of POSIX.1-2024 that dash 0.5.12 does not have yet.  It
is part of the distribution Proc-Spawner, whose L<Proc::ShellSpawn> runs the
trees: C<Proc::ShellSpawn::run($tree)>, or C<run($string)>, which calls the
parser itself.  Nothing is exported.

Where dash and bash run a construct differently, the parser takes it only if
one of the two ways is plainly the logical one, or if POSIX.1-2024 decides;
then that way is what L<Proc::ShellSpawn> does.  Otherwise it refuses the
construct, so that the caller can give the string to F</bin/sh>.  The
choices are listed, one by one, in
F<doc/large-subset/large-subset-logical.md>.

=head1 FUNCTIONS

=head2 parse

  my $tree_or_error = Proc::ShellSubset::Large::parse($string, %options);

Returns the tree, or the error hash, as L<Proc::ShellSubset/parse> does.
It first gives the string to L<Proc::ShellSubset>, always with C<if>,
C<while>, C<for>, C<case>, C<read>, C<assign> and C<param_ops> on, whatever
the caller gives for these (an C<< if => 0 >> has no effect).  The caller's
other options hold for both grammars.  Only if that parser refuses the
string does it
parse the string again, by the wider grammar.  So a string that the smaller
parser takes has, as a rule, the same tree here.  There are three
exceptions:

=over 4

=item *

Either tree is checked once more: the arguments of C<test>, C<[>, C<kill> and
C<pwd>, where they are written in the string, for forms that dash and bash
run differently (the table "Builtins" of
F<doc/large-subset/large-subset-spec.md> has them).  So a few strings that
the smaller parser takes are refused here (C<< test a \< b -a c >>, unless the
option C<test_lt_gt> is given).

=item *

A string that has the word C<alias>, and any string when the option
C<aliases> is given, goes to the wider grammar at once.

=item *

A redirection to or from a name under F</dev/tcp/> or F</dev/udp/> is
refused: bash would open a network connection.

=back

The options are those of L<Proc::ShellSubset/parse>, with two differences:
C<brace> is ignored (brace expansion is bash's alone), and C<fdmulti> is on
unless the caller gives it as C<0>.  The parser has seven more options; the
second, third and fourth are for the use of L<Proc::ShellSpawn>, and a
program that only parses does not need them.

=over 4

=item C<< interactive => 'nop' | 'dash' | 'reject' >>

What to do with the commands that make sense only in an interactive shell
(C<history>, C<fc>, C<bind>, C<help>, C<compopt>, C<logout>, and
C<set -o history>): C<reject> refuses them; C<nop> (the default) and C<dash>
both take them.  For the parser the last two are the same; what the
commands then do when the tree is run is decided by the option of the same
name of L<Proc::ShellSpawn/run>.

=item C<< aliases => { NAME => VALUE, ... } >>

Aliases that are already defined when the string starts.  L<Proc::ShellSpawn>
gives them when it parses the text of C<eval> or of C<.>.

=item C<< nolineno => 1 >>

Refuses C<$LINENO>.  L<Proc::ShellSpawn> sets it for the text of C<eval> and
of a trap's action.

=item C<< lineoff => N >>

The number of lines that come before the string in a longer text, so that
C<$LINENO> counts from there.  L<Proc::ShellSpawn> gives it when it parses
the rest of a text (the node C<rest> under L</THE TREE>).

=item C<< test_lt_gt => 1 >>

The programs C<test> and C<[> do not know C<< < >> and C<< > >>; dash and bash
compare two strings with them.  So the parser looks at the arguments of
C<test> and C<[>, and without this option takes these two only in the plain
comparisons C<< s1 < s2 >> and C<< s1 > s2 >> (also after C<!>), which
L<Proc::ShellSpawn> does itself.  With the option every form is taken; that
suits an executor whose C<test> knows the two, as the one inside Perl of
L<Proc::ShellSpawn::Programs> does.

=item C<< reflexive => 1 >>

Takes the commands that act on the shell itself: so far C<ulimit> with a
limit to set (C<ulimit -n 256>).  dash and bash do the same with them; the
parser refuses them without this option because L<Proc::ShellSpawn> runs a
tree inside the Perl process that called it, so that such a command would
act on that process, and for the rest of its life.  L<Proc::ShellSpawn>
gives the option when its setting C<PROC_SHELLSPAWN_REFLEXIVE> allows such
actions (L<Proc::ShellSpawn/ENVIRONMENT>).

=item C<< defer => 1 >>

Does not refuse a string for a command that the parser can read but does
not take: a command whose text it reads to the end as the grammar reads
it, and of which only the meaning is outside the subset.  Such are a
variable that the shell sets (C<$RANDOM>), C<$@> in the target of a
redirection, C<$->, a C<{> that bash expands, C<NAME+=>, C<$@> or C<$*>
inside C<$(( ))>, a built-in command that is left to sh, and a form of the
other built-in commands that is refused.  The tree
then has a node C<refused>, with the reason, in the place of that command
(L</THE TREE>); the commands before and after it are parsed as always.
L<Proc::ShellSpawn> runs such a tree until it gets to such a node, and stops
the shell there with the status 248.  A refused command that the run never
gets to (in a branch that is not taken, in a function that is not called)
has no effect.  The option is meant for long scripts written for many
shells, such as the F<configure> scripts that Autoconf makes: there the
branches for other shells hold what the subset does not take.

A compound command is refused as a whole for what is its own: the word of
C<case> and its patterns, the words of C<for>, its redirections.  The
commands inside it are refused each for itself.  A function definition is
refused for its name; the commands of its body each for itself.

Where the parser cannot read on (an error of syntax, or a form whose end it
does not know, such as bash's C<[[ ]]>), it keeps what stands before the
command at the top of the string in which it stopped, and one node
C<refused> stands for that command and for all that follows it.

What concerns the string as a whole is refused with the option too: a NUL
character; a first character C<-> or C<+>; the callback of C<check>; a
redirection to a name under F</dev/tcp/> or F</dev/udp/>; a here-document
that cannot be cut out of the text before the parse (its delimiter has a
C<$(>, it has no end, it stands inside backquotes and has a backquote in its
body, or in a C<( )> that ends on its line); the body of a here-document that no C<<< << >>> took; and
C<unset> of a name that a function of the string makes C<local>.  A C<trap>
whose action, written in the string, has a refused command is taken as it
is: the action is parsed again when the trap is set, and the refusal is met
when the action runs.

A string that is taken without the option has the same tree with it.  A
string with a node C<refused> may run in part before the shell stops; so,
unlike a refused string, it cannot be given to F</bin/sh> instead.  A caller
who wants to decide before the run asks L</deferred> for the nodes.

=back

=head2 deferred

  my @nodes = Proc::ShellSubset::Large::deferred($tree);

The nodes C<refused> of a tree that was parsed with the option C<defer>:
the hashes that stand in the tree, in the order of their places in the
string (those without a place last).  An empty list for a tree without such
a node.  The list is of the tree alone: the texts that are parsed only when
the string runs (of C<eval>, of C<.>, the action of a trap) may have refused
commands of their own, which are met when those texts run.

=head1 THE SUBSET

In outline; the rules in full are in
F<doc/large-subset/large-subset-spec.md>, section 3.

Taken, besides what L<Proc::ShellSubset> takes:

=over 4

=item *

function definitions (C<f() { ...; }>), with C<local> and C<return>;

=item *

the positional parameters and C<$#>, C<$@>, C<$*>, C<$$>, C<$0>, with
C<shift> and C<set>; C<for NAME> without C<in>;

=item *

every parameter form of POSIX: C<${x:=w}>, C<${x:?w}>, C<${x%p}>, C<${x%%p}>,
C<${x#p}>, C<${x##p}>, also for the positional parameters;

=item *

here-documents (C<<< << >>> and C<<< <<- >>>);

=item *

assignments in arithmetic (C<$((x += 1))>);

=item *

redirections without a command (C<< >file >>), and C<exec> with redirections
only;

=item *

a command name that comes from an expansion (C<$cmd args>);

=item *

aliases: an C<alias NAME=VALUE> written as a command of its own holds from
the next line on, and the parser puts VALUE in place of NAME;

=item *

C<$'...'>, and C<;&> in C<case>, which POSIX.1-2024 added;

=item *

a backslash before a newline anywhere outside single quotes and comments;

=item *

C<{> and C<}> as text, wherever bash 5.2 expands no brace: the C<{> has no
C<}> after it that follows a C<,> or a C<..>, or what stands between them
has no C<,> and is no sequence (C<{1..3}>, C<{a..c}>); every C<{> in the
value of a setting and in the word and the patterns of C<case>;

=item *

here-documents inside backquotes; a C<$> in the delimiter of a
here-document;

=item *

the built-in commands C<.>, C<alias>, C<bg>, C<command>, C<eval>,
C<export>, C<fg>, C<getopts>, C<hash>, C<jobs>, C<kill>, C<local>,
C<readonly>, C<return>, C<set>, C<shift>, C<times>, C<trap>, C<type>,
C<ulimit>, C<umask>, C<unalias>, C<unset> and C<wait>, each in the forms that
dash and bash run alike (the table "Builtins" of the file named above).

=back

Still refused: what only bash has (C<[[ ]]>, C<(( ))> as a command, arrays,
C<< <( ) >>, C<<<< <<< >>>>, C<< &> >>, C<function f>, C<${x/a/b}>, C<${!x}>, ...);
C<++> and C<--> in arithmetic; the commands C<builtin>, C<caller>, C<chdir>,
C<compgen>, C<complete>, C<declare>, C<dirs>, C<disown>, C<enable>, C<let>,
C<mapfile>, C<popd>, C<pushd>, C<readarray>, C<shopt>, C<source>,
C<suspend> and C<typeset>.

What can be known only when the string runs (the text of C<eval>, a command
name from an expansion) cannot be refused here.  If it turns out to be
outside the subset, L<Proc::ShellSpawn> stops that shell with the status
248.  Two forms are left to the run because dash and bash differ in them
for some values only: C<< >&WORD >> and C<< <&WORD >> where WORD has an
expansion (it must give one digit or C<->), and C<$@> in the value of a
setting or in a here-document (the shells differ with two or more
parameters and an C<IFS> that does not begin with a space).  With the option C<defer> the same holds for a command that the parser
could read but did not take: the string is taken, and the shell stops when
it gets to that command.

=head1 THE TREE

The tree of L<Proc::ShellSubset/THE TREE>, with these additions.

  Command  = { func => NAME, body => Command }
           | { export => [NAME, Word, ...] } | { readonly => [NAME, Word, ...] } | { local => [NAME, Word, ...] }
           | { exec => 1, redir => [Redir, ...] }
           | { argv => [], exec => 1, env => [...], redir => [Redir, ...] }
           | { argv => [], redir => [Redir, ...] }
           | { set => [...], redir => [Redir, ...] }
           | { case => Word, in => [...], fall => [N, ...] }
           | { rest => TEXT, lineoff => N }
           | { refused => REASON, pos => N, lineno => N }
  Redir    = [ FD, '<<', Word ] | [ FD, '>&' or '<&', Word ]
  Part     = [ '$', N ] | [ '${', N, OP, Word ]
           | [ "'", 'text' ] | [ '$@', LINE ]

=over 4

=item Command

C<func> is a function definition; its C<body> is the compound command, with
the body's redirections.  In C<export> and C<readonly> a name without a value
has C<undef> in the place of the Word.  An argument of the two that does
not begin with a written name (C<export $v=x>) stands in the place of a NAME,
as a Word, with C<undef> after it: it is expanded as any word when it runs,
and each field that it gives is a name, or a name, C<=> and a value.  An
C<export> or C<readonly> written after C<command> has C<< viacmd => 1 >>.
C<exec> with only C<redir> is C<exec> without a command (C<redir> is empty
for C<exec> alone); after settings it has C<argv> empty and C<env>.  C<argv>
empty with C<redir>, and no C<exec>, is redirections
alone (C<< >file >>); C<set> with C<redir> is assignments with redirections.
C<fall> lists the items of a C<case> (its pairs of patterns and List),
counted from 0, that end in C<;&>.

In a simple command, C<< argv->[0] >> may now be a Word with expansions, and
a simple command with C<< exec => 1 >> may stand anywhere in the string.  A
simple command in which C<$LINENO> is used has C<< line => N >>, the number of
its line (counted from 1, plus the option C<lineoff>).  A C<cd> command may also have C<< cd_p => 1 >> (C<cd -P>),
C<< cd_dd => 1 >> (a C<--> was written) and C<< cd_more => [Word, ...] >> (further
operands; what C<cd> does with them is a setting of L<Proc::ShellSpawn>,
C<PROC_SHELLSPAWN_CD_EXTRA_OPERANDS>).

C<rest> is the last command of a tree whose text defines an alias in a way
that the parser cannot follow (C<alias $1=...>, or C<alias> inside a
function).  The parser then stops at the end of the line on which that
command ends: TEXT is the unparsed rest of the string, from the next line
on, and N the number of lines before it.  L<Proc::ShellSpawn> parses TEXT
when it gets there, with the aliases that are defined by then.  A program
that only parses can do the same: parse TEXT in turn, with the options
C<aliases> and C<< lineoff => N >>.

C<refused> stands in the place of a command that is outside the subset, in
a tree parsed with the option C<defer>; without that option no tree has it.
REASON says why, in the words that the key C<error> of the error hash has
for a refused string; C<pos> is the position in the string where the
refusal was found (the first one, if the command has several), and
C<lineno> the line of that position (counted from 1, plus the option
C<lineoff>).
C<lineno> is absent with the option C<nolineno>.  C<pos> and C<lineno> are
both absent where the refusal was found in the tree after the parse (the
forms of C<test>, C<[>, C<kill> and C<pwd> named under L</parse>).  As any
command, the node has C<< line => N >> in a string that uses C<$LINENO>.
Where the parser could not read on, the node is the last command of the
tree, and stands for the rest of the string too; its REASON and C<pos> are
those of the place where the parser stopped.

=item Redir

A here-document: the Word is its body, with the leading tabs already removed
for C<<< <<- >>>.  After C<< >& >> and C<< <& >> the third element is a Word
where the string has an expansion there (C<< >&$fd >>); a digit or C<-> as
written is that string, as in L<Proc::ShellSubset>.

=item Part

In C<< ['$', N] >> and C<< ['${', N, OP, Word] >>, N may also be a digit, a
number in braces (C<${10}>), or one of C<@>, C<*>, C<#>, C<$>; OP may also be
C<=>, C<:=>, C<?>, C<:?>, C<%>, C<%%>, C<#>, C<##>.  In the Word after C<%> or
C<#> a C<< ['*', TEXT] >> part is a pattern.  C<< ["'", TEXT] >> is quoted text
in the Word of an unquoted C<${x:-word}>, which is not split into fields.
The same Part with empty text stands for an empty quoted piece (C<''>)
written beside C<"$@"> in a word; the executor needs to know of it there.
The text of C<$(( ))> may also hold assignments and C<$1>, C<${10}>, C<$#>,
C<$$>.  C<< ['$@', LINE] >> is C<$@>, quoted or not, in the value of a setting
or in a here-document, LINE being its line (absent with the option
C<nolineno>): what it gives is decided when it runs.

=back

=head1 POSIX CONFORMANCE

As L<Proc::ShellSubset/"POSIX CONFORMANCE">: where POSIX.1-2024 decides how a
text is read, the parser reads it so; a string outside the subset is
refused, which is not counted as a departure; each choice cites the standard
in the code.  Beyond POSIX the parser takes a few forms that dash and bash
share, such as C<local>.  It also takes two forms that POSIX.1-2024 added and
dash 0.5.12 lacks: C<$'...'> (XCU 2.2.4) and C<;&> in C<case> (XCU 2.9.4.3).
What a review of the parsers against POSIX.1-2024 found and fixed is listed
under the number X100 in F<doc/pspawn-known-issues.md>.
Every known departure of the distribution with the default settings, the
settings and options that conform or depart, and what the claim rests on:
L<README.md, "POSIX conformance"|https://metacpan.org/dist/Proc-Spawner/view/README.md#my-posix-conformance>.

=head1 SEE ALSO

L<Proc::ShellSubset>, L<Proc::ShellSpawn>;
F<doc/large-subset/large-subset-spec.md>, the rules and the tree in full;
F<doc/large-subset/README.md>, the map of the documents on this parser,
among them the counts of how many command strings from real programs it
takes.

=cut
