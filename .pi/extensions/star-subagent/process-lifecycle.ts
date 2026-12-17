import type { ChildProcess } from "node:child_process";

export interface ChildProcessCompletion {
	exitCode: number;
	signal: NodeJS.Signals | null;
	wasAborted: boolean;
	diagnostic?: string;
}

/** Wait for a child to close and enforce abort escalation while it is still running. */
export function waitForChildProcess(
	proc: ChildProcess,
	abortSignal?: AbortSignal,
	forceKillDelayMs = 5000,
): Promise<ChildProcessCompletion> {
	return new Promise((resolve) => {
		let exited = proc.exitCode !== null || proc.signalCode !== null;
		let settled = false;
		let wasAborted = false;
		let forceKillTimer: ReturnType<typeof setTimeout> | undefined;

		const clearForceKillTimer = () => {
			if (forceKillTimer) {
				clearTimeout(forceKillTimer);
				forceKillTimer = undefined;
			}
		};

		const removeAbortListener = () => abortSignal?.removeEventListener("abort", abort);

		const cleanup = () => {
			proc.off("exit", onExit);
			proc.off("close", onClose);
			proc.off("error", onError);
		};

		const finish = (code: number | null, signal: NodeJS.Signals | null, errorMessage?: string) => {
			if (settled) return;
			settled = true;
			exited = true;
			cleanup();
			clearForceKillTimer();
			removeAbortListener();
			const diagnostic =
				errorMessage ?? (signal ? `Subagent terminated by signal ${signal}.` : undefined);
			resolve({
				exitCode: code ?? 1,
				signal,
				wasAborted,
				diagnostic,
			});
		};

		const abort = () => {
			wasAborted = true;
			if (exited) return;
			proc.kill("SIGTERM");
			forceKillTimer = setTimeout(() => {
				if (!exited) proc.kill("SIGKILL");
			}, forceKillDelayMs);
		};

		const onExit = () => {
			exited = true;
			clearForceKillTimer();
			removeAbortListener();
		};

		const onClose = (code: number | null, signal: NodeJS.Signals | null) => finish(code, signal);
		const onError = (err: Error) => finish(1, null, `Subagent failed to start: ${err.message}`);

		if (exited) {
			wasAborted = Boolean(abortSignal?.aborted);
			finish(proc.exitCode, proc.signalCode);
			return;
		}

		proc.once("exit", onExit);
		proc.once("close", onClose);
		proc.once("error", onError);

		if (abortSignal) {
			if (abortSignal.aborted) abort();
			else abortSignal.addEventListener("abort", abort, { once: true });
		}
	});
}
