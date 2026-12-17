import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { test } from "node:test";

// Stub the external Pi runtime package in memory so we can execute the real
// .pi/extensions/star-hooks/index.ts module directly under Node's test runner.
registerHooks({
	resolve(specifier, context, nextResolve) {
		if (specifier === "@earendil-works/pi-coding-agent") {
			return {
				shortCircuit: true,
				url: "data:text/javascript,export function isToolCallEventType(name, event) { return event?.toolName === name; }",
			};
		}
		return nextResolve(specifier, context);
	},
});

const { default: registerStarHooks } = await import("../../../.pi/extensions/star-hooks/index.ts");

function makeHarness(execImpl) {
	const handlers = new Map();
	const calls = [];
	const pi = {
		on(event, fn) {
			handlers.set(event, fn);
		},
		async exec(cmd, args, opts) {
			calls.push({ cmd, args, opts });
			return execImpl(cmd, args, opts);
		},
	};
	registerStarHooks(pi);
	return { handlers, calls };
}

test("star-hooks commit_guard passes 60s timeout, honors GUARD_PRECHECK, and fails closed on timeout/errors", async () => {
	let nextOutcome = async () => ({ code: 0, stdout: "", stderr: "", killed: false });
	const { handlers, calls } = makeHarness((...a) => nextOutcome(...a));
	const onToolCall = handlers.get("tool_call");
	assert.equal(typeof onToolCall, "function");

	// Non-matching command skips pi.exec via GUARD_PRECHECK.
	const skipped = await onToolCall({ toolName: "bash", input: { command: "python3 train.py" } }, { cwd: "/proj" });
	assert.equal(skipped, undefined);
	assert.equal(calls.length, 0);

	// Matching allowed command passes 60000ms timeout and cwd, returns undefined.
	const allowed = await onToolCall({ toolName: "bash", input: { command: "git status" } }, { cwd: "/proj" });
	assert.equal(allowed, undefined);
	assert.equal(calls.length, 1);
	assert.equal(calls[0].opts.timeout, 60000);
	assert.deepEqual(calls[0].args.slice(1), ["git status", "/proj"]);

	// Quoted-git obfuscation triggers GUARD_PRECHECK.
	nextOutcome = async () => ({ code: 1, stdout: "STAR conventions §1.1: declined", stderr: "", killed: false });
	const obfuscated = await onToolCall({ toolName: "bash", input: { command: "g'i't add -A" } }, { cwd: "/proj" });
	assert.deepEqual(obfuscated, { block: true, reason: "STAR conventions §1.1: declined" });

	// Timeout (killed: true) fails closed with block: true.
	nextOutcome = async () => ({ code: 0, stdout: "", stderr: "", killed: true });
	const timedOut = await onToolCall({ toolName: "bash", input: { command: "git commit -m x" } }, { cwd: "/proj" });
	assert.equal(timedOut?.block, true);
	assert.match(timedOut?.reason ?? "", /timed out after 60s/i);

	// Execution exception fails closed with block: true.
	nextOutcome = async () => {
		throw new Error("spawn EACCES");
	};
	const errored = await onToolCall({ toolName: "bash", input: { command: "git commit -m x" } }, { cwd: "/proj" });
	assert.equal(errored?.block, true);
	assert.match(errored?.reason ?? "", /spawn EACCES/);

	// Non-zero exit with empty stdout (e.g. missing shared core) fails closed with block: true.
	nextOutcome = async () => ({ code: 1, stdout: "", stderr: "cannot load .agents/scripts/commit_guard.sh", killed: false });
	const missingCore = await onToolCall({ toolName: "bash", input: { command: "bash execs/run.sh run1" } }, { cwd: "/proj" });
	assert.equal(missingCore?.block, true);
	assert.match(missingCore?.reason ?? "", /cannot load/);
});

test("star-hooks tracks modelPending and memoryPending independently across model_select and session_start", async () => {
	const { handlers, calls } = makeHarness(async (_cmd, args) => {
		const script = args[0];
		if (script.endsWith("star_model_id.sh")) return { code: 0, stdout: `MODEL:${args[1] ?? ""}\n`, stderr: "" };
		if (script.endsWith("star_memory.sh")) return { code: 0, stdout: "MEMORY:index\n", stderr: "" };
		return { code: 0, stdout: "", stderr: "" };
	});
	const onStart = handlers.get("session_start");
	const onSelect = handlers.get("model_select");
	const onBefore = handlers.get("before_agent_start");

	// Initial turn injects both model and memory once.
	const first = await onBefore({}, { model: { provider: "anthropic", id: "claude-opus" } });
	assert.equal(first?.message?.content, "MODEL:anthropic/claude-opus\n\nMEMORY:index");
	assert.equal(calls.length, 2);

	// Second turn without model switch injects nothing.
	const second = await onBefore({}, { model: { provider: "anthropic", id: "claude-opus" } });
	assert.equal(second, undefined);
	assert.equal(calls.length, 2);

	// Selecting the same model does not re-inject.
	await onSelect({ model: { provider: "anthropic", id: "claude-opus" } });
	assert.equal(await onBefore({}, { model: { provider: "anthropic", id: "claude-opus" } }), undefined);
	assert.equal(calls.length, 2);

	// Switching model re-injects ONLY model provenance, NOT memory.
	await onSelect({ model: { provider: "openai", id: "gpt-5" } });
	const switched = await onBefore({}, { model: { provider: "openai", id: "gpt-5" } });
	assert.equal(switched?.message?.content, "MODEL:openai/gpt-5");
	assert.equal(calls.length, 3);

	// New session_start re-arms both flags.
	await onStart();
	const restarted = await onBefore({}, { model: { provider: "openai", id: "gpt-5" } });
	assert.equal(restarted?.message?.content, "MODEL:openai/gpt-5\n\nMEMORY:index");
	assert.equal(calls.length, 5);
});
