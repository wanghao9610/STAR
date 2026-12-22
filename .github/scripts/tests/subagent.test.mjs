import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { EventEmitter, getEventListeners, once } from "node:events";
import { test } from "node:test";
import { setTimeout as delay } from "node:timers/promises";

import { waitForChildProcess } from "../../../.pi/extensions/star-subagent/process-lifecycle.ts";
import { isReadOnlySession, writeCapableAgents } from "../../../.pi/extensions/star-subagent/write-guard.ts";

function spawnNode(source) {
	return spawn(process.execPath, ["-e", source], { stdio: ["ignore", "pipe", "pipe"] });
}

function trackChild(t, proc) {
	t.after(() => {
		if (proc.exitCode === null && proc.signalCode === null) proc.kill("SIGKILL");
	});
	return proc;
}

async function waitUntilReady(proc) {
	proc.stdout.setEncoding("utf8");
	for await (const chunk of proc.stdout) {
		if (chunk.includes("ready")) return;
	}
	throw new Error("Child process exited before becoming ready");
}

test("reports normal and nonzero exits", { timeout: 2000 }, async (t) => {
	await t.test("normal exit", async () => {
		const result = await waitForChildProcess(trackChild(t, spawnNode("process.exit(0)")));
		assert.deepEqual(result, { exitCode: 0, signal: null, wasAborted: false, diagnostic: undefined });
	});

	await t.test("nonzero exit", async () => {
		const result = await waitForChildProcess(trackChild(t, spawnNode("process.exit(7)")));
		assert.deepEqual(result, { exitCode: 7, signal: null, wasAborted: false, diagnostic: undefined });
	});
});

test("normalizes signal termination to failure with a diagnostic", { timeout: 2000 }, async (t) => {
	const proc = trackChild(t, spawnNode("setInterval(() => {}, 1000)"));
	await once(proc, "spawn");
	const completion = waitForChildProcess(proc);
	proc.kill("SIGTERM");

	const result = await completion;
	assert.equal(result.exitCode, 1);
	assert.equal(result.signal, "SIGTERM");
	assert.equal(result.diagnostic, "Subagent terminated by signal SIGTERM.");
});

test("aborting escalates to SIGKILL when the child ignores SIGTERM", { timeout: 2000 }, async (t) => {
	const proc = trackChild(
		t,
		spawnNode('process.on("SIGTERM", () => {}); console.log("ready"); setInterval(() => {}, 1000)'),
	);
	await waitUntilReady(proc);
	const controller = new AbortController();
	const completion = waitForChildProcess(proc, controller.signal, 50);

	controller.abort();
	const result = await completion;

	assert.equal(result.wasAborted, true);
	assert.equal(result.exitCode, 1);
	assert.equal(result.signal, "SIGKILL");
	assert.equal(result.diagnostic, "Subagent terminated by signal SIGKILL.");
});

test("removes the abort listener and cancels escalation after the child exits", { timeout: 2000 }, async (t) => {
	const proc = trackChild(
		t,
		spawnNode(
			'process.on("SIGTERM", () => process.exit(0)); console.log("ready"); setInterval(() => {}, 1000)',
		),
	);
	await waitUntilReady(proc);
	const sentSignals = [];
	const kill = proc.kill.bind(proc);
	proc.kill = (signal) => {
		sentSignals.push(signal);
		return kill(signal);
	};
	const controller = new AbortController();
	const completion = waitForChildProcess(proc, controller.signal, 50);
	assert.equal(getEventListeners(controller.signal, "abort").length, 1);

	controller.abort();
	const result = await completion;
	await delay(100);

	assert.equal(result.wasAborted, true);
	assert.equal(getEventListeners(controller.signal, "abort").length, 0);
	assert.deepEqual(sentSignals, ["SIGTERM"]);
});

