#!/usr/bin/env bash
# STAR upstream consistency check.
#
# Guards the invariants the seven per-tool skill trees (.agents/.claude/.cursor/
# .dsh/.kimi-code/.pi/.qwen) and the shared docs are supposed to keep. Six of the
# trees are generated from .agents/skills by port.sh, which proves byte equality;
# this script holds the invariants port.sh does not — hooks, registrations, docs
# and cross-file contracts. Run from anywhere inside the repo: bash .github/scripts/check_consistency.sh
# Exits non-zero if any check fails. Upstream-maintainer tooling only — this
# directory is not synced to downstream projects by execs/update.sh.
set -uo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
cd "${ROOT_DIR}"
source "${ROOT_DIR}/.agents/scripts/json.sh"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/star-consistency.XXXXXX")"
trap 'rm -rf -- "${TMP_DIR}"' EXIT

SKILL_ROOTS=(.agents/skills .claude/skills .cursor/skills .dsh/skills .kimi-code/skills .pi/skills .qwen/skills)
FAILURES=0

fail() { printf 'FAIL  %s\n' "$*"; FAILURES=$(( FAILURES + 1 )); }
note() { printf 'ok    %s\n' "$*"; }
section() { printf '\n== %s ==\n' "$*"; }

# Emit FAIL lines produced by a single-pass perl/awk helper (lines beginning with
# "FAIL\t<message>", optional continuation lines beginning with "DETAIL\t<text>").
# Returns 0 if no FAIL lines were emitted, 1 otherwise.
consume_report() {
    local had_fail=0 line
    while IFS= read -r line; do
        case "${line}" in
            FAIL$'\t'*)
                fail "${line#FAIL$'\t'}"
                had_fail=1
                ;;
            DETAIL$'\t'*)
                printf '      %s\n' "${line#DETAIL$'\t'}"
                ;;
        esac
    done
    return "${had_fail}"
}

# Run a perl checker capturing stdout to a temp file so any non-zero perl exit
# status (e.g. syntax error) fails loudly rather than being masked by a pipe.
run_perl_report() { # $1 = label, rest = perl args
    local label="$1"; shift
    local out="${TMP_DIR}/report.out"
    if ! perl "$@" > "${out}"; then
        fail "${label}: internal checker error"
        return 1
    fi
    consume_report < "${out}"
}

list_skills() { # $1 = skill root
    find "$1" -mindepth 1 -maxdepth 1 -type d | sed 's|.*/||' | sort
}

frontmatter_has_line() { # $1 = file, $2 = exact line expected inside the leading --- block
    awk -v want="$2" 'NR == 1 { next } /^---[ \t]*$/ { exit } $0 == want { found = 1; exit } END { exit !found }' "$1"
}

devin_user_only() { # $1 = SKILL.md
    [[ -f "$1" ]] && frontmatter_has_line "$1" "triggers:" && \
        frontmatter_has_line "$1" "  - user" && ! frontmatter_has_line "$1" "  - model"
}

# 1. The seven roots carry the same, non-empty set of skill directories.
section "Skill directory sets"
SKILLS="$(list_skills "${SKILL_ROOTS[0]}")"
if [[ -z "${SKILLS}" ]]; then
    fail "${SKILL_ROOTS[0]} contains no skill directories"
else
    for root in "${SKILL_ROOTS[@]:1}"; do
        if [[ "$(list_skills "${root}")" != "${SKILLS}" ]]; then
            fail "${root} skill set differs from ${SKILL_ROOTS[0]}:"
            diff <(printf '%s\n' "${SKILLS}") <(list_skills "${root}") | sed 's/^/      /'
        fi
    done
    note "$(printf '%s\n' "${SKILLS}" | wc -l | tr -d ' ') skills, same set in all ${#SKILL_ROOTS[@]} roots"
fi

SKILLS_CSV="$(printf '%s' "${SKILLS}" | paste -sd, -)"
ROOTS_CSV="$(IFS=,; echo "${SKILL_ROOTS[*]}")"

# Collect the complete skill-tree file inventory once and reuse it across
# Checks 3, 5, 7, 11, 13, 22, 23, 24 to avoid repeated find -L walks.
ALL_SKILL_FILES="${TMP_DIR}/all-skill-files"
find -L "${SKILL_ROOTS[@]}" -type f | sort > "${ALL_SKILL_FILES}"

# 2. Frontmatter name matches the directory name in every tree.
section "Frontmatter name = directory name"
name_errors=0
if ! run_perl_report "Check 2" -e '
    my @roots = split /,/, shift;
    my @skills = grep { length } split /,/, shift;
    for my $root (@roots) {
        for my $skill (@skills) {
            my $m = "$root/$skill/SKILL.md";
            if (!-f $m) {
                print "FAIL\t$m is missing\n";
                next;
            }
            open my $fh, "<", $m or do { print "FAIL\t$m cannot be read\n"; next };
            my ($first, $found) = (1, 0);
            while (my $line = <$fh>) {
                $line =~ s/\r?\n$//;
                if ($first) { $first = 0; next; }
                last if $line =~ /^---[ \t]*$/;
                if ($line eq "name: $skill") { $found = 1; last; }
            }
            close $fh;
            if (!$found) {
                print "FAIL\t$m: frontmatter name does not match directory \x27$skill\x27\n";
            }
        }
    }
' "${ROOTS_CSV}" "${SKILLS_CSV}"; then
    name_errors=1
fi
(( name_errors == 0 )) && note "every SKILL.md name matches its directory"

