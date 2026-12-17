import assert from "node:assert/strict";
import { test } from "node:test";
import { apply, inject, name } from "../../../.dsh/commands/star/lib/index.js";

function setupRouter() {
	const registered = new Map();
	const ctx = {
		commands: {
			register(cmd) {
				registered.set(cmd.name, cmd);
			},
		},
	};
	apply(ctx);
	return registered;
}

function invoke(cmd, rawInput) {
	const followups = [];
	const agent = {
		followup(msg) {
			followups.push(msg);
		},
	};
	const result = cmd.handler({ agent, rawInput });
	return { result, followups };
}

test("DSH star command plugin exports expected Cordis metadata and registers /star and /star-auto", () => {
	assert.equal(name, "star");
	assert.deepEqual(inject, ["commands"]);
	const registered = setupRouter();
	assert.deepEqual([...registered.keys()].sort(), ["star", "star-auto"]);
	for (const cmd of registered.values()) {
		assert.equal(cmd.recordInput, false);
		assert.equal(typeof cmd.description, "string");
		assert.ok(cmd.description.length > 0);
		assert.equal(typeof cmd.input?.hint, "string");
		assert.equal(typeof cmd.handler, "function");
	}
});

test("/star with empty or whitespace input routes to star-flow-status with DSH adaptation", () => {
	const registered = setupRouter();
	const star = registered.get("star");
	for (const rawInput of ["", "   \t\n  ", undefined, null]) {
		const { result, followups } = invoke(star, rawInput);
		assert.deepEqual(result, { kind: "success" });
		assert.equal(followups.length, 1);
		const msg = followups[0];
		assert.match(msg.id, /^[0-9a-f-]{36}$/i);
		assert.equal(msg.role, "user");
		assert.deepEqual(msg.source, { kind: "user" });
		assert.equal(msg.content.length, 1);
		assert.equal(msg.content[0].type, "text");
		const text = msg.content[0].text;
		assert.match(text, /Read `\.agents\/commands\/star\.md`/);
		assert.match(text, /empty request \(select `star-flow-status`\)/);
		assert.match(text, /\/skill:star-<name> <argument>/);
		assert.match(text, /\.dsh\/skills\//);
	}
});

test("/star with non-empty input trims outer whitespace and forwards request verbatim", () => {
	const registered = setupRouter();
	const star = registered.get("star");
	const { result, followups } = invoke(star, "  add scipy numpy — 检查依赖  ");
	assert.deepEqual(result, { kind: "success" });
	assert.equal(followups.length, 1);
	const text = followups[0].content[0].text;
	assert.match(text, /Read `\.agents\/commands\/star\.md` and apply its router to this request: add scipy numpy — 检查依赖/);
	assert.match(text, /\/skill:star-<name> <argument>/);
	assert.match(text, /\.dsh\/skills\//);
});

test("/star-auto with empty or whitespace input asks for a goal and notes DSH subagent model limit", () => {
	const registered = setupRouter();
	const starAuto = registered.get("star-auto");
	for (const rawInput of ["", "  \n\t ", undefined, null]) {
		const { result, followups } = invoke(starAuto, rawInput);
		assert.deepEqual(result, { kind: "success" });
		assert.equal(followups.length, 1);
		const text = followups[0].content[0].text;
		assert.match(text, /Read `\.agents\/commands\/star-auto\.md`/);
		assert.match(text, /carries no goal, so ask for one/);
		assert.match(text, /\/skill:star-<name> <argument>/);
		assert.match(text, /\.dsh\/skills\//);
		assert.match(text, /subagent.*no per-dispatch model or thinking-depth selector/);
	}
});

test("/star-auto with non-empty input forwards trimmed invocation and generates distinct UUIDs", () => {
	const registered = setupRouter();
	const starAuto = registered.get("star-auto");
	const first = invoke(starAuto, "  finish 02_core stop=4h involve=low  ");
	const second = invoke(starAuto, "finish 02_core stop=4h involve=low");
	assert.deepEqual(first.result, { kind: "success" });
	assert.deepEqual(second.result, { kind: "success" });
	assert.notEqual(first.followups[0].id, second.followups[0].id);
	const text = first.followups[0].content[0].text;
	assert.match(text, /Read `\.agents\/commands\/star-auto\.md` and follow it with this invocation: finish 02_core stop=4h involve=low/);
	assert.match(text, /do not invent `model` or `agentOptions`/);
});
