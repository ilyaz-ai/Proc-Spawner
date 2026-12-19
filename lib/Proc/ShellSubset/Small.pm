package Proc::ShellSubset::Small;  # Proc::ShellSubset with its options frozen (see doc/parsers/shell-subset-spec.md, section 9)
our $VERSION = '0.16';
use strict; use warnings;
no warnings 'recursion';   # commands nested 100 deep are no cause for a warning of Perl's

# Proc::ShellSubset::Small::parse($string): what it returns and what it takes are described in the POD at the end, and only
# there.  The options of Proc::ShellSubset are frozen here, each at the value that leaves the least code.
#
# POSIX.1-2024 marks (D7), as in Proc::ShellSpawn: [XCU 2.x] specified, done as specified; [XCU x unspec: RULE] and
# [... impl-def: RULE] left open there, RULE decides ('refused': the string goes to sh); [subset: refused] specified but
# outside this grammar (sh runs it); [not POSIX: who] an extension; [≠POSIX x] a departure.  A refusal is no departure.
#
# Proc::ShellSubset is this code and what its options add.  For the time of its own parse it fills %ALSO, which the
# code here calls at five places when it is filled, puts entries of its own into the tables %DO and %EX, and puts subs
# of its own in the place of some of these.  Nothing here needs it, and nothing here fills %ALSO.
#
# List     = [ AndOr, ... ]
# AndOr    = [ Pipeline, '&&' | '||', Pipeline, ..., '&' (only if in background) ]
# Pipeline = [ '!' (only if negated), Command, ... ]
# Command  = { argv => [Word, ...], env => [NAME, Word, ...], redir => [Redir, ...], exec => 1 }
#          | { sub => List, redir => [...] } | { group => List, redir => [...] } | { cd => Word | undef }
#            (keys only when non-empty; argv->[0] is a plain string; cd alone has cd => undef)
# Redir    = [ fd, op, Word ]   (for <& and >&: [ fd, op, 'digit or -' ])
# Word     = 'literal text' | [ Part, ... ]
# Part     = 'literal text' | [ '$', NAME or '?' or '!' ] | [ '$((', 'expr' ] | [ '$(', List ]
#          | the same three with '"' in front ('"$' ...) when inside double quotes
#          | [ '~', 'user' or '' ] | [ '*', 'pattern text' ]

our ($M, @OPEN, $ATT, $LAST);   # position map of a backquote's inside; arrays being filled (for the
    # partial tree); how many of them are in the tree; end of the last top-level chain
our (@S, $X, $P);   # the word being read: its pieces so far, [kind, text]; a(rgument), e(nv value) or r(edirection
    # target); where the piece being read starts
our %ALSO;          # see above
our %KW = map +($_ => 1), qw(if then else elif fi case esac for while until do done in [[ ]] function select coproc !);   # [XCU 2.4;
  # [[ ]] function select: may be reserved, unspec: refused; namespace, time: unspec: not reserved, as dash (time: the program);
  # a first word ending in ":": reserved, unspec: a word, as both; coproc: not POSIX: bash, refused]
our %BI = map +($_ => 1), qw(. break continue eval export readonly return set shift times trap unset alias
  unalias read wait umask ulimit jobs fg bg command getopts hash type fc chdir local source let declare
  typeset shopt enable builtin caller dirs pushd popd disown mapfile readarray suspend logout help
  history bind compgen complete compopt);   # [subset: refused] (the large grammar runs most; bash's own: [not POSIX: bash])
our %SH = map +($_ => 1), qw(IFS PS1 PS2 PS4 OPTIND PPID OLDPWD LINENO _ BASH BASHOPTS BASHPID DIRSTACK
  EPOCHREALTIME EPOCHSECONDS EUID FUNCNAME GROUPS HISTCMD HOSTTYPE MACHTYPE OPTERR OSTYPE PIPESTATUS
  POSIXLY_CORRECT RANDOM SECONDS SHELLOPTS SHLVL SRANDOM UID);   # set by the shell: [XCU 2.5.3; bash's: not POSIX: refused]