# 3. Per-skill file inventory is identical across the seven trees, apart from the
#    Codex-only agents/ manifest directory.
section "File inventory parity (ignoring .agents agents/ manifests)"
parity_errors=0
inv_mismatch="${TMP_DIR}/inv-mismatch"
perl -e '
    my $base_root = shift;
    my @roots = split /,/, shift;
    my @skills = grep { length } split /,/, shift;
    my %files;
    while (my $p = <STDIN>) {
        chomp $p;
        next unless $p =~ m{^([^/]+/skills)/([^/]+)/(.+)$};
        my ($root, $skill, $rel) = ($1, $2, $3);
        next if $root eq $base_root && $rel =~ m{^agents/};
        push @{ $files{$root}{$skill} }, "./$rel";
    }
    for my $skill (@skills) {
        my $base = join("\n", sort @{ $files{$base_root}{$skill} // [] });
        for my $root (@roots) {
            next if $root eq $base_root;
            my $cur = join("\n", sort @{ $files{$root}{$skill} // [] });
            if ($cur ne $base) {
                print "$root\t$skill\n";
            }
        }
    }
' "${SKILL_ROOTS[0]}" "${ROOTS_CSV}" "${SKILLS_CSV}" < "${ALL_SKILL_FILES}" > "${inv_mismatch}"
while IFS=$'\t' read -r root skill; do
    [[ -n "${root}" ]] || continue
    baseline="$(cd "${SKILL_ROOTS[0]}/${skill}" && find -L . -type f ! -path './agents/*' | sort)"
    listing="$(cd "${root}/${skill}" && find -L . -type f | sort)"
    fail "${root}/${skill} file set differs from ${SKILL_ROOTS[0]}/${skill}:"
    diff <(printf '%s\n' "${baseline}") <(printf '%s\n' "${listing}") | sed 's/^/      /'
    parity_errors=1
done < "${inv_mismatch}"
rm -f "${inv_mismatch}"
(( parity_errors == 0 )) && note "file sets match across all ${#SKILL_ROOTS[@]} trees"

# 4. Slash-only guards match the conventions roster (§10).
section "Slash-only guards match the conventions roster"
guard_errors=0
CONVENTIONS="docs/mds/star-workflow/research-workflow-conventions.md"
roster_rows() { # $1 = conventions file, $2 = row regex -> matching §10 skill names, sorted
    awk '/^## /{k=/^## 10\./} k' "$1" | sed -nE "$2" | sort
}
DAGGER_ROW='s/^\| `(star-[a-z-]+)` † \|.*/\1/p'
ANY_ROW='s/^\| `(star-[a-z-]+)`( †)? \|.*/\1/p'
SLASH_ONLY="$(roster_rows "${CONVENTIONS}" "${DAGGER_ROW}")"
if [[ -z "${SLASH_ONLY}" ]]; then
    fail "${CONVENTIONS}: no skill marked † in the §10 roster; the slash-only set cannot be resolved"
    guard_errors=1
fi
ROSTER_ALL="$(roster_rows "${CONVENTIONS}" "${ANY_ROW}")"
if [[ "${ROSTER_ALL}" != "${SKILLS}" ]]; then
    fail "${CONVENTIONS}: the §10 roster does not list exactly the skills the ${#SKILL_ROOTS[@]} trees carry:"
    diff <(printf '%s\n' "${SKILLS}") <(printf '%s\n' "${ROSTER_ALL}") | sed 's/^/      /'
    guard_errors=1
fi
ROUTER=".agents/commands/star.md"
ROUTER_DAGGER='s/^\| `(star-[a-z-]+)` \| † \|.*/\1/p'
ROUTER_ANY='s/^\| `(star-[a-z-]+)` \|.*$/\1/p'
router_rows() { # $1 = router file, $2 = row regex -> matching skill names, sorted
    sed -nE "$2" "$1" | sort
}
if [[ ! -f "${ROUTER}" ]]; then
    fail "${ROUTER} is missing"
    guard_errors=1
else
    if [[ "$(router_rows "${ROUTER}" "${ROUTER_ANY}")" != "${ROSTER_ALL}" ]]; then
        fail "${ROUTER}: the shared /star router does not list exactly the convention roster"
        guard_errors=1
    fi
    if [[ "$(router_rows "${ROUTER}" "${ROUTER_DAGGER}")" != "${SLASH_ONLY}" ]]; then
        fail "${ROUTER}: the shared /star router's † set differs from the convention roster"
        guard_errors=1
    fi
fi

SLASH_ONLY_CSV="$(printf '%s' "${SLASH_ONLY}" | paste -sd, -)"
if ! run_perl_report "Check 4" -e '
    my @skills = grep { length } split /,/, shift;
    my %slash = map { $_ => 1 } grep { length } split /,/, shift;
    my @gen_roots = qw(.claude/skills .cursor/skills .dsh/skills .kimi-code/skills .pi/skills .qwen/skills);

    sub fm_lines {
        my ($path) = @_;
        open my $fh, "<", $path or return ();
        my ($first, @out) = (1);
        while (my $line = <$fh>) {
            $line =~ s/\r?\n$//;
            if ($first) { $first = 0; next; }
            last if $line =~ /^---[ \t]*$/;
            push @out, $line;
        }
        close $fh;
        return @out;
    }

    for my $skill (@skills) {
        my $want = $slash{$skill} ? 1 : 0;

        my $codex = ".codex/skills/$skill/agents/openai.yaml";
        if (!-f $codex) {
            print "FAIL\t$codex is missing\n";
        } else {
            open my $fh, "<", $codex;
            my $policy = "";
            while (<$fh>) {
                if (/^[ \t]*allow_implicit_invocation:[ \t]*(true|false)[ \t]*\r?$/) {
                    $policy = $1;
                }
            }
            close $fh;
            if ($policy eq "") {
                print "FAIL\t$codex: allow_implicit_invocation is absent or not literally true/false\n";
            } elsif ($want && $policy ne "false") {
                print "FAIL\t$codex: $skill is slash-only in the roster but allows implicit invocation\n";
            } elsif (!$want && $policy ne "true") {
                print "FAIL\t$codex: $skill carries no † in the roster but forbids implicit invocation\n";
            }
        }

        for my $root (@gen_roots) {
            my $m = "$root/$skill/SKILL.md";
            my %fm = map { $_ => 1 } fm_lines($m);
            my $has = $fm{"disable-model-invocation: true"} ? 1 : 0;
            if ($want != $has) {
                if ($want) {
                    print "FAIL\t$m: slash-only in the roster but no \x27disable-model-invocation: true\x27\n";
                } else {
                    print "FAIL\t$m: carries \x27disable-model-invocation: true\x27 but no † in the roster\n";
                }
            }
        }

        my $dw = ".devin/skills/$skill/SKILL.md";
        if ($want) {
            my $ok = 0;
            if (-f $dw) {
                my %fm = map { $_ => 1 } fm_lines($dw);
                open my $fh, "<", $dw;
                local $/; my $body = <$fh>; close $fh;
                if ($fm{"triggers:"} && $fm{"  - user"} && !$fm{"  - model"} &&
                    $fm{"name: $skill"} && index($body, "Read `.agents/skills/$skill/SKILL.md`") >= 0) {
                    $ok = 1;
                }
            }
            if (!$ok) {
                print "FAIL\t$dw: slash-only in the roster but not a user-only wrapper reading .agents/skills/$skill/SKILL.md\n";
            }
        } elsif (-e ".devin/skills/$skill") {
            print "FAIL\t.devin/skills/$skill shadows a skill that carries no † in the roster\n";
        }
    }
' "${SKILLS_CSV}" "${SLASH_ONLY_CSV}"; then
    guard_errors=1
fi
(( guard_errors == 0 )) && note "conventions and shared /star router list all $(printf '%s\n' "${SKILLS}" | wc -l | tr -d ' ') skills; $(printf '%s\n' "${SLASH_ONLY}" | wc -l | tr -d ' ') slash-only skills guarded identically in all ${#SKILL_ROOTS[@]} trees and by user-only Devin wrappers"

# 4a. Roster run tiers and forked .claude manifests stamped by configure.sh.
section "Roster run tiers"
tier_errors=0
TIER_NAME='s/^\| `(star-[a-z-]+)`( †)? \| (plan|exec|read) \|.*/\1/p'
TIER_PAIR='s/^\| `(star-[a-z-]+)`( †)? \| (plan|exec|read) \|.*/\1 \3/p'
TIERED="$(roster_rows "${CONVENTIONS}" "${TIER_NAME}")"
if [[ "${TIERED}" != "${ROSTER_ALL}" ]]; then
    fail "${CONVENTIONS}: not every §10 roster row carries a tier in {plan, exec, read}:"
    diff <(printf '%s\n' "${ROSTER_ALL}") <(printf '%s\n' "${TIERED}") | sed 's/^/      /'
    tier_errors=1
fi
TIERS_EN="$(roster_rows "${CONVENTIONS}" "${TIER_PAIR}")"
FORKED_MANIFESTS="$(grep -l '^context: fork' .claude/skills/*/SKILL.md 2>/dev/null | sort)"
STAMPED_MANIFESTS="$(grep -oE '\.claude/skills/[a-z-]+/SKILL[A-Za-z_]*\.md' execs/configure.sh | sort -u)"
if [[ "${FORKED_MANIFESTS}" != "${STAMPED_MANIFESTS}" ]]; then
    fail "the .claude manifests carrying 'context: fork' are not the ones execs/configure.sh names for its stamp:"
    diff <(printf '%s\n' "${FORKED_MANIFESTS}") <(printf '%s\n' "${STAMPED_MANIFESTS}") | sed 's/^/      /'
    tier_errors=1
fi
(( tier_errors == 0 )) && note "all $(printf '%s\n' "${TIERS_EN}" | wc -l | tr -d ' ') §10 rows carry a tier, and the $(printf '%s\n' "${FORKED_MANIFESTS}" | wc -l | tr -d ' ') forked manifests are the ones execs/configure.sh stamps"

# 4b. Harness-owned router packages, stray-dir checks (.agy/skills, .devin/skills),
#     .pi/prompts 15-skill parity, and named-agent rosters (.cursor/.devin/.qwen).
section "Harness-owned STAR router packages"
plugin_errors=0
MARKETPLACE=".codex/plugins/marketplace.json"
PLUGIN_ROOT=".codex/plugins/star"
DISCOVERY=".agents/plugins/marketplace.json"
if [[ ! -L "${DISCOVERY}" ]]; then
    fail "${DISCOVERY} is not a file symlink"
    plugin_errors=1
elif [[ "$(readlink "${DISCOVERY}")" != "../../.codex/plugins/marketplace.json" ]]; then
    fail "${DISCOVERY} does not point to ../../.codex/plugins/marketplace.json"
    plugin_errors=1
elif ! cmp -s "${DISCOVERY}" "${MARKETPLACE}"; then
    fail "${DISCOVERY} does not resolve to ${MARKETPLACE}"
    plugin_errors=1
fi
KIMI_MARKETPLACE=".kimi-code/plugins/marketplace.json"
KIMI_PLUGIN_ROOT=".kimi-code/plugins/star"
DSH_PLUGIN_ROOT=".dsh/commands/star"
AGY_SKILL_ROOT=".agy/skills"
DEVIN_SKILL_ROOT=".devin/skills"

# Single batched JSON metadata check across Codex, Kimi, DSH, Antigravity, and Devin.
if ! cat "${MARKETPLACE}" "${PLUGIN_ROOT}/.codex-plugin/plugin.json" \
         "${KIMI_MARKETPLACE}" "${KIMI_PLUGIN_ROOT}/.kimi-plugin/plugin.json" \
         "${DSH_PLUGIN_ROOT}/package.json" .agents/skills.json .devin/config.json | \
    star_json_awk 'END {
        r = stream(input); if (size(r) != 7) exit 1
        cm = get(r,0); cp = get(r,1); cpl = get(cm,"plugins"); cx = get(cpl,0); cs = get(cx,"source"); cpi = get(cp,"interface")
        if (field(cm,"name")!="star" || size(cpl)!=1 || field(cx,"name")!="star" || size(cs)!=2 || field(cs,"source")!="local" || field(cs,"path")!="./.codex/plugins/star" || field(cp,"name")!="star" || field(cp,"skills")!="./skills/" || field(cpi,"composerIcon")!="./assets/icon.png" || field(cpi,"logo")!="./assets/icon.png") exit 1
        km = get(r,2); kp = get(r,3); kpl = get(km,"plugins"); kx = get(kpl,0)
        if (type(get(km,"version"))!="string" || field(km,"version")!="2" || size(kpl)!=1 || field(kx,"id")!="star" || field(kx,"source")!="./.kimi-code/plugins/star" || field(kp,"name")!="star" || field(kp,"skills")!="./skills/") exit 1
        dp = get(r,4)
        if (field(dp,"name")!="star" || field(dp,"main")!="lib/index.js" || val(at(dp,"dsh.bundle.patch"))!="./cordis.patch.yml") exit 1
        ae = get(get(r,5),"entries"); aok = 0
        for (i=0; i<size(ae); i++) if (field(get(ae,i),"path")==".agy/skills") aok = 1
        if (!aok) exit 1
        dc = get(get(r,6),"read_config_from")
        if (field(dc,"claude")!="false" || field(dc,"codex")!="false" || field(dc,"cursor")!="false") exit 1
    }' >/dev/null 2>&1; then
    # Fall back to per-package diagnostics so failures name the exact broken package.
    if ! cat "${MARKETPLACE}" "${PLUGIN_ROOT}/.codex-plugin/plugin.json" | star_json_awk 'END { r=stream(input); m=get(r,0); p=get(r,1); plugins=get(m,"plugins"); x=get(plugins,0); src=get(x,"source"); pi=get(p,"interface"); if(size(r)!=2 || field(m,"name")!="star" || size(plugins)!=1 || field(x,"name")!="star" || size(src)!=2 || field(src,"source")!="local" || field(src,"path")!="./.codex/plugins/star" || field(p,"name")!="star" || field(p,"skills")!="./skills/" || field(pi,"composerIcon")!="./assets/icon.png" || field(pi,"logo")!="./assets/icon.png") exit 1 }' >/dev/null 2>&1; then
        fail "Codex STAR plugin or marketplace metadata is invalid"
        plugin_errors=1
    fi
    if ! cat "${KIMI_MARKETPLACE}" "${KIMI_PLUGIN_ROOT}/.kimi-plugin/plugin.json" | star_json_awk 'END {r=stream(input); m=get(r,0); p=get(r,1); plugins=get(m,"plugins"); x=get(plugins,0); if(size(r)!=2 || type(get(m,"version"))!="string" || field(m,"version")!="2" || size(plugins)!=1 || field(x,"id")!="star" || field(x,"source")!="./.kimi-code/plugins/star" || field(p,"name")!="star" || field(p,"skills")!="./skills/") exit 1 }' >/dev/null 2>&1; then
        fail "Kimi STAR plugin or marketplace metadata is invalid"
        plugin_errors=1
    fi
    if ! star_json_eval 'if(field(r,"name")!="star" || field(r,"main")!="lib/index.js" || val(at(r,"dsh.bundle.patch"))!="./cordis.patch.yml") exit 1' < "${DSH_PLUGIN_ROOT}/package.json" >/dev/null 2>&1; then
        fail "DSH STAR package metadata is invalid"
        plugin_errors=1
    fi
    if ! star_json_eval 'e=get(r,"entries"); ok=0; for(i=0;i<size(e);i++) if(field(get(e,i),"path")==".agy/skills") ok=1; if(!ok) exit 1' < .agents/skills.json >/dev/null 2>&1; then
        fail ".agents/skills.json does not register ${AGY_SKILL_ROOT}"
        plugin_errors=1
    fi
    if ! star_json_eval 'x=get(r,"read_config_from"); if(field(x,"claude")!="false" || field(x,"codex")!="false" || field(x,"cursor")!="false") exit 1' < .devin/config.json >/dev/null 2>&1; then
        fail ".devin/config.json does not turn off Devin's claude, codex and cursor imports"
        plugin_errors=1
    fi
fi

if [[ ! -s "${PLUGIN_ROOT}/assets/icon.png" ]]; then
    fail "${PLUGIN_ROOT}/assets/icon.png is missing or empty"
    plugin_errors=1
fi

if ! run_perl_report "Check 4b" -e '
    my @skills = grep { length } split /,/, shift;
    my @slash_list = grep { length } split /,/, shift;

    sub slurp {
        my ($p) = @_;
        open my $fh, "<", $p or return undef;
        local $/; my $c = <$fh>; close $fh;
        return $c;
    }
    sub fm_has {
        my ($c, $want) = @_;
        return 0 unless defined $c;
        my @ls = split /\r?\n/, $c;
        for (my $i = 1; $i < @ls; $i++) {
            last if $ls[$i] =~ /^---[ \t]*$/;
            return 1 if $ls[$i] eq $want;
        }
        return 0;
    }
    sub devin_user_only_str {
        my ($c) = @_;
        return defined($c) && fm_has($c, "triggers:") && fm_has($c, "  - user") && !fm_has($c, "  - model");
    }

    my $pr = ".codex/plugins/star";
    my $kp = ".kimi-code/plugins/star";
    my $dp = ".dsh/commands/star";

    for my $cmd ("star", "star-auto") {
        my $cf = "$pr/skills/$cmd/SKILL.md";
        my $cy = "$pr/skills/$cmd/agents/openai.yaml";
        my ($cc, $cyc) = (slurp($cf), slurp($cy));
        if (!defined($cc) || !fm_has($cc, "name: $cmd") ||
            index($cc, "Read `.agents/commands/$cmd.md`") < 0 ||
            !defined($cyc) || index($cyc, "allow_implicit_invocation: false") < 0) {
            my $desc = $cmd eq "star" ? "shared router" : "shared auto procedure";
            print "FAIL\t$pr/skills/$cmd is not the explicit-only wrapper around the $desc\n";
        }
        my $kf = "$kp/skills/$cmd/SKILL.md";
        my $kc = slurp($kf);
        if (!defined($kc) || !fm_has($kc, "name: $cmd") ||
            !fm_has($kc, "disableModelInvocation: true") ||
            index($kc, "Read `.agents/commands/$cmd.md`") < 0) {
            my $desc = $cmd eq "star" ? "shared router" : "shared auto procedure";
            print "FAIL\t$kp/skills/$cmd is not the explicit-only wrapper around the $desc\n";
        }
        my $af = ".agy/skills/$cmd/SKILL.md";
        my $ac = slurp($af);
        if (!defined($ac) || !fm_has($ac, "name: $cmd") ||
            !fm_has($ac, "disable-model-invocation: true") ||
            index($ac, "Do not use unless the user typed /$cmd") < 0 ||
            index($ac, "Read `.agents/commands/$cmd.md`") < 0) {
            print "FAIL\t$af is not the explicit-only wrapper around .agents/commands/$cmd.md\n";
        }
        my $df = ".devin/skills/$cmd/SKILL.md";
        my $dc = slurp($df);
        if (!devin_user_only_str($dc) || !fm_has($dc, "name: $cmd") ||
            index($dc, "Do not use unless the user typed /$cmd") < 0 ||
            index($dc, "Read `.agents/commands/$cmd.md`") < 0) {
            print "FAIL\t$df is not the explicit-only wrapper around .agents/commands/$cmd.md\n";
        }
    }

    for my $sf ("$pr/skills/star/SKILL.md", "$kp/skills/star/SKILL.md",
                ".agy/skills/star/SKILL.md", ".devin/skills/star/SKILL.md") {
        my $c = slurp($sf) // "";
        if (index($c, "STAR_LANG=zh") < 0 || index($c, "conventions §7.6") < 0 || index($c, "star.zh-CN.md") >= 0) {
            print "FAIL\t$sf must apply conventions §7.6 reply language directly without referencing star.zh-CN.md\n";
        }
    }

    my $dsh_yml = slurp("$dp/cordis.patch.yml") // "";
    my $dsh_js  = slurp("$dp/lib/index.js") // "";
    if (index($dsh_yml, "- id: star") < 0 || index($dsh_yml, "name: \x27star\x27") < 0 ||
        index($dsh_js, "const name = \"star\";") < 0 || index($dsh_js, "const inject = [\"commands\"];") < 0 ||
        index($dsh_js, "ctx.commands.register({") < 0 || index($dsh_js, "agent.followup({") < 0 ||
        index($dsh_js, "Read `.agents/commands/star.md`") < 0 || index($dsh_js, "export { apply, inject, name };") < 0) {
        print "FAIL\t$dp is not an injected /star command forwarding to the shared router\n";
    }
    if (index($dsh_js, "name: \"star-auto\",") < 0 || index($dsh_js, "Read `.agents/commands/star-auto.md`") < 0) {
        print "FAIL\t$dp does not also register /star-auto forwarding to the shared auto procedure\n";
    }

    my $dr = slurp(".devin/rules/skill-roots.md");
    if (!defined($dr) || !fm_has($dr, "trigger: always_on")) {
        print "FAIL\t.devin/rules/skill-roots.md is missing or not always_on\n";
    }

    # Stray-dir checks for .agy/skills/ and .devin/skills/.
    {
        my $dh;
        if (opendir($dh, ".agy/skills")) {
            my @dirs = sort grep { $_ !~ /^\./ && -d ".agy/skills/$_" } readdir $dh;
            closedir $dh;
            if (join(",", @dirs) ne "star,star-auto") {
                print "FAIL\t.agy/skills contains unexpected directories (expected only star and star-auto): " . join(", ", @dirs) . "\n";
            }
        } else {
            print "FAIL\t.agy/skills directory is missing\n";
        }
    }
    {
        my $dh;
        if (opendir($dh, ".devin/skills")) {
            my @dirs = sort grep { $_ !~ /^\./ && -d ".devin/skills/$_" } readdir $dh;
            closedir $dh;
            my @exp = sort ("star", "star-auto", @slash_list);
            if (join(",", @dirs) ne join(",", @exp)) {
                print "FAIL\t.devin/skills contains stray or missing directories: " . join(", ", @dirs) . "\n";
            }
        } else {
            print "FAIL\t.devin/skills directory is missing\n";
        }
    }

    # execs/update.sh coverage checks.
    my $upd = slurp("execs/update.sh") // "";
    my @upd_lines = split /\r?\n/, $upd;
    my %line_cnt;
    $line_cnt{$_}++ for @upd_lines;
    print "FAIL\texecs/update.sh must install .agents/skills.json\n" unless $line_cnt{"    \".agents/skills.json\""};
    if (($line_cnt{"        \".devin/rules\""} // 0) != 2 || !$line_cnt{"    \".devin/config.json\""}) {
        print "FAIL\texecs/update.sh must carry .devin/rules in both adopt and full-update paths and install .devin/config.json\n";
    }
    for my $rt (".codex/plugins", ".dsh/commands", ".kimi-code/plugins", ".agy/skills", ".devin/skills") {
        if (($line_cnt{"        \"$rt\""} // 0) != 2) {
            print "FAIL\texecs/update.sh must carry $rt in both adopt and full-update paths\n";
        }
    }
    for my $ot (".dsh/commands", ".kimi-code/plugins", ".agy/skills", ".devin/skills") {
        if (index($upd, "\"$ot\")") < 0) {
            print "FAIL\texecs/update.sh does not allow an older ref to omit $ot\n";
        }
    }
    if (index($upd, "if is_optional_path \"\${tree}\"; then") < 0) {
        print "FAIL\texecs/update.sh --adopt does not skip router packages absent from an older ref\n";
    }

    # README setup/update coverage.
    my @cmds = (
        "codex plugin marketplace add .",
        "codex plugin add star\@star",
        "/plugins install ./.kimi-code/plugins/star",
        "/reload",
        "dsh plugin --profile YOUR_PROFILE add ./.dsh/commands/star",
        "dsh --profile YOUR_PROFILE --dump-config",
    );
    my @topics = (
        "STAR_LANG", "STAR_HARNESSES", "INVOLVE=low", ".star/memory/",
        "bash execs/update.sh --diff", "bash execs/update.sh TAG_OR_BRANCH",
        "bash execs/update.sh --harnesses claude", "bash execs/update.sh --skill star-flow-status",
        "--adopt", "--force",
    );
    for my $rm ("README.md", "README.zh-CN.md") {
        my $rc = slurp($rm) // "";
        for my $cmd (@cmds) {
            print "FAIL\t$rm omits router setup step: $cmd\n" if index($rc, $cmd) < 0;
        }
        for my $tp (@topics) {
            print "FAIL\t$rm omits shared setup or update topic: $tp\n" if index($rc, $tp) < 0;
        }
    }

    # .pi/prompts/ 15-skill parity.
    my %expected_pi = map { ("$_.md" => 1) } ("star", "star-auto", @skills);
    {
        my $dh;
        if (opendir($dh, ".pi/prompts")) {
            my %actual_pi = map { $_ => 1 } grep { /\.md$/ } readdir $dh;
            closedir $dh;
            for my $f (sort keys %expected_pi) {
                if (!$actual_pi{$f}) {
                    print "FAIL\t.pi/prompts/$f is missing\n";
                } elsif ($f ne "star.md" && $f ne "star-auto.md") {
                    (my $s = $f) =~ s/\.md$//;
                    my $c = slurp(".pi/prompts/$f") // "";
                    if (index($c, "Read `.pi/skills/$s/SKILL.md`") < 0) {
                        print "FAIL\t.pi/prompts/$f does not delegate to .pi/skills/$s/SKILL.md\n";
                    }
                }
            }
            for my $f (sort keys %actual_pi) {
                print "FAIL\t.pi/prompts/$f is a stray prompt not matching the skill roster\n" unless $expected_pi{$f};
            }
        } else {
            print "FAIL\t.pi/prompts directory is missing\n";
        }
    }

    # Named-agent frontmatter/roster checks (.cursor/agents, .devin/agents, .qwen/agents).
    my %rosters = (
        ".cursor/agents" => [qw(star-exec star-plan star-read)],
        ".qwen/agents"   => [qw(star-exec star-plan star-read)],
        ".devin/agents"  => [qw(star-exec star-plan star-plan-blind star-read star-read-local)],
    );
    for my $dir (sort keys %rosters) {
        my %want = map { ("$_.md" => 1) } @{ $rosters{$dir} };
        my $dh;
        if (!opendir($dh, $dir)) {
            print "FAIL\t$dir directory is missing\n";
            next;
        }
        my %actual = map { $_ => 1 } grep { /\.md$/ } readdir $dh;
        closedir $dh;
        for my $f (sort keys %actual) {
            print "FAIL\t$dir/$f is not in the expected named-agent roster\n" unless $want{$f};
        }
        for my $stem (@{ $rosters{$dir} }) {
            my $p = "$dir/$stem.md";
            if (!-f $p) {
                print "FAIL\t$p is missing\n";
                next;
            }
            my $c = slurp($p) // "";
            my ($in_fm, $has_name, $has_desc, $has_model, $has_tools, $bad_ro) = (0, 0, 0, 0, 0, 0);
            my $ln = 0;
            for my $line (split /\r?\n/, $c) {
                $ln++;
                if ($ln == 1) {
                    if ($line =~ /^---[ \t]*$/) { $in_fm = 1; next; }
                    last;
                }
                if ($in_fm && $line =~ /^---[ \t]*$/) { $in_fm = 0; last; }
                next unless $in_fm;
                $has_name  = 1 if $line eq "name: $stem";
                $has_desc  = 1 if $line =~ /^description:[ \t]+\S/;
                $has_model = 1 if $line =~ /^model:[ \t]+\S/;
                $has_tools = 1 if $line =~ /^allowed-tools:[ \t]*$/;
                if ($stem eq "star-plan-blind" || $stem eq "star-read-local") {
                    $bad_ro = 1 if $line =~ /^[ \t]+-[ \t]+(edit|write|exec|bash|shell)\b/i;
                }
            }
            print "FAIL\t$p: missing frontmatter name: $stem\n" unless $has_name;
            print "FAIL\t$p: missing non-empty frontmatter description\n" unless $has_desc;
            if ($dir ne ".devin/agents" && !$has_model) {
                print "FAIL\t$p: missing frontmatter model\n";
            }
            if ($dir eq ".devin/agents" && ($stem eq "star-plan-blind" || $stem eq "star-read-local")) {
                print "FAIL\t$p: read-only Devin agent must declare allowed-tools without write/exec tools\n"
                    if !$has_tools || $bad_ro;
            }
        }
    }
' "${SKILLS_CSV}" "${SLASH_ONLY_CSV}"; then
    plugin_errors=1
fi
(( plugin_errors == 0 )) && note "Codex, Kimi, DSH, Antigravity and Devin router packages, .pi/prompts, and named-agent rosters all valid"

# 5. Bilingual twins & references hygiene: assets/*.md keep bilingual _zh.md
#    twins (assets/refs_index_template_zh.md pairs with references/refs-index-template.md),
#    references/*.md are English kebab-case with zero *_zh.md, and SKILL_zh.md is forbidden.
section "Bilingual twins in skill trees"
twin_errors=0
if ! run_perl_report "Check 5" -e '
    my %md;
    while (my $f = <STDIN>) {
        chomp $f;
        next unless $f =~ /\.md$/;
        $md{$f} = 1;
    }
    for my $f (sort keys %md) {
        next if $f =~ m{/SKILL\.md$};
        if ($f =~ m{/references/([^/]+)$}) {
            my $base = $1;
            if ($base =~ /_zh\.md$/) {
                print "FAIL\t$f: skill references/ are English-only (no *_zh.md)\n";
            } elsif ($base !~ /^[a-z0-9]+(?:-[a-z0-9]+)*\.md$/) {
                print "FAIL\t$f: skill reference filename must be kebab-case\n";
            }
            next;
        }
        next unless $f =~ m{/assets/};
        if ($f =~ m{^([^/]+/skills/star-refs-reviewer)/assets/refs_index_template_zh\.md$}) {
            my $en = "$1/references/refs-index-template.md";
            print "FAIL\t$f has no English counterpart ($en)\n" unless $md{$en} || -f $en;
            next;
        }
        next if $f =~ m{/star-code-architect/assets/upstream_template\.md$};
        if ($f =~ /_zh\.md$/) {
            (my $en = $f) =~ s/_zh\.md$/.md/;
            print "FAIL\t$f has no English counterpart\n" unless $md{$en} || -f $en;
        } else {
            (my $zh = $f) =~ s/\.md$/_zh.md/;
            print "FAIL\t$f has no _zh.md counterpart\n" unless $md{$zh} || -f $zh;
        }
    }
' < "${ALL_SKILL_FILES}"; then
    twin_errors=1
fi
while IFS= read -r f; do
    fail "${f}: SKILL.md has no Chinese edition; a Chinese run reads SKILL.md and replies in Chinese"
    twin_errors=1
done < <(find -L "${SKILL_ROOTS[@]}" .agy/skills .codex/skills .codex/plugins .devin/skills .kimi-code/plugins -name SKILL_zh.md | sort)
(( twin_errors == 0 )) && note "every asset template has its bilingual twin, references/ are English kebab-case with zero *_zh.md, and no tree or plugin carries a SKILL_zh.md"

# 5b. EN/ZH heading-level sequence parity (h1-h4, ignoring fenced code blocks)
#     across all bilingual asset pairs in .agents/skills/.
section "EN/ZH heading-level parity in .agents/skills"
en_zh_errors=0
en_zh_report="${TMP_DIR}/en-zh-parity"
if ! perl -CSD -Mutf8 -e '
    sub heading_levels {
        my ($path) = @_;
        open my $fh, "<:encoding(UTF-8)", $path or return "";
        my ($in_fence, $fence_ch, @lvls) = (0, "");
        while (my $line = <$fh>) {
            if ($line =~ /^[ \t]*(`{3,}|~{3,})/) {
                my $ch = substr($1, 0, 1);
                if (!$in_fence) { $in_fence = 1; $fence_ch = $ch; }
                elsif ($ch eq $fence_ch) { $in_fence = 0; $fence_ch = ""; }
                next;
            }
            next if $in_fence;
            if ($line =~ /^(#{1,4}) /) {
                push @lvls, "h" . length($1);
            }
        }
        close $fh;
        return join(",", @lvls);
    }
    my $pairs = 0;
    while (my $zh = <STDIN>) {
        chomp $zh;
        next unless $zh =~ m{^\.agents/skills/[^/]+/assets/.*_zh\.md$};
        my $en;
        if ($zh eq ".agents/skills/star-refs-reviewer/assets/refs_index_template_zh.md") {
            $en = ".agents/skills/star-refs-reviewer/references/refs-index-template.md";
        } else {
            ($en = $zh) =~ s/_zh\.md$/.md/;
        }
        next unless -f $en;
        $pairs++;
        my $le = heading_levels($en);
        my $lz = heading_levels($zh);
        if ($le ne $lz) {
            print "FAIL\t$zh: h1-h4 heading-level sequence differs from $en\n";
            print "DETAIL\tEN: $le\n";
            print "DETAIL\tZH: $lz\n";
        }
    }
    print "COUNT\t$pairs\n";
' < "${ALL_SKILL_FILES}" > "${en_zh_report}"; then
    fail "Check 5b: internal checker error"
    en_zh_errors=1
fi
en_zh_pairs="$(awk -F'\t' '$1=="COUNT"{print $2}' "${en_zh_report}")"
if ! consume_report < "${en_zh_report}"; then
    en_zh_errors=1
fi
rm -f "${en_zh_report}"
(( en_zh_errors == 0 )) && note "h1-h4 heading-level sequences match across all ${en_zh_pairs} bilingual pairs in .agents/skills"

# 6. Every SKILL.md defers to the shared conventions document.
section "Shared-conventions reference"
conv_errors=0
if ! run_perl_report "Check 6" -e '
    my @roots = split /,/, shift;
    my @skills = grep { length } split /,/, shift;
    my %hw = map { $_ => 1 } qw(star-idea-storm star-plan-coach star-refs-reviewer star-expt-digest star-metd-summarize star-code-release);
    for my $root (@roots) {
        for my $skill (@skills) {
            my $p = "$root/$skill/SKILL.md";
            next unless -f $p;
            open my $fh, "<", $p or next;
            local $/; my $c = <$fh>; close $fh;
            if ($c !~ /research-workflow-conventions\.md/) {
                print "FAIL\t$p does not reference research-workflow-conventions.md\n";
            }
            if ($hw{$skill} && $c !~ /human-writing contract/i) {
                print "FAIL\t$p does not cite the human-writing contract (conventions §7)\n";
            }
        }
    }
' "${ROOTS_CSV}" "${SKILLS_CSV}"; then
    conv_errors=1
fi

HARNESS_LEAK_RE='antigravity|claude|codex|cursor|devin|kimi|qwen|(^|[^[:alnum:]_])(agy|pi|dsh)([^[:alnum:]_]|$)|spawn_agent|invoke_subagent|run_subagent|reasoning_effort|AgentSwarm|SessionStart|default_effort|/swarm|/teamwork|Agent Teams|run_workflow'
if awk '/^## 13\. /{exit} {print}' "${CONVENTIONS}" | grep -niE "${HARNESS_LEAK_RE}"; then
    fail "${CONVENTIONS}: harness-specific wording belongs in §13 (harness adapters)"
    conv_errors=1
fi
for neutral_doc in AGENTS.md .agents/commands/star-auto.md; do
    if grep -niE "${HARNESS_LEAK_RE}" "${neutral_doc}"; then
        fail "${neutral_doc}: harness-specific wording belongs in harness wrappers or conventions §13"
        conv_errors=1
    fi
done
if ! awk '/^## 13\. /{f=1;next} f&&NF{print;exit}' "${CONVENTIONS}" | grep -Fq 'This is the one section of this file that names a harness'; then
    fail "${CONVENTIONS}: §13 (harness adapters) no longer opens by claiming the harness names"
    conv_errors=1
fi
(( conv_errors == 0 )) && note "every SKILL.md references the conventions document"

# 7. Invocation tokens are tree-appropriate — single-pass perl with whole-file
#    prefilter and per-(rule-group, inode) caching.
section "Invocation-token hygiene"
token_errors=0
if ! run_perl_report "Check 7" -e '
    my @skills = grep { length } split /,/, shift;
    my $skill_alt = join("|", map { quotemeta($_) } @skills);
    my %group_of = (
        ".agents/skills"    => "agents",
        ".claude/skills"    => "slash",
        ".cursor/skills"    => "slash",
        ".pi/skills"        => "slash",
        ".qwen/skills"      => "slash",
        ".dsh/skills"       => "skill_colon",
        ".kimi-code/skills" => "skill_colon",
    );
    my %banned_re = (
        agents      => qr{(?:\/|skill:|\$)(?:$skill_alt)},
        slash       => qr{(?:\$|skill:)(?:$skill_alt)},
        skill_colon => qr{(?:\$|\/)(?:$skill_alt)},
    );
    my (%slurp_cache, %scan_cache, %hits, @mangled);

    while (my $path = <STDIN>) {
        chomp $path;
        next if $path =~ m{/agents/};
        next unless $path =~ m{^([^/]+/skills)/};
        my $root = $1;
        my $grp = $group_of{$root} or next;
        my @st = stat($path);
        next unless @st;
        my $ino = "$st[0]:$st[1]";
        my $ck = "$grp|$ino";
        if (!exists $scan_cache{$ck}) {
            if (!exists $slurp_cache{$ino}) {
                open my $fh, "<", $path or do { $slurp_cache{$ino} = ""; next };
                local $/; $slurp_cache{$ino} = <$fh> // ""; close $fh;
            }
            my $c = $slurp_cache{$ino};
            my $re = $banned_re{$grp};
            my (@th, @mh);
            my $need_tok = ($c =~ $re);
            my $need_mng = ($c =~ m{docs/mds[^/]});
            if ($need_tok || $need_mng) {
                my @lines = split /\n/, $c;
                for (my $i = 0; $i < @lines; $i++) {
                    my $raw = $lines[$i];
                    $raw =~ s/\r$//;
                    if ($need_mng && $raw =~ m{docs/mds[^/]}) {
                        push @mh, [$i + 1, $raw];
                    }
                    if ($need_tok && $raw =~ $re) {
                        my $body = $raw;
                        $body =~ s{\.agents/skills/star-[a-z-]+/(?:scripts|references)/[A-Za-z0-9_.-]+}{}g;
                        my %seen_tok;
                        while ($body =~ /($re)/g) {
                            my $tok = $1;
                            next if $seen_tok{$tok}++;
                            push @th, [$tok, $i + 1, $raw];
                        }
                    }
                }
            }
            $scan_cache{$ck} = [\@th, \@mh];
        }
        my ($th, $mh) = @{ $scan_cache{$ck} };
        for my $h (@$th) {
            push @{ $hits{$root}{$h->[0]} }, "$path:$h->[1]:$h->[2]";
        }
        for my $m (@$mh) {
            push @mangled, "$path:$m->[0]:$m->[1]";
        }
    }

    for my $root (sort keys %hits) {
        for my $tok (sort keys %{ $hits{$root} }) {
            print "FAIL\t$root contains foreign invocation token \x27$tok\x27:\n";
            for my $h (@{ $hits{$root}{$tok} }) { print "DETAIL\t$h\n"; }
        }
    }
    if (@mangled) {
        print "FAIL\tdocs/mds/ path separator damaged (token rewrite hit a directory name):\n";
        for my $m (@mangled) { print "DETAIL\t$m\n"; }
    }
' "${SKILLS_CSV}" < "${ALL_SKILL_FILES}"; then
    token_errors=1
fi

for wrapper in \
    .claude/commands/star.md \
    .cursor/commands/star.md \
    .qwen/commands/star.md \
    .pi/prompts/star.md; do
    if [[ ! -f "${wrapper}" ]]; then
        fail "${wrapper} is missing"
        token_errors=1
    elif ! grep -qF '.agents/commands/star.md' "${wrapper}"; then
        fail "${wrapper} does not delegate to the shared .agents/commands/star.md router"
        token_errors=1
    fi
done
for wrapper in \
    .claude/commands/star-auto.md \
    .cursor/commands/star-auto.md \
    .qwen/commands/star-auto.md \
    .pi/prompts/star-auto.md; do
    if [[ ! -f "${wrapper}" ]]; then
        fail "${wrapper} is missing"
        token_errors=1
    elif ! grep -qF '.agents/commands/star-auto.md' "${wrapper}"; then
        fail "${wrapper} does not delegate to the shared .agents/commands/star-auto.md procedure"
        token_errors=1
    fi
done
for wrapper in .claude/commands/star-auto.md; do
    if [[ -f "${wrapper}" ]] && ! grep -qF 'disable-model-invocation: true' "${wrapper}"; then
        fail "${wrapper} allows implicit invocation; typing the command is the grant, so only the user may start it"
        token_errors=1
    fi
done
(( token_errors == 0 )) && note "invocation tokens are consistent per tree; all nine harness entry points delegate to the shared /star router"

# 8. The workflow docs are English, apart from the skills user guide (en/zh pair).
section "Bilingual twins in docs/mds/star-workflow"
doc_errors=0
ZH_DOC_PAIRS=(docs/mds/star-workflow/research-workflow-skills)
for base in "${ZH_DOC_PAIRS[@]}"; do
    for f in "${base}.md" "${base}.zh-CN.md"; do
        [[ -f "${f}" ]] || { fail "${f} is missing; the skills user guide ships as an en/zh pair"; doc_errors=1; }
    done
done
while IFS= read -r f; do
    [[ -f "${f%.zh-CN.md}.md" ]] || { fail "${f} has no English counterpart"; doc_errors=1; }
    if [[ " ${ZH_DOC_PAIRS[*]} " != *" ${f%.zh-CN.md} "* ]]; then
        fail "${f}: only the skills user guide has a Chinese edition among the workflow docs"
        doc_errors=1
    fi
done < <(find docs/mds/star-workflow -name '*.zh-CN.md' | sort)
for f in AGENTS.zh-CN.md .github/CONTRIBUTING.zh-CN.md .agents/commands/star.zh-CN.md .agents/commands/star-auto.zh-CN.md; do
    if [[ -e "${f}" || -L "${f}" ]]; then
        fail "${f}: STAR ships no Chinese edition of this file; the English one is the only copy"
        doc_errors=1
    fi
done
(( doc_errors == 0 )) && note "the skills user guide is paired en/zh; no other workflow doc has a Chinese edition, nor do AGENTS.md, CONTRIBUTING.md or the /star and /star-auto commands"

# 9. The always-on Cursor rule body stays in sync with AGENTS.md.
section "Cursor rule mirrors AGENTS.md"
if diff <(tail -n +3 AGENTS.md) <(tail -n +6 .cursor/rules/agent-instructions.mdc) > /dev/null; then
    note ".cursor/rules/agent-instructions.mdc matches the AGENTS.md body"
else
    fail ".cursor/rules/agent-instructions.mdc has drifted from AGENTS.md:"
    diff <(tail -n +3 AGENTS.md) <(tail -n +6 .cursor/rules/agent-instructions.mdc) | sed 's/^/      /'
fi

# 10. Hooks exist, are executable, and are registered; thin-adapter hook cores
#     supported seamlessly alongside standalone hooks.
section "Session hooks"
hook_errors=0
if ! run_perl_report "Check 10 static" -e '
    sub slurp {
        my ($p) = @_;
        open my $fh, "<", $p or return undef;
        local $/; my $c = <$fh>; close $fh;
        return $c;
    }
    my @execs = qw(
        .claude/hooks/star_model_id.sh .codex/hooks/star_model_id.sh
        .cursor/hooks/star_model_id.sh .devin/hooks/star_model_id.sh
        .kimi-code/hooks/star_model_id.sh .dsh/hooks/star_model_id.sh
        .pi/extensions/star-hooks/star_model_id.sh .qwen/hooks/star_model_id.sh
        .agy/hooks/star_model_id.sh
        .claude/hooks/star_memory.sh .codex/hooks/star_memory.sh
        .cursor/hooks/star_memory.sh .devin/hooks/star_memory.sh
        .kimi-code/hooks/star_memory.sh .dsh/hooks/star_memory.sh
        .pi/extensions/star-hooks/star_memory.sh .qwen/hooks/star_memory.sh
        .agy/hooks/star_memory.sh
        .claude/hooks/star_commit_guard.sh .codex/hooks/star_commit_guard.sh
        .cursor/hooks/star_commit_guard.sh .devin/hooks/star_commit_guard.sh
        .kimi-code/hooks/star_commit_guard.sh .dsh/hooks/star_commit_guard.sh
        .pi/extensions/star-hooks/star_commit_guard.sh .qwen/hooks/star_commit_guard.sh
        .agy/hooks/star_commit_guard.sh
        .agy/hooks/star_involve_gate.sh .claude/hooks/star_involve_gate.sh
        .codex/hooks/star_involve_gate.sh .devin/hooks/star_involve_gate.sh
        .qwen/hooks/star_involve_gate.sh
        .claude/hooks/star_bash_gate.sh .devin/hooks/star_bash_gate.sh
        .claude/hooks/star_involve_level.sh
        .devin/hooks/star_involve_level.sh .devin/hooks/star_involve_record.sh
        .dsh/hooks/install.sh .kimi-code/hooks/install.sh
    );
    for my $f (@execs) {
        print "FAIL\t$f is missing or not executable\n" unless -x $f;
    }

    my @configs = qw(
        .agents/hooks.json .claude/settings.json .codex/hooks.json .cursor/hooks.json
        .devin/hooks.v1.json .dsh/hooks.json .kimi-code/hooks.example.toml
        .pi/extensions/star-hooks/index.ts .qwen/settings.json
    );
    for my $f (@configs) {
        my $c = slurp($f);
        if (!defined $c) { print "FAIL\t$f is missing\n"; next; }
        my $dir = $f eq ".agents/hooks.json" ? "../.agy/hooks/"
                : $f =~ m{^\.pi/}            ? ""
                : do { (my $h = $f) =~ s{/.*}{}; "$h/hooks/" };
        my @hooks = qw(star_model_id.sh star_memory.sh star_commit_guard.sh);
        push @hooks, qw(star_involve_gate.sh star_bash_gate.sh) if $f =~ m{^\.claude/};
        push @hooks, qw(star_involve_gate.sh star_bash_gate.sh star_involve_record.sh) if $f =~ m{^\.devin/};
        push @hooks, qw(star_involve_gate.sh) if $f =~ m{^\.(agents|codex|qwen)/};
        for my $h (@hooks) {
            print "FAIL\t$f does not register its own $h\n" if index($c, "$dir$h") < 0;
        }
    }

    my $ki = slurp(".kimi-code/hooks/install.sh") // "";
    for my $h (qw(star_model_id.sh star_memory.sh star_commit_guard.sh)) {
        print "FAIL\t.kimi-code/hooks/install.sh does not install $h\n" if index($ki, $h) < 0;
    }
    for my $f (".dsh/hooks/install.sh", ".dsh/cordis.patch.yml") {
        my $c = slurp($f) // "";
        for my $lit ("\x40deepseek-ai/dsh-hooks-claude-code", "./.dsh/hooks.json") {
            print "FAIL\t$f no longer names $lit\n" if index($c, $lit) < 0;
        }
    }

    for my $f (qw(.claude/hooks/star_commit_guard.sh .codex/hooks/star_commit_guard.sh
                  .dsh/hooks/star_commit_guard.sh .qwen/hooks/star_commit_guard.sh)) {
        my $c = slurp($f) // "";
        print "FAIL\t$f no longer emits a PreToolUse deny decision\n"
            if index($c, "\"hookEventName\":\"PreToolUse\",\"permissionDecision\":\"deny\"") < 0;
    }
    print "FAIL\t.agy/hooks/star_commit_guard.sh no longer emits Antigravity\x27s deny shape\n"
        if index(slurp(".agy/hooks/star_commit_guard.sh") // "", "\"decision\":\"deny\"") < 0;
    print "FAIL\t.devin/hooks/star_commit_guard.sh no longer emits Devin\x27s block shape\n"
        if index(slurp(".devin/hooks/star_commit_guard.sh") // "", "\"decision\":\"block\"") < 0;
    print "FAIL\t.kimi-code/hooks/star_commit_guard.sh no longer emits Kimi\x27s deny shape\n"
        if index(slurp(".kimi-code/hooks/star_commit_guard.sh") // "", "\"hookSpecificOutput\":{\"permissionDecision\":\"deny\"") < 0;
    my $curg = slurp(".cursor/hooks/star_commit_guard.sh") // "";
    print "FAIL\t.cursor/hooks/star_commit_guard.sh lost its deny permission or its exit 2\n"
        if index($curg, "\"permission\":\"deny\"") < 0 || index($curg, "exit 2") < 0;
    my $pig = slurp(".pi/extensions/star-hooks/star_commit_guard.sh") // "";
    print "FAIL\t.pi/extensions/star-hooks/star_commit_guard.sh lost its non-zero refusal or its reason line\n"
        if index($pig, "exit 1") < 0 || index($pig, "declined by .pi/extensions/star-hooks/star_commit_guard.sh") < 0;
    print "FAIL\t.pi/extensions/star-hooks/index.ts no longer blocks a declined bash call\n"
        if index(slurp(".pi/extensions/star-hooks/index.ts") // "", "block: true") < 0;
    print "FAIL\t.dsh/hooks.json no longer matches DSH\x27s lowercase bash tool\n"
        if (slurp(".dsh/hooks.json") // "") !~ /"matcher"[ \t]*:[ \t]*"bash"/;

    my $conv = slurp("docs/mds/star-workflow/research-workflow-conventions.md") // "";
    print "FAIL\tdocs/mds/star-workflow/research-workflow-conventions.md no longer carries the memory index separator \x27 · \x27\n"
        if index($conv, " \xC2\xB7 ") < 0;
    print "FAIL\tconventions §12 no longer states the 180-day aging window\n"
        if index($conv, "180 days") < 0;

    my @shared_core = qw(
        .agents/scripts/json.awk .agents/scripts/json.sh .agents/scripts/shell_heredoc.sh
        .agents/scripts/commit_guard.sh .agents/scripts/bash_gate.sh .agents/scripts/involve.sh
        .agents/scripts/memory.sh .agents/scripts/model_id.sh
    );
    for my $f (@shared_core) {
        print "FAIL\t$f is missing from the 8-script shared core\n" unless -f $f;
    }
    for my $obsolete (qw(
        .agents/scripts/commit_guard_core.sh .agents/scripts/bash_gate_core.sh
        .agents/scripts/involve_core.sh .agents/scripts/memory_core.sh
        .agents/scripts/involve_common.sh .agents/scripts/memory_index.sh
    )) {
        print "FAIL\t$obsolete is obsolete and must not coexist with the canonical 8-script shared core\n" if -e $obsolete;
    }

    my @mhooks = qw(
        .claude/hooks/star_memory.sh .codex/hooks/star_memory.sh
        .cursor/hooks/star_memory.sh .kimi-code/hooks/star_memory.sh
        .dsh/hooks/star_memory.sh .pi/extensions/star-hooks/star_memory.sh
        .qwen/hooks/star_memory.sh .agy/hooks/star_memory.sh
        .devin/hooks/star_memory.sh
    );
    if (-f ".agents/scripts/memory.sh") {
        my $mc = slurp(".agents/scripts/memory.sh") // "";
        print "FAIL\t.agents/scripts/memory.sh no longer carries the memory index separator \x27 · \x27\n"
            if index($mc, " \xC2\xB7 ") < 0;
        print "FAIL\t.agents/scripts/memory.sh lost a spelling of the 180-day cutoff (-v-180d / \x27180 days ago\x27)\n"
            if index($mc, "-v-180d") < 0 || index($mc, "180 days ago") < 0;
        print "FAIL\t.agents/scripts/memory.sh no longer gates the stale mark on the literal type env\n"
            if index($mc, "f[\"type\"] == \"env\"") < 0;
        for my $f (@mhooks) {
            next unless -f $f;
            my $c = slurp($f) // "";
            if (index($c, "memory.sh") < 0 && index($c, " \xC2\xB7 ") < 0) {
                print "FAIL\t$f neither sources memory.sh nor carries the memory index separator \x27 · \x27\n";
            }
        }
    } else {
        for my $f (@mhooks) {
            my $c = slurp($f) // "";
            print "FAIL\t$f no longer carries the memory index separator \x27 · \x27\n"
                if index($c, " \xC2\xB7 ") < 0;
            print "FAIL\t$f lost a spelling of the 180-day cutoff (-v-180d / \x27180 days ago\x27)\n"
                if index($c, "-v-180d") < 0 || index($c, "180 days ago") < 0;
            print "FAIL\t$f no longer gates the stale mark on the literal type env\n"
                if index($c, "f[\"type\"] == \"env\"") < 0;
        }
    }
'; then
    hook_errors=1
fi

MEMORY_HOOKS=(
    .claude/hooks/star_memory.sh .codex/hooks/star_memory.sh
    .cursor/hooks/star_memory.sh .kimi-code/hooks/star_memory.sh
    .dsh/hooks/star_memory.sh .pi/extensions/star-hooks/star_memory.sh
    .qwen/hooks/star_memory.sh .agy/hooks/star_memory.sh
    .devin/hooks/star_memory.sh
)
memory_fixture="${TMP_DIR}/memory-fixture"
mkdir -p "${memory_fixture}/.star/memory/local" "${memory_fixture}/.agents"
cp -R .agents/scripts "${memory_fixture}/.agents/scripts"
printf -- '---\ntype: env\nscope: machine:box\nsummary: needs driver 535\nverified: 2025-01-01\n---\nbody\n' > "${memory_fixture}/.star/memory/old-driver.md"
printf -- '---\ntype: insight\nscope: plan:03\nsummary: seed 7 is the outlier\nverified: 2025-01-01\n---\nbody\n' > "${memory_fixture}/.star/memory/keep-seed.md"
printf -- '---\ntype: pref\nscope: global\nverified: 2026-09-01\n---\n\nThe first body line stands in.\n' > "${memory_fixture}/.star/memory/local/legacy.md"
idx=0
for f in "${MEMORY_HOOKS[@]}"; do
    idx=$(( idx + 1 ))
    [[ -f "${f}" ]] || continue
    mkdir -p "${memory_fixture}/$(dirname "${f}")"
    cp "${f}" "${memory_fixture}/${f}"
    (
        bash "${memory_fixture}/${f}" --list 2>/dev/null > "${TMP_DIR}/mem_${idx}.out"
    ) &
done
wait
idx=0
for f in "${MEMORY_HOOKS[@]}"; do
    idx=$(( idx + 1 ))
    [[ -f "${f}" ]] || continue
    listed="$(cat "${TMP_DIR}/mem_${idx}.out" 2>/dev/null || true)"
    if [[ "$(grep -c '^- ' <<< "${listed}")" != 3 || "$(grep -c '\[stale:' <<< "${listed}")" != 1 || "${listed}" != *"— The first body line stands in."* ]]; then
        fail "${f} --list does not index the fixture store (3 lines, 1 stale mark, legacy summary from the body):"
        printf '%s\n' "${listed:-<nothing>}" | sed 's/^/      /'
        hook_errors=1
    fi
done
rm -rf "${memory_fixture}" "${TMP_DIR}"/mem_*.out

model_check_dir="${TMP_DIR}/model-id-check"
mkdir -p "${model_check_dir}" || {
    fail "could not create the model-id check fixture directory"
    hook_errors=1
    model_check_dir=""
}
if [[ -n "${model_check_dir}" ]]; then
    model_rollout="${model_check_dir}/rollout.jsonl"
    model_artifact="${model_check_dir}/report.md"
    printf '%s\n' '{"type":"turn_context","payload":{"model":"gpt-5.6-sol"}}' > "${model_rollout}"

    printf '%s\n' '---' 'model_id: gpt-5' '---' > "${model_artifact}"
    model_check_output="$(bash .codex/hooks/star_model_id.sh --check \
        "${model_artifact}" "${model_rollout}" "gpt-5.6-sol" 2>&1)"
    model_check_rc=$?
    if (( model_check_rc == 0 )); then
        fail "model-id check accepted gpt-5 against rollout gpt-5.6-sol"
        hook_errors=1
    elif ! grep -qF "expected 'gpt-5.6-sol', found 'gpt-5'" <<< "${model_check_output}"; then
        fail "model-id mismatch failed without the expected diagnostic: ${model_check_output}"
        hook_errors=1
    else
        note "model-id check rejects gpt-5 against rollout gpt-5.6-sol"
    fi

    printf '%s\n' '---' 'model_id: gpt-5.6-sol' '---' > "${model_artifact}"
    if bash .codex/hooks/star_model_id.sh --check \
        "${model_artifact}" "${model_rollout}" "gpt-5.6-sol"; then
        note "model-id check accepts gpt-5.6-sol against rollout gpt-5.6-sol"
    else
        fail "model-id check rejected gpt-5.6-sol against rollout gpt-5.6-sol"
        hook_errors=1
    fi

    printf '%s\n' '---' 'model_id: unrecorded' '---' > "${model_artifact}"
    if bash .codex/hooks/star_model_id.sh --check "${model_artifact}" "" ""; then
        note "model-id check accepts unrecorded when rollout and session model are absent"
    else
        fail "model-id check rejected unrecorded with no rollout or session model"
        hook_errors=1
    fi

    rm -rf "${model_check_dir}"
fi
(( hook_errors == 0 )) && note "all three hooks present, executable, registered in all nine harnesses, each guard copy emitting its own harness's deny, and the session hooks agreed on the index separator and the 180-day aging rule"

# 10b. Config JSON syntax validation via .agents/scripts/json.sh across all
#      hook and project JSON configuration files.
section "Config JSON syntax"
json_cfg_errors=0
CONFIG_JSONS=(
    .agents/hooks.json
    .agents/skills.json
    .claude/settings.json
    .codex/hooks.json
    .cursor/hooks.json
    .devin/config.json
    .devin/hooks.v1.json
    .dsh/hooks.json
    .pi/settings.json
    .qwen/settings.json
)
missing_json=0
for cfg in "${CONFIG_JSONS[@]}"; do
    [[ -f "${cfg}" ]] || { fail "${cfg} is missing"; json_cfg_errors=1; missing_json=1; }
done
if (( missing_json == 0 )); then
    if ! cat "${CONFIG_JSONS[@]}" | star_json_awk \
        'END { r=stream(input); if(size(r)!=a(1)+0) exit 1; for(i=0;i<size(r);i++) if(type(get(r,i))!="object") exit 1 }' \
        "${#CONFIG_JSONS[@]}" >/dev/null 2>&1; then
        for cfg in "${CONFIG_JSONS[@]}"; do
            if ! star_json_eval 'if(type(r)!="object") exit 1' < "${cfg}" >/dev/null 2>&1; then
                fail "${cfg} is not a valid JSON object"
                json_cfg_errors=1
            fi
        done
    fi
fi
(( json_cfg_errors == 0 )) && note "all ${#CONFIG_JSONS[@]} harness/project JSON configs parse cleanly"

# 11. Heading structure matches across the six generated trees (inode-cached perl pass).
section "Heading structure (.claude / .cursor / .dsh / .kimi-code / .pi / .qwen)"
STRUCT_ROOTS=(.claude/skills .cursor/skills .dsh/skills .kimi-code/skills .pi/skills .qwen/skills)

norm_headings() { # $1 = file; prints one normalized heading per line
    awk '
        /^#/ {
            n = 0
            while (substr($0, n + 1, 1) == "#") n++
            if (n < 2 || n > 4) next
            if (substr($0, n + 1, 1) != " ") next
            line = $0
            p = index(line, "(")
            q = index(line, "（")
            if (q > 0 && (p == 0 || q < p)) p = q
            if (p > 0) line = substr(line, 1, p - 1)
            gsub(/`/, "", line)
            gsub(/[ \t]+/, " ", line)
            sub(/^ +/, "", line)
            sub(/ +$/, "", line)
            print tolower(line)
        }
    ' "$1"
}

struct_errors=0
struct_mismatch="${TMP_DIR}/struct-mismatch"
struct_meta="${TMP_DIR}/struct-meta"
if ! perl -CSD -Mutf8 -e '
    my $baseline = shift;
    (my $b = $baseline) =~ s{/skills$}{};
    my %want_root = map { $_ => 1 } split /,/, shift;
    my (%ino_seq, %seq, %seen, %base);

    sub headings_of {
        my ($p) = @_;
        my @st = stat($p);
        my $k = @st ? "$st[0]:$st[1]" : $p;
        if (!exists $ino_seq{$k}) {
            my $acc = "";
            if (open my $fh, "<:encoding(UTF-8)", $p) {
                while (my $line = <$fh>) {
                    next unless $line =~ /^(#{2,4}) /;
                    $line =~ s/\r?\n$//;
                    $line =~ s/[(（].*$//;
                    $line =~ s/`//g;
                    $line =~ s/[ \t]+/ /g;
                    $line =~ s/^ +| +$//g;
                    $acc .= lc($line) . "\n";
                }
                close $fh;
            }
            $ino_seq{$k} = $acc;
        }
        return $ino_seq{$k};
    }

    while (my $p = <STDIN>) {
        chomp $p;
        next unless $p =~ /\.md$/;
        next unless $p =~ m{^([^/]+/skills)/(.+)$};
        my ($root, $rel) = ($1, $2);
        next unless $want_root{$root};
        (my $tree = $root) =~ s{/skills$}{};
        $seen{$tree} = 1;
        $base{$rel} = 1 if $root eq $baseline;
        $seq{"$tree\0$rel"} = headings_of($p);
    }

    my @mismatches;
    for my $rel (keys %base) {
        my $bseq = $seq{"$b\0$rel"};
        for my $tree (keys %seen) {
            next if $tree eq $b;
            my $k = "$tree\0$rel";
            next unless exists $seq{$k};
            if ($seq{$k} ne $bseq) {
                push @mismatches, "$tree/skills/$rel";
            }
        }
    }
    for my $m (sort @mismatches) { print "MISMATCH\t$m\n"; }
    print "COUNT\t" . scalar(keys %base) . "\n";
' "${STRUCT_ROOTS[0]}" "$(IFS=,; echo "${STRUCT_ROOTS[*]}")" < "${ALL_SKILL_FILES}" > "${struct_meta}"; then
    fail "the heading-structure pass did not run to completion"
    struct_errors=1
fi
struct_files="$(awk -F'\t' '$1=="COUNT"{print $2}' "${struct_meta}")"
awk -F'\t' '$1=="MISMATCH"{print $2}' "${struct_meta}" > "${struct_mismatch}"
rm -f "${struct_meta}"
while IFS= read -r other; do
    [[ -n "${other}" ]] || continue
    rel="${other#*/skills/}"
    baseline_file="${STRUCT_ROOTS[0]}/${rel}"
    fail "${other}: heading structure differs from ${baseline_file}:"
    diff <(norm_headings "${baseline_file}") <(norm_headings "${other}") | sed 's/^/      /'
    struct_errors=1
done < "${struct_mismatch}"
rm -f "${struct_mismatch}"
(( struct_errors == 0 )) && note "heading structure matches across the ${#STRUCT_ROOTS[@]} trees (${struct_files} files)"

# 12. Frontmatter descriptions stay inside the SKILL.md spec limit (1024 chars)
#     and DSH's stricter 500-char catalog bound — single UTF-8 perl pass.
desc_lengths="${TMP_DIR}/desc-lengths"
perl -CSD -Mutf8 -e '
    while (my $path = <STDIN>) {
        chomp $path;
        next unless $path =~ m{/SKILL\.md$};
        open my $fh, "<:encoding(UTF-8)", $path or next;
        my ($fm, $grab, $body, $nr) = (0, 0, "", 0);
        while (my $line = <$fh>) {
            $line =~ s/\r?\n$//;
            $nr++;
            if ($nr == 1 && $line =~ /^---[ \t]*$/) { $fm = 1; next; }
            last if $fm && $line =~ /^---[ \t]*$/;
            if ($fm && $line =~ /^description:/) {
                $grab = 1;
                $line =~ s/^description:[ \t]*//;
                $line =~ s/^[>|][-+]?[ \t]*$//;
            } elsif ($fm && $grab && $line =~ /^[A-Za-z_-]+:/) {
                last;
            }
            if ($grab) {
                $line =~ s/^[ \t]+|[ \t]+$//g;
                if (length($line)) {
                    $body .= (length($body) ? " " : "") . $line;
                }
            }
        }
        close $fh;
        printf "%s\t%d\n", $path, length($body);
    }
' < "${ALL_SKILL_FILES}" > "${desc_lengths}"

section "Description length (<= ${DESC_MAX:=1024} characters, SKILL.md spec)"
desc_errors=0
while IFS=$'\t' read -r manifest len; do
    [[ -n "${manifest}" ]] || continue
    if (( len > DESC_MAX )); then
        fail "${manifest}: description is ${len} characters, over the ${DESC_MAX}-character SKILL.md limit"
        desc_errors=1
    fi
done < "${desc_lengths}"
(( desc_errors == 0 )) && note "all descriptions within ${DESC_MAX} characters in all ${#SKILL_ROOTS[@]} trees"

section "Description length in .dsh (<= ${DSH_DESC_MAX:=500}, DSH catalog bound)"
dsh_desc_errors=0
while IFS=$'\t' read -r manifest len; do
    [[ "${manifest}" == .dsh/skills/* ]] || continue
    if (( len > DSH_DESC_MAX )); then
        fail "${manifest}: description is ${len} characters; DSH truncates its catalog at ${DSH_DESC_MAX}, cutting the trailing trigger clause"
        dsh_desc_errors=1
    fi
done < "${desc_lengths}"
rm -f "${desc_lengths}"
(( dsh_desc_errors == 0 )) && note "every .dsh description survives DSH's ${DSH_DESC_MAX}-character catalog intact"

# 13. Skill helper scripts are byte-identical across the seven trees, and executable.
section "Skill script parity"
script_errors=0
if ! run_perl_report "Check 13" -e '
    my $base_root = shift;
    my (%by_rel, %by_base, %content, %inode);
    while (my $p = <STDIN>) {
        chomp $p;
        next unless $p =~ /\.(?:sh|py)$/;
        next unless $p =~ m{^([^/]+/skills)/(.+)$};
        my ($root, $rel) = ($1, $2);
        (my $base = $rel) =~ s{.*/}{};
        if ($rel =~ /\.sh$/ && !-x $p) {
            print "FAIL\t$p is not executable\n";
        }
        my @st = stat($p);
        my $ino = @st ? "$st[0]:$st[1]" : "";
        $inode{$p} = $ino;
        if ($ino ne "" && !exists $content{$ino}) {
            open my $fh, "<:raw", $p or next;
            local $/; $content{$ino} = <$fh>; close $fh;
        }
        $by_rel{$rel}{$root} = $p;
        push @{ $by_base{$base} }, $p;
    }
    sub same_bytes {
        my ($a, $b) = @_;
        return 1 if $inode{$a} ne "" && $inode{$a} eq $inode{$b};
        return ($content{$inode{$a}} // "") eq ($content{$inode{$b}} // "");
    }
    for my $rel (sort keys %by_rel) {
        my $base = $by_rel{$rel}{$base_root} or next;
        for my $root (sort keys %{ $by_rel{$rel} }) {
            next if $root eq $base_root;
            my $other = $by_rel{$rel}{$root};
            if (!same_bytes($base, $other)) {
                print "FAIL\t$other differs from $base; skill scripts must be byte-identical\n";
            }
        }
    }
    for my $base (sort keys %by_base) {
        my @paths = sort @{ $by_base{$base} };
        my $first = shift @paths;
        for my $p (@paths) {
            if (!same_bytes($first, $p)) {
                print "FAIL\t$p differs from $first; same-named skill scripts must be one shared file\n";
            }
        }
    }
' "${SKILL_ROOTS[0]}" < "${ALL_SKILL_FILES}"; then
    script_errors=1
fi
(( script_errors == 0 )) && note "skill helpers are byte-identical in all ${#SKILL_ROOTS[@]} trees; shell entrypoints are executable"

# 14. Top-level section parity between the authored source and Claude manifests.
section "Manifest section parity (.agents vs .claude)"
norm_sections() { # $1 = file; prints the file's normalized ## headings, sorted unique
    awk '
        /^## / {
            line = $0
            p = index(line, "(")
            q = index(line, "（")
            if (q > 0 && (p == 0 || q < p)) p = q
            if (p > 0) line = substr(line, 1, p - 1)
            gsub(/`/, "", line)
            gsub(/[ \t]+/, " ", line)
            sub(/^ +/, "", line)
            sub(/ +$/, "", line)
            print tolower(line)
        }
    ' "$1" | sort -u
}

section_errors=0
section_meta="${TMP_DIR}/section-meta"
perl -CSD -Mutf8 -e '
    my @skills = grep { length } split /,/, shift;
    sub secs {
        my ($p) = @_;
        open my $fh, "<:encoding(UTF-8)", $p or return "";
        my %s;
        while (my $line = <$fh>) {
            next unless $line =~ /^## /;
            $line =~ s/\r?\n$//;
            $line =~ s/[(（].*$//;
            $line =~ s/`//g;
            $line =~ s/[ \t]+/ /g;
            $line =~ s/^ +| +$//g;
            $s{ lc($line) } = 1;
        }
        close $fh;
        return join("\n", sort keys %s);
    }
    my $n = 0;
    for my $skill (@skills) {
        my ($b, $o) = (".agents/skills/$skill/SKILL.md", ".claude/skills/$skill/SKILL.md");
        next unless -f $b && -f $o;
        $n++;
        if (secs($b) ne secs($o)) {
            print "DIFF\t$skill\n";
        }
    }
    print "COUNT\t$n\n";
' "${SKILLS_CSV}" > "${section_meta}"
section_files="$(awk -F'\t' '$1=="COUNT"{print $2}' "${section_meta}")"
while IFS=$'\t' read -r tag skill; do
    [[ "${tag}" == "DIFF" ]] || continue
    baseline=".agents/skills/${skill}/SKILL.md"
    other=".claude/skills/${skill}/SKILL.md"
    fail "${other}: ## sections differ from ${baseline}:"
    diff <(norm_sections "${baseline}") <(norm_sections "${other}") | sed 's/^/      /'
    section_errors=1
done < "${section_meta}"
rm -f "${section_meta}"
(( section_errors == 0 )) && note ".claude manifests carry the same ## sections as the authored .agents source (${section_files} files)"

# 15. Every unique tracked shell script parses (`bash -n`), and every string
#     shared scripts match byte-exactly still has a producer in all 7 trees.
#     SHARED_SCRIPTS includes .agents/scripts/*.sh and .agents/scripts/*.awk
#     so canonical scan.sh under .agents/scripts/scan.sh is searched cleanly.
section "Grepped literals have a producer"
LITERAL_REGISTRY=(
    "Sub-plans|star-plan-decomposer/SKILL.md"
    "Revision History|star-plan-reviser/references/revision-rules.md"
    "Plan-level finding|star-plan-executor/assets/exec_log_template.md"
    "analysis:|star-plan-executor/assets/exec_log_template.md"
    "star-source-state|star-flow-status/scripts/source_state.sh"
    "方向性信号|star-plan-executor/assets/exec_log_template_zh.md"
    "[TBD]|star-plan-decomposer/SKILL.md"
    "【待定】|star-plan-decomposer/SKILL.md"
    "model_trail:|star-plan-coach/assets/plan_template.md"
    "model_id|star-code-reviewer/assets/code_review_template.md,star-plan-reviser/assets/review_report_template.md,star-refs-reviewer/references/refs-index-template.md"
    "review_gate:|star-code-reviewer/assets/code_review_template.md,star-code-reviewer/SKILL.md"
    "star-launch-receipt|star-plan-executor/assets/exec_log_template.md,star-plan-executor/SKILL.md"
    "finding_id|star-plan-reviser/assets/review_report_template.md,star-plan-reviser/SKILL.md"
)

literal_errors=0
unique_sh_list="${TMP_DIR}/unique-sh"
{
    git ls-files '*.sh'
    grep '\.sh$' "${ALL_SKILL_FILES}" || true
    find -L .agents/scripts -type f -name '*.sh' 2>/dev/null
} | sort -u | perl -ne '
    chomp;
    next unless -f $_;
    my @st = stat($_);
    next unless @st;
    my $k = "$st[0]:$st[1]";
    print "$_\n" unless $seen{$k}++;
' > "${unique_sh_list}"

unique_sh_count="$(wc -l < "${unique_sh_list}" | tr -d ' ')"
if (( unique_sh_count == 0 )); then
    fail "no shell scripts found; the literal registry has nothing to check against"
    literal_errors=1
else
    # Run bash -n in bounded parallel batches so 65+ scripts parse in ~0.15s.
    sh_err_dir="${TMP_DIR}/sh-errs"
    mkdir -p "${sh_err_dir}"
    idx=0
    while IFS= read -r script; do
        [[ -n "${script}" ]] || continue
        idx=$(( idx + 1 ))
        (
            if ! err="$(bash -n "${script}" 2>&1)"; then
                printf '%s\n%s\n' "${script}" "${err}" > "${sh_err_dir}/${idx}.err"
            fi
        ) &
        (( idx % 8 == 0 )) && wait
    done < "${unique_sh_list}"
    wait
    for ef in "${sh_err_dir}"/*.err; do
        [[ -f "${ef}" ]] || continue
        bad_script="$(head -n 1 "${ef}")"
        fail "${bad_script} does not parse:"
        tail -n +2 "${ef}" | sed 's/^/      /'
        literal_errors=1
    done
    rm -rf "${sh_err_dir}"
fi
rm -f "${unique_sh_list}"

registry_file="${TMP_DIR}/literal-registry"
printf '%s\n' "${LITERAL_REGISTRY[@]}" > "${registry_file}"
shared_search_list="${TMP_DIR}/shared-scripts"
{
    grep '\.sh$' "${ALL_SKILL_FILES}" || true
    find -L .agents/scripts -type f \( -name '*.sh' -o -name '*.awk' \) 2>/dev/null
} | sort -u | perl -ne '
    chomp;
    next unless -f $_;
    my @st = stat($_);
    next unless @st;
    my $k = "$st[0]:$st[1]";
    print "$_\n" unless $seen{$k}++;
' > "${shared_search_list}"

if ! run_perl_report "Check 15" -e '
    my ($reg_path, $scripts_path, $roots_csv) = @ARGV;
    my @roots = split /,/, $roots_csv;
    my @rows;
    open my $rfh, "<", $reg_path or die $!;
    while (<$rfh>) { chomp; next unless length; push @rows, $_; }
    close $rfh;

    my $all_scripts = "";
    open my $sfh, "<", $scripts_path or die $!;
    while (my $p = <$sfh>) {
        chomp $p;
        open my $fh, "<", $p or next;
        local $/; my $c = <$fh>; close $fh;
        $all_scripts .= "\n" . ($c // "");
    }
    close $sfh;

    my %cache;
    sub slurp_cached {
        my ($p) = @_;
        return undef unless -f $p;
        my @st = stat($p);
        my $k = @st ? "$st[0]:$st[1]" : $p;
        if (!exists $cache{$k}) {
            open my $fh, "<", $p or return undef;
            local $/; $cache{$k} = <$fh>; close $fh;
        }
        return $cache{$k};
    }

    for my $row (@rows) {
        my ($lit, $prods) = split /\|/, $row, 2;
        if (index($all_scripts, $lit) < 0) {
            print "FAIL\tno shared script matches on \x27$lit\x27 any more; drop the registry row or restore the match\n";
        }
        my @rels = split /,/, $prods;
        for my $root (@roots) {
            my $found = 0;
            for my $rel (@rels) {
                my $c = slurp_cached("$root/$rel");
                if (defined $c && index($c, $lit) >= 0) { $found = 1; last; }
            }
            if (!$found) {
                print "FAIL\t\x27$lit\x27 is matched byte-exactly by a shared script but no longer produced in $root (expected in: $prods)\n";
            }
        }
    }
' "${registry_file}" "${shared_search_list}" "${ROOTS_CSV}"; then
    literal_errors=1
fi
rm -f "${registry_file}" "${shared_search_list}"
(( literal_errors == 0 )) && note "${unique_sh_count} unique shell scripts parse; ${#LITERAL_REGISTRY[@]} grepped literals still produced in all ${#SKILL_ROOTS[@]} trees"

# 16. Numbered citations of AGENTS.md sections still name the section they claim.
section "AGENTS.md section citations"
AGENTS_SECTIONS=(
    "1|Think Before Coding"
    "2|Simplicity First"
    "3|Surgical Changes"
    "4|Goal-Driven Execution"
    "5|Research Workflow"
    "6|Reply Language"
    "7|Reply Wording"
    "8|Project Layout"
    "9|Project Runtime"
    "10|Project Memory"
    "11|Verification"
)
CITATION_LABELS=(
    "Project Layout|§[0-9]+ layout"
    "Project Layout|[Ll]ayout (conformance|rules) \((AGENTS\.md )?§[0-9]+\)"
    "Project Runtime|§[0-9]+ runtime"
    "Project Runtime|§[0-9]+: no hardcoded"
    "Simplicity First|§[0-9]+ simplicity"
    "Surgical Changes|§[0-9]+ surgical"
)
cite_errors=0
cite_checked=0

expected_map="$(printf '%s\n' "${AGENTS_SECTIONS[@]}" | sed 's/|/. /')"
actual_map="$(sed -nE 's/^## ([0-9]+\. .+)$/\1/p' AGENTS.md)"
if [[ "${expected_map}" != "${actual_map}" ]]; then
    fail "AGENTS.md section numbering or titles changed; citations elsewhere are numbered against the old map. Re-audit them, then update AGENTS_SECTIONS in this script:"
    diff <(printf '%s\n' "${expected_map}") <(printf '%s\n' "${actual_map}") | sed 's/^/      /'
    cite_errors=1
fi

cite_rules_file="${TMP_DIR}/cite-rules"
printf '%s\n' "${CITATION_LABELS[@]}" > "${cite_rules_file}"
cite_report="${TMP_DIR}/cite-report"
{
    grep '\.md$' "${ALL_SKILL_FILES}" || true
    find docs/mds/star-workflow -type f -name '*.md' 2>/dev/null
} | grep -v 'research-workflow-conventions' | sort | perl -CSD -Mutf8 -e '
    my ($rules_path) = @ARGV;
    my %sec_num;
    open my $afh, "<:encoding(UTF-8)", "AGENTS.md" or die $!;
    while (<$afh>) {
        if (/^## ([0-9]+)\. (.+?)\r?$/) { $sec_num{$2} //= $1; }
    }
    close $afh;

    my @rules;
    open my $rfh, "<:encoding(UTF-8)", $rules_path or die $!;
    while (my $row = <$rfh>) {
        chomp $row;
        next unless length $row;
        my ($title, $pat) = split /\|/, $row, 2;
        if (!exists $sec_num{$title}) {
            print "FAIL\tcitation rule names \x27$title\x27, which is no longer a heading in AGENTS.md\n";
            next;
        }
        push @rules, { title => $title, pat => $pat, re => qr/$pat/, want => $sec_num{$title}, hits => 0 };
    }
    close $rfh;

    # Single combined prefilter + inode cache: skip files without "§" entirely.
    my $combined = qr/@{[ join("|", map { "(?:$_->{pat})" } @rules) ]}/;
    my %ino_hits;
    while (my $file = <STDIN>) {
        chomp $file;
        my @st = stat($file);
        next unless @st;
        my $k = "$st[0]:$st[1]";
        if (!exists $ino_hits{$k}) {
            my @found;
            if (open my $fh, "<:encoding(UTF-8)", $file) {
                local $/; my $c = <$fh> // ""; close $fh;
                if (index($c, "\x{00A7}") >= 0 && $c =~ $combined) {
                    my $ln = 0;
                    for my $line (split /\n/, $c) {
                        $ln++;
                        next if index($line, "\x{00A7}") < 0;
                        for (my $ri = 0; $ri < @rules; $ri++) {
                            my $re = $rules[$ri]{re};
                            while ($line =~ /($re)/g) {
                                my $m = $1;
                                my ($got) = ($m =~ /([0-9]+)/);
                                push @found, [$ri, $ln, $m, $got];
                            }
                        }
                    }
                }
            }
            $ino_hits{$k} = \@found;
        }
        for my $hit (@{ $ino_hits{$k} }) {
            my ($ri, $ln, $m, $got) = @$hit;
            my $r = $rules[$ri];
            $r->{hits}++;
            if ($got ne $r->{want}) {
                print "FAIL\t$file:$ln: \"$m\" cites §$got, but \x27$r->{title}\x27 is AGENTS.md §$r->{want}\n";
            }
        }
    }

    my $total = 0;
    for my $r (@rules) {
        if ($r->{hits} == 0) {
            print "FAIL\tcitation rule \x27$r->{pat}\x27 matches nothing any more; drop the row or restore the citation\n";
        }
        $total += $r->{hits};
    }
    print "COUNT\t$total\n";
' "${cite_rules_file}" > "${cite_report}"
cite_checked="$(awk -F'\t' '$1=="COUNT"{print $2}' "${cite_report}")"
if ! consume_report < "${cite_report}"; then
    cite_errors=1
fi
rm -f "${cite_rules_file}" "${cite_report}"
(( cite_errors == 0 )) && note "AGENTS.md heading map pinned; ${cite_checked} labelled citations resolve"

# 17. The conventions document's numbered structure is pinned, and a workflow
#     doc with a Chinese edition stays line-aligned with it.
section "Conventions document structure"
CONV_EN="docs/mds/star-workflow/research-workflow-conventions.md"
CONV_HEADINGS=(
    '0. Vocabulary'
    '1. Git'
    '2. The STOP line'
    '3. `.env` and the project runtime'
    '4. Real dates'
    '5. Plan-name resolution'
    '6. Delegation'
    '7. Dialogue'
    '8. The output table'
    '9. Project layout'
    '10. The skill roster'
    '11. Execution branches and worktrees'
    '12. Project memory'
    '13. Harness adapters'
)
CONV_ITEMS=("1|6" "3|6" "4|3" "5|6" "6|10" "7|13" "10|8" "11|9")
CONV_MAX_SECTION="${CONV_HEADINGS[$(( ${#CONV_HEADINGS[@]} - 1 ))]%%.*}"

conv_items() { # $1 = file, $2 = section number -> top-level numbered items in it
    awk -v want="$2" '
        /^## / { n = $2; sub(/\./, "", n); insec = (n == want) }
        insec && /^[0-9]+\. / { c++ }
        END { print c + 0 }
    ' "$1"
}

conv_errors=0
expected_conv="$(printf '%s\n' "${CONV_HEADINGS[@]}")"
actual_conv="$(sed -nE 's/^## (.+)$/\1/p' "${CONV_EN}")"
if [[ "${expected_conv}" != "${actual_conv}" ]]; then
    fail "${CONV_EN} headings changed; skills cite this file as §n and §n.m. Re-audit the citations, then update CONV_HEADINGS in this script:"
    diff <(printf '%s\n' "${expected_conv}") <(printf '%s\n' "${actual_conv}") | sed 's/^/      /'
    conv_errors=1
fi
for row in "${CONV_ITEMS[@]}"; do
    sec="${row%%|*}"
    want="${row#*|}"
    got="$(conv_items "${CONV_EN}" "${sec}")"
    if [[ "${got}" != "${want}" ]]; then
        fail "${CONV_EN}: §${sec} carries ${got} numbered items, pinned at ${want} — every §${sec}.n citation past the change now points at a different item"
        conv_errors=1
    fi
done
if ! grep -Fqx '### Collaborative multi-agent sessions' "${CONV_EN}"; then
    fail "${CONV_EN}: missing §6 '### Collaborative multi-agent sessions' subsection"
    conv_errors=1
fi
if ! grep -Fqx '### Multi-agent adapters' "${CONV_EN}"; then
    fail "${CONV_EN}: missing §13 '### Multi-agent adapters' subsection"
    conv_errors=1
fi
if ! grep -Fq 'collaborative multi-agent' AGENTS.md; then
    fail "AGENTS.md: missing multi-agent collaboration boundaries in §5"
    conv_errors=1
fi
if ! grep -Fqx '## Parallel and multi-agent coordination' .agents/commands/star-auto.md; then
    fail ".agents/commands/star-auto.md: missing '## Parallel and multi-agent coordination' section"
    conv_errors=1
fi
if ! grep -Fq 'launch_state.sh' .agents/commands/star-auto.md; then
    fail ".agents/commands/star-auto.md: missing required 'launch_state.sh' launch/receipt contract"
    conv_errors=1
fi
for forbidden_phrase in 'Never on a timer' 'no log read, no status pass, no watch'; do
    if grep -Fq "${forbidden_phrase}" .agents/commands/star-auto.md; then
        fail ".agents/commands/star-auto.md: re-introduced removed monitoring prohibition '${forbidden_phrase}'"
        conv_errors=1
    fi
done
while IFS= read -r en_doc; do
    zh_doc="${en_doc%.md}.zh-CN.md"
    [[ -f "${zh_doc}" ]] || continue
    en_lines="$(wc -l < "${en_doc}" | tr -d ' ')"
    zh_lines="$(wc -l < "${zh_doc}" | tr -d ' ')"
    if [[ "${en_lines}" != "${zh_lines}" ]]; then
        fail "${en_doc} is ${en_lines} lines and ${zh_doc} is ${zh_lines}; the workflow docs are kept line-aligned so cross-language diffs stay readable"
        conv_errors=1
    fi
done < <(find docs/mds/star-workflow -type f -name '*.md' ! -name '*.zh-CN.md' | sort)
(( conv_errors == 0 )) && note "conventions headings and item counts pinned; workflow docs line-aligned en/zh"

# 18. The skills guide and the two READMEs stay tied to the skills they describe.
section "Skills guide coverage"
GUIDES=("docs/mds/star-workflow/research-workflow-skills.md|guide"
        "docs/mds/star-workflow/research-workflow-skills.zh-CN.md|guide"
        "README.md|readme"
        "README.zh-CN.md|readme")
guide_errors=0
CONV_ITEMS_CSV="$(IFS=,; echo "${CONV_ITEMS[*]}")"
GUIDES_CSV="$(IFS=,; echo "${GUIDES[*]}")"
if ! run_perl_report "Check 18" -CSD -Mutf8 -e '
    use File::Basename qw(dirname);
    my @guides = split /,/, shift;
    my @skills = grep { length } split /,/, shift;
    my $max_sec = shift() + 0;
    my %item_max = map { my ($s, $n) = split /\|/; ($s => $n + 0) } split /,/, shift;

    sub anchor_of {
        my ($s) = @_;
        $s = lc($s);
        $s =~ s/[`\$.,:;?!()\[\]{}"\x27\/\\|<>*#+=~^&%@]//g;
        $s =~ s/[\x{2014}\x{2013}\x{ff1f}\x{ff01}\x{ff0c}\x{3001}\x{ff1a}\x{ff1b}\x{3002}\x{ff08}\x{ff09}\x{201c}\x{201d}\x{2018}\x{2019}]//g;
        $s =~ s/ /-/g;
        return $s;
    }

    for my $row (@guides) {
        my ($guide, $mode) = split /\|/, $row, 2;
        if (!-f $guide) { print "FAIL\t$guide is missing\n"; next; }
        open my $fh, "<:encoding(UTF-8)", $guide or do { print "FAIL\t$guide cannot be read\n"; next };
        my @lines = <$fh>;
        close $fh;
        my $content = join("", @lines);
        my $dir = dirname($guide);

        if ($mode eq "guide") {
            my @h2 = grep { /^## / } @lines;
            if (scalar(@h2) != 4) {
                print "FAIL\t$guide: has " . scalar(@h2) . " top-level ## sections, expected 4\n";
            }
            my @skill_h3 = map { /^### (star-[a-z-]+)\r?$/ ? ($1) : () } @lines;
            for my $skill (@skills) {
                my $n = grep { $_ eq $skill } @skill_h3;
                if ($n != 1) {
                    print "FAIL\t$guide: $n ### sections for $skill, expected 1 — a skill was added, removed, or renamed without the guide\n";
                }
            }
            my $sections = scalar(@skill_h3);
            my $exp = scalar(@skills);
            if ($sections != $exp) {
                print "FAIL\t$guide has $sections per-skill ### sections for $exp skills\n";
            }
        } else {
            for my $skill (@skills) {
                my $q = quotemeta($skill);
                if ($content !~ /$q(?:[^A-Za-z0-9_-]|$)/m) {
                    print "FAIL\t$guide never names $skill — a skill was added or renamed without the landing page\n";
                }
            }
            my @req_h2 = ($guide eq "README.md")
                ? ("## Requirements", "## Agent harnesses", "## Change log", "## Citation", "## License")
                : ("## 环境依赖", "## 支持的 Agent 宿主", "## 更新日志", "## 引用", "## 许可证");
            for my $h (@req_h2) {
                my $qh = quotemeta($h);
                if ($content !~ /^$qh\r?$/m) {
                    print "FAIL\t$guide is missing required top-level section: $h\n";
                }
            }
            my $cl_hdr = ($guide eq "README.md") ? "## Change log" : "## 更新日志";
            my $in_cl = 0;
            my ($cl_link, $cl_bullets) = (0, 0);
            for my $line (@lines) {
                if ($line =~ /^## /) {
                    $in_cl = ($line =~ /^\Q$cl_hdr\E\r?$/) ? 1 : 0;
                    next;
                }
                next unless $in_cl;
                $cl_link = 1 if index($line, "CHANGELOG.md") >= 0;
                $cl_bullets++ if $line =~ /^- \*\*[0-9]{4}-[0-9]{2}-[0-9]{2}\*\*/;
            }
            if (!$cl_link || $cl_bullets > 0) {
                print "FAIL\t$guide: $cl_hdr must be a concise link to CHANGELOG.md (no inline date bullets)\n";
            }
        }

        my (%targets, %anchors, %cites, %headings);
        for my $line (@lines) {
            chomp $line;
            if ($line =~ /^#{2,3} (.+)$/) { $headings{ anchor_of($1) } = 1; }
            while ($line =~ /\]\(([^)#][^)]*)\)/g) {
                my $t = $1;
                $t =~ s/#.*$//;
                next if $t eq "" || $t =~ /^(?:https?|mailto):/;
                $targets{$t} = 1;
            }
            while ($line =~ /\]\(#([^)]+)\)/g) { $anchors{$1} = 1; }
            while ($line =~ /(?:conventions|规约) §([0-9]+(?:\.[0-9]+)?)/g) { $cites{$1} = 1; }
            if (index($line, "research-workflow-conventions") >= 0) {
                while ($line =~ /§([0-9]+(?:\.[0-9]+)?)/g) { $cites{$1} = 1; }
            }
        }

        for my $t (sort keys %targets) {
            print "FAIL\t$guide: link target $t does not exist\n" unless -e "$dir/$t";
        }
        for my $cite (sort keys %cites) {
            my ($sec, $item) = split /\./, $cite, 2;
            if ($sec + 0 > $max_sec) {
                print "FAIL\t$guide: cites conventions §$cite, which has no such section\n";
            } elsif (defined $item && exists $item_max{$sec} && $item + 0 > $item_max{$sec}) {
                print "FAIL\t$guide: cites conventions §$cite, but §$sec has only $item_max{$sec} items\n";
            }
        }
        for my $a (sort keys %anchors) {
            print "FAIL\t$guide: in-page link #$a matches no heading\n" unless $headings{$a};
        }
    }
' "${GUIDES_CSV}" "${SKILLS_CSV}" "${CONV_MAX_SECTION}" "${CONV_ITEMS_CSV}"; then
    guide_errors=1
fi
(( guide_errors == 0 )) && note "skills guide covers every skill once, links and anchors resolve, conventions citations land"

# 18b. Landing pages (docs/htmls/star*.html): 15 skills, 9 harnesses, valid
#      local ./srcs/ assets, and zero hardcoded /STAR/ links.
section "Landing pages (docs/htmls/star*.html)"
html_errors=0
for idx in docs/index.html docs/index_zh.html; do
    if [[ ! -f "${idx}" ]]; then
        fail "${idx} does not resolve to an existing landing page"
        html_errors=1
    fi
done
if ! run_perl_report "Check 18b" -CSD -Mutf8 -e '
    my @skills = grep { length } split /,/, shift;
    my @harnesses = ("Antigravity", "Codex", "Claude", "Cursor", "Devin", "DSH", "Kimi", "Pi", "Qwen Code");
    for my $page ("docs/htmls/star.html", "docs/htmls/star_zh.html") {
        if (!-f $page) { print "FAIL\t$page is missing\n"; next; }
        open my $fh, "<:encoding(UTF-8)", $page or do { print "FAIL\t$page cannot be read\n"; next };
        local $/; my $c = <$fh>; close $fh;

        for my $skill (@skills) {
            print "FAIL\t$page omits workflow skill $skill\n" if index($c, "<code>$skill</code>") < 0;
        }
        for my $h (@harnesses) {
            print "FAIL\t$page omits supported harness $h\n" if index($c, $h) < 0;
        }
        if ($c !~ m{<b>15</b>} || $c !~ m{<b>9</b>}) {
            print "FAIL\t$page hero stats must report 15 skills and 9 harnesses\n";
        }
        while ($c =~ /(?:href|src)="(\/STAR\/[^"]*)"/g) {
            print "FAIL\t$page contains hardcoded /STAR/ link: $1\n";
        }
        my %srcs;
        while ($c =~ /(?:href|src)="(\.\/srcs\/[^"]+)"/g) { $srcs{$1} = 1; }
        print "FAIL\t$page references no local ./srcs/ assets\n" unless %srcs;
        for my $ref (sort keys %srcs) {
            for my $base ("docs", "docs/htmls") {
                print "FAIL\t$page: asset $ref does not resolve at $base/$ref\n" unless -f "$base/$ref";
            }
        }
    }
' "${SKILLS_CSV}"; then
    html_errors=1
fi
(( html_errors == 0 )) && note "docs/htmls/star*.html list all 15 skills and 9 harnesses, local ./srcs/ assets resolve, and no hardcoded /STAR/ links remain"

# 19. Skills expose shared environment and language controls.
section "Shared environment and language controls"
control_errors=0
if ! run_perl_report "Check 19" -e '
    my @roots = split /,/, shift;
    my @skills = grep { length } split /,/, shift;
    my @keys = qw(STAR_LANG INVOLVE STAR_ .env);
    for my $root (@roots) {
        for my $skill (@skills) {
            my $p = "$root/$skill/SKILL.md";
            next unless -f $p;
            open my $fh, "<", $p or next;
            local $/; my $c = <$fh>; close $fh;
            for my $k (@keys) {
                print "FAIL\t$p: missing shared environment control $k\n" if index($c, $k) < 0;
            }
        }
    }
' "${ROOTS_CSV}" "${SKILLS_CSV}"; then
    control_errors=1
fi
(( control_errors == 0 )) && note "all manifests expose language, involvement and model controls"

# 22. Delegation tool names stay native to each harness (whole-file prefilter + inode cache).
section "Delegation vocabulary"
delegation_errors=0
if ! run_perl_report "Check 22" -e '
    my $re_neutral = qr/spawn_agent|star_subagent|(?:^|[^A-Za-z0-9_])(?:sub)?agent_type:|`Agent`|`Task`/m;
    my $re_foreign = qr/spawn_agent|(?:^|[^A-Za-z0-9_])agent_type:/m;
    my %want = map { $_ => 1 } qw(.agents/skills .claude/skills .cursor/skills .kimi-code/skills .qwen/skills);
    my (%slurp, %scan, @neutral, @foreign);

    while (my $p = <STDIN>) {
        chomp $p;
        next unless $p =~ /\.md$/;
        next unless $p =~ m{^([^/]+/skills)/};
        my $root = $1;
        next unless $want{$root};
        my $mode = $root eq ".agents/skills" ? "N" : "F";
        my @st = stat($p);
        next unless @st;
        my $ino = "$st[0]:$st[1]";
        my $ck = "$mode|$ino";
        if (!exists $scan{$ck}) {
            if (!exists $slurp{$ino}) {
                open my $fh, "<", $p or do { $slurp{$ino} = ""; next };
                local $/; $slurp{$ino} = <$fh> // ""; close $fh;
            }
            my $c = $slurp{$ino};
            my $re = $mode eq "N" ? $re_neutral : $re_foreign;
            my @found;
            if ($c =~ $re) {
                my @ls = split /\n/, $c;
                for (my $i = 0; $i < @ls; $i++) {
                    my $line = $ls[$i]; $line =~ s/\r$//;
                    push @found, [$i + 1, $line] if $line =~ $re;
                }
            }
            $scan{$ck} = \@found;
        }
        for my $h (@{ $scan{$ck} }) {
            if ($mode eq "N") { push @neutral, substr("$p:$h->[0]:$h->[1]", 0, 140); }
            else              { push @foreign, "$p:$h->[0]:$h->[1]"; }
        }
    }
    if (@neutral) {
        print "FAIL\t.agents/skills names a harness\x27s delegation tool or type key, and it is the neutral root:\n";
        my $n = @neutral < 5 ? @neutral : 5;
        for (my $i = 0; $i < $n; $i++) { print "DETAIL\t$neutral[$i]\n"; }
    }
    if (@foreign) {
        print "FAIL\tnon-Codex skill tree contains Codex delegation vocabulary:\n";
        for my $h (@foreign) { print "DETAIL\t$h\n"; }
    }
' < "${ALL_SKILL_FILES}"; then
    delegation_errors=1
fi
(( delegation_errors == 0 )) && note "the neutral tree names no delegation tool or type key, and no tree carries another's"

# 23. Every tree names only its own harness's tools — whole-file prefilter +
#     per-(tree, inode) caching.
section "Harness tool vocabulary"
vocab_errors=0
if ! run_perl_report "Check 23" -e '
    my %want_re = (
        ".claude/skills"    => qr/`Read`/,
        ".kimi-code/skills" => qr/`Read`/,
        ".cursor/skills"    => qr/`Read`/,
        ".qwen/skills"      => qr/`read_file`/,
        ".pi/skills"        => qr/`read`/,
        ".dsh/skills"       => qr/`read`/,
    );
    my %want_label = (
        ".claude/skills"    => "`Read`",
        ".kimi-code/skills" => "`Read`",
        ".cursor/skills"    => "`Read`",
        ".qwen/skills"      => "`read_file`",
        ".pi/skills"        => "`read`",
        ".dsh/skills"       => "`read`",
    );
    my %banned_re = (
        ".claude/skills"    => qr/\b(?:Shell|ReadFile|AskQuestion|ask_user_question|request_user_input|star_questionnaire)\b/,
        ".kimi-code/skills" => qr/\b(?:Shell|ReadFile|AskQuestion|ask_user_question|request_user_input|star_questionnaire)\b/,
        ".cursor/skills"    => qr/\b(?:Bash|ReadFile|AskUserQuestion|ask_user_question|request_user_input|star_questionnaire)\b/,
        ".agents/skills"    => qr/(?:\b(?:Bash|Shell|ReadFile|AskUserQuestion|AskQuestion|ask_user_question|ask_question|request_user_input|star_questionnaire|SwitchMode|invoke_subagent|run_subagent|update_plan|EnterPlanMode|ExitPlanMode|enter_plan_mode|exit_plan_mode)\b|`(?:Read|read|read_file|run_shell_command)`)/,
        ".qwen/skills"      => qr/(?:\b(?:Bash|Shell|ReadFile|AskUserQuestion|AskQuestion|request_user_input|star_questionnaire)\b|`Read`)/,
        ".pi/skills"        => qr/(?:\b(?:Bash|Shell|ReadFile|AskUserQuestion|AskQuestion|ask_user_question|request_user_input)\b|`Read`)/,
        ".dsh/skills"       => qr/(?:\b(?:Bash|Shell|ReadFile|AskUserQuestion|AskQuestion|request_user_input|star_questionnaire)\b|`Read`)/,
    );
    my %allowed_sub = (
        ".claude/skills"    => qr/^(?:Explore|general-purpose|star-plan|star-exec|star-read)$/,
        ".cursor/skills"    => qr/^(?:explore)$/,
        ".kimi-code/skills" => qr/^(?:explore|coder)$/,
        ".qwen/skills"      => qr/^(?:Explore|general-purpose|fork)$/,
    );
    my %allowed_label = (
        ".claude/skills"    => "Explore|general-purpose|star-plan|star-exec|star-read",
        ".cursor/skills"    => "explore",
        ".kimi-code/skills" => "explore|coder",
        ".qwen/skills"      => "Explore|general-purpose|fork",
    );

    sub read_roster {
        my ($glob) = @_;
        my %r;
        for my $f (glob($glob)) {
            open my $fh, "<", $f or next;
            while (<$fh>) { if (/^name:\s*(\S+)/) { $r{$1} = 1; last; } }
            close $fh;
        }
        return %r;
    }
    my %claude_roster = read_roster(".claude/agents/*.md");
    my %pi_roster     = read_roster(".pi/agents/*.md");

    my (%slurp, %banned_hits, %want_found, %bad_sub, %claude_named, @pi_types, %pi_named, @dsh_types);
    my %ino_scanned;
    while (my $p = <STDIN>) {
        chomp $p;
        next unless $p =~ /\.md$/;
        next unless $p =~ m{^([^/]+/skills)/};
        my $root = $1;
        my @st = stat($p);
        next unless @st;
        my $ino = "$st[0]:$st[1]";
        my $ck = "$root|$ino";
        if (!exists $ino_scanned{$ck}) {
            if (!exists $slurp{$ino}) {
                open my $fh, "<", $p or do { $slurp{$ino} = ""; next };
                local $/; $slurp{$ino} = <$fh> // ""; close $fh;
            }
            my $c = $slurp{$ino};
            my $bre = $banned_re{$root};
            my $wre = $want_re{$root};
            my $are = $allowed_sub{$root};

            my $has_want = ($wre && $c =~ $wre) ? 1 : 0;
            my (@bh, @bs, @cn, @pt, @pn, @dt);
            if ($bre && $c =~ $bre) {
                my @ls = split /\n/, $c;
                for (my $i = 0; $i < @ls; $i++) {
                    my $line = $ls[$i]; $line =~ s/\r$//;
                    push @bh, [$i + 1, $line] if $line =~ $bre;
                }
            }
            if ($are && index($c, "subagent_type:") >= 0) {
                my @ls = split /\n/, $c;
                for (my $i = 0; $i < @ls; $i++) {
                    my $line = $ls[$i]; $line =~ s/\r$//;
                    while ($line =~ /subagent_type: ([A-Za-z_-]+)/g) {
                        my $v = $1;
                        push @bs, [$i + 1, $v] if $v !~ $are;
                        push @cn, $v if $root eq ".claude/skills" && $v =~ /^star-[a-z-]+$/;
                    }
                }
            }
            if ($root eq ".pi/skills") {
                if ($c =~ /subagent_type|spawn_agent|agent_type/) {
                    my @ls = split /\n/, $c;
                    for (my $i = 0; $i < @ls; $i++) {
                        my $line = $ls[$i]; $line =~ s/\r$//;
                        push @pt, [$i + 1, $line] if $line =~ /subagent_type|spawn_agent|agent_type/;
                    }
                }
                while ($c =~ /agent: "([a-z0-9-]+)"/g) { push @pn, $1; }
            }
            if ($root eq ".dsh/skills" && $c =~ /subagent_type|spawn_agent|agent_type/) {
                my @ls = split /\n/, $c;
                for (my $i = 0; $i < @ls; $i++) {
                    my $line = $ls[$i]; $line =~ s/\r$//;
                    push @dt, [$i + 1, $line] if $line =~ /subagent_type|spawn_agent|agent_type/;
                }
            }
            $ino_scanned{$ck} = [$has_want, \@bh, \@bs, \@cn, \@pt, \@pn, \@dt];
        }
        my ($hw, $bh, $bs, $cn, $pt, $pn, $dt) = @{ $ino_scanned{$ck} };
        $want_found{$root} = 1 if $hw;
        for my $h (@$bh) { push @{ $banned_hits{$root} }, substr("$p:$h->[0]:$h->[1]", 0, 140); }
        for my $h (@$bs) { push @{ $bad_sub{$root} }, "$p:$h->[0]:subagent_type: $h->[1]"; }
        $claude_named{$_} = 1 for @$cn;
        for my $h (@$pt) { push @pi_types, substr("$p:$h->[0]:$h->[1]", 0, 140); }
        $pi_named{$_} = 1 for @$pn;
        for my $h (@$dt) { push @dsh_types, substr("$p:$h->[0]:$h->[1]", 0, 140); }
    }

    for my $root (qw(.claude/skills .kimi-code/skills .cursor/skills .agents/skills .qwen/skills .pi/skills .dsh/skills)) {
        if ($banned_hits{$root}) {
            print "FAIL\t$root: names a tool this harness does not have:\n";
            my $arr = $banned_hits{$root};
            my $n = @$arr < 5 ? @$arr : 5;
            for (my $i = 0; $i < $n; $i++) { print "DETAIL\t$arr->[$i]\n"; }
        }
        if ($want_re{$root} && !$want_found{$root}) {
            print "FAIL\t$root: no file names its file reader ($want_label{$root})\n";
        }
    }
    for my $root (qw(.claude/skills .cursor/skills .kimi-code/skills .qwen/skills)) {
        if ($bad_sub{$root}) {
            print "FAIL\t$root: subagent_type outside this harness\x27s published types ($allowed_label{$root}):\n";
            for my $h (@{ $bad_sub{$root} }) { print "DETAIL\t$h\n"; }
        }
    }
    my @claude_unk = grep { !$claude_roster{$_} } sort keys %claude_named;
    if (@claude_unk) {
        print "FAIL\t.claude/skills dispatches to an agent that is not in .claude/agents:\n";
        for my $u (@claude_unk) { print "DETAIL\t$u\n"; }
    }
    if (@pi_types) {
        print "FAIL\t.pi/skills: names a delegation type, and Pi\x27s star_subagent takes an agent name instead:\n";
        my $n = @pi_types < 5 ? @pi_types : 5;
        for (my $i = 0; $i < $n; $i++) { print "DETAIL\t$pi_types[$i]\n"; }
    }
    if (!%pi_roster) {
        print "FAIL\t.pi/agents holds no agent definitions, and .pi/skills dispatches to them.\n";
    } else {
        my @pi_unk = grep { !$pi_roster{$_} } sort keys %pi_named;
        if (@pi_unk) {
            print "FAIL\t.pi/skills dispatches to an agent that is not in .pi/agents:\n";
            for my $u (@pi_unk) { print "DETAIL\t$u\n"; }
        }
    }
    if (@dsh_types) {
        print "FAIL\t.dsh/skills: names a delegation type, and DSH\x27s subagent tool takes none:\n";
        my $n = @dsh_types < 5 ? @dsh_types : 5;
        for (my $i = 0; $i < $n; $i++) { print "DETAIL\t$dsh_types[$i]\n"; }
    }
' < "${ALL_SKILL_FILES}"; then
    vocab_errors=1
fi
(( vocab_errors == 0 )) && note "each tree names only its own harness's file reader, terminal, and question tool"

# 24. Every reference/asset/script path named by a skill exists, and every
#     shipped reference file is named by its skill — single-pass inode-cached perl.
section "Reference paths a skill names"
ref_errors=0
ref_report="${TMP_DIR}/ref-report"
if ! perl -e '
    my @roots = split /,/, shift;
    my @skills = grep { length } split /,/, shift;

    my (%exists_in_skill, %exists_in_root, %skill_mds, %skill_refs);
    while (my $p = <STDIN>) {
        chomp $p;
        next unless $p =~ m{^([^/]+/skills)/([^/]+)/(.+)$};
        my ($root, $skill, $rel) = ($1, $2, $3);
        $exists_in_skill{$root}{$skill}{$rel} = 1;
        $exists_in_root{$root}{$rel} = 1;
        if ($rel =~ /\.md$/) {
            push @{ $skill_mds{$root}{$skill} }, [$p, $rel];
            if ($rel =~ m{^references/([^/]+\.md)$}) {
                push @{ $skill_refs{$root}{$skill} }, [$p, $1];
            }
        }
    }

    my (%ino_bt, %ino_refnames);
    sub scan_md {
        my ($p) = @_;
        my @st = stat($p);
        my $k = @st ? "$st[0]:$st[1]" : $p;
        if (!exists $ino_bt{$k}) {
            my (%bt, %rn);
            if (open my $fh, "<", $p) {
                local $/; my $c = <$fh> // ""; close $fh;
                while ($c =~ /`((?:references|assets|scripts)\/[^`\s]+)`/g) {
                    my $ref = $1;
                    next if $ref =~ /[*<]/;
                    $bt{$ref} = 1;
                }
                while ($c =~ m{references/([A-Za-z0-9_.-]+\.md)}g) { $rn{$1} = 1; }
            }
            $ino_bt{$k} = [ sort keys %bt ];
            $ino_refnames{$k} = \%rn;
        }
        return ($ino_bt{$k}, $ino_refnames{$k});
    }

    my $checked = 0;
    for my $root (@roots) {
        for my $skill (@skills) {
            my $d = "$root/$skill";
            my (%named, %ref_mentioned_by);
            for my $entry (@{ $skill_mds{$root}{$skill} // [] }) {
                my ($path, $rel) = @$entry;
                (my $bname = $rel) =~ s{.*/}{};
                my ($bt, $rn) = scan_md($path);
                $named{$_} = 1 for @$bt;
                for my $rname (keys %$rn) { $ref_mentioned_by{$rname}{$bname} = 1; }
            }
            for my $p (sort keys %named) {
                $checked++;
                next if $exists_in_skill{$root}{$skill}{$p} || $exists_in_root{$root}{$p};
                print "FAIL\t$d: names $p, which exists in no skill of $root\n";
            }
            for my $entry (@{ $skill_refs{$root}{$skill} // [] }) {
                my ($rpath, $b) = @$entry;
                (my $base = $b) =~ s/_zh\.md$/.md/;
                (my $zh = $base) =~ s/\.md$/_zh.md/;
                my $namers = $ref_mentioned_by{$base} // {};
                my $found = 0;
                for my $nb (keys %$namers) {
                    if ($nb ne $base && $nb ne $zh) { $found = 1; last; }
                }
                if (!$found) {
                    print "FAIL\t$rpath: no file in $skill names references/$base; a moved section left it behind\n";
                }
            }
        }
    }
    print "COUNT\t$checked\n";
' "${ROOTS_CSV}" "${SKILLS_CSV}" < "${ALL_SKILL_FILES}" > "${ref_report}"; then
    fail "Check 24: internal checker error"
    ref_errors=1
fi
ref_checked="$(awk -F'\t' '$1=="COUNT"{print $2}' "${ref_report}")"
if ! consume_report < "${ref_report}"; then
    ref_errors=1
fi
rm -f "${ref_report}"
(( ref_errors == 0 )) && note "${ref_checked} reference paths resolve, and every reference file is named by the skill that ships it"

# 25. Every skill names its tier on one "**Tier:**" line at the head of Workflow.
section "Tier line"
tier_errors=0
if ! run_perl_report "Check 25" -e '
    my @roots = split /,/, shift;
    my @skills = grep { length } split /,/, shift;
    my $conv = shift;
    my %roster;
    open my $cfh, "<", $conv or die $!;
    while (<$cfh>) {
        if (/^\| `(star-[a-z-]+)`(?: †)? \| (plan|exec|read) \|/) { $roster{$1} = uc($2); }
    }
    close $cfh;

    for my $root (@roots) {
        for my $skill (@skills) {
            my $p = "$root/$skill/SKILL.md";
            next unless -f $p;
            open my $fh, "<", $p or next;
            my ($restate, $wf_at, $first_step, @tier_lines, @tier_vals) = (0, 0, 0);
            my $ln = 0;
            while (my $line = <$fh>) {
                $ln++;
                $line =~ s/\r?\n$//;
                $restate = 1 if $line =~ /^\*\*(?:Where this run executes\.|READ-tier entry on this harness\.)\*\*/;
                $wf_at = $ln if !$wf_at && $line =~ /^## Workflow/;
                $first_step = $ln if $wf_at && !$first_step && $ln > $wf_at && $line =~ /^### /;
                if ($line =~ /^\*\*Tier:\*\* ([A-Z]+)/) {
                    push @tier_lines, $ln; push @tier_vals, $1;
                } elsif ($line =~ /^\*\*Tier:\*\* /) {
                    push @tier_lines, $ln; push @tier_vals, "";
                }
            }
            close $fh;

            if ($restate) {
                print "FAIL\t$p: restates the run-location notice or hands the whole run to a READ delegate; AGENTS.md and conventions §10.8 hold that rule\n";
            }
            my $n = scalar(@tier_lines);
            if ($n != 1) {
                print "FAIL\t$p: $n Tier lines, expected exactly 1\n";
                next;
            }
            my $want = $roster{$skill} // "";
            my $got  = $tier_vals[0];
            if ($want eq "" || $got ne $want) {
                my $w = $want ne "" ? $want : "no tier";
                print "FAIL\t$p: Tier line names $got, but the conventions §10 roster gives $w\n";
            }
            my $at = $tier_lines[0];
            if (!$wf_at || $at < $wf_at || ($first_step && $at > $first_step)) {
                print "FAIL\t$p: the Tier line is not at the head of Workflow (after its heading, before its first step)\n";
            }
        }
    }
' "${ROOTS_CSV}" "${SKILLS_CSV}" "${CONVENTIONS}"; then
    tier_errors=1
fi
(( tier_errors == 0 )) && note "every skill names its roster tier on one Tier line at the head of its Workflow; none restates the run-location notice"

# 26. The versioned memory store ships as its template.
section "Upstream memory store ships as its template"
MEMORY_TEMPLATE_FILES='.star/memory/.gitkeep'
tracked_memory="$(git ls-files .star/memory)"
if [[ "${tracked_memory}" == "${MEMORY_TEMPLATE_FILES}" ]]; then
    note ".star/memory/ tracks only the files the template ships"
else
    fail ".star/memory/ tracks more than the template ships; STAR's own memories belong under the git-ignored .star/memory/local/:"
    diff <(printf '%s\n' "${MEMORY_TEMPLATE_FILES}") <(printf '%s\n' "${tracked_memory}") | sed 's/^/      /'
fi

printf '\n'
if (( FAILURES > 0 )); then
    printf '%d check(s) failed.\n' "${FAILURES}"
    exit 1
fi
printf 'All consistency checks passed.\n'
