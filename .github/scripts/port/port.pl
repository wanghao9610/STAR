#!/usr/bin/env perl
# Unified skill-porting engine for STAR, STAGE, and STORY.
#
#   port.pl check|write|regen TREE [TREE ...]
#   port.pl print-claude-frontmatter [SKILL]
#
# Materializes, verifies, and prunes five target classes from neutral sources
# (.agents/skills, .codex/skills/*/agents/openai.yaml, and AGENTS.md):
#   1. Six harness skill trees (.claude, .cursor, .dsh, .kimi-code, .pi, .qwen)
#      using two-stage Markdown adaptation (Stage 1 cached Claude adapter +
#      Stage 2 target adapter) and frontmatter sync, with byte-identical files
#      linked back to .agents/skills and non-Markdown helpers (.sh, .awk, .pl)
#      copied/linked with source executable bits preserved.
#   2. Codex manifest links: .agents/skills/<skill>/agents/openai.yaml ->
#      ../../../../.codex/skills/<skill>/agents/openai.yaml
#   3. Pi prompt entry points: .pi/prompts/<skill>.md
#   4. Devin explicit-only (†) wrappers: .devin/skills/<skill>/SKILL.md
#   5. Cursor always-on rule mirror: .cursor/rules/agent-instructions.mdc
# Plus stale generated entries in skill trees, .pi/prompts, and .devin/skills.
#
# Repo-specific metadata (prefix, conventions path, Cursor rule header,
# [claude-frontmatter], [argument-hint]) lives in optional
# .github/scripts/port/port.conf so this engine stays identical across repos.
use strict;
use warnings;
use utf8;
use File::Basename qw(dirname);
use File::Copy qw(move);
use File::Path qw(make_path remove_tree);

binmode(STDOUT, ':encoding(UTF-8)');
binmode(STDERR, ':encoding(UTF-8)');

my $ROOT = $ENV{PORT_ROOT} or die "PORT_ROOT unset\n";
my $mode = shift // 'check';
my @ORDER = qw(claude cursor dsh kimi-code pi qwen);
my %VALID = map { $_ => 1 } @ORDER;
die "unknown mode: $mode\n"
    unless $mode =~ /\A(?:check|write|regen|print-claude-frontmatter)\z/;

my $SOURCE_ROOT = '.agents/skills';
my $CODEX_ROOT  = '.codex/skills';
my $DEVIN_ROOT  = '.devin/skills';
my $PI_PROMPTS  = '.pi/prompts';
my $CURSOR_RULE = '.cursor/rules/agent-instructions.mdc';

# ---------------------------------------------------------------- file helpers
sub slurp {
    my ($path) = @_;
    open my $fh, '<:encoding(UTF-8)', $path or return undef;
    local $/;
    my $text = <$fh>;
    close $fh;
    return $text;
}

# CRLF and trailing-whitespace tolerant YAML frontmatter splitter.
sub split_fm {
    my ($text) = @_;
    return ('', '') unless defined $text;
    if ($text =~ /\A(---[ \t]*\r?\n(?:.*?\r?\n)?---[ \t]*(?:\r?\n|\z))/s) {
        return ($1, substr($text, length($1)));
    }
    return ('', $text);
}

sub parse_fm_blocks {
    my ($fm) = @_;
    return () unless defined $fm && length($fm);
    (my $norm = $fm) =~ s/\r\n/\n/g;
    return () unless $norm =~ /\A---[ \t]*\n(.*)\n---[ \t]*\n?\z/s;
    my $inner = $1;
    my @blocks;
    for my $line (split /\n/, $inner, -1) {
        if ($line =~ /^([A-Za-z0-9_-]+):/) {
            push @blocks, [$1, [$line]];
        } elsif (@blocks) {
            push @{ $blocks[-1][1] }, $line;
        } else {
            push @blocks, [undef, [$line]];
        }
    }
    return @blocks;
}

sub yaml_double_quote {
    my ($s) = @_;
    $s =~ s/\\/\\\\/g;
    $s =~ s/"/\\"/g;
    return qq{"$s"};
}

sub unquote_yaml_scalar {
    my ($s) = @_;
    return '' unless defined $s;
    $s =~ s/\A\s+//;
    $s =~ s/\s+\z//;
    if ($s =~ /\A"(.*)"\z/s) {
        my $inner = $1;
        $inner =~ s/\\"/"/g;
        $inner =~ s/\\\\/\\/g;
        return $inner;
    }
    if ($s =~ /\A'(.*)'\z/s) {
        my $inner = $1;
        $inner =~ s/''/'/g;
        return $inner;
    }
    return $s;
}

sub write_file {
    my ($path, $rel, $text, $preserve_src) = @_;
    make_path(dirname($path));
    unlink $path or die "cannot replace link $path\n" if -l $path;
    open my $fh, '>:encoding(UTF-8)', $path or die "cannot write $path\n";
    print {$fh} $text;
    close $fh;
    if ($preserve_src) {
        chmod 0755, $path if -x "$ROOT/$SOURCE_ROOT/$rel" || $rel =~ /\.sh\z/;
    }
}

sub relative_link {
    my ($dest, $source) = @_;
    my $dir = dirname($dest);
    $dir =~ s{\A\./}{};
    return $source if $dir eq '.' || $dir eq '';
    my $up = ($dir =~ tr{/}{}) + 1;
    return ('../' x $up) . $source;
}

sub link_to_source {
    my ($rel) = @_;
    my $up = ($rel =~ tr{/}{}) + 2;
    return ('../' x $up) . "$SOURCE_ROOT/$rel";
}

sub replace_with_link {
    my ($path, $target_rel) = @_;
    make_path(dirname($path));
    unlink $path or die "cannot replace $path\n" if -e $path || -l $path;
    symlink($target_rel, $path) or die "cannot link $path -> $target_rel\n";
}

