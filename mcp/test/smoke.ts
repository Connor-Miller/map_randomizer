// Integration smoke test against the REAL game: spawns this MCP server over
// stdio (the way Claude Code runs it), and through it launches gen1recomp
// hidden, reads state, presses a direction, takes a screenshot, saves and
// loads a checkpoint, and quits. Needs love, luajit and an imported Crystal
// cache (identity crystal-dev). Run with `npm run smoke`.

import assert from "node:assert/strict";
import { readFile, stat } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";

const PORT = Number(process.env.SMOKE_PORT ?? 8791);
const main = fileURLToPath(new URL("../src/main.ts", import.meta.url));

type Content = Array<{ type: string; text?: string; data?: string; mimeType?: string }>;

const client = new Client({ name: "smoke", version: "0" });
const transport = new StdioClientTransport({ command: process.execPath, args: [main], stderr: "inherit" });

let pid: number | undefined;

function log(step: string, value: unknown): void {
  const text = typeof value === "string" ? value : JSON.stringify(value);
  console.log(`[smoke] ${step}: ${text.length > 400 ? text.slice(0, 400) + "..." : text}`);
}

async function call(name: string, args: Record<string, unknown> = {}): Promise<Record<string, unknown>> {
  const res = await client.callTool({ name, arguments: args }, undefined, { timeout: 180_000 });
  const content = res.content as Content;
  const text = content.find((c) => c.type === "text")?.text ?? "";
  if (res.isError) throw new Error(`${name} failed: ${text}`);
  return JSON.parse(text) as Record<string, unknown>;
}

function alive(p: number): boolean {
  try {
    process.kill(p, 0);
    return true;
  } catch {
    return false;
  }
}

let failed = false;
try {
  await client.connect(transport);

  // 1. launch hidden
  const launched = await call("launch_game", { port: PORT, background: true, speed: 4 });
  pid = launched.pid as number;
  log("launch_game", { pid, port: launched.port });

  // 2-3. connected: read state, map id and coordinates present
  const s0 = await call("get_state", { flags: ["EVENT_GOT_A_POKEMON_FROM_ELM"] });
  log("get_state", { map_id: s0.map_id, x: s0.x, y: s0.y, facing: s0.facing, seed: s0.seed, flags: s0.flags });
  assert.equal(typeof s0.map_id, "string");
  assert.equal(typeof s0.x, "number");
  assert.equal(typeof s0.y, "number");

  // 4. press a direction: facing or position changes
  const dir = s0.facing === "left" ? "right" : "left";
  const p1 = await call("press", { buttons: [dir], wait_frames: 12 });
  log(`press ${dir}`, { x: p1.x, y: p1.y, facing: p1.facing });
  assert.ok(p1.facing !== s0.facing || p1.x !== s0.x || p1.y !== s0.y, "pressing a direction changed nothing");

  // 5. screenshot: PNG on disk and as image content
  const shot = await client.callTool({ name: "screenshot", arguments: {} });
  const content = shot.content as Content;
  const image = content.find((c) => c.type === "image");
  const meta = JSON.parse(content.find((c) => c.type === "text")!.text!) as { path: string };
  const onDisk = await readFile(meta.path);
  assert.equal(onDisk.subarray(1, 4).toString("ascii"), "PNG");
  assert.equal(image?.mimeType, "image/png");
  log("screenshot", { path: meta.path, bytes: (await stat(meta.path)).size, image_b64_chars: image?.data?.length });

  // 6. checkpoint save, move away, load, back where we saved
  const saved = await call("checkpoint_save", { name: "smoke" });
  log("checkpoint_save", { name: saved.name, x: saved.x, y: saved.y, map: saved.map });
  const moved = await call("press", { buttons: [dir, dir], wait_frames: 20 });
  log("moved", { x: moved.x, y: moved.y, facing: moved.facing });
  const loaded = await call("checkpoint_load", { name: "smoke" });
  log("checkpoint_load", { x: loaded.x, y: loaded.y, map: loaded.map, facing: loaded.facing });
  assert.equal(loaded.map, saved.map);
  assert.equal(loaded.x, saved.x);
  assert.equal(loaded.y, saved.y);

  // 7. quit cleanly
  const stopped = await call("stop_game");
  log("stop_game", stopped);
  assert.equal(stopped.stopped, true);
  assert.equal(stopped.graceful, true);
  assert.ok(pid !== undefined && !alive(pid), `love pid ${pid} is still running`);
  log("result", "PASS");
} catch (err) {
  failed = true;
  console.error("[smoke] FAIL", err);
} finally {
  await client.close().catch(() => undefined);
  // never leave our own game behind
  if (pid !== undefined && alive(pid)) {
    console.error(`[smoke] killing leftover love pid ${pid}`);
    process.kill(pid, "SIGKILL");
    failed = true;
  }
}
process.exit(failed ? 1 : 0);
