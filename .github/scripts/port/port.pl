#!/usr/bin/env perl
# Port the neutral skill source under .agents/skills into six harness trees.
#
#   port.pl check|write|regen TREE [TREE ...]
#
# A Markdown body is adapted in two stages.  The Claude rules and overrides turn
# the neutral source into Claude wording (cached once per run); another harness
# then applies its own existing Claude-to-harness rules and overrides.  Shared
# SKILL.md frontmatter (`description:` from .agents and `disable-model-invocation:`
# from conventions §10) is synced while harness-owned keys (`allowed-tools`,
# `context`, `model`, `effort`, `argument-hint`) stay preserved.  Shell helpers
# are copied without prose substitutions.
use strict;
use warnings;
use utf8;
use File::Basename qw(dirname);
use File::Path qw(make_path);

binmode(STDOUT, ':encoding(UTF-8)');
binmode(STDERR, ':encoding(UTF-8)');

my $ROOT = $ENV{PORT_ROOT} or die "PORT_ROOT unset\n";
my $mode = shift // 'check';
my @requested = @ARGV or die "no trees given\n";
my @ORDER = qw(claude cursor dsh kimi-code pi qwen);
my %VALID = map { $_ => 1 } @ORDER;
die "unknown mode: $mode\n" unless $mode =~ /\A(?:check|write|regen)\z/;
for my $tree (@requested) {
    die "unknown tree: $tree\n" unless $VALID{$tree};
}
my %wanted = map { $_ => 1 } @requested;
my @trees = grep { $wanted{$_} } @ORDER;
my $SOURCE_ROOT = '.agents/skills';

# ---------------------------------------------------------------- file helpers
sub slurp {
    my ($path) = @_;
    open my $fh, '<:encoding(UTF-8)', $path or return undef;
    local $/;
    my $text = <$fh>;
    close $fh;
    return $text;
}

sub split_fm {
    my ($text) = @_;
    return ('', $text) unless $text =~ /\A---\n/;
    my $at = index($text, "\n---\n", 4);
    return ('', $text) if $at < 0;
    return (substr($text, 0, $at + 5), substr($text, $at + 5));
}

