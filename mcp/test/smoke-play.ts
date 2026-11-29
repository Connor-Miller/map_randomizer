// Integration smoke test for the player tools against the REAL game, over
// this MCP server on stdio. Johto seed 12345 (the playtest seed). Segments:
//   starter  a new game through Mom, Elm and the Cyndaquil ball: the jingle
//            page ("received CYNDAQUIL!") and the picture box in advance_dialogue
//   battle   a wild battle on Route 29: fight, then run
//   heal     talk_to across the counter: heal at the shuffled Azalea Center door
//   buy      one Poke Ball at the shuffled Mahogany Mart door
//   travel   travel_to across two shuffled doors (Cherrygrove -> Ecruteak ->
//            Earl's Academy)
// The later segments start from the playtest checkpoints j12345-02-cherrygrove
// and j12345-14-route30-healed (crystal-dev identity). Run: npm run smoke:play
// (SMOKE_ONLY=heal,buy picks segments).

import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";

const PORT = Number(process.env.SMOKE_PORT ?? 8792);
const ONLY = process.env.SMOKE_ONLY ? new Set(process.env.SMOKE_ONLY.split(",")) : null;
const main = fileURLToPath(new URL("../src/main.ts", import.meta.url));

type R = Record<string, unknown>;
const client = new Client({ name: "smoke-play", version: "0" });
const transport = new StdioClientTransport({ command: process.execPath, args: [main], stderr: "inherit" });
let calls = 0;

function log(step: string, value: unknown): void {
  const text = typeof value === "string" ? value : JSON.stringify(value);
  console.log(`[smoke-play] ${step}: ${text.length > 700 ? text.slice(0, 700) + "..." : text}`);
}

async function call(name: string, args: R = {}): Promise<R> {
  calls++;
  const res = await client.callTool({ name, arguments: args }, undefined, { timeout: 900_000 });
  const text = (res.content as Array<{ type: string; text?: string }>).find((c) => c.type === "text")?.text ?? "";
  if (res.isError) throw new Error(`${name} failed: ${text}`);
  return JSON.parse(text) as R;
}

const want = (s: string) => !ONLY || ONLY.has(s);
let pid: number | undefined;
let failed = false;
const alive = (p: number) => { try { process.kill(p, 0); return true; } catch { return false; } };