# ------------------------------------------------------------------ port.conf
sub load_conf {
    my $path = "$ROOT/.github/scripts/port/port.conf";
    my %conf = (
        settings          => {},
        claude_fm         => {},
        claude_fm_keys    => {},
        has_claude_fm     => 0,
        argument_hints    => {},
        has_argument_hint => 0,
    );
    return \%conf unless -f $path;
    open my $fh, '<:encoding(UTF-8)', $path or die "cannot read $path\n";
    my $section = '';
    my $lineno  = 0;
    while (my $line = <$fh>) {
        $lineno++;
        $line =~ s/\r?\n\z//;
        next if $line =~ /^\s*#/ || $line =~ /^\s*$/;
        if ($line =~ /^\s*\[([A-Za-z0-9_-]+)\]\s*$/) {
            $section = $1;
            $conf{has_claude_fm}     = 1 if $section eq 'claude-frontmatter';
            $conf{has_argument_hint} = 1 if $section eq 'argument-hint';
            next;
        }
        if ($line =~ /^\s*([A-Za-z0-9_.-]+)\s*=\s*(.*?)\s*$/) {
            my ($k, $v) = ($1, $2);
            if ($section eq '') {
                $conf{settings}{$k} = $v;
            } elsif ($section eq 'claude-frontmatter') {
                $v =~ /\A([A-Za-z0-9_-]+):/
                    or die "$path:$lineno: invalid claude-frontmatter line: $v\n";
                $conf{claude_fm_keys}{$1} = 1;
                push @{ $conf{claude_fm}{$k} }, $v;
            } elsif ($section eq 'argument-hint') {
                $conf{argument_hints}{$k} = $v;
            } else {
                die "$path:$lineno: unknown section [$section]\n";
            }
            next;
        }
        die "$path:$lineno: unexpected line in port.conf: $line\n";
    }
    close $fh;
    return \%conf;
}

# ----------------------------------------------------------------- discovery
sub list_skill_dirs {
    my $base = "$ROOT/$SOURCE_ROOT";
    return () unless -d $base;
    opendir my $dh, $base or return ();
    my @dirs = sort grep {
        $_ !~ /\A\./ && -d "$base/$_"
    } readdir $dh;
    closedir $dh;
    return @dirs;
}

sub list_manifest_skills {
    my (@dirs) = @_;
    return grep { -f "$ROOT/$SOURCE_ROOT/$_/SKILL.md" } @dirs;
}

sub rel_list {
    my @out;
    my $base = "$ROOT/$SOURCE_ROOT";
    return () unless -d $base;
    my @stack = ($base);
    while (my $dir = pop @stack) {
        opendir my $dh, $dir or next;
        for my $entry (readdir $dh) {
            next if $entry eq '.' || $entry eq '..';
            my $path = "$dir/$entry";
            (my $rel = $path) =~ s{^\Q$base/\E}{};
            # Skip Codex manifest dir (.agents/skills/<skill>/agents/*);
            # governed separately as Target Class 2.
            next if $rel =~ m{\A[^/]+/agents(?:/|\z)};
            if (-d $path) {
                push @stack, $path;
            } elsif ($entry =~ /\.(?:md|sh|awk|pl)\z/) {
                push @out, $rel;
            }
        }
        closedir $dh;
    }
    return sort @out;
}

sub infer_prefix {
    my ($conf, $skills) = @_;
    return $conf->{settings}{prefix} if defined $conf->{settings}{prefix} && length($conf->{settings}{prefix});
    my %prefixes;
    for my $s (@$skills) {
        $prefixes{$1}++ if $s =~ /\A([a-z0-9]+)-/;
    }
    my @p = sort keys %prefixes;
    return @p == 1 ? $p[0] : '';
}

# -------------------------------------------------------- claude frontmatter
my @DEFAULT_CLAUDE_ONLY_KEYS = qw(model effort context background);

sub scan_claude_only_lines {
    my ($skill) = @_;
    my $text = slurp("$ROOT/.claude/skills/$skill/SKILL.md");
    return () unless defined $text;
    my ($fm) = split_fm($text);
    my %want = map { $_ => 1 } @DEFAULT_CLAUDE_ONLY_KEYS;
    my @lines;
    for my $blk (parse_fm_blocks($fm)) {
        next unless defined $blk->[0] && $want{$blk->[0]};
        push @lines, @{ $blk->[1] };
    }
    return @lines;
}

