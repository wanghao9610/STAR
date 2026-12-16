#!/usr/bin/env bash
# Offline regressions for port.sh / port.pl: helper links, two-stage Markdown
# porting, frontmatter sync/preservation, symlink promotion/demotion, and --regen.
set -euo pipefail
ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
trees=(claude cursor dsh kimi-code pi qwen)
mkdir -p "$fixture/.github/scripts/port" "$fixture/.agents/skills/example/scripts"
for tree in "${trees[@]}"; do printf 'sentinel\tchanged\n' > "$fixture/.github/scripts/port/$tree.rules"; done
printf '#!/bin/bash\nprintf sentinel\n' > "$fixture/.agents/skills/example/scripts/check.sh"
chmod +x "$fixture/.agents/skills/example/scripts/check.sh"
port() { PORT_ROOT="$fixture" perl "$ROOT_DIR/.github/scripts/port/port.pl" "$@" > "$fixture/result"; }

# 1. Shell helpers are generated as exact relative links and repaired when drifted.
if port check "${trees[@]}"; then echo 'missing helper passed check' >&2; exit 1; fi
port write "${trees[@]}"
for tree in "${trees[@]}"; do
    target="$fixture/.$tree/skills/example/scripts/check.sh"
    [[ -L $target && -x $target ]]
    cmp -s "$target" "$fixture/.agents/skills/example/scripts/check.sh"
done
port check "${trees[@]}"
target="$fixture/.claude/skills/example/scripts/check.sh"
rm "$target"
printf 'wrong\n' > "$target"
if port check "${trees[@]}"; then echo 'drifted helper passed check' >&2; exit 1; fi
port write "${trees[@]}"
port check "${trees[@]}"

# 2. --tree argument validation in port.sh.
rc=0
missing_tree_err="$(bash "$ROOT_DIR/.github/scripts/port.sh" --tree 2>&1)" || rc=$?
[[ $rc -eq 2 && $missing_tree_err == *'--tree requires a tree name'* ]] || {
    echo "unexpected --tree error (rc=$rc): $missing_tree_err" >&2
    exit 1
}

# 3. Two-stage Markdown porting, frontmatter sync/preservation, symlink promotion/demotion, --regen.
mdfix="$fixture/md"
mkdir -p "$mdfix/.github/scripts/port" \
    "$mdfix/.agents/skills/star-demo/references" \
    "$mdfix/docs/mds/star-workflow"

# Stage-1 (claude) maps NEUTRAL_TOOL -> `Agent`, Stage-2 maps `Agent` per harness.
printf 'NEUTRAL_TOOL\t`Agent`\n' > "$mdfix/.github/scripts/port/claude.rules"
printf '`Agent`\t`Task`\n' > "$mdfix/.github/scripts/port/cursor.rules"
printf '`Agent`\t`subagent`\n' > "$mdfix/.github/scripts/port/dsh.rules"
printf '`Agent`\t`Agent`\n' > "$mdfix/.github/scripts/port/kimi-code.rules"
printf '`Agent`\t`star_subagent`\n' > "$mdfix/.github/scripts/port/pi.rules"
printf '`Agent`\t`agent`\n' > "$mdfix/.github/scripts/port/qwen.rules"

cat > "$mdfix/docs/mds/star-workflow/research-workflow-conventions.md" <<'EOF'
# Conventions

## 10. The skill roster

| Skill | Tier | Role |
| --- | --- | --- |
| `star-demo` † | plan | demo slash-only skill |
EOF

cat > "$mdfix/.agents/skills/star-demo/SKILL.md" <<'EOF'
---
name: star-demo
description: >-
  Neutral description line one,
  line two.
---

# Demo

Call NEUTRAL_TOOL for bounded work.
EOF

cat > "$mdfix/.agents/skills/star-demo/references/shared.md" <<'EOF'
# Shared Reference

Plain neutral guidance identical in every tree.
EOF

# Seed harness SKILL.md files with harness-owned keys and stale frontmatter.
for tree in "${trees[@]}"; do
    mkdir -p "$mdfix/.$tree/skills/star-demo/references"
    cp "$mdfix/.agents/skills/star-demo/references/shared.md" "$mdfix/.$tree/skills/star-demo/references/shared.md"
done
cat > "$mdfix/.claude/skills/star-demo/SKILL.md" <<'EOF'
---
name: star-demo
model: sonnet
effort: medium
context: fork
argument-hint: "[ARG]"
allowed-tools:
  - Bash(echo:*)
description: stale description
---

# Demo

stale body
EOF
for tree in cursor dsh kimi-code pi qwen; do
    cat > "$mdfix/.$tree/skills/star-demo/SKILL.md" <<'EOF'
---
name: star-demo
description: stale description
---

# Demo

stale body
EOF
done

port_md() { PORT_ROOT="$mdfix" perl "$ROOT_DIR/.github/scripts/port/port.pl" "$@" > "$mdfix/result"; }

# Check must fail before write (stale body, stale frontmatter, unlinked identical ref).
if port_md check "${trees[@]}"; then echo 'stale markdown fixture passed check' >&2; exit 1; fi

