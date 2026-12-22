/**
 * Keeps delegation inside a read-only session.
 *
 * A delegate runs as its own pi process with its own tool roster, so a plan mode that
 * disables edit and write in this session does not reach it. This repository ships no
 * plan mode; the check reads the active tools, so it holds under any extension that
 * works that way, pi's own examples/extensions/plan-mode included.
 *
 * No runtime imports, so the offline Node tests can load it without pi installed.
 */

export interface SubagentInput {
	agent?: string;
	agentScope?: "user" | "project" | "both";
	tasks?: { agent?: string }[];
	chain?: { agent?: string }[];
}

export function isReadOnlySession(activeTools: string[]): boolean {
	return !activeTools.includes("edit") && !activeTools.includes("write");
}

// The agents a star_subagent call names that could edit files or run unrestricted
// shell commands: an edit, write, or bash tool in their roster, or an empty/missing
// roster, which gives them pi's full default. An unknown name is left to
// star_subagent, which reports it itself.
export function writeCapableAgents(input: SubagentInput, agents: { name: string; tools?: string[] }[]): string[] {
	const names = [input.agent, ...(input.tasks ?? []).map((t) => t.agent), ...(input.chain ?? []).map((s) => s.agent)]
		.filter((name): name is string => typeof name === "string" && name.length > 0);
	return [...new Set(names)].filter((name) => {
		const agent = agents.find((a) => a.name === name);
		if (!agent) return false;
		return !agent.tools?.length || agent.tools.some((tool) => tool === "edit" || tool === "write" || tool === "bash");
	});
}