sub load_slash_only_roster {
    my $path = "$ROOT/docs/mds/star-workflow/research-workflow-conventions.md";
    return undef unless -f $path;
    my $text = slurp($path);
    return undef unless defined $text;
    my %roster;
    my $in_sec10 = 0;
    for my $line (split /\n/, $text) {
        if ($line =~ /^## /) {
            $in_sec10 = ($line =~ /^## 10\./) ? 1 : 0;
            next;
        }
        next unless $in_sec10;
        if ($line =~ /^\| `([a-z0-9-]+)`( \x{2020})? \|/) {
            $roster{$1} = defined($2) ? 1 : 0;
        }
    }
    return %roster ? \%roster : undef;
}

sub parse_fm_blocks {
    my ($fm) = @_;
    return () unless defined $fm && length($fm) >= 9 && $fm =~ /\A---\n/ && $fm =~ /\n---\n\z/;
    my $inner = substr($fm, 4, length($fm) - 9);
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

sub sync_frontmatter {
    my ($target_fm, $source_fm, $rel, $slash_only) = @_;
    return $target_fm unless $rel =~ m{\A([^/]+)/SKILL\.md\z};
    my $skill = $1;
    return $target_fm unless length($target_fm) && length($source_fm);

    my @src_blocks = parse_fm_blocks($source_fm);
    my ($src_desc) = grep { defined $_->[0] && $_->[0] eq 'description' } @src_blocks;
    my @blocks = parse_fm_blocks($target_fm);
    return $target_fm unless @blocks;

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

    if (defined $slash_only && exists $slash_only->{$skill}) {
        if ($slash_only->{$skill}) {
            my $found = 0;
            for my $blk (@blocks) {
                if (defined $blk->[0] && $blk->[0] eq 'disable-model-invocation') {
                    $blk->[1] = ['disable-model-invocation: true'];
                    $found = 1;
                    last;
                }
            }
            if (!$found) {
                my $insert_at = 0;
                for my $i (0 .. $#blocks) {
                    if (defined $blocks[$i][0] && $blocks[$i][0] eq 'name') {
                        $insert_at = $i + 1;
                        last;
                    }
                }
                splice @blocks, $insert_at, 0,
                    ['disable-model-invocation', ['disable-model-invocation: true']];
            }
        } else {
            @blocks = grep { !defined $_->[0] || $_->[0] ne 'disable-model-invocation' } @blocks;
        }
    }

    my @lines = map { @{ $_->[1] } } @blocks;
    return "---\n" . join("\n", @lines) . "\n---\n";
}

sub write_file {
    my ($path, $rel, $text) = @_;
    make_path(dirname($path));
    unlink $path or die "cannot replace link $path\n" if -l $path;
    open my $fh, '>:encoding(UTF-8)', $path or die "cannot write $path\n";
    print {$fh} $text;
    close $fh;
    chmod 0755, $path if $rel =~ /\.sh\z/;
}

sub rel_list {
    my @out;
    my $base = "$ROOT/$SOURCE_ROOT";
    my @stack = ($base);
    while (my $dir = pop @stack) {
        opendir my $dh, $dir or next;
        for my $entry (readdir $dh) {
            next if $entry eq '.' or $entry eq '..';
            my $path = "$dir/$entry";
            if (-d $path) {
                push @stack, $path;
            } elsif ($entry =~ /\.(?:md|sh)\z/) {
                push @out, $path;
            }
        }
        closedir $dh;
    }
    s{^\Q$base/\E}{} for @out;
    return sort @out;
}

# ---------------------------------------------------------------- rules
sub load_rules {
    my ($tree) = @_;
    my $path = "$ROOT/.github/scripts/port/$tree.rules";
    open my $fh, '<:encoding(UTF-8)', $path or die "missing rules: $path\n";
    my @rules;
    while (my $line = <$fh>) {
        chomp $line;
        next if $line =~ /^\s*#/ or $line !~ /\t/;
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
    while (my $line = <$fh>) {
        chomp $line;
        if ($line =~ /^### (.+)$/) {
            $rel = $1;
            next;
        }
        if ($line =~ /^--- (\d+)$/) {
            defined $rel or die "$path: record without a relative path\n";
            my $old_count = $1;
            my @old = map {
                my $item = <$fh>;
                defined $item or die "$path: truncated source span in $rel\n";
                chomp $item;
                $item;
            } (1 .. $old_count);
            my $header = <$fh>;
            defined $header or die "$path: truncated record in $rel\n";
            chomp $header;
            $header =~ /^\+\+\+ (\d+)$/ or die "$path: malformed record in $rel\n";
            my $new_count = $1;
            my @new = map {
                my $item = <$fh>;
                defined $item or die "$path: truncated replacement span in $rel\n";
                chomp $item;
                $item;
            } (1 .. $new_count);
            push @{ $overrides{$rel} }, [\@old, \@new];
        }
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
                "%s  %s\n      this override no longer finds its neutral-source anchor:\n      %s",
                $tree, $rel, substr($old->[0], 0, 150)
            );
            next;
        }
        splice @lines, $found, $count, @$new;
        $cursor = $found + scalar @$new;
    }
    return join("\n", @lines);
}

# --------------------------------------------------------------- transformation
my %SOURCE;
my @rels = rel_list();
$SOURCE{$_} = slurp("$ROOT/$SOURCE_ROOT/$_") for @rels;
my $SLASH_ONLY = load_slash_only_roster();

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
    push @$errors, @$c_errors if $report_stage1 && @$c_errors;
    return undef unless defined $body;
    return $body unless $rel =~ /\.md\z/;

    if ($tree ne 'claude') {
        $body = apply_rules($body, $adapters->{tree_rules});
        if (!defined $skip_override || $skip_override ne $tree) {
            $body = apply_overrides(
                $body, $adapters->{tree_overrides}{$rel}, $rel, $tree, $errors
            );
        }
    }
    return $body;
}