# Write ports two-stage bodies, syncs description + disable-model-invocation, promotes identical ref to symlink.
port_md write "${trees[@]}"
port_md check "${trees[@]}"

# Verify two-stage body adaptation.
grep -Fq 'Call `Agent` for bounded work.' "$mdfix/.claude/skills/star-demo/SKILL.md"
grep -Fq 'Call `Task` for bounded work.' "$mdfix/.cursor/skills/star-demo/SKILL.md"
grep -Fq 'Call `subagent` for bounded work.' "$mdfix/.dsh/skills/star-demo/SKILL.md"
grep -Fq 'Call `star_subagent` for bounded work.' "$mdfix/.pi/skills/star-demo/SKILL.md"
grep -Fq 'Call `agent` for bounded work.' "$mdfix/.qwen/skills/star-demo/SKILL.md"

# Verify harness-owned keys in .claude stayed intact while description & disable-model-invocation synced.
for want in 'model: sonnet' 'effort: medium' 'context: fork' 'argument-hint: "[ARG]"' '  - Bash(echo:*)' 'disable-model-invocation: true' '  Neutral description line one,'; do
    grep -Fqx "$want" "$mdfix/.claude/skills/star-demo/SKILL.md" || {
        echo "missing expected claude frontmatter line: $want" >&2
        exit 1
    }
done
for tree in cursor dsh kimi-code pi qwen; do
    grep -Fqx 'disable-model-invocation: true' "$mdfix/.$tree/skills/star-demo/SKILL.md"
    grep -Fqx '  Neutral description line one,' "$mdfix/.$tree/skills/star-demo/SKILL.md"
done

# Verify symlink promotion on byte-identical shared.md.
for tree in "${trees[@]}"; do
    ref="$mdfix/.$tree/skills/star-demo/references/shared.md"
    [[ -L $ref ]] || { echo "$ref should be a symlink" >&2; exit 1; }
    [[ "$(readlink "$ref")" == "../../../../.agents/skills/star-demo/references/shared.md" ]]
done

# Verify removing † in §10 removes disable-model-invocation: true across all trees.
cat > "$mdfix/docs/mds/star-workflow/research-workflow-conventions.md" <<'EOF'
# Conventions

## 10. The skill roster

| Skill | Tier | Role |
| --- | --- | --- |
| `star-demo` | plan | demo unmarked skill |
EOF
if port_md check "${trees[@]}"; then echo 'stale disable-model-invocation passed check' >&2; exit 1; fi
port_md write "${trees[@]}"
port_md check "${trees[@]}"
for tree in "${trees[@]}"; do
    if grep -Fq 'disable-model-invocation' "$mdfix/.$tree/skills/star-demo/SKILL.md"; then
        echo "$tree still carries disable-model-invocation after † removal" >&2
        exit 1
    fi
done

# Verify symlink demotion -> real file when a rule makes shared.md harness-specific, then re-promotion.
printf 'Plain neutral guidance\tCursor-only guidance\n' >> "$mdfix/.github/scripts/port/cursor.rules"
if port_md check cursor; then echo 'harness-specific symlink passed check' >&2; exit 1; fi
port_md write cursor
[[ ! -L "$mdfix/.cursor/skills/star-demo/references/shared.md" ]]
grep -Fq 'Cursor-only guidance' "$mdfix/.cursor/skills/star-demo/references/shared.md"
grep -Fq 'Plain neutral guidance' "$mdfix/.agents/skills/star-demo/references/shared.md"
port_md check "${trees[@]}"
# Remove the cursor-only rule -> shared.md promotes back to a symlink.
printf '`Agent`\t`Task`\n' > "$mdfix/.github/scripts/port/cursor.rules"
if port_md check cursor; then echo 'unlinked identical file passed check' >&2; exit 1; fi
port_md write cursor
[[ -L "$mdfix/.cursor/skills/star-demo/references/shared.md" ]]
port_md check "${trees[@]}"

# Verify --regen captures hand-edited overrides and invalidates Stage-1 Claude cache when claude regenerates.
cat > "$mdfix/.claude/skills/star-demo/SKILL.md" <<'EOF'
---
name: star-demo
model: sonnet
effort: medium
context: fork
argument-hint: "[ARG]"
allowed-tools:
  - Bash(echo:*)
description: >-
  Neutral description line one,
  line two.
---

# Demo

Call `Agent` (`subagent_type: Explore`) for bounded work.
EOF
cat > "$mdfix/.cursor/skills/star-demo/SKILL.md" <<'EOF'
---
name: star-demo
description: >-
  Neutral description line one,
  line two.
---

# Demo

Call `Task` (`subagent_type: explore`) for bounded work.
EOF
# Regenerating claude and cursor in one invocation must make cursor anchor on claude's new override.
port_md regen claude cursor
grep -Fq 'subagent_type: Explore' "$mdfix/.github/scripts/port/claude.overrides"
grep -Fq 'subagent_type: explore' "$mdfix/.github/scripts/port/cursor.overrides"
port_md write "${trees[@]}"
port_md check "${trees[@]}"

echo 'PASS port helpers: helper links, two-stage porting, frontmatter sync/preservation, symlink promotion/demotion, and --regen'
