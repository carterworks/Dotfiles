import { spawn } from "node:child_process";
import os from "node:os";
import path from "node:path";

const CLAUDE_TOOL_NAMES = { shell: "Bash", webfetch: "WebFetch" };
const DENY = 2;

export function defaultCommand() {
  return [path.join(os.homedir(), ".config", "opencode", "agent-guard-hook")];
}

export function runGuard(command, payload, timeoutMs) {
  return new Promise((resolve) => {
    let child;
    try {
      child = spawn(command[0], command.slice(1), {
        stdio: ["pipe", "ignore", "pipe"],
        timeout: timeoutMs,
      });
    } catch {
      resolve({ code: null, stderr: "" });
      return;
    }
    let stderr = "";
    child.stderr.setEncoding("utf8");
    child.stderr.on("data", (chunk) => {
      stderr += chunk;
    });
    child.on("error", () => resolve({ code: null, stderr }));
    child.on("close", (code) => resolve({ code, stderr }));
    child.stdin.on("error", () => {});
    child.stdin.end(JSON.stringify(payload));
  });
}

export default {
  id: "dotfiles.agent-guard",
  async setup(ctx) {
    const options = ctx.options ?? {};
    const command = Array.isArray(options.command) && options.command.length ? options.command : defaultCommand();
    const timeoutMs = options.timeoutMs ?? 10_000;
    const directory = ctx.location?.directory ?? process.cwd();

    const registration = await ctx.tool.hook("execute.before", async (event) => {
      const toolName = CLAUDE_TOOL_NAMES[event.tool];
      if (!toolName || typeof event.input !== "object" || event.input === null) return;
      const workdir = typeof event.input.workdir === "string" ? event.input.workdir : undefined;
      const { code, stderr } = await runGuard(
        command,
        { tool_name: toolName, tool_input: event.input, cwd: path.resolve(directory, workdir ?? ".") },
        timeoutMs,
      );
      if (code === DENY) throw new Error(stderr.trim() || "Denied by the agent guard.");
    });

    return () => registration.dispose();
  },
};
