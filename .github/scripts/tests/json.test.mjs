import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const helper = fileURLToPath(new URL("../../../.agents/scripts/json.sh", import.meta.url));
function run(input, program = "print json(r)", executable = "bash") {
    return spawnSync(executable, ["-c", 'source "$1"; star_json_eval "$2"', "json-test", helper, program], {
        input, encoding: "utf8",
    });
}

test("shell JSON reader round-trips values against Node's independent parser", () => {
    const values = [null, true, false, 0, -0.5, 1e50, "", "中文😀", 'quote " slash \\ /',
        "\b\f\r\n\t\u001f\u007f", ["01", "1", null, [], {}],
        { "odd\"key\\\n": "$(touch never-executed)", nested: { list: [1, true, ""] } }];
    for (const executable of ["bash", "/bin/bash"]) {
        for (const value of values) {
            const result = run(JSON.stringify(value), undefined, executable);
            assert.equal(result.status, 0, result.stderr);
            assert.deepEqual(JSON.parse(result.stdout), value);
        }
    }
    const escaped = run('{"text":"\\u4e2d\\u6587\\ud83d\\ude00"}');
    assert.equal(escaped.status, 0, escaped.stderr);
    assert.deepEqual(JSON.parse(escaped.stdout), { text: "中文😀" });
});

test("shell JSON reader rejects malformed input without accepting a valid prefix", () => {
    for (const input of ["", '"\\u0000"', "null trailing", "01", "+1", "1.", "1e", "[1,]", '{"a":}',
        '{"a":1,}', '{a:1}', '[true false]', '"\\x41"', '"\\u123"', '"\\ud800"',
        '"\\udc00"', '"unclosed', '"raw\nnewline"', '"raw\tcontrol"']) {
        const result = run(input);
        assert.equal(result.status, 2, input);
        assert.equal(result.stdout, "", input);
    }
});

test("shell JSON equality retains types, numeric meaning and missing fields", () => {
    const result = run('{"value":1}', `
        if(!equal(parse("1.0"),parse("1"))) exit 1
        if(equal(string("01"),string("1"))) exit 1
        if(equal(string("1"),number(1))) exit 1
        x=get(r,"absent"); if(has(r,"absent")) exit 1
        if(!equal(parse("{\\"x\\":1.0}"),parse("{\\"x\\":1}"))) exit 1
        print "passed"
    `);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout.trim(), "passed");
});

test("shell JSON sorting uses decoded text rather than escaped JSON spellings", () => {
    const input = ["/aA", "/a\t", '/a"', "/a\\", "/a", "/a中"];
    const result = run(JSON.stringify(input), 'print json(sorted(r,"",0))');
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(JSON.parse(result.stdout), input.toSorted());
});

test("shell JSON canonical object keys keep prefix keys before longer keys", () => {
    const result = run('{"runtime_digest":"","runtime":"","aa":2,"a":1}');
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout.trim(), '{"a":1,"aa":2,"runtime":"","runtime_digest":""}');
});

test("star_json_models ignores empty model strings and star_json_invocations ignores lookalike skills", () => {
    const models = spawnSync(
        "bash",
        ["-c", 'source "$1"; star_json_models agy', "json-test", helper],
        {
            input: '{"type":"PLANNER_RESPONSE","model":"gemini-4-live"}\n{"type":"PLANNER_RESPONSE","model":""}\n',
            encoding: "utf8",
        },
    );
    assert.equal(models.status, 0, models.stderr);
    assert.equal(models.stdout.trim(), "gemini-4-live");

    const invocations = spawnSync(
        "bash",
        ["-c", 'source "$1"; star_json_invocations claude', "json-test", helper],
        {
            input: '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"startup","args":"involve=low"}}]}}\n',
            encoding: "utf8",
        },
    );
    assert.equal(invocations.status, 0, invocations.stderr);
    assert.equal(invocations.stdout.trim(), "");
});