our $NM  = qr/[A-Za-z_][A-Za-z0-9_]*/;   # [XBD 3.216 Name]
our $END = qr/(?=[ \t\n;&|()<>]|\z)/;   # what ends a word: a blank, an operator's first character [XCU 2.3 r6, r7; XBD 3.243]
our $B   = qr/(?:[ \t]|\\\n|#.*)*+/;           # blanks, line continuations, a comment [XCU 2.3 r7, r9; 2.2.1; <blank>: the POSIX locale's]
our $BN  = qr/(?:[ \t\n]|\\\n|#.*)*+/;        # the same, and newlines (linebreak) [XCU 2.10.2 linebreak]
our $SEP = qr/;(?!;)|\n/;                      # what ends a chain, besides '&' [XCU 2.9.3.2; 2.10 separator, DSEMI]
our $GRP = qr/\{(?=[ \t\n])/;                  # the '{' that starts a group: a word of its own [XCU 2.4]
our %UPTO = (')' => qr/\G(?=\))/, '}' => qr/\G(?=\}$END)/, '' => qr/\G\z/);   # where a list ends: subshell or $(), group, the string
our $PIECE = qr/\G(?: '(?<sq>[^']*)' | (?<dq>") | \\(?<bs>.) | (?<ex>[\$`]) | (?<gl>[*?]) | (?<br>\[)
  | (?<ti>~) | (?<lit>(?:\{\}|[^ \t\n;&|()<>'"\\\$`*?\[{}~\x00-\x1f\x7f])+) | (?<bad>.) )/sx;   # {} is literal (C2)
  # [XCU 2.2.2 sq, 2.2.3 dq, 2.2.1 bs, 2.3 r5 ex, 2.14.1 gl br, 2.6.1 ti; 2.4: { } reserved only as a command's first word; 2.2:
  # { } ^ , may need quoting: an unquoted '{' or '}' refused (no brace expansion), ^ and , ordinary; control characters: refused]
our $BRK = qr/!?\]?[^\] \t\n;&|()<>'"\\\$`{}^\/,]*\]/;   # a plain bracket expression, after its '['
our $ARITH = qr{(?(DEFINE)                    # the expression grammar of $((...))
  (?<w>   [ \t\n]* )
  (?<num> (?: 0[xX][0-9a-fA-F]+ | 0[0-7]* | [1-9][0-9]* ) (?![0-9A-Za-z_]) )
  (?<atom> (?&w) (?: [-+!~] (?&w) )* (?: (?&num) | \$? [A-Za-z_][A-Za-z0-9_]* | \$\{[A-Za-z_][A-Za-z0-9_]*\} | \$[?!] | \$\{[?!]\}
            | \( (?&e) (?&w) \) ) )                     # $NAME, ${NAME}: substituted as text first (C9)
  (?<op>  (?&w) (?: << | >> | <= | >= | == | != | && | \|\| | [-+*/%<>&^|] ) )
  (?<e>   (?&atom) (?: (?&op) (?&atom) )* (?: (?&w) \? (?&e) (?&w) : (?&e) )? ) )}x;   # [XCU 2.6.4: C's operators and
  # decimal, octal, hex constants; ++ --: not required: refused; assignments: the large grammar's; the comma: not required: refused]

our %EX = ('$' => \&dollar, '`' => \&bq);   # the expansion a $ or ` starts: ($q, $p) -> Part

sub P  { my $p = shift; $M ? $$M[$p] // $$M[-1] : $p }   # position in the original
sub E  { push @{$OPEN[$ATT // -1]}, { ERROR => 1 } if @OPEN; die [shift, P(shift)] }
sub U  { /\G$B/gc; E(/\G(.)/s ? 'unexpected ' . ($1 eq "\n" ? 'newline' : "'$1'") : 'unexpected end', pos) }
sub parse {
  my $s = shift; local ($M, @OPEN, $ATT); local $LAST = 0; my @l;
  my $t = eval {
    local $_ = $s;
    E('NUL character', $-[0]) if /\0/;   # [XCU sh INPUT FILES: a text file: refused]
    E(q{starts with - or +: sh would read it as options}, $-[1]) if /\A[ \t\n\r\f\cK]*([-+])/;   # Perl skips leading white space, then runs sh -c STRING (U1)
    shell('', \@l) };   # (an empty string: an empty List) [XCU 2.10 program]
  $t // (ref $@ eq 'ARRAY' ? { error => $@->[0], pos => $@->[1], last => $LAST, tree => \@l } : die $@) }

sub list {   # up to ')' (subshell, $()), '}' (group) or the end ('')
  my ($t, $l) = @_; local $OPEN[@OPEN] = $l; my $top = !$t && !$M;   # fills @$l in place
  my $e = $UPTO{$t};
  while (/\G$BN/gc, !/$e/) {        # (zero-length /gc matches can't repeat at one place: test with plain //)
    push @$l, my $c = []; andor($c);
    if    (/\G$B&(?!&)/gc)    { push @$c, '&' }   # [XCU 2.9.3.1; 2.10 separator_op]
    elsif (!/\G$B(?:$SEP)/gc) { /\G$B/gc, /$e/ ? last : U() }
    $LAST = pos if $top }
  $l }

sub shell {   # a list that runs in a shell of its own: exec is checked at its end
  my $l = list(@_); xc($l, 1); $l }

sub andor {
  my $ao = shift; local $OPEN[@OPEN] = $ao;
  do { push @$ao, my $p = []; pipeline($p) } while /\G$B(&&|\|\|)$BN/gc && push @$ao, $1 }   # [XCU 2.9.3.3, 2.9.3.4; 2.10 and_or]

sub pipeline {
  my $p = shift; local $OPEN[@OPEN] = $p;
  push @$p, '!' if /\G!(?=[ \t])$B/gc;   # [XCU 2.9.2: '!' then '(': unspec: refused; '!' then a newline: a syntax error]
  E("'! !'", pos) if @$p && /\G!$END/;   # [XCU 2.10 pipeline: one Bang]
  do { command($p) } while /\G$B\|(?![|&])$BN/gc }   # [XCU 2.9.2; 2.10 pipe_sequence; |&: not POSIX: bash, refused]

sub command {   # pushes the command onto the pipeline @{$_[0]}
  my $pl = shift; my $p = pos; my $c;
  E("'((' at the start of a command", $p) if /\G\(\(/;   # [XCU 2.9.4.1: (( may start arithmetic: unspec: refused]
  if (/\G\(/gc) {
    push @$pl, $c = { sub => my $l = [] };
    shell(')', $l); /\G\)/gc; @$l or E('empty subshell', $p) }   # [XCU 2.9.4.1]
  elsif (/\G$GRP/gc) {   # [XCU 2.9.4.1; 2.4: '{' a word of its own]
    push @$pl, $c = { group => my $l = [] };
    list('}', $l); /\G\}/gc; @$l or E('empty group', $p) }   # xc: by the parent
  else { $c = $ALSO{command} && $ALSO{command}->($pl, $p) or return simple($pl) }
  my ($r, @r); push @r, $r while /\G$B/gc, $r = redir();   # [XCU 2.10 compound_command redirect_list]
  $c->{redir} = \@r if @r;
  $c }

sub redir {   # a redirection, or nothing (pos unchanged) if none starts here [XCU 2.7; 2.10.1 IO_NUMBER]
  my $p = pos;
  E('process substitution (bash)', $p) if /\G[<>]\(/;   # [not POSIX: bash, refused]
  /\G([0-9]*)(<<|>>|<>|>\||<&|>&|<|>)$B/gc or return;
  E('target followed by a redirection operator (dash: a descriptor)', pos) if /\G[0-9]+[<>]/;   # x >&2>f (U4) [XCU 2.10.1 r2:
  my ($n, $op) = ($1, $2);                                                                       #   an IO_NUMBER there: a syntax error]
  E('here-document', $p) if $op eq '<<';   # [subset: refused; the large grammar's (XCU 2.7.4)]
  $ALSO{fd}->($n, $p) if $ALSO{fd};
  my $fd = length $n ? 0 + $n : $op =~ /^</ ? 0 : 1;   # multi-digit: as bash [XCU 2.7: one or more digits]
  return [$fd, $op, /\G([0-9-])$END/gc ? $1 : E("'$op' takes one digit or '-'", pos)] if $op =~ /&/;   # [XCU 2.7.5, 2.7.6: digits
  [$fd, $op, word('r')] }                                                                             #   or '-'; else unspec: refused]

sub simple {
  my $pl = shift; my (@env, @av, @ap, @r, @np, $kw); my $p0 = pos;   # @ap: the position of each word of @av
  push @$pl, my $c = { argv => \@av }; local $OPEN[@OPEN] = \@av;
  while (/\G$B/gc, !/\G(?=[;&|()\n]|\z)/) {
    my $p = pos;
    if (my $r = redir()) { push @r, $r }
    elsif (!@av and /\G($NM)(\+?)=/gc) { E("'$1+='", $p) if $2; push @np, ["$1", $p]; push @env, "$1", word('e') }   # "$1", not $1: word() matches again
      # [XCU 2.10.2 r7: NAME= before the command name; NAME+=: impl-def: refused]
    else { push @av, word('a'); push @ap, $p; $kw //= substr $_, $p, pos() - $p } }
  return $ALSO{set}->($c, \@env, \@np) if $ALSO{set} && !@av && @env && !@r;
  name(@$_) for grep $$_[0] ne 'IFS', @np;                         # bash refuses its own names (UID=5 cmd) (U5)
  @av or E(@env || @r ? 'no command name' : 'missing command', $p0);   # [XCU 2.9.1.3: subset: refused; 2.10 simple_command]
  E('command name not literal', $ap[0]) if ref $av[0];                # [XCU 2.9.1.1 2: subset: refused]
  my $n = $av[0];
  if ($n eq 'exec') {
    shift @av; my $xp = shift @ap;
    @av or E("'exec' without a command", $p0);
    E("unsupported 'exec' form", $ap[0]) if ref($av[0]) || $av[0] =~ /^-|^(?:cd|:|exit|read|break|continue|exec)\z/
      || $BI{$av[0]};   # X56: no exec of a builtin (V7): the shells look only for a program there, and find none
      # [XCU 2.15 exec: a non-built-in utility; a builtin's name: refused]
    $c->{exec} = P($xp) }   # its position, until xc() has checked it and made it 1
  else {
    E("keyword '$n'", $ap[0]) if $KW{$n} && $kw eq $n;   # [XCU 2.10.2 r1, r7a]
    E("builtin '$n'", $ap[0]) if $BI{$n}   # (read, break, continue too: no loops here) [subset: refused]
      and !$ALSO{builtin} || !$ALSO{builtin}->(\@av, \@ap, \@env, \@r);
    if ($n eq 'cd') {   # [XCU cd; CDPATH: subset: refused; HOME unset: impl-def (cd 1): refused]
      @av <= 2 && !@env && !@r && !defined $ENV{CDPATH} && ($av[1] // '') !~ /^-/
        or E('unsupported cd form', $ap[0]);   # C8: the argument may have expansions; cd alone goes home
      E('cd to $HOME without HOME', $ap[0]) if !defined $ENV{HOME}
        && (@av == 1 || ref $av[1] && grep { ref && $$_[0] =~ /^\$/ } @{$av[1]});
      return %$c = (cd => $av[1]) }
    if ($n =~ /^(?::|exit)\z/) {
      E("settings before '$n'", $p0) if @env;   # [XCU 2.9.1.2: before a special builtin they stay: subset: refused]
      E('unsupported exit status', $ap[0]) if $n eq 'exit' && (@av > 2 || @av == 2   # [XCU 2.15 exit: above 255: undefined:
        && ($av[1] !~ /^(?:0|[1-9][0-9]{0,2})\z/ || $av[1] > 255)) } }                 #   refused here, modulo 256 in the large]
  $c->{env} = \@env if @env; $c->{redir} = \@r if @r;
  $c }

our %DO = (   # what to do with the piece that $PIECE found, by its kind there: it pushes [kind, text] onto @S
  sq  => sub { push @S, [q => shift] },
  dq  => sub { push @S, [q => '']; dq(\@S, $P) },
  bs  => sub { $_[0] eq "\n" ? E('backslash-newline in a word', $P) : push @S, [q => shift] },   # [XCU 2.2.1: subset: refused]
  ex  => sub { push @S, [x => $EX{$_[0]}->('', $P)] },   # also in redirection targets (Q1)
  gl  => sub { E('pattern in a redirection target', $P) if $X eq 'r'; push @S, [$X eq 'e' ? 'u' : 'g', shift] },
    # [XCU 2.7: no pathname expansion in a non-interactive shell: refused here; literal in the large grammar]
  br  => sub {
    E('pattern in a redirection target', $P) if $X eq 'r';
    push @S, $X eq 'e' ? [u => '['] : /\G($BRK)/gc ? [g => "[$1"]
      : /\G(?:\\.|'[^']*'|"(?:[^"\\]|\\.)*"|[^ \t\n;&|()<>\\'"])*?\]/s   # a ] later in the word, past quotes
        ? E('bracket expression with a quote, expansion or slash', $P) : [g => '['] },
  ti  => sub {   # ~ at the start of the word, or after an unquoted ':' in a setting, is an expansion
    return push @S, [u => '~'] if @S && !($X eq 'e' && $S[-1][0] eq 'u' && $S[-1][1] =~ /:\z/);
    push @S, tilde($X eq 'e' ? qr{(?=[/:])|$END} : qr{(?=/)|$END}) },   # ~ also before ':' in a setting [XCU 2.6.1; NAME=~ in an
                                                                        #   argument: no]
  lit => sub { push @S, [u => shift] },
  bad => sub { E({"'" => 'unterminated quote', '\\' => 'final backslash', '{' => "unquoted '{'", '}' => "unquoted '}'"}->{$_[0]}   # [XCU 2.2.2; 2.2.1 unspec]
                 // sprintf('control character \\x%02x', ord shift), $P) });

sub tilde {   # the piece for a '~' that starts an expansion; the login name after it ends where $te matches
  my $te = shift;
  /\G((?:[A-Za-z0-9._][A-Za-z0-9._-]*)?)$te/gc or E('unsupported ~ form', $P);   # [XCU 2.6.1: a portable login name; else unspec: refused]
  my $n = $1;   # (~0: a login name, as dash and POSIX; bash: a directory of its stack: X152)
  E('~ without HOME', $P) if $n eq '' && !defined $ENV{HOME};   # [XCU 2.6.1: HOME unset: unspec: refused]
  [x => ['~', $n]] }

sub word {   # $X: a(rgument), e(nv value), r(edirection target)
  local $X = shift; my $p0 = pos; local $ATT = $ATT // $#OPEN;
  return '[' if $X eq 'a' and /\G\[$END/gc;                   # '[' alone: literal [XCU 2.14.1: no bracket expression]
  my @s = pieces($END);
  @s or $X eq 'e' or E('missing word', $p0);
  parts($p0, @s) }

sub pieces {   # the pieces of a word, up to where $stop matches
  my $stop = shift; local (@S, $P);
  until (/\G$stop/) { $P = pos; /$PIECE/gc; my ($k, $v) = %+; $DO{$k}($v) }
  @S }

sub parts {   # the Word of a word's pieces, which began at $p0
  my ($p0, @s) = @_;
  my $k = join '', map $$_[0], @s; my @v;    # kinds: u(nquoted) q(uoted) g(lob char) x(pansion)
  push @v, defined $1 ? ['*', join '', map $$_[1], splice @s, 0, length $1] : (shift @s)->[1]
    while $k =~ /([ug]*g[ug]*)|./g;           # unquoted text next to a pattern character joins it
  dots(@v) and E("pattern that may match '.' or '..'", $p0);   # dash: yes, bash 5.2: no (U2) [XCU 2.14.3: may be ignored: refused]
  mkword(@v) }

sub dots {   # can a pattern in these Parts match a whole file name component '.' or '..'? (U2)
  my ($re, $g) = ('', 0);   # the component so far as a regex (only the character '.' matters); has it a pattern?
  for my $x (@_, '/') {      # literal text and patterns, split at '/'; an expansion is taken to match no '.'
    for (ref $x ? $$x[0] eq '*' ? map [g => $_], split m{(/)}, $$x[1] : [x => ''] : map [l => $_], split m{(/)}, $x) {
      my ($k, $v) = @$_;
      if ($v eq '/') { return 1 if $g && $re =~ /^\\\./ && grep /^$re\z/, '.', '..'; ($re, $g) = ('', 0) }   # only a written '.' matches a leading one
      elsif ($k eq 'l') { $re .= quotemeta $v }
      elsif ($k eq 'x') { $re .= '(?!)' }
      else { $g ||= $v =~ /[*?[]/; $re .= $v =~ s{\[(!?)(\]?[^\]]*)\]|([*?])|(.)}{   # a bracket expression: can it match '.'?
        defined $2 ? (($1 ? $2 !~ /\./ : $2 =~ /[.\-]|\[:/) ? q{[.]} : q{(?!)}) : defined $3 ? ($3 eq '*' ? '.*' : '.') : quotemeta $4}gesr } } }
  0 }

sub mkword {   # a Word from Parts: adjacent strings joined, a lone string bare, nothing ''
  my @w; !ref && @w && !ref $w[-1] ? $w[-1] .= $_ : push @w, $_ for @_;
  @w == 1 && !ref $w[0] ? $w[0] : @w ? \@w : '' }

sub dq {   # after '"', up to the closing '"' [XCU 2.2.3: \ escapes $ ` " \ newline]
  my ($s, $p) = @_;
  until (/\G"/gc) {
    next if /\G\\\n/gc;
    if    (/\G(?:([^"\\\$`]+)|\\([\$`"\\])|(\\))/gc) { push @$s, [q => $+] }
    elsif (/\G([\$`])/gc) { push @$s, [x => $EX{$1}->('"', pos() - 1)] }
    else  { E('unterminated double quote', $p) } } }

sub dollar {   # after '$'; $q is '"' inside double quotes
  my ($q, $p) = @_;
  return '$' unless /\G[A-Za-z_0-9{(@*#?\$!\[-]/ or !$q && /\G['"]/;   # starts nothing: literal (C1) [XCU 2.6: before a blank or
                                                                          #   at the end: literal; before another: unspec: literal, as both]
  return [$q . '$((', arith($p)] if /\G\(\(/gc;   # [XCU 2.6.4; 2.6.3: $(( that is no arithmetic: a $( ( ...: refused]
  if (/\G\(/gc) { my $l = shell(')', []); /\G\)/gc; return [$q . '$(', $l] }   # [XCU 2.6.3]
  return [$q . '$', name("$1", $p)] if /\G(?|\{($NM|[?!])\}|($NM|[?!]))/gc;   # $? and $! (corpus-round C6) [XCU 2.6.2: the longest name; 2.5.2]
  E(/\G['"\[]/ ? 'bash-only $ form' : 'unsupported parameter form', $p) }   # [not POSIX: bash ($" $[); $': XCU 2.2.4, the
                                                                             #   large grammar's (P24); other forms: subset: refused]

sub name {
  my ($n, $p) = @_;
  E("shell-set variable '$n'", $p) if $SH{$n} || $n =~ /^(?:BASH|COMP|READLINE)_/   # [XCU 2.5.3; refused]
    || $n =~ /^(?:PATH|SHELL|TERM|HOSTNAME)\z/ && !defined $ENV{$n};
  $n }

sub arith {   # after '$((': check the expression by its grammar, return its text
  my $p = shift;
  /\G((?&e))(?&w)\)\)$ARITH/gc && $1 !~ /\+\+|--/ or E('bad arithmetic expression', $p);
  my $t = $1; name("$1", $p) while $t =~ /\b($NM)/g;
  $t }

sub bq {   # after '`': find the closing '`', undo its escapes, parse the result as its own string [XCU 2.6.3; 2.2.3: \" in "..."]
  my ($q, $p) = @_; my $s = pos;
  /\G((?:[^`\\]|\\.)*)`/sgc or E('unterminated backquote', $p);
  my ($raw, $in, @m) = ($1, '');
  while ($raw =~ /\\([\$`\\$q])|(\\\n)|(.)/sg) {   # a backslash escapes $ ` \ and, inside double quotes, "
    E('backslash-newline inside backquotes', $s + $-[0]) if defined $2;   # [subset: refused]
    $in .= $+; push @m, P($s + $-[$#-]) }
  push @m, P(pos() - 1);
  [$q . '$(', do { local $_ = $in; local $M = \@m; shell('', []) }] }

sub xc {   # B3: 'exec' only where nothing can follow it in the shell (or subshell) it replaces [subset: refused; XCU 2.15 exec]
  my ($l, $ok) = @_;                         # $ok: nothing follows this list in its shell
  for my $ch (@$l) { my @p = grep ref, @$ch;
    for my $pl (@p) { my @c = grep ref, @$pl;
      my $last = @c > 1                      # each element of a longer pipeline is a subshell
        || $pl == $p[-1] && $pl->[0] ne '!' && ($ch->[-1] eq '&' || $ok && $ch == $l->[-1]);
      for my $x (@c) {
        xc($x->{group}, $last) if $x->{group};
        $ALSO{xc}->($x, $last) if $ALSO{xc};
        if (exists $x->{exec}) { my $xp = $x->{exec}; $x->{exec} = 1;
          $x->{ERROR} = 1, die ["'exec' with something after it", $xp] if !$last } } } } }

1;
__END__

=head1 NAME

Proc::ShellSubset::Small - the Proc::ShellSubset grammar with its options fixed (EXPERIMENTAL)

=head1 SYNOPSIS

  use Proc::ShellSubset::Small;
  my $t = Proc::ShellSubset::Small::parse('grep -c x file >count');
  if (ref $t eq 'ARRAY') { ... }                        # the tree
  else { warn "$t->{error} at $t->{pos}\n" }            # outside the subset

=head1 DESCRIPTION

The smallest of the three parsers, for a program that wants to load as
little code as possible.  L<Proc::ShellSubset> is this code with the code of
its options added to it.  It takes what L<Proc::ShellSubset/THE SUBSET>
lists as taken, without the constructs that the options add: simple
commands, pipelines,
lists, C<( )>, C<{ }>, quoting, redirections, C<$NAME>, C<$( )>, C<$(( ))>,
C<~>, patterns, and the commands C<cd>, C<:>, C<exit> and C<exec>.  It is
part of the distribution Proc-Spawner, whose L<Proc::ShellSpawn> runs the
trees.

=head1 FUNCTIONS

=head2 parse

  my $tree_or_error = Proc::ShellSubset::Small::parse($string);

It takes no options; further arguments are ignored.  It returns what
L<Proc::ShellSubset/parse> returns when that is called with the options
C<empty> and C<fdmulti> on and every other option off: the tree, or the
error hash.  Both are described on that page.

So, in the words of that page's options: no C<if>, C<while>, C<until>,
C<for>, C<case>, C<read>, C<break> or C<continue>; no command of assignments
only; no C<${x:-w}> forms; no brace expansion; C<~> after C<NAME=> in an
argument is an ordinary character; C<^> and C<$PWD> are taken; there is no
checker; an empty string gives an empty tree; descriptor numbers of several
digits are taken, and read as bash reads them (dash reads C<< 10>f >> as the
argument C<10> and a redirection).

The test F<t/parsers.t> of the distribution checks that this parser and
L<Proc::ShellSubset> with those options agree on every test string.  A
program that needs another choice (C<check>, C<nocaret>, C<nopwd>) uses
L<Proc::ShellSubset>.

=head1 POSIX CONFORMANCE

As L<Proc::ShellSubset/"POSIX CONFORMANCE">: a subset of the shell language
of POSIX.1-2024, with a string outside it refused, which is no departure.
The comments in the code cite the standard at each choice, in the marks
that L<Proc::ShellSubset/"POSIX CONFORMANCE"> describes.  It has no options,
so neither of the two options of L<Proc::ShellSubset> that bring in bash's
ways.
Every known departure of the distribution with the default settings, the
settings and options that conform or depart, and what the claim rests on:
L<README.md, "POSIX conformance"|https://metacpan.org/dist/Proc-Spawner/view/README.md#my-posix-conformance>.

=head1 SEE ALSO

L<Proc::ShellSubset>, L<Proc::ShellSubset::Large>, L<Proc::ShellSpawn>;
F<doc/parsers/shell-subset-spec.md>, section 9.

=cut