test("reports a failed spawn and cleans up the abort listener", { timeout: 2000 }, async (t) => {
	await t.test("synthetic error event", async () => {
		const proc = Object.assign(new EventEmitter(), {
			exitCode: null,
			signalCode: null,
			kill: () => false,
		});
		const controller = new AbortController();
		const completion = waitForChildProcess(proc, controller.signal);
		assert.equal(getEventListeners(controller.signal, "abort").length, 1);

		proc.emit("error", new Error("spawn ENOENT"));
		const result = await completion;

		assert.deepEqual(result, {
			exitCode: 1,
			signal: null,
			wasAborted: false,
			diagnostic: "Subagent failed to start: spawn ENOENT",
		});
		assert.equal(getEventListeners(controller.signal, "abort").length, 0);
	});

	await t.test("missing executable", async () => {
		const proc = trackChild(t, spawn("star-subagent-command-that-does-not-exist", [], { stdio: "ignore" }));
		const result = await waitForChildProcess(proc);

		assert.equal(result.exitCode, 1);
		assert.equal(result.signal, null);
		assert.match(result.diagnostic ?? "", /Subagent failed to start:.*(ENOENT|star-subagent-command-that-does-not-exist)/);
	});
});

test("resolves immediately when the child has already exited", { timeout: 2000 }, async (t) => {
	await t.test("already exited normally", async () => {
		const proc = Object.assign(new EventEmitter(), {
			exitCode: 0,
			signalCode: null,
			kill: () => false,
		});
		const result = await waitForChildProcess(proc);
		assert.deepEqual(result, { exitCode: 0, signal: null, wasAborted: false, diagnostic: undefined });
	});

	await t.test("already terminated by signal with an aborted controller", async () => {
		const proc = Object.assign(new EventEmitter(), {
			exitCode: null,
			signalCode: "SIGTERM",
			kill: () => false,
		});
		const controller = new AbortController();
		controller.abort();
		const result = await waitForChildProcess(proc, controller.signal);
		assert.deepEqual(result, {
			exitCode: 1,
			signal: "SIGTERM",
			wasAborted: true,
			diagnostic: "Subagent terminated by signal SIGTERM.",
		});
	});
});

test("honors an already-aborted signal", { timeout: 2000 }, async (t) => {
	const proc = trackChild(
		t,
		spawnNode('process.on("SIGTERM", () => {}); console.log("ready"); setInterval(() => {}, 1000)'),
	);
	await waitUntilReady(proc);
	const controller = new AbortController();
	controller.abort();

	const result = await waitForChildProcess(proc, controller.signal, 50);

	assert.equal(result.wasAborted, true);
	assert.equal(result.signal, "SIGKILL");
});

test("a session is read-only only when both edit and write are disabled", () => {
	assert.equal(isReadOnlySession(["read", "bash", "grep", "find", "ls", "star_subagent"]), true);
	assert.equal(isReadOnlySession(["read", "bash", "edit", "write"]), false);
	assert.equal(isReadOnlySession(["read", "edit"]), false);
	assert.equal(isReadOnlySession(["read", "write"]), false);
});

test("names every delegate that can edit or run unrestricted bash, in every dispatch shape", () => {
	const agents = [
		{ name: "star-collector", tools: ["read", "grep", "find", "ls", "bash"] },
		{ name: "star-auditor", tools: ["read", "grep", "find", "ls"] },
		{ name: "star-implementer", tools: ["read", "bash", "edit", "write"] },
		{ name: "empty-tools", tools: [] },
		{ name: "untyped" },
	];
	assert.deepEqual(writeCapableAgents({ agent: "star-auditor" }, agents), []);
	assert.deepEqual(writeCapableAgents({ agent: "star-collector" }, agents), ["star-collector"]);
	assert.deepEqual(writeCapableAgents({ agent: "star-implementer" }, agents), ["star-implementer"]);
	assert.deepEqual(writeCapableAgents({ agent: "empty-tools" }, agents), ["empty-tools"]);
	assert.deepEqual(writeCapableAgents({ agent: "untyped" }, agents), ["untyped"]);
	assert.deepEqual(writeCapableAgents({ tasks: [{ agent: "star-auditor" }, { agent: "star-collector" }] }, agents), ["star-collector"]);
	assert.deepEqual(writeCapableAgents({ tasks: [{ agent: "star-auditor" }, { agent: "star-implementer" }] }, agents), ["star-implementer"]);
	assert.deepEqual(writeCapableAgents({ chain: [{ agent: "star-collector" }, { agent: "untyped" }] }, agents), ["star-collector", "untyped"]);
	assert.deepEqual(writeCapableAgents({ chain: [{ agent: "star-auditor" }] }, agents), []);
	assert.deepEqual(writeCapableAgents({ agent: "unknown" }, agents), []);
});
