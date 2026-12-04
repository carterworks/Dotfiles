import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import plugin from "./index.js";

const guardPy = fileURLToPath(new URL("../../agents/guard/guard.py", import.meta.url));

function nodeGuard(source) {
  return [process.execPath, "-e", source];
}

const recordingGuard = (file, exitCode, reason = "") =>
  nodeGuard(`
    const fs = require("node:fs");
    fs.writeFileSync(${JSON.stringify(file)}, fs.readFileSync(0, "utf8"));
    process.stderr.write(${JSON.stringify(reason)});
    process.exit(${exitCode});
  `);

async function setupPlugin(options, directory = "/repo") {
  let hook;
  let disposed = false;
  const dispose = await plugin.setup({
    options,
    location: { directory },
    tool: {
      hook: async (name, callback) => {
        assert.equal(name, "execute.before");
        hook = callback;
        return { dispose: async () => (disposed = true) };
      },
    },
  });
  return { before: (event) => hook(event), dispose, isDisposed: () => disposed };
}

function tempFile(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "agent-guard-test-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return path.join(dir, "payload.json");
}

test("a denial rejects the call with the guard's reason", async (t) => {
  const payload = tempFile(t);
  const { before } = await setupPlugin({ command: recordingGuard(payload, 2, "Use podman, not docker.\n") });
  await assert.rejects(before({ tool: "shell", input: { command: "docker ps" } }), {
    message: "Use podman, not docker.",
  });
});

test("the guard gets a Claude Code payload with the shell's working directory", async (t) => {
  const payload = tempFile(t);
  const { before } = await setupPlugin({ command: recordingGuard(payload, 0) }, "/repo");
  await before({ tool: "shell", input: { command: "ls", workdir: "sub" } });
  assert.deepEqual(JSON.parse(fs.readFileSync(payload, "utf8")), {
    tool_name: "Bash",
    tool_input: { command: "ls", workdir: "sub" },
    cwd: "/repo/sub",
  });

  await before({ tool: "webfetch", input: { url: "https://example.com", format: "markdown" } });
  assert.deepEqual(JSON.parse(fs.readFileSync(payload, "utf8")), {
    tool_name: "WebFetch",
    tool_input: { url: "https://example.com", format: "markdown" },
    cwd: "/repo",
  });
});

test("an absolute workdir is the guard's cwd, and exit 1 allows despite stderr", async (t) => {
  const payload = tempFile(t);
  const { before } = await setupPlugin({ command: recordingGuard(payload, 1, "guard bug\n") }, "/repo");
  await before({ tool: "shell", input: { command: "ls", workdir: "/elsewhere" } });
  assert.equal(JSON.parse(fs.readFileSync(payload, "utf8")).cwd, "/elsewhere");
});

test("an allowing guard lets the call run", async (t) => {
  const { before } = await setupPlugin({ command: recordingGuard(tempFile(t), 0) });
  await before({ tool: "shell", input: { command: "ls" } });
});

test("a crashing, missing or hanging guard never blocks the call", async () => {
  for (const command of [
    nodeGuard("throw new Error('boom')"),
    ["/nonexistent/agent-guard"],
    nodeGuard("setTimeout(() => process.exit(2), 10_000)"),
  ]) {
    const { before } = await setupPlugin({ command, timeoutMs: 200 });
    await before({ tool: "shell", input: { command: "docker ps" } });
  }
});

test("other tools never reach the guard", async (t) => {
  const payload = tempFile(t);
  const { before } = await setupPlugin({ command: recordingGuard(payload, 2, "denied") });
  await before({ tool: "read", input: { filePath: "/etc/hosts", command: "docker ps" } });
  await before({ tool: "websearch", input: { query: "github.com" } });
  assert.equal(fs.existsSync(payload), false);
});

test("setup's cleanup disposes the hook", async (t) => {
  const plugin = await setupPlugin({ command: recordingGuard(tempFile(t), 0) });
  await plugin.dispose();
  assert.equal(plugin.isDisposed(), true);
});

const python = spawnSync("python3", ["--version"]).status === 0;

test("the real guard denies docker and GitHub fetches and allows the rest", { skip: !python && "no python3" }, async () => {
  const { before } = await setupPlugin({ command: ["python3", "-I", guardPy] });
  await assert.rejects(before({ tool: "shell", input: { command: "docker run alpine" } }), /podman/);
  await assert.rejects(before({ tool: "webfetch", input: { url: "https://github.com/x/y" } }), /gh/);
  await before({ tool: "shell", input: { command: "podman run alpine" } });
  await before({ tool: "webfetch", input: { url: "https://example.com" } });
});
