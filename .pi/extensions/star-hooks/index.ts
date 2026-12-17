// STAR session hooks for Pi.
//
// Pi's extension point is TypeScript, not a command-hook table, so this file
// plays the part .claude/settings.json, .codex/hooks.json, .cursor/hooks.json and
// .qwen/settings.json play in the other trees: it is the registration, and the
// three scripts beside this file are the logic, one copy per tree as everywhere
// else. They sit here rather than in .pi/hooks/ because Pi reserves that name for
// the old extensions directory and warns whenever it exists. Pi discovers
// .pi/extensions/*/index.ts by itself once the project is trusted, so there is
// nothing to register by hand and nothing to merge after an update.
//
// What it wires:
//   - model-id provenance and the project-memory index, injected as one message
//     before the first agent run, and model provenance refreshed on model change
//   - the commit guard, on the bash tool, declining what conventions §1/§2 forbid
//     (fail-closed on timeout or guard error)
//
// What it deliberately does not wire: the involve gate. That hook exists to
// answer the permission prompt before a file edit while .env reads INVOLVE=low,
// and Pi ships no permission prompts — there is no prompt to skip, so the level
// governs only what the skills themselves ask.

import { isToolCallEventType, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const HOOKS_DIR = dirname(fileURLToPath(import.meta.url));

const GUARD_PRECHECK = /git|g['"\\]|execs\/(?:scpts|run\.sh)|\.await/;
const GUARD_TIMEOUT_MS = 60000;

export default function (pi: ExtensionAPI) {
	// The context message is injected at a prompt rather than at session start,
	// because session_start cannot add to the conversation. Only modelPending is
	// re-armed on a model switch so /model refreshes provenance without
	// re-injecting the project-memory index.
	let modelPending = true;
	let memoryPending = true;
	let injectedModel = "";

	const hook = (name: string) => join(HOOKS_DIR, name);

	// Capture exit code, stdout, stderr, and killed/timeout status so context
	// hooks can stay silent on empty output while commit_guard can fail closed
	// on any timeout, spawn error, or non-zero exit.
	const run = async (script: string, args: string[], timeoutMs = 10000) => {
		try {
			const result = await pi.exec("bash", [script, ...args], { timeout: timeoutMs });
			return {
				code: typeof result.code === "number" ? result.code : -1,
				text: (result.stdout ?? "").trim(),
				err: (result.stderr ?? "").trim(),
				killed: Boolean((result as { killed?: boolean }).killed),
			};
		} catch (e) {
			return {
				code: -1,
				text: "",
				err: e instanceof Error ? e.message : String(e ?? ""),
				killed: false,
			};
		}
	};

	// The two context hooks say what they have to say on stdout and exit 0.
	const context = async (name: string, args: string[] = []) => {
		const { code, text, killed } = await run(hook(name), args);
		return !killed && code === 0 ? text : "";
	};

	pi.on("session_start", async () => {
		modelPending = true;
		memoryPending = true;
		injectedModel = "";
	});

	pi.on("model_select", async (event) => {
		if (modelId(event.model) !== injectedModel) modelPending = true;
	});

	pi.on("before_agent_start", async (_event, ctx) => {
		if (!modelPending && !memoryPending) return;
		const needModel = modelPending;
		const needMemory = memoryPending;
		modelPending = false;
		memoryPending = false;
		if (needModel) injectedModel = modelId(ctx.model);

		const parts: string[] = [];
		if (needModel) {
			const modelPart = await context("star_model_id.sh", [injectedModel]);
			if (modelPart.length > 0) parts.push(modelPart);
		}
		if (needMemory) {
			const memoryPart = await context("star_memory.sh");
			if (memoryPart.length > 0) parts.push(memoryPart);
		}
		if (parts.length === 0) return;

		return {
			message: {
				customType: "star-context",
				content: parts.join("\n\n"),
				display: false,
			},
		};
	});

	pi.on("tool_call", async (event, ctx) => {
		if (!isToolCallEventType("bash", event)) return;
		if (typeof event.input.command !== "string" || !GUARD_PRECHECK.test(event.input.command)) return;
		// Fail closed: exit 0 (not killed) allows; any decline, 60s timeout, or
		// execution error blocks the command so a broken or stalled guard never
		// lets a forbidden git operation or unreviewed launch through.
		const args = ctx?.cwd ? [event.input.command, ctx.cwd] : [event.input.command];
		const { code, text, err, killed } = await run(hook("star_commit_guard.sh"), args, GUARD_TIMEOUT_MS);
		if (killed) {
			return {
				block: true,
				reason:
					"STAR commit guard timed out after 60s (blocked fail-closed by .pi/extensions/star-hooks/index.ts — inspect the command or hand it to the user to run)",
			};
		}
		if (code !== 0) {
			if (text) return { block: true, reason: text };
			const detail = err || `guard exited with code ${code}`;
			return {
				block: true,
				reason: `STAR commit guard error: ${detail} (blocked fail-closed by .pi/extensions/star-hooks/index.ts — run execs/update.sh or hand the command to the user to run)`,
			};
		}
	});
}

// ctx.model is the model object, and the id alone is what conventions §8 records.
// The provider goes with it because two providers serve the same id under
// different names, and an artifact says which one wrote it.
function modelId(model: { id?: string; provider?: string } | undefined): string {
	if (!model?.id) return "";
	return model.provider ? `${model.provider}/${model.id}` : model.id;
}
