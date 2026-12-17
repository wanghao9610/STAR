import assert from "node:assert/strict";
import { test } from "node:test";
import {
	cleanStepText,
	extractDoneSteps,
	extractTodoItems,
	isSafeCommand,
	markCompletedSteps,
	writeCapableAgents,
} from "../../../.pi/extensions/star-plan-mode/utils.ts";

test("plan mode permits common reads and treats quoted search text as data", () => {
	for (const command of [
		"git status --short",
		"git --no-pager -C 'project with spaces' log --oneline -n5",
		"git diff --stat HEAD -- 'file with spaces.ts'",
		"git log --format='%h %s' --max-count=5",
		"git diff -U5 HEAD",
		"git branch",
		"git branch -av",
		"git branch --list 'feature/*'",
		"git remote -v",
		"git config --get remote.origin.url",
		"git ls-files --cached",
		"git ls-tree -r HEAD",
		"rg --files --hidden -g '*.ts'",
		"rg -n -F 'rm -rf; $(whoami) | >' -- README.md",
		"grep -nE '^(foo|bar)$' 'input file.txt'",
		'cat "input file.txt"',
		"head -n20 README.md",
		"tail --lines=10 README.md",
		"ls -lah",
		"wc -l README.md",
		"sort -nr -k 2 input.txt",
		"uniq -c input.txt",
		"diff -u before.txt after.txt",
		"python --version",
		"node --version",
	]) assert.equal(isSafeCommand(command), true, command);
});

test("plan mode rejects writes hidden behind otherwise readable command names", () => {
	for (const command of [
		"git branch new-branch",
		"git branch -D old-branch",
		"git branch --edit-description",
		"git branch new-branch\u00a0--list",
		"git branch new-branch\u2003--list",
		"git remote add fixture https://example.invalid/repo",
		"git remote set-url origin https://example.invalid/repo",
		"git config user.name Changed",
		"git -c alias.read='!touch marker' read",
		"git log --output=output.txt",
		"git log --pretty --output=output.txt",
		"git log --format --output=output.txt",
		"git log -U --output=output.txt",
		"git diff --output output.txt",
		"git diff --ext-diff",
		"git show --textconv HEAD:file",
		"curl -o output.txt https://example.invalid",
		"curl -K options.txt https://example.invalid",
		"sort -o output.txt input.txt",
		"sort -rooutput.txt input.txt",
		"sort --output=output.txt input.txt",
		"sort --out=output.txt input.txt",
		"sort --compress-program=helper input.txt",
		"uniq input.txt output.txt",
		"rg --pre helper text",
		"rg --hostname-bin helper text",
		"find . -delete",
		"awk 'BEGIN { system(\"touch marker\") }'",
		"sed -n 'w output.txt' input.txt",
		"env sh script.sh",
		"npm audit fix",
		"node --version script.js",
		"python --version script.py",
	]) assert.equal(isSafeCommand(command), false, command);
});

test("plan mode refuses unsupported shell syntax and malformed arguments", () => {
	for (const command of [
		"", " ", "git", "git -C", "git status --unknown", "head -n",
		"cat input.txt > output.txt",
		"cat input.txt | tee output.txt",
		"git status && touch marker",
		"git status; touch marker",
		"git status\ntouch marker",
		"cat $(touch marker)",
		'cat "$(touch marker)"',
		"cat `touch marker`",
		"cat <(touch marker)",
		"cat $INPUT",
		"cat *.txt",
		"cat input{1,2}.txt",
		"cat 'unfinished",
		'cat "unfinished',
		"git status # comment",
		"g\\it status",
		"constructor",
	]) assert.equal(isSafeCommand(command), false, command);
});

test("plan mode refuses delegates that can edit or run unrestricted bash, in every dispatch shape", () => {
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

test("plan mode extracts, cleans, and marks todo steps", () => {
	assert.equal(cleanStepText("Run the `scan.sh` check over **tasks/**"), "Scan.sh check over tasks/");
	assert.equal(
		cleanStepText("Verify the full benchmark table numbers against every registered manifest fingerprint"),
		"Full benchmark table numbers against every regi...",
	);

	assert.deepEqual(extractTodoItems("No plan header here.\n1. Ignored step."), []);

	const items = extractTodoItems([
		"Intro text.",
		"1. Pre-header item ignored",
		"",
		"**Plan:**",
		"1. **Check the experiment summary against tasks/01_setup/PLAN.md**",
		"2) Update `metds/01_baseline/model.py` config",
		"3. `skip backtick line`",
		"4. /skip slash line",
		"5. - skip bullet line",
		"6. tiny",
	].join("\n"));

	assert.deepEqual(items, [
		{ step: 1, text: "Experiment summary against tasks/01_setup/PLAN.md", completed: false },
		{ step: 2, text: "Metds/01_baseline/model.py config", completed: false },
	]);

	assert.deepEqual(extractDoneSteps("Finished [DONE:1] and [done:2], ignore [DONE:x]"), [1, 2]);
	assert.equal(markCompletedSteps("Completed [DONE:2] and [DONE:99]", items), 2);
	assert.deepEqual(
		items.map((item) => item.completed),
		[false, true],
	);
});