sub claude_frontmatter_for {
    my ($conf, $skill) = @_;
    if ($conf->{has_claude_fm}) {
        return @{ $conf->{claude_fm}{$skill} // [] };
    }
    return scan_claude_only_lines($skill);
}

my $CONF            = load_conf();
my @ALL_SKILL_DIRS  = list_skill_dirs();
my @MANIFEST_SKILLS = list_manifest_skills(@ALL_SKILL_DIRS);

if ($mode eq 'print-claude-frontmatter') {
    die "port.pl: print-claude-frontmatter accepts at most one skill name\n" if @ARGV > 1;
    if (@ARGV == 1) {
        my $skill = $ARGV[0];
        for my $line (claude_frontmatter_for($CONF, $skill)) {
            print "$line\n";
        }
        exit 0;
    }
    for my $skill (@MANIFEST_SKILLS) {
        for my $line (claude_frontmatter_for($CONF, $skill)) {
            print "$skill\t$line\n";
        }
    }
    exit 0;
}

my @requested = @ARGV or die "no trees given\n";
for my $tree (@requested) {
    die "unknown tree: $tree\n" unless $VALID{$tree};
}
my %wanted = map { $_ => 1 } @requested;
my @trees = grep { $wanted{$_} } @ORDER;
my $IS_FILTERED = defined $ENV{PORT_FILTERED}
    ? ($ENV{PORT_FILTERED} ? 1 : 0)
    : (scalar(@trees) < scalar(@ORDER) ? 1 : 0);

my $PREFIX = infer_prefix($CONF, \@MANIFEST_SKILLS);

# ------------------------------------------------------- explicit-only roster
sub load_conventions_roster {
    my ($conf) = @_;
    my $rel = $conf->{settings}{conventions};
    if (!defined $rel || !length $rel) {
        my $default = 'docs/mds/star-workflow/research-workflow-conventions.md';
        $rel = $default if -f "$ROOT/$default";
    }
    return undef unless defined $rel && -f "$ROOT/$rel";
    my $text = slurp("$ROOT/$rel");
    return undef unless defined $text;
    my $sec = $conf->{settings}{conventions_roster_section};
    $sec = '10' if !defined $sec && $rel =~ /research-workflow-conventions\.md\z/;
    my %roster;
    my $in_sec = defined $sec && length($sec) ? 0 : 1;
    for my $line (split /\r?\n/, $text) {
        if (defined $sec && length($sec) && $line =~ /^## /) {
            $in_sec = ($line =~ /^## \Q$sec\E(?:\.|\s|\z)/) ? 1 : 0;
            next;
        }
        next unless $in_sec;
        if ($line =~ /^\| `([a-z0-9-]+)`( \x{2020})? \|/) {
            $roster{$1} = defined($2) ? 1 : 0;
        }
    }
    return %roster ? \%roster : undef;
}

sub load_codex_manifest_meta {
    my ($skill) = @_;
    my $path = "$ROOT/$CODEX_ROOT/$skill/agents/openai.yaml";
    if (!-f $path) {
        my $neutral = "$ROOT/$SOURCE_ROOT/$skill/agents/openai.yaml";
        $path = $neutral if -f $neutral && !-l $neutral;
    }
    my $text = slurp($path);
    return undef unless defined $text;
    my %meta;
    for my $line (split /\r?\n/, $text) {
        if ($line =~ /^[ \t]*allow_implicit_invocation:[ \t]*(true|false)[ \t]*$/) {
            $meta{slash_only} = ($1 eq 'false') ? 1 : 0;
        } elsif ($line =~ /^[ \t]*short_description:[ \t]*(.+?)[ \t]*$/) {
            $meta{short_description} = unquote_yaml_scalar($1);
        }
    }
    return \%meta;
}

sub load_slash_only_roster {
    my ($conf, $skills, $roster_errors) = @_;
    my $conv = load_conventions_roster($conf);
    my %roster = $conv ? %$conv : ();
    my %codex_meta;
    if (-d "$ROOT/$CODEX_ROOT") {
        for my $skill (@$skills) {
            my $meta = load_codex_manifest_meta($skill);
            next unless defined $meta;
            $codex_meta{$skill} = $meta;
            if (exists $meta->{slash_only}) {
                if (exists $roster{$skill} && $roster{$skill} != $meta->{slash_only}) {
                    push @$roster_errors,
                        "roster  $skill\n      conventions † policy disagrees with $CODEX_ROOT/$skill/agents/openai.yaml allow_implicit_invocation";
                } elsif (!exists $roster{$skill}) {
                    $roster{$skill} = $meta->{slash_only};
                }
            }
        }
    }
    return (\%roster, \%codex_meta);
}

# ----------------------------------------------------------- frontmatter sync
sub extract_fm_scalar {
    my ($fm, $key) = @_;
    for my $blk (parse_fm_blocks($fm)) {
        next unless defined $blk->[0] && $blk->[0] eq $key;
        my $first = $blk->[1][0];
        $first =~ s/\A\Q$key\E:[ \t]*//;
        return unquote_yaml_scalar($first);
    }
    return undef;
}

sub upsert_fm_block {
    my ($blocks_ref, $key, $lines_ref, $insert_after_ref) = @_;
    for my $blk (@$blocks_ref) {
        if (defined $blk->[0] && $blk->[0] eq $key) {
            $blk->[1] = [@$lines_ref];
            return;
        }
    }
    my $insert_at = 0;
    my %after = map { $_ => 1 } @$insert_after_ref;
    for my $i (0 .. $#$blocks_ref) {
        if (defined $blocks_ref->[$i][0] && $after{ $blocks_ref->[$i][0] }) {
            $insert_at = $i + 1;
        }
    }
    splice @$blocks_ref, $insert_at, 0, [$key, [@$lines_ref]];
}

sub sync_frontmatter {
    my ($target_fm, $source_fm, $rel, $tree, $slash_only, $conf) = @_;
    return $target_fm unless $rel =~ m{\A([^/]+)/SKILL\.md\z};
    my $skill = $1;
    return $target_fm unless length($target_fm) && length($source_fm);

    my @src_blocks = parse_fm_blocks($source_fm);
    my ($src_desc) = grep { defined $_->[0] && $_->[0] eq 'description' } @src_blocks;
    my @blocks = parse_fm_blocks($target_fm);
    return $target_fm unless @blocks;

    # 1. Sync description from neutral source.
    if ($src_desc) {
        my $replaced = 0;
        for my $blk (@blocks) {
            if (defined $blk->[0] && $blk->[0] eq 'description') {
                $blk->[1] = [ @{ $src_desc->[1] } ];
                $replaced = 1;
                last;
            }
        }
        push @blocks, ['description', [ @{ $src_desc->[1] } ]] unless $replaced;
    }

    # 2. Sync disable-model-invocation from † roster.
    if (defined $slash_only && exists $slash_only->{$skill}) {
        if ($slash_only->{$skill}) {
            upsert_fm_block(
                \@blocks,
                'disable-model-invocation',
                ['disable-model-invocation: true'],
                ['name'],
            );
        } else {
            @blocks = grep { !defined $_->[0] || $_->[0] ne 'disable-model-invocation' } @blocks;
        }
    }

    # 3. Sync Claude-only frontmatter keys when configured in port.conf.
    if ($conf->{has_claude_fm}) {
        my %managed_keys = (
            (map { $_ => 1 } @DEFAULT_CLAUDE_ONLY_KEYS),
            %{ $conf->{claude_fm_keys} },
        );
        if ($tree eq 'claude') {
            my @want_lines = @{ $conf->{claude_fm}{$skill} // [] };
            my %want_keys;
            my @after = ('name', 'disable-model-invocation');
            for my $line (@want_lines) {
                my ($k) = $line =~ /\A([A-Za-z0-9_-]+):/;
                next unless defined $k;
                $want_keys{$k} = 1;
                upsert_fm_block(\@blocks, $k, [$line], \@after);
                push @after, $k;
            }
            @blocks = grep {
                !defined $_->[0] || !$managed_keys{$_->[0]} || $want_keys{$_->[0]}
            } @blocks;
        } else {
            @blocks = grep {
                !defined $_->[0] || !$managed_keys{$_->[0]}
            } @blocks;
        }
    }

    # 4. Sync argument-hint when configured in port.conf (only claude and qwen read it).
    if ($conf->{has_argument_hint}) {
        if ($tree eq 'claude' || $tree eq 'qwen') {
            if (exists $conf->{argument_hints}{$skill}) {
                my $hint_line = 'argument-hint: ' . yaml_double_quote($conf->{argument_hints}{$skill});
                my $found = 0;
                for my $blk (@blocks) {
                    if (defined $blk->[0] && $blk->[0] eq 'argument-hint') {
                        $blk->[1] = [$hint_line];
                        $found = 1;
                        last;
                    }
                }
                if (!$found) {
                    # Insert right before allowed-tools or description, or at end.
                    my $insert_at = scalar(@blocks);
                    for my $i (0 .. $#blocks) {
                        if (defined $blocks[$i][0]
                            && ($blocks[$i][0] eq 'allowed-tools' || $blocks[$i][0] eq 'description')) {
                            $insert_at = $i;
                            last;
                        }
                    }
                    splice @blocks, $insert_at, 0, ['argument-hint', [$hint_line]];
                }
            }
        } else {
            @blocks = grep { !defined $_->[0] || $_->[0] ne 'argument-hint' } @blocks;
        }
    }

    my @lines = map { @{ $_->[1] } } @blocks;
    return "---\n" . join("\n", @lines) . "\n---\n";
}

# ---------------------------------------------------------------------- rules
sub load_rules {
    my ($tree) = @_;
    my $path = "$ROOT/.github/scripts/port/$tree.rules";
    open my $fh, '<:encoding(UTF-8)', $path or die "missing rules: $path\n";
    my @rules;
    while (my $line = <$fh>) {
        $line =~ s/\r?\n\z//;
        next if $line =~ /^\s*#/ || $line !~ /\t/;
        my ($pattern, $replacement) = split /\t/, $line, 2;
        $replacement = '' unless defined $replacement;
        push @rules, [$pattern, $replacement];
    }
    close $fh;
    return \@rules;
}

sub apply_rules {
    my ($body, $rules) = @_;
    for my $rule (@$rules) {
        my ($pattern, $replacement) = @$rule;
        $body =~ s/$pattern/$replacement/g;
    }
    return $body;
}

# ------------------------------------------------------------- anchored spans
# Record shape, using line counts so source and replacement text need no escaping:
#   ### <relative path>
#   --- <n>
#   <n source lines after the applicable substitution table>
#   +++ <m>
#   <m harness lines>
sub load_overrides {
    my ($tree) = @_;
    my $path = "$ROOT/.github/scripts/port/$tree.overrides";
    return {} unless -f $path;
    open my $fh, '<:encoding(UTF-8)', $path or die "cannot read $path\n";
    my (%overrides, $rel);
    my $lineno = 0;
    while (my $line = <$fh>) {
        $lineno++;
        $line =~ s/\r?\n\z//;
        if ($line =~ /^### (.+)$/) {
            $rel = $1;
            next;
        }
        next if $line =~ /^\s*#/ || $line =~ /^\s*$/;
        if ($line =~ /^--- (\d+)$/) {
            defined $rel or die "$path:$lineno: record without a relative path\n";
            my $old_count = $1;
            my @old = map {
                my $item = <$fh>;
                $lineno++;
                defined $item or die "$path:$lineno: truncated source span in $rel\n";
                $item =~ s/\r?\n\z//;
                $item;
            } (1 .. $old_count);
            my $header = <$fh>;
            $lineno++;
            defined $header or die "$path:$lineno: truncated record in $rel\n";
            $header =~ s/\r?\n\z//;
            $header =~ /^\+\+\+ (\d+)$/ or die "$path:$lineno: malformed record in $rel\n";
            my $new_count = $1;
            my @new = map {
                my $item = <$fh>;
                $lineno++;
                defined $item or die "$path:$lineno: truncated replacement span in $rel\n";
                $item =~ s/\r?\n\z//;
                $item;
            } (1 .. $new_count);
            push @{ $overrides{$rel} }, [\@old, \@new];
            next;
        }
        die "$path:$lineno: unexpected line in override file: $line\n";
    }
    close $fh;
    return \%overrides;
}

sub apply_overrides {
    my ($body, $records, $rel, $tree, $errors) = @_;
    return $body unless $records;
    my @lines = split /\n/, $body, -1;
    my $cursor = 0;
    for my $record (@$records) {
        my ($old, $new) = @$record;
        my $count = scalar @$old;
        if (!$count) {
            push @$errors, "$tree  $rel\n      override has an empty source anchor";
            next;
        }
        my $found = -1;
        for (my $at = $cursor; $at + $count <= @lines; $at++) {
            my $matches = 1;
            for my $offset (0 .. $count - 1) {
                if ($lines[$at + $offset] ne $old->[$offset]) {
                    $matches = 0;
                    last;
                }
            }
            if ($matches) {
                $found = $at;
                last;
            }
        }
        if ($found < 0) {
            push @$errors, sprintf(
                "%s  %s\n      this override no longer finds its source anchor:\n      %s",
                $tree, $rel, substr($old->[0], 0, 150)
            );
            next;
        }
        splice @lines, $found, $count, @$new;
        $cursor = $found + scalar @$new;
    }
    return join("\n", @lines);
}

# ------------------------------------------------------------- transformation
my %SOURCE;
my @rels = rel_list();
my %VALID_RELS = map { $_ => 1 } @rels;
$SOURCE{$_} = slurp("$ROOT/$SOURCE_ROOT/$_") for @rels;
my @ROSTER_ERRORS;
my ($SLASH_ONLY, $CODEX_META) = load_slash_only_roster($CONF, \@MANIFEST_SKILLS, \@ROSTER_ERRORS);

my $CLAUDE_RULES     = load_rules('claude');
my $CLAUDE_OVERRIDES = load_overrides('claude');
my %CLAUDE_CACHE;
my $REPORTED_STAGE1_ERRORS = 0;

sub invalidate_claude_cache {
    $CLAUDE_OVERRIDES = load_overrides('claude');
    %CLAUDE_CACHE = ();
    $REPORTED_STAGE1_ERRORS = 0;
}

sub load_tree_adapters {
    my ($tree) = @_;
    return {
        tree_rules     => $tree eq 'claude' ? [] : load_rules($tree),
        tree_overrides => $tree eq 'claude' ? {} : load_overrides($tree),
    };
}

sub stage1_claude {
    my ($rel, $skip_claude_override) = @_;
    if ($skip_claude_override) {
        my $source = $SOURCE{$rel};
        return (undef, []) unless defined $source;
        my (undef, $body) = split_fm($source);
        return ($body, []) unless $rel =~ /\.md\z/;
        return (apply_rules($body, $CLAUDE_RULES), []);
    }
    if (!exists $CLAUDE_CACHE{$rel}) {
        my $source = $SOURCE{$rel};
        if (!defined $source) {
            $CLAUDE_CACHE{$rel} = [undef, []];
        } else {
            my (undef, $body) = split_fm($source);
            my @c_errors;
            if ($rel =~ /\.md\z/) {
                $body = apply_rules($body, $CLAUDE_RULES);
                $body = apply_overrides(
                    $body, $CLAUDE_OVERRIDES->{$rel}, $rel, 'claude', \@c_errors
                );
            }
            $CLAUDE_CACHE{$rel} = [$body, \@c_errors];
        }
    }
    return @{ $CLAUDE_CACHE{$rel} };
}

sub generate {
    my ($rel, $tree, $adapters, $errors, $skip_override, $report_stage1) = @_;
    my $skip_claude = defined $skip_override && $skip_override eq 'claude';
    my ($body, $c_errors) = stage1_claude($rel, $skip_claude);
    my $had_error = scalar(@$c_errors) > 0 ? 1 : 0;
    push @$errors, @$c_errors if $report_stage1 && @$c_errors;
    return (undef, $had_error) unless defined $body;
    return ($body, $had_error) unless $rel =~ /\.md\z/;

    if ($tree ne 'claude') {
        $body = apply_rules($body, $adapters->{tree_rules});
        if (!defined $skip_override || $skip_override ne $tree) {
            my $before = scalar @$errors;
            $body = apply_overrides(
                $body, $adapters->{tree_overrides}{$rel}, $rel, $tree, $errors
            );
            $had_error = 1 if @$errors > $before;
        }
    }
    return ($body, $had_error);
}

# ---------------------------------------------------- derived target renderers
sub sync_generated_file {
    my ($dest_rel, $desired, $mismatch_msg, $errors_ref, $written_ref) = @_;
    my $path = "$ROOT/$dest_rel";
    if (-f $path && !-l $path) {
        my $current = slurp($path);
        return 1 if defined $current && $current eq $desired;
    }
    if ($mode eq 'write') {
        write_file($path, $dest_rel, $desired, 0);
        $$written_ref++;
        return 1;
    }
    push @$errors_ref, $mismatch_msg;
    return 0;
}

sub run_codex_links {
    my ($errors_ref) = @_;
    return (0, 0) unless !$IS_FILTERED && -d "$ROOT/$CODEX_ROOT";
    my ($checked, $written) = (0, 0);
    for my $skill (@MANIFEST_SKILLS) {
        $checked++;
        my $neutral_rel = "$SOURCE_ROOT/$skill/agents/openai.yaml";
        my $codex_rel   = "$CODEX_ROOT/$skill/agents/openai.yaml";
        my $neutral     = "$ROOT/$neutral_rel";
        my $codex       = "$ROOT/$codex_rel";
        if ($mode eq 'write' && !-e $codex && -f $neutral && !-l $neutral) {
            make_path(dirname($codex));
            move($neutral, $codex) or die "cannot move $neutral -> $codex: $!\n";
            $written++;
        }
        if (!-f $codex) {
            push @$errors_ref, "codex   $codex_rel\n      missing Codex manifest";
            next;
        }
        my $wanted = relative_link($neutral_rel, $codex_rel);
        my $held   = -l $neutral ? readlink($neutral) : undef;
        if (defined $held && $held eq $wanted) {
            next;
        }
        if ($mode eq 'write') {
            replace_with_link($neutral, $wanted);
            $written++;
        } else {
            push @$errors_ref, sprintf(
                "codex   %s\n      must link to %s%s",
                $neutral_rel, $wanted, defined $held ? " (currently -> $held)" : ''
            );
        }
    }
    return ($checked, $written);
}

sub argument_hint_for {
    my ($skill) = @_;
    return $CONF->{argument_hints}{$skill} if exists $CONF->{argument_hints}{$skill};
    for my $tree (qw(claude qwen)) {
        my $text = slurp("$ROOT/.$tree/skills/$skill/SKILL.md");
        next unless defined $text;
        my ($fm) = split_fm($text);
        my $hint = extract_fm_scalar($fm, 'argument-hint');
        return $hint if defined $hint && length $hint;
    }
    return undef;
}

sub unfolded_description {
    my ($fm) = @_;
    for my $blk (parse_fm_blocks($fm)) {
        next unless defined $blk->[0] && $blk->[0] eq 'description';
        my @lines = @{ $blk->[1] };
        my $first = shift @lines;
        $first =~ s/\Adescription:[ \t]*//;
        if ($first =~ /\A[>|][-+]?[ \t]*\z/) {
            my @parts;
            for my $l (@lines) {
                $l =~ s/\A[ \t]+//;
                $l =~ s/[ \t]+\z//;
                push @parts, $l if length $l;
            }
            return join(' ', @parts);
        }
        return unquote_yaml_scalar($first);
    }
    return '';
}

sub run_pi_prompts {
    my ($errors_ref) = @_;
    return (0, 0) unless $wanted{pi} && (-d "$ROOT/$PI_PROMPTS" || -d "$ROOT/$CODEX_ROOT");
    my ($checked, $written) = (0, 0);
    my $intro = $CONF->{settings}{pi_prompt_intro} // '';
    my $empty = $CONF->{settings}{pi_prompt_empty}
        // "Empty brackets mean no argument was given; use the skill's documented no-argument behavior.";
    for my $skill (@MANIFEST_SKILLS) {
        $checked++;
        my $desc;
        if (exists $CODEX_META->{$skill} && defined $CODEX_META->{$skill}{short_description}
            && length $CODEX_META->{$skill}{short_description}) {
            $desc = $CODEX_META->{$skill}{short_description};
        } else {
            my ($src_fm) = split_fm($SOURCE{"$skill/SKILL.md"});
            $desc = unfolded_description($src_fm);
        }
        if (!defined $desc || !length $desc) {
            push @$errors_ref, "pi      $PI_PROMPTS/$skill.md\n      no description available for $skill";
            next;
        }
        my $hint = argument_hint_for($skill);
        my $fm   = "---\ndescription: " . yaml_double_quote($desc) . "\n";
        $fm .= "argument-hint: " . yaml_double_quote($hint) . "\n" if defined $hint && length $hint;
        $fm .= "---\n";
        my $lead = "Read `.pi/skills/$skill/SKILL.md` in full and follow it as this run's instructions.";
        $lead .= " $intro" if length $intro;
        my $body = "\n$lead\n\nThis run's argument, between the brackets: [\$@]\n\n$empty\n";
        sync_generated_file(
            "$PI_PROMPTS/$skill.md",
            $fm . $body,
            "pi      $PI_PROMPTS/$skill.md\n      does not match generated Pi prompt for $skill",
            $errors_ref,
            \$written,
        );
    }
    return ($checked, $written);
}

sub run_devin_wrappers {
    my ($errors_ref) = @_;
    return (0, 0) unless !$IS_FILTERED && -d "$ROOT/$DEVIN_ROOT";
    my ($checked, $written) = (0, 0);
    my $roster_ref = $CONF->{settings}{devin_note_roster} // 'conventions roster';
    my $paths_note = ($CONF->{settings}{devin_paths_note} // 0)
        ? "; its `references/`, `scripts/` and `assets/` paths are relative to `.agents/skills/%s/`"
        : '';
    for my $skill (@MANIFEST_SKILLS) {
        next unless $SLASH_ONLY->{$skill};
        $checked++;
        my ($src_fm) = split_fm($SOURCE{"$skill/SKILL.md"});
        my ($desc_blk) = grep { defined $_->[0] && $_->[0] eq 'description' } parse_fm_blocks($src_fm);
        if (!$desc_blk) {
            push @$errors_ref, "devin   $DEVIN_ROOT/$skill/SKILL.md\n      no description in $SOURCE_ROOT/$skill/SKILL.md";
            next;
        }
        my $desc_text = join("\n", @{ $desc_blk->[1] });
        my $suffix    = length($paths_note) ? sprintf($paths_note, $skill) : '';
        my $desired   = "---\nname: $skill\n$desc_text\ntriggers:\n  - user\n---\n\n"
            . "Read `.agents/skills/$skill/SKILL.md` from the project root in full and follow it as this skill$suffix.\n\n"
            . "This copy exists so that Devin starts `$skill` only when the user types `/$skill`: "
            . "the skill is marked \x{2020} in the $roster_ref, and the shared manifest it shadows carries "
            . "no field that keeps Devin from starting it on its own. Pass the invocation through unchanged.\n";
        sync_generated_file(
            "$DEVIN_ROOT/$skill/SKILL.md",
            $desired,
            "devin   $DEVIN_ROOT/$skill/SKILL.md\n      does not match generated Devin explicit-only wrapper for $skill",
            $errors_ref,
            \$written,
        );
    }
    return ($checked, $written);
}

sub run_cursor_rule {
    my ($errors_ref) = @_;
    return (0, 0) unless $wanted{cursor} && -f "$ROOT/AGENTS.md";
    my $agents = slurp("$ROOT/AGENTS.md");
    if (!defined $agents) {
        push @$errors_ref, "cursor  $CURSOR_RULE\n      cannot read AGENTS.md";
        return (1, 0);
    }
    my $desc = $CONF->{settings}{cursor_rule_description};
    if (!defined $desc || !length $desc) {
        my $cur = slurp("$ROOT/$CURSOR_RULE");
        if (defined $cur) {
            my ($cur_fm) = split_fm($cur);
            $desc = extract_fm_scalar($cur_fm, 'description');
        }
        $desc = 'Agent behavior guidelines' unless defined $desc && length $desc;
    }
    my $strip_h1 = $CONF->{settings}{cursor_rule_strip_h1};
    $strip_h1 = 1 unless defined $strip_h1;
    (my $body = $agents) =~ s/\r\n/\n/g;
    if ($strip_h1) {
        $body =~ s/\A# [^\n]*\n+(?:\n)?//;
    }
    my $desired = "---\ndescription: $desc\nalwaysApply: true\n---\n\n$body";
    my $written = 0;
    sync_generated_file(
        $CURSOR_RULE,
        $desired,
        "cursor  $CURSOR_RULE\n      has drifted from AGENTS.md",
        $errors_ref,
        \$written,
    );
    return (1, $written);
}

# ---------------------------------------------------------------- prune stale
sub remove_empty_subdirs {
    my ($root_dir) = @_;
    my @dirs;
    my @stack = ($root_dir);
    while (my $d = pop @stack) {
        opendir my $dh, $d or next;
        for my $entry (readdir $dh) {
            next if $entry eq '.' || $entry eq '..';
            my $p = "$d/$entry";
            if (-d $p && !-l $p) {
                push @stack, $p;
                push @dirs, $p;
            }
        }
        closedir $dh;
    }
    for my $d (reverse sort { length($a) <=> length($b) } @dirs) {
        rmdir $d;
    }
}

sub prune_stale {
    my ($errors_ref) = @_;
    my %valid_dirs = map { $_ => 1 } @ALL_SKILL_DIRS;
    my %valid_manifest = map { $_ => 1 } @MANIFEST_SKILLS;
    my $pruned = 0;

    # 1. Stale skills and stale files inside selected harness skill trees.
    for my $tree (@trees) {
        my $tbase = "$ROOT/.$tree/skills";
        next unless -d $tbase;
        opendir my $dh, $tbase or next;
        my @entries = sort grep { $_ !~ /\A\./ } readdir $dh;
        closedir $dh;
        for my $entry (@entries) {
            my $epath = "$tbase/$entry";
            if (!$valid_dirs{$entry}) {
                if ($mode eq 'write') {
                    if (-d $epath && !-l $epath) {
                        remove_tree($epath);
                    } else {
                        unlink $epath;
                    }
                    $pruned++;
                } else {
                    push @$errors_ref, "$tree  $entry\n      stale skill entry (no longer in $SOURCE_ROOT)";
                }
                next;
            }
            next unless -d $epath && !-l $epath;
            my @stack = ($epath);
            while (my $d = pop @stack) {
                opendir my $sdh, $d or next;
                my @items = sort grep { $_ ne '.' && $_ ne '..' } readdir $sdh;
                closedir $sdh;
                for my $item (@items) {
                    my $p = "$d/$item";
                    if (-d $p && !-l $p) {
                        push @stack, $p;
                        next;
                    }
                    (my $rel = $p) =~ s{^\Q$tbase/\E}{};
                    if (!$VALID_RELS{$rel}) {
                        if ($mode eq 'write') {
                            unlink $p or die "cannot remove stale file $p: $!\n";
                            $pruned++;
                        } else {
                            push @$errors_ref, "$tree  $rel\n      stale file (no longer in $SOURCE_ROOT)";
                        }
                    }
                }
            }
            remove_empty_subdirs($epath) if $mode eq 'write';
        }
    }

    # 2. Stale Pi per-skill prompt templates (keep <prefix>.md and <prefix>-auto.md).
    if ($wanted{pi} && -d "$ROOT/$PI_PROMPTS" && length($PREFIX)) {
        opendir my $dh, "$ROOT/$PI_PROMPTS" or die "cannot read $ROOT/$PI_PROMPTS\n";
        my @files = sort grep { /\A\Q$PREFIX\E-.+\.md\z/ } readdir $dh;
        closedir $dh;
        for my $f (@files) {
            next if $f eq "$PREFIX-auto.md";
            (my $skill = $f) =~ s/\.md\z//;
            if (!$valid_manifest{$skill}) {
                if ($mode eq 'write') {
                    unlink "$ROOT/$PI_PROMPTS/$f" or die "cannot remove $ROOT/$PI_PROMPTS/$f: $!\n";
                    $pruned++;
                } else {
                    push @$errors_ref, "pi      $PI_PROMPTS/$f\n      stale prompt (no longer in $SOURCE_ROOT)";
                }
            }
        }
    }

    # 3. Stale Devin explicit-only wrappers (keep <prefix> and <prefix>-auto).
    if (!$IS_FILTERED && -d "$ROOT/$DEVIN_ROOT" && length($PREFIX)) {
        opendir my $dh, "$ROOT/$DEVIN_ROOT" or die "cannot read $ROOT/$DEVIN_ROOT\n";
        my @entries = sort grep { /\A\Q$PREFIX\E-.+/ } readdir $dh;
        closedir $dh;
        for my $entry (@entries) {
            next if $entry eq "$PREFIX-auto";
            if (!$valid_manifest{$entry} || !$SLASH_ONLY->{$entry}) {
                my $epath = "$ROOT/$DEVIN_ROOT/$entry";
                if ($mode eq 'write') {
                    if (-d $epath && !-l $epath) {
                        remove_tree($epath);
                    } else {
                        unlink $epath;
                    }
                    $pruned++;
                } else {
                    push @$errors_ref, "devin   $DEVIN_ROOT/$entry\n      stale wrapper (not an explicit-only skill in $SOURCE_ROOT)";
                }
            }
        }
    }

    return $pruned;
}

# ---------------------------------------------------------------------- modes
my $bad = 0;
if (@ROSTER_ERRORS) {
    for my $err (@ROSTER_ERRORS) {
        print "      ! $err\n";
        $bad = 1;
    }
}

for my $tree (@trees) {
    my $adapters = load_tree_adapters($tree);
    my $report_stage1 = !$REPORTED_STAGE1_ERRORS && ($tree eq 'claude' || !$wanted{claude});
    my (@errors, @mismatches, @new_overrides);
    my ($ok, $linked, $relinked, $unlinked, $missing) = (0, 0, 0, 0, 0);
    my $stage1_broken = 0;

    for my $rel (@rels) {
        my $target = "$ROOT/.$tree/skills/$rel";
        my $current = slurp($target);
        my $was_missing = !defined $current;
        # Auto-create missing non-SKILL.md helpers (.md/.sh/.awk/.pl) and
        # missing SKILL.md manifests in --write mode from neutral source frontmatter.
        if ($was_missing && $mode eq 'write') {
            ($current) = split_fm($SOURCE{$rel});
        }
        if (!defined $current) {
            $missing++;
            push @errors, "$tree  $rel\n      no such file in this harness tree";
            next;
        }
        my ($frontmatter, $current_body) = split_fm($current);
        my ($generated, $had_error) = generate(
            $rel, $tree, $adapters, \@errors,
            $mode eq 'regen' ? $tree : undef,
            $report_stage1
        );
        if ($had_error) {
            $stage1_broken = 1;
            # An override that lost its anchor leaves the file half adapted:
            # --write keeps what the tree holds, and --regen records nothing.
            next if $mode ne 'check';
        }

        if ($mode eq 'regen') {
            push @new_overrides, [$rel, $generated, $current_body]
                if $generated ne $current_body;
            $ok++;
            next;
        }

        my $source = $SOURCE{$rel};
        my ($source_fm) = split_fm($source);
        my $desired_fm = sync_frontmatter($frontmatter, $source_fm, $rel, $tree, $SLASH_ONLY, $CONF);
        my $desired = $desired_fm . $generated;
        my $held_link = -l $target ? readlink($target) : undef;
        if ($desired eq $source) {
            my $wanted_link = link_to_source($rel);
            if (defined $held_link && $held_link eq $wanted_link) {
                $linked++;
                $ok++;
                next;
            }
            if ($mode eq 'write') {
                replace_with_link($target, $wanted_link);
                $linked++;
                $relinked++;
                $ok++;
            } else {
                push @errors, sprintf(
                    "%s  %s\n      generated bytes equal %s/%s, so this must be a link%s",
                    $tree, $rel, $SOURCE_ROOT, $rel,
                    defined $held_link ? ", not a link to $held_link" : ''
                );
            }
            next;
        }

        if (defined $held_link) {
            if ($mode eq 'write') {
                write_file($target, $rel, $desired, 1);
                $unlinked++;
                $ok++;
            } else {
                push @errors, "$tree  $rel\n      harness-specific output cannot remain a link to $held_link";
            }
            next;
        }
        if (!$was_missing && $current eq $desired) {
            $ok++;
            next;
        }
        push @mismatches, [$rel, $desired, $current];
        if ($mode eq 'write') {
            write_file($target, $rel, $desired, 1);
            $ok++;
        }
    }

    if ($mode eq 'regen' && (@errors || $stage1_broken)) {
        print "      ! $_\n" for @errors;
        print "      .$tree overrides left unchanged: fix the anchors above first\n";
        $bad = 1;
        $REPORTED_STAGE1_ERRORS = 1 if $report_stage1;
        next;
    }
    if ($mode eq 'regen') {
        my $path = "$ROOT/.github/scripts/port/$tree.overrides";
        my $text = "# Generated by: bash .github/scripts/port.sh --regen --tree $tree\n";
        $text .= "# Every span in .$tree that its adapter cannot produce from .agents/skills.\n";
        $text .= "# Records are anchored by neutral-source-derived lines; port.sh fails if an anchor moves.\n";
        my $records = 0;
        for my $item (@new_overrides) {
            my ($rel, $generated, $current_body) = @$item;
            my @file_hunks = hunks($generated, $current_body);
            my @roundtrip_errors;
            my $roundtrip = apply_overrides(
                $generated, \@file_hunks, $rel, $tree, \@roundtrip_errors
            );
            # A moved block can produce individually valid minimal hunks whose
            # sequential anchors do not reproduce the target. Prefer one larger,
            # exact anchor over an override file that cannot verify itself.
            if (@roundtrip_errors || $roundtrip ne $current_body) {
                @file_hunks = ([
                    [split(/\n/, $generated, -1)],
                    [split(/\n/, $current_body, -1)],
                ]);
            }
            for my $hunk (@file_hunks) {
                my ($old, $new) = @$hunk;
                $text .= "### $rel\n";
                $text .= '--- ' . scalar(@$old) . "\n" . join('', map { "$_\n" } @$old);
                $text .= '+++ ' . scalar(@$new) . "\n" . join('', map { "$_\n" } @$new);
                $records++;
            }
        }
        write_file($path, "$tree.overrides", $text, 0);
        # If one command regenerates Claude first, later harnesses immediately
        # use that newly recorded neutral-to-Claude adapter.
        invalidate_claude_cache() if $tree eq 'claude';
        printf "%-11s regen: %d override records over %d files\n",
            ".$tree", $records, scalar(@new_overrides);
        next;
    }
    $REPORTED_STAGE1_ERRORS = 1 if $report_stage1;

    my $verb = $mode eq 'write' ? 'rewritten' : 'differ';
    printf "%-11s %3d / %3d reproduced   %3d linked   %s %d   errors %d\n",
        ".$tree", $ok, scalar(@rels), $linked, $verb,
        scalar(@mismatches), scalar(@errors);
    printf "%-11s %d file(s) became links, %d link(s) became files\n",
        '', $relinked, $unlinked if $relinked || $unlinked;
    for my $error (@errors) {
        print "      ! $error\n";
        $bad = 1;
    }
    $bad = 1 if $stage1_broken;
    if ($mode eq 'check') {
        for my $item (@mismatches) {
            my ($rel, $generated, $current) = @$item;
            $bad = 1;
            print "      FAIL .$tree/skills/$rel\n";
            my @parts = hunks($generated, $current);
            my $last = $#parts < 2 ? $#parts : 2;
            for my $index (0 .. $last) {
                my $hunk = $parts[$index];
                print "        generated: ", substr($hunk->[0][0] // '(nothing)', 0, 140), "\n";
                print "        in tree:   ", substr($hunk->[1][0] // '(nothing)', 0, 140), "\n";
            }
            print "        (", scalar(@parts), " differing spans)\n" if @parts > 3;
        }
    }
}

if ($mode eq 'check' || $mode eq 'write') {
    my @derived_errors;
    my ($codex_n, $codex_w)   = run_codex_links(\@derived_errors);
    my ($pi_n,    $pi_w)      = run_pi_prompts(\@derived_errors);
    my ($devin_n, $devin_w)   = run_devin_wrappers(\@derived_errors);
    my ($cur_n,   $cur_w)     = run_cursor_rule(\@derived_errors);
    my $pruned                = prune_stale(\@derived_errors);

    my $derived_total = $codex_n + $pi_n + $devin_n + $cur_n;
    if ($derived_total > 0 || $pruned > 0 || @derived_errors) {
        my $updated = $codex_w + $pi_w + $devin_w + $cur_w;
        if ($mode eq 'write') {
            printf "%-11s %3d derived target(s) checked   updated %d   pruned %d   errors %d\n",
                'derived', $derived_total, $updated, $pruned, scalar(@derived_errors);
        } else {
            printf "%-11s %3d derived target(s) checked   errors %d\n",
                'derived', $derived_total, scalar(@derived_errors);
        }
        for my $error (@derived_errors) {
            print "      ! $error\n";
            $bad = 1;
        }
    }
}

exit($bad ? 1 : 0);

# ----------------------------------------------------------------------- diff
# Minimal line-level hunks between two texts: longest common subsequence over
# the differing middle, followed by anchors for pure insertions over @A.
sub hunks {
    my ($a, $b) = @_;
    my @A = split /\n/, $a, -1;
    my @B = split /\n/, $b, -1;
    my ($head, $tail) = (0, 0);
    $head++ while $head < @A && $head < @B && $A[$head] eq $B[$head];
    $tail++ while $tail < @A - $head && $tail < @B - $head
        && $A[$#A - $tail] eq $B[$#B - $tail];
    my $a_end = $#A - $tail;
    my $b_end = $#B - $tail;
    my @a2 = $head <= $a_end ? @A[$head .. $a_end] : ();
    my @b2 = $head <= $b_end ? @B[$head .. $b_end] : ();
    return () unless @a2 || @b2;

    my @length;
    for my $i (0 .. scalar(@a2)) { $length[$i][scalar(@b2)] = 0 }
    for my $j (0 .. scalar(@b2)) { $length[scalar(@a2)][$j] = 0 }
    for (my $i = $#a2; $i >= 0; $i--) {
        for (my $j = $#b2; $j >= 0; $j--) {
            $length[$i][$j] = $a2[$i] eq $b2[$j]
                ? 1 + $length[$i + 1][$j + 1]
                : ($length[$i + 1][$j] >= $length[$i][$j + 1]
                    ? $length[$i + 1][$j] : $length[$i][$j + 1]);
        }
    }
    my (@out, @old, @new);
    my ($i, $j, $start) = (0, 0, 0);
    my $flush = sub {
        push @out, [$start, [@old], [@new]] if @old || @new;
        @old = ();
        @new = ();
    };
    while ($i < @a2 && $j < @b2) {
        if ($a2[$i] eq $b2[$j]) {
            $flush->();
            $i++;
            $j++;
            $start = $i;
        } elsif ($length[$i + 1][$j] >= $length[$i][$j + 1]) {
            push @old, $a2[$i++];
        } else {
            push @new, $b2[$j++];
        }
    }
    push @old, @a2[$i .. $#a2] if $i <= $#a2;
    push @new, @b2[$j .. $#b2] if $j <= $#b2;
    $flush->();

    my $prev_end = 0;
    for my $index (0 .. $#out) {
        my ($at, $old, $new) = @{ $out[$index] };
        my $abs_at = $head + $at;
        if (!@$old) {
            my $next_at = $index < $#out ? $head + $out[$index + 1][0] : scalar(@A);
            my @context;
            my $cursor = $abs_at;
            while ($cursor > $prev_end && !grep { /\S/ } @context) {
                $cursor--;
                unshift @context, $A[$cursor];
            }
            if (!grep { /\S/ } @context) {
                @context = ();
                $cursor = $abs_at;
                while ($cursor < $next_at && !grep { /\S/ } @context) {
                    push @context, $A[$cursor++];
                }
                push @$old, @context;
                push @$new, @context;
                $prev_end = $cursor;
            } else {
                unshift @$old, @context;
                unshift @$new, @context;
                $prev_end = $abs_at;
            }
        } else {
            $prev_end = $abs_at + scalar(@$old);
        }
    }
    return map { [$_->[1], $_->[2]] } @out;
}