sub link_to_source {
    my ($rel) = @_;
    my $up = ($rel =~ tr{/}{}) + 2;
    return ('../' x $up) . "$SOURCE_ROOT/$rel";
}

sub replace_with_link {
    my ($path, $rel) = @_;
    make_path(dirname($path));
    unlink $path or die "cannot replace $path\n" if -e $path || -l $path;
    symlink(link_to_source($rel), $path) or die "cannot link $path\n";
}

# ---------------------------------------------------------------------- modes
my $bad = 0;
for my $tree (@trees) {
    my $adapters = load_tree_adapters($tree);
    my $report_stage1 = !$REPORTED_STAGE1_ERRORS && ($tree eq 'claude' || !$wanted{claude});
    my (@errors, @mismatches, @new_overrides);
    my ($ok, $linked, $relinked, $unlinked, $missing) = (0, 0, 0, 0, 0);

    for my $rel (@rels) {
        my $target = "$ROOT/.$tree/skills/$rel";
        my $current = slurp($target);
        if (!defined $current && $mode eq 'write' && $rel =~ /\.sh\z/) {
            # Helpers have no harness-owned frontmatter to preserve.
            replace_with_link($target, $rel);
            $current = slurp($target);
            $relinked++;
        }
        if (!defined $current) {
            $missing++;
            push @errors, "$tree  $rel\n      no such file in this harness tree";
            next;
        }
        my ($frontmatter, $current_body) = split_fm($current);
        my $generated = generate(
            $rel, $tree, $adapters, \@errors,
            $mode eq 'regen' ? $tree : undef,
            $report_stage1
        );

        if ($mode eq 'regen') {
            push @new_overrides, [$rel, $generated, $current_body]
                if $generated ne $current_body;
            $ok++;
            next;
        }

        my $source = $SOURCE{$rel};
        my ($source_fm) = split_fm($source);
        my $desired_fm = sync_frontmatter($frontmatter, $source_fm, $rel, $SLASH_ONLY);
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
                replace_with_link($target, $rel);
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
                write_file($target, $rel, $desired);
                $unlinked++;
                $ok++;
            } else {
                push @errors, "$tree  $rel\n      harness-specific output cannot remain a link to $held_link";
            }
            next;
        }
        if ($current eq $desired) {
            $ok++;
            next;
        }
        push @mismatches, [$rel, $desired, $current];
        if ($mode eq 'write') {
            write_file($target, $rel, $desired);
            $ok++;
        }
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
        write_file($path, "$tree.overrides", $text);
        # If one command regenerates Claude first, later harnesses immediately
        # use that newly recorded neutral-to-Claude adapter.
        invalidate_claude_cache() if $tree eq 'claude';
        printf "%-11s regen: %d override records over %d files\n",
            ".$tree", $records, scalar(@new_overrides);
        # A stale Claude anchor or a missing file is as wrong here as in --check;
        # a regen that hid it would record the wrong wording as an override.
        for my $error (@errors) {
            print "      ! $error\n";
            $bad = 1;
        }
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
exit($bad ? 1 : 0);

# ----------------------------------------------------------------------- diff
# Minimal line-level hunks between two texts: longest common subsequence over
# the differing middle, followed by anchors for pure insertions.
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

    for my $index (0 .. $#out) {
        my ($at, $old, $new) = @{ $out[$index] };
        next if @$old;
        my $previous_end = $index > 0
            ? $out[$index - 1][0] + scalar(@{ $out[$index - 1][1] }) : 0;
        my $next_at = $index < $#out ? $out[$index + 1][0] : scalar(@a2);
        my @context;
        my $cursor = $at;
        while ($cursor > $previous_end && !grep { /\S/ } @context) {
            $cursor--;
            unshift @context, $a2[$cursor];
        }
        if (!grep { /\S/ } @context) {
            @context = ();
            $cursor = $at;
            while ($cursor < $next_at && !grep { /\S/ } @context) {
                push @context, $a2[$cursor++];
            }
            push @$old, @context;
            push @$new, @context;
        } else {
            unshift @$old, @context;
            unshift @$new, @context;
        }
    }
    return map { [$_->[1], $_->[2]] } @out;
}