try {
  await client.connect(transport);
  const launched = await call("launch_game", { port: PORT, speed: 10, seed: 12345, scope: "johto" });
  pid = launched.pid as number;
  log("launch_game", { pid, port: launched.port });

  if (want("starter")) {
    await call("walk_to", { x: 7, y: 0 });                 // stairs down
    await call("walk_to", { x: 7, y: 4 });                 // Mom's scene trips here
    const mom = await call("advance_dialogue");
    log("mom", { reason: mom.reason, pages: mom.pages, screen: mom.screen });
    assert.ok((mom.pages as string[]).some((p) => p.includes("received POK")), "Mom's jingle page was read through");
    // the clock setter: confirm the day, then DST no, time yes, phone yes
    const clock = await call("get_state");
    log("clock screen", clock.screen);
    await call("press", { buttons: ["a"], wait_frames: 30 });
    await call("press", { buttons: ["a"], wait_frames: 30 });
    const rest = await call("advance_dialogue", { answers: ["no", "yes", "yes"] });
    log("clock dialogue", { reason: rest.reason, answered: rest.answered });
    await call("take_warp", { x: 7, y: 7 });               // the house's exit mat
    await call("take_warp", { x: 6, y: 3 });               // Elm's lab
    const elm = await call("advance_dialogue", { answers: ["yes"] });
    log("elm", { reason: elm.reason, pages: (elm.pages as string[]).length });
    const pick = await call("talk_to", { x: 6, y: 3, answers: ["yes", "no"] });
    log("starter ball", { reason: pick.reason, presses: pick.presses, frames: pick.frames, pages: pick.pages, party: pick.party });
    const pages = pick.pages as string[];
    assert.ok(pages.some((p) => p.includes("picture of CYNDAQUIL")), "the picture box was pressed through");
    assert.ok(pages.some((p) => p.includes("received CYNDAQUIL")), "the jingle page was read through");
    assert.equal(pick.reason, "done");
    assert.equal((pick.party as string[]).length, 1);
  }

  if (want("battle")) {
    await call("checkpoint_load", { name: "j12345-02-cherrygrove" });
    await call("debug_teleport", { map: "ROUTE_29", x: 48, y: 12 });
    let met: R | undefined;
    for (let i = 0; i < 20 && !met; i++) {
      for (const x of [44, 52]) {
        const w = await call("walk_to", { x, y: 12 });
        if (w.reason === "battle") { met = w; break; }
      }
    }
    assert.ok(met, "no wild battle in 40 walks");
    const enemy = ((met.battle as R).enemy as R);
    log("encounter", { species: enemy.species, level: enemy.level, waiting_for: (met.battle as R).waiting_for });
    const f = await call("fight", {});
    log("fight", { stopped: f.stopped, outcome: f.outcome, chose: f.chose, text: f.text, party: f.party,
      enemy_hp: f.battle && ((f.battle as R).enemy as R).hp });
    assert.ok((f.text as string[]).some((t) => t.includes("used")), "the turn's text came back");
    if (f.stopped === "action") {
      const r = await call("run", { attempts: 5 });
      log("run", { stopped: r.stopped, outcome: r.outcome, text: r.text });
      assert.equal(r.stopped, "ended");
    }
    // on_encounter=run: a walk that runs from whatever it meets and keeps going
    const w = await call("walk_to", { x: 44, y: 12, on_encounter: "run" });
    log("walk with on_encounter=run", { reason: w.reason, encounters: w.encounters });
  }

  if (want("heal")) {
    await call("checkpoint_load", { name: "j12345-14-route30-healed" });
    const door = await call("take_warp", { x: 7, y: 39 });  // ROUTE_30#1, shuffled to the Azalea Center
    log("take_warp", { reason: door.reason, map: door.map });
    assert.equal(door.map, "AZALEA_POKECENTER_1F");
    const h = await call("heal");
    log("heal", { reason: h.reason, healed: h.healed, talked_to: h.talked_to, pages: h.pages });
    assert.equal(h.healed, true);
    assert.equal((h.talked_to as R).across_counter, true);
  }

  if (want("buy")) {
    await call("checkpoint_load", { name: "j12345-02-cherrygrove" });
    await call("debug_teleport", { map: "ROUTE_29", x: 27, y: 2 });
    const door = await call("take_warp", { x: 27, y: 1 }); // ROUTE_29#1, shuffled to Mahogany Mart
    assert.equal(door.map, "MAHOGANY_MART_1F");
    const b = await call("buy", { item: "POKE_BALL", count: 1 });
    log("buy", { bought: b.bought, spent: b.spent, money: b.money, stock: b.stock, problem: b.problem });
    assert.equal(b.bought, 1);
  }

  if (want("travel")) {
    await call("checkpoint_load", { name: "j12345-02-cherrygrove" });
    const plan = await call("route_to", { map: "EARLS_POKEMON_ACADEMY" });
    log("route_to", (plan.steps as R[]).map((s) => `${s.from_map} ${s.door} -> ${s.shuffled_to}`));
    const t = await call("travel_to", { map: "EARLS_POKEMON_ACADEMY" });
    log("travel_to", { ok: t.ok, reason: t.reason, map: t.map, hops_done: t.hops_done });
    assert.equal(t.ok, true);
    const doors = (t.hops_done as R[]).filter((h) => h.kind === "door");
    assert.ok(doors.length >= 2, "crossed at least two shuffled doors");
  }

  const stopped = await call("stop_game");
  log("stop_game", stopped);
  assert.equal(stopped.graceful, true);
  log("result", `PASS (${calls} tool calls)`);
} catch (err) {
  failed = true;
  console.error("[smoke-play] FAIL", err);
} finally {
  await client.close().catch(() => undefined);
  if (pid !== undefined && alive(pid)) {
    console.error(`[smoke-play] killing leftover love pid ${pid}`);
    process.kill(pid, "SIGKILL");
    failed = true;
  }
}
process.exit(failed ? 1 : 0);