test("readstring and quote handle large heavily escaped strings in linear time across 4 KB chunk boundaries", () => {
    // Include quotes, backslashes, newlines, tabs, BMP Unicode, and surrogate pairs,
    // plus an escape positioned right across the 4096-byte chunk boundary.
    const boundary = "a".repeat(4094) + '\\"\\n\\u4e2d\\ud83d\\ude00';
    const repeated = 'line \\"quoted\\" \\\\ slash\\t\\n'.repeat(4000);
    const rawJson = `{"boundary":"${boundary}","big":"${repeated}"}`;
    const expected = JSON.parse(rawJson);

    const t0 = performance.now();
    const result = run(rawJson);
    const elapsed = performance.now() - t0;

    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(JSON.parse(result.stdout), expected);
    assert.ok(elapsed < 5000, `large escaped string round-trip took ${elapsed.toFixed(1)}ms`);
});

test("star_json_models and star_json_invocations reverse-scan files identically to forward fallback", () => {
    const dir = mkdtempSync(join(tmpdir(), "star-json-rev-"));
    try {
        // 1. Models transcript with trailing empty/synthetic/sidechain/noise lines + no final newline.
        const modelFile = join(dir, "models.jsonl");
        const modelLines = [
            '{"type":"assistant","message":{"model":"claude-old"}}',
            ...Array.from({ length: 200 }, (_, i) => JSON.stringify({ type: "user", message: { content: `noise ${i} "model"` } })),
            '{"type":"assistant","message":{"model":"claude-live"}}',
            '{"type":"assistant","isSidechain":true,"message":{"model":"delegate-ignored"}}',
            '{"type":"assistant","message":{"model":"<synthetic>"}}',
            '{"type":"assistant","message":{"model":""}}',
        ];
        writeFileSync(modelFile, modelLines.join("\n") + "\n");

        const modelRev = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_models claude false < "$2"', "_", helper, modelFile], { encoding: "utf8" });
        const modelFwd = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; STAR_JSON_REV=none star_json_models claude false < "$2"', "_", helper, modelFile], { encoding: "utf8" });
        const modelPipe = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; cat "$2" | star_json_models claude false', "_", helper, modelFile], { encoding: "utf8" });
        for (const r of [modelRev, modelFwd, modelPipe]) {
            assert.equal(r.status, 0, r.stderr);
            assert.equal(r.stdout.trim(), "claude-live");
        }

        // 2. Models file without trailing newline (both merged JSON objects and partial tail).
        const noNlFile = join(dir, "models-nonl.jsonl");
        writeFileSync(noNlFile, '{"type":"assistant","model":"qwen-1"}\n{"type":"assistant","model":"qwen-2"}');
        const noNlRes = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_models qwen < "$2"', "_", helper, noNlFile], { encoding: "utf8" });
        assert.equal(noNlRes.status, 0, noNlRes.stderr);
        assert.equal(noNlRes.stdout.trim(), "qwen-2");

        const partialTailFile = join(dir, "models-partial.jsonl");
        writeFileSync(partialTailFile, '{"type":"assistant","model":"qwen-valid"}\npartial truncated line');
        const partialRes = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_models qwen < "$2"', "_", helper, partialTailFile], { encoding: "utf8" });
        assert.equal(partialRes.status, 0, partialRes.stderr);
        assert.equal(partialRes.stdout.trim(), "qwen-valid");

        // 3. Invocations: typed command followed by multiple Skill tool_use blocks -> chronological T + S records.
        const multiSkillFile = join(dir, "inv-multi.jsonl");
        writeFileSync(multiSkillFile, [
            '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>01 involve=high</command-args>"}}',
            '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"star-auto","args":"01 involve=low"}},{"type":"tool_use","name":"Skill","input":{"skill":"star-plan-executor","args":"01 involve=medium"}}]}}',
            '{"type":"assistant","message":{"content":[{"type":"text","text":"noise command-name Skill"}]}}',
        ].join("\n") + "\n");
        const multiRev = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_invocations < "$2"', "_", helper, multiSkillFile], { encoding: "utf8" });
        const multiFwd = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; STAR_JSON_REV=none star_json_invocations < "$2"', "_", helper, multiSkillFile], { encoding: "utf8" });
        const expectedMulti = "T\t01 involve=high\nS\t01 involve=low\nS\t01 involve=medium";
        assert.equal(multiRev.status, 0, multiRev.stderr);
        assert.equal(multiRev.stdout.trim(), expectedMulti);
        assert.equal(multiFwd.stdout.trim(), expectedMulti);

        // 4. Invocations: later bare STAR command with empty args stops reverse scan instead of leaking earlier involve=low.
        const resetFile = join(dir, "inv-reset.jsonl");
        writeFileSync(resetFile, [
            '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>01 involve=low</command-args>"}}',
            '{"type":"user","message":{"content":"<command-name>/star-flow-status</command-name><command-args></command-args>"}}',
        ].join("\n") + "\n");
        const resetRev = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_invocations < "$2"', "_", helper, resetFile], { encoding: "utf8" });
        const resetFwd = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; STAR_JSON_REV=none star_json_invocations < "$2"', "_", helper, resetFile], { encoding: "utf8" });
        assert.equal(resetRev.status, 0, resetRev.stderr);
        assert.equal(resetRev.stdout, "T\t\n");
        assert.equal(resetFwd.stdout, "T\t\n");

        // 5. skip_first=1 drops a truncated leading line from a mid-file tail chunk.
        const chunkFile = join(dir, "inv-chunk.jsonl");
        writeFileSync(chunkFile, [
            '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>01 involve=low</command-args>"}}',
            '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"star-plan-executor","args":"01 involve=high"}}]}}',
        ].join("\n") + "\n");
        const chunkRes = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_invocations claude 1 < "$2"', "_", helper, chunkFile], { encoding: "utf8" });
        assert.equal(chunkRes.status, 0, chunkRes.stderr);
        assert.equal(chunkRes.stdout.trim(), "S\t01 involve=high");

        // 6. 4-harness invocations: codex ($star / /star) and qwen (direct, command-args, and Read fallback).
        const codexFile = join(dir, "inv-codex.jsonl");
        writeFileSync(codexFile, [
            '{"type":"event_msg","payload":{"type":"user_message","message":"$star-auto plan 01 involve=low"}}',
            '{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"/star-plan-executor 02 involve=high"}]}}',
        ].join("\n") + "\n");
        const codexRev = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_invocations codex < "$2"', "_", helper, codexFile], { encoding: "utf8" });
        const codexFwd = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; STAR_JSON_REV=none star_json_invocations codex < "$2"', "_", helper, codexFile], { encoding: "utf8" });
        assert.equal(codexRev.status, 0, codexRev.stderr);
        assert.equal(codexRev.stdout.trim(), "T\t02 involve=high");
        assert.equal(codexFwd.stdout.trim(), "T\t02 involve=high");

        const qwenFile = join(dir, "inv-qwen.jsonl");
        writeFileSync(qwenFile, [
            '{"type":"user","message":{"parts":[{"text":"/star-auto 01 involve=low"}]}}',
            '{"type":"user","message":{"parts":[{"text":"Read `.agents/commands/star-auto.md` [02 involve=high]"}]}}',
        ].join("\n") + "\n");
        const qwenRev = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_invocations qwen < "$2"', "_", helper, qwenFile], { encoding: "utf8" });
        const qwenFwd = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; STAR_JSON_REV=none star_json_invocations qwen < "$2"', "_", helper, qwenFile], { encoding: "utf8" });
        assert.equal(qwenRev.status, 0, qwenRev.stderr);
        assert.equal(qwenRev.stdout.trim(), "T\t02 involve=high");
        assert.equal(qwenFwd.stdout.trim(), "T\t02 involve=high");

        // 7. star_json_context explicit devin case.
        const devinCtx = spawnSync("bash", ["-c", 'source "$1"; star_json_context devin SessionStart "hello devin"', "_", helper], { encoding: "utf8" });
        assert.equal(devinCtx.status, 0, devinCtx.stderr);
        assert.deepEqual(JSON.parse(devinCtx.stdout), {
            hookSpecificOutput: { hookEventName: "SessionStart", additionalContext: "hello devin" },
        });

        // 8. /swarm, /teamwork, and single-wrapper invocations across agy, claude, codex, and qwen
        //    in reverse, forward (STAR_JSON_REV=none), and piped modes (exercising grep -F prefilters).
        const runInvAllModes = (mode, lines) => {
            const fp = join(dir, `inv-${mode}-${Math.random().toString(36).slice(2)}.jsonl`);
            writeFileSync(fp, lines.join("\n") + "\n");
            const revRes = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; star_json_invocations "$2" < "$3"', "_", helper, mode, fp], { encoding: "utf8" });
            const fwdRes = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; STAR_JSON_REV=none star_json_invocations "$2" < "$3"', "_", helper, mode, fp], { encoding: "utf8" });
            const pipeRes = spawnSync("bash", ["-c", 'set -euo pipefail; source "$1"; cat "$3" | star_json_invocations "$2"', "_", helper, mode, fp], { encoding: "utf8" });
            for (const r of [revRes, fwdRes, pipeRes]) {
                assert.equal(r.status, 0, `${mode}: ${r.stderr}`);
            }
            assert.equal(fwdRes.stdout, revRes.stdout, `${mode} forward mismatch`);
            assert.equal(pipeRes.stdout, revRes.stdout, `${mode} pipe mismatch`);
            return revRes.stdout;
        };

        // agy: standalone /swarm, /teamwork, wrapped /swarm /star-auto, /goal /star-auto, reset, and prose/lookalikes ignored.
        assert.equal(runInvAllModes("agy", [
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/swarm run ablation involve=low\\n</USER_REQUEST>"}',
        ]), "T\trun ablation involve=low\n");
        assert.equal(runInvAllModes("agy", [
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/teamwork review diffs involve=low\\n</USER_REQUEST>"}',
        ]), "T\treview diffs involve=low\n");
        assert.equal(runInvAllModes("agy", [
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/swarm /star-auto finish leaf 01 involve=low\\n</USER_REQUEST>"}',
        ]), "T\tfinish leaf 01 involve=low\n");
        assert.equal(runInvAllModes("agy", [
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/goal /star-auto finish leaf 02 involve=low\\n</USER_REQUEST>"}',
        ]), "T\tfinish leaf 02 involve=low\n");
        assert.equal(runInvAllModes("agy", [
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/swarm run ablation involve=low\\n</USER_REQUEST>"}',
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/swarm fresh task\\n</USER_REQUEST>"}',
        ]), "T\tfresh task\n");
        assert.equal(runInvAllModes("agy", [
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\nplease use swarm involve=low\\n</USER_REQUEST>"}',
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/swarming goal involve=low\\n</USER_REQUEST>"}',
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/teamwork2 goal involve=low\\n</USER_REQUEST>"}',
            '{"type":"USER_INPUT","content":"<USER_REQUEST>\\n/a /b /star-auto goal involve=low\\n</USER_REQUEST>"}',
        ]), "");

        // codex: standalone /swarm, /teamwork, wrapped /swarm $star-auto, /goal /star-auto, reset, prose ignored.
        assert.equal(runInvAllModes("codex", [
            '{"type":"event_msg","payload":{"type":"user_message","message":"/swarm run leaf 01 involve=low"}}',
        ]), "T\trun leaf 01 involve=low\n");
        assert.equal(runInvAllModes("codex", [
            '{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"/teamwork audit tests involve=low"}]}}',
        ]), "T\taudit tests involve=low\n");
        assert.equal(runInvAllModes("codex", [
            '{"type":"event_msg","payload":{"type":"user_message","message":"/swarm $star-auto finish leaf 01 involve=low"}}',
        ]), "T\tfinish leaf 01 involve=low\n");
        assert.equal(runInvAllModes("codex", [
            '{"type":"event_msg","payload":{"type":"user_message","message":"/swarm run leaf 01 involve=low"}}',
            '{"type":"event_msg","payload":{"type":"user_message","message":"/teamwork"}}',
        ]), "T\t\n");
        assert.equal(runInvAllModes("codex", [
            '{"type":"event_msg","payload":{"type":"user_message","message":"please use /swarm involve=low"}}',
        ]), "");

        // qwen: plain text + XML <command-name> for /swarm, /teamwork, wrapped /goal /star-auto, reset.
        assert.equal(runInvAllModes("qwen", [
            '{"type":"user","message":{"parts":[{"text":"/swarm run leaf 01 involve=low"}]}}',
        ]), "T\trun leaf 01 involve=low\n");
        assert.equal(runInvAllModes("qwen", [
            '{"type":"user","message":{"parts":[{"text":"<command-name>/teamwork</command-name><command-args>audit involve=low</command-args>"}]}}',
        ]), "T\taudit involve=low\n");
        assert.equal(runInvAllModes("qwen", [
            '{"type":"user","message":{"parts":[{"text":"/goal /star-auto plan 02 involve=low"}]}}',
        ]), "T\tplan 02 involve=low\n");
        assert.equal(runInvAllModes("qwen", [
            '{"type":"user","message":{"parts":[{"text":"/teamwork audit involve=low"}]}}',
            '{"type":"user","message":{"parts":[{"text":"/swarm next task"}]}}',
        ]), "T\tnext task\n");
        assert.equal(runInvAllModes("qwen", [
            '{"type":"user","message":{"parts":[{"text":"please use teamwork involve=low"}]}}',
        ]), "");

        // claude: XML <command-name> for /swarm, /teamwork, wrapped /goal /star-auto and /swarm /star-auto, reset, prose ignored.
        assert.equal(runInvAllModes("claude", [
            '{"type":"user","message":{"content":"<command-name>/swarm</command-name><command-args>run leaf 01 involve=low</command-args>"}}',
        ]), "T\trun leaf 01 involve=low\n");
        assert.equal(runInvAllModes("claude", [
            '{"type":"user","message":{"content":"<command-name>/teamwork</command-name><command-args>audit involve=low</command-args>"}}',
        ]), "T\taudit involve=low\n");
        assert.equal(runInvAllModes("claude", [
            '{"type":"user","message":{"content":"<command-name>/goal</command-name><command-args>/star-auto finish 01 involve=low</command-args>"}}',
        ]), "T\t/star-auto finish 01 involve=low\n");
        assert.equal(runInvAllModes("claude", [
            '{"type":"user","message":{"content":"<command-name>/swarm</command-name><command-args>/star-auto finish 01 involve=low</command-args>"}}',
            '{"type":"user","message":{"content":"<command-name>/swarm</command-name><command-args>new task</command-args>"}}',
        ]), "T\tnew task\n");
        assert.equal(runInvAllModes("claude", [
            '{"type":"user","message":{"content":"please use /swarm involve=low"}}',
            '{"type":"user","message":{"content":"<command-name>/swarming</command-name><command-args>involve=low</command-args>"}}',
        ]), "");
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});

test("star_json_read and a(i) numeric coercion handle 10+ args, fallback chains, and multiline values", () => {
    // 12 args to star_json_object tests ENVIRON["STAR_JSON_ARG_COUNT"]+0 numeric comparison (10 vs "2").
    const objRes = spawnSync(
        "bash",
        ["-c", 'set -euo pipefail; source "$1"; star_json_object k1 v1 k2 v2 k3 v3 k4 v4 k5 v5 k6 v6', "_", helper],
        { encoding: "utf8" },
    );
    assert.equal(objRes.status, 0, objRes.stderr);
    assert.deepEqual(JSON.parse(objRes.stdout), { k1: "v1", k2: "v2", k3: "v3", k4: "v4", k5: "v5", k6: "v6" });

    // Single-pass star_json_read preserves newlines, tabs, quotes, trailing spaces, and fallback order.
    const payload = JSON.stringify({
        tool_input: {
            command: 'line 1 "quoted"\n\tline 2 trailing   \n',
            workdir: "",
        },
        cwd: "/tmp/fallback dir",
        nested: { empty: "", hit: "ok" },
    });
    const readRes = spawnSync(
        "bash",
        [
            "-c",
            'set -euo pipefail; source "$1"; input=$(cat); star_json_read "$input" cmd "tool_input.command" dir "tool_input.workdir|cwd" val "nested.empty|nested.hit" miss "no.such|also.missing"; printf "%s\\0%s\\0%s\\0%s" "$cmd" "$dir" "$val" "$miss"',
            "_",
            helper,
        ],
        { input: payload, encoding: "utf8" },
    );
    assert.equal(readRes.status, 0, readRes.stderr);
    const [cmd, dir, val, miss] = readRes.stdout.split("\0");
    assert.equal(cmd, 'line 1 "quoted"\n\tline 2 trailing   \n');
    assert.equal(dir, "/tmp/fallback dir");
    assert.equal(val, "ok");
    assert.equal(miss, "");
});
