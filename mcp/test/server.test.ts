// Unit tests: the bridge client and the MCP tools against a fake bridge that
// speaks the same newline-delimited JSON as tools/bridge/driver.lua. No game.

import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import net from "node:net";
import { mkdtemp, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { BridgeClient, BridgeError } from "../src/bridge.ts";
import { runArgs } from "../src/game.ts";
import { budgetFor, createServer, Session } from "../src/server.ts";

// 1x1 PNG
const PNG = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
  "base64",
);

type Req = Record<string, unknown> & { id: number; cmd: string };
const seen: Req[] = [];
let fake: net.Server;
let port = 0;
let shotPath = "";
const sockets = new Set<net.Socket>();

function answer(req: Req): Record<string, unknown> {
  switch (req.cmd) {
    case "state":
      return { ok: true, result: { map_id: "PLAYERS_HOUSE_2F", x: 3, y: 3, facing: "down", seed: { seed: null } } };
    case "press":
      return { ok: true, result: { map: "PLAYERS_HOUSE_2F", x: 3, y: 3, facing: "left" } };
    case "screenshot":
      return { ok: true, result: { path: shotPath, bytes: PNG.length } };
    case "walk_to":
      return { ok: false, error: { code: "not_ready", message: "the overworld is not up" } };
    case "slow":
      return { ok: true, result: { slow: true } };
    case "fight":
    case "run":
    case "switch":
    case "use_item":
    case "battle_continue":
      return { ok: true, result: { stopped: "action", outcome: "ongoing", text: ["CYNDAQUIL used EMBER!"], party: ["CYNDAQUIL L9 20/27"] } };
    case "teach":
    case "ride_elevator":
    case "solve_puzzle":
    case "grind":
    case "debug_party":
    case "talk_to":
    case "heal":
    case "buy":
    case "take_warp":
    case "route_to":
    case "travel_to":
    case "advance_dialogue":
    case "league_next":
    case "pc_deposit":
    case "pc_withdraw":
    case "pc_box":
    case "grant_audit":
    case "debug_map":
    case "level_to_cap":
    case "debug_exports":
    case "black_out":
    case "debug_rng":
    case "debug_give":
    case "return_home":
    case "door_log":
    case "swap_party":
    case "pace":
      return { ok: true, result: { echo: req.cmd } };
    default:
      return { ok: false, error: { code: "unknown_command", message: `unknown cmd ${req.cmd}` } };
  }
}

before(async () => {
  const dir = await mkdtemp(path.join(tmpdir(), "mr-mcp-"));
  shotPath = path.join(dir, "shot.png");
  await writeFile(shotPath, PNG);
  fake = net.createServer((sock) => {
    sockets.add(sock);
    sock.on("close", () => sockets.delete(sock));
    let buf = "";
    sock.setEncoding("utf8");
    sock.on("data", (chunk: string) => {
      buf += chunk;
      let nl: number;
      while ((nl = buf.indexOf("\n")) >= 0) {
        const req = JSON.parse(buf.slice(0, nl)) as Req;
        buf = buf.slice(nl + 1);
        seen.push(req);
        const reply = () => sock.write(JSON.stringify({ id: req.id, cmd: req.cmd, ...answer(req) }) + "\n");
        // "slow" answers late, to prove replies are matched by id and in order
        if (req.cmd === "slow") setTimeout(reply, 50);
        else reply();
      }
    });
  });
  await new Promise<void>((r) => fake.listen(0, "127.0.0.1", r));
  port = (fake.address() as net.AddressInfo).port;
});

after(() => {
  for (const s of sockets) s.destroy();
  fake.close();
});

test("BridgeClient sends cmd+args and resolves the result", async () => {
  const c = await BridgeClient.connect(port);
  const state = await c.request("state", { flags: ["EVENT_X"] });
  assert.equal(state.map_id, "PLAYERS_HOUSE_2F");
  const last = seen.at(-1)!;
  assert.equal(last.cmd, "state");
  assert.deepEqual(last.flags, ["EVENT_X"]);
  c.close();
});

test("BridgeClient keeps replies in request order", async () => {
  const c = await BridgeClient.connect(port);
  const [a, b] = await Promise.all([c.request("slow"), c.request("state")]);
  assert.deepEqual(a, { slow: true });
  assert.equal(b.x, 3);
  c.close();
});

test("BridgeClient turns error replies into BridgeError with the code", async () => {
  const c = await BridgeClient.connect(port);
  await assert.rejects(c.request("walk_to", { x: 1, y: 1 }), (err: unknown) =>
    err instanceof BridgeError && err.code === "not_ready");
  c.close();
});

test("BridgeClient.connect fails cleanly when nothing listens", async () => {
  const closed = net.createServer();
  await new Promise<void>((r) => closed.listen(0, "127.0.0.1", r));
  const deadPort = (closed.address() as net.AddressInfo).port;
  await new Promise<void>((r) => closed.close(() => r()));
  await assert.rejects(BridgeClient.connect(deadPort, "127.0.0.1", 1000), BridgeError);
});

test("runArgs passes per-launch mod options; restoreArgs names the port", async () => {
  const { restoreArgs } = await import("../src/game.ts");
  const args = runArgs({ port: 8801, options: { level_cap: "on", hm_free: "off", seed_like: 3, flag: true } });
  const pairs: string[] = [];
  for (let i = 0; i < args.length; i++) if (args[i] === "--option") pairs.push(args[i + 1]!);
  assert.deepEqual(pairs, ["level_cap=on", "hm_free=off", "seed_like=3", "flag=true"]);
  assert.throws(() => runArgs({ options: { "bad key": "x" } }));
  assert.deepEqual(restoreArgs({ port: 8801, identity: "crystal-dev" }), ["--restore", "--identity", "crystal-dev", "--port", "8801"]);
});

test("MCP launch_game takes options (any key) and refuses bad keys", async () => {
  const client = await mcpClient();
  const { tools } = await client.listTools();
  const schema = JSON.stringify((tools.find((t) => t.name === "launch_game")!.inputSchema as { properties: Record<string, unknown> }).properties.options);
  assert.ok(schema.includes("additionalProperties") || schema.includes("propertyNames"), "options is a free-form record");
  assert.ok((tools.find((t) => t.name === "launch_game")!.description ?? "").includes("put back"));
  const bad = await client.callTool({ name: "launch_game", arguments: { options: { "no spaces": "on" }, port: 8809 } });
  assert.ok(bad.isError);
  await client.close();
});

test("runArgs maps launch options to run.sh flags", () => {
  assert.deepEqual(runArgs({ seed: 7, mods: "off", speed: 4, port: 9000, background: false }),
    ["--port", "9000", "--speed", "4", "--background", "off", "--seed", "7", "--mods", "off"]);
  assert.deepEqual(runArgs({ port: 9001 }), ["--port", "9001", "--background", "on"]);
});

async function mcpClient(): Promise<Client> {
  const session = new Session();
  session.port = port;
  const server = createServer(session);
  const [clientSide, serverSide] = InMemoryTransport.createLinkedPair();
  await server.connect(serverSide);
  const client = new Client({ name: "test", version: "0" });
  await client.connect(clientSide);
  return client;
}

test("MCP lists the player tools with descriptions", async () => {
  const client = await mcpClient();
  const { tools } = await client.listTools();
  const names = tools.map((t) => t.name).sort();
  for (const want of ["launch_game", "stop_game", "get_state", "press", "step", "walk_to", "screenshot",
    "checkpoint_save", "checkpoint_load", "get_flags", "advance_dialogue", "fight", "run", "switch", "use_item",
    "battle_continue", "talk_to", "take_warp", "heal", "buy", "route_to", "travel_to", "solve_puzzle", "grind"]) {
    assert.ok(names.includes(want), `missing tool ${want}`);
  }
  for (const t of tools) assert.ok((t.description ?? "").length > 40, `${t.name} needs a real description`);
  await client.close();
});

test("MCP get_state and press go through to the bridge", async () => {
  const client = await mcpClient();
  const state = await client.callTool({ name: "get_state", arguments: {} });
  assert.ok(!state.isError);
  const text = (state.content as Array<{ type: string; text: string }>)[0]!.text;
  assert.equal(JSON.parse(text).map_id, "PLAYERS_HOUSE_2F");
  await client.callTool({ name: "press", arguments: { buttons: ["left"] } });
  const last = seen.at(-1)!;
  assert.equal(last.cmd, "press");
  assert.deepEqual(last.buttons, ["left"]);
  assert.equal(last.frames, 2);
  await client.close();
});

test("MCP screenshot returns PNG image content", async () => {
  const client = await mcpClient();
  const res = await client.callTool({ name: "screenshot", arguments: {} });
  const content = res.content as Array<{ type: string; data?: string; mimeType?: string }>;
  assert.equal(content[0]!.type, "image");
  assert.equal(content[0]!.mimeType, "image/png");
  assert.deepEqual(Buffer.from(content[0]!.data!, "base64"), PNG);
  await client.close();
});

test("MCP reports bridge errors as tool errors, not crashes", async () => {
  const client = await mcpClient();
  const res = await client.callTool({ name: "walk_to", arguments: { x: 1, y: 2 } });
  assert.equal(res.isError, true);
  assert.match((res.content as Array<{ text: string }>)[0]!.text, /not_ready/);
  await client.close();
});

test("MCP battle tools pass the move and the learn policy through", async () => {
  const client = await mcpClient();
  const res = await client.callTool({ name: "fight", arguments: { move: "EMBER", learn: 2 } });
  assert.ok(!res.isError);
  const last = seen.at(-1)!;
  assert.equal(last.cmd, "fight");
  assert.equal(last.move, "EMBER");
  assert.equal(last.learn, 2);
  const text = (res.content as Array<{ text: string }>)[0]!.text;
  assert.equal(JSON.parse(text).stopped, "action");
  // a level-up's full-moveset question: the same learn table as level_to_cap
  await client.callTool({ name: "fight", arguments: { learn: { CROSS_CHOP: 1, "VITAL THROW": "no" } } });
  assert.deepEqual(seen.at(-1)!.learn, { CROSS_CHOP: 1, "VITAL THROW": "no" });
  await client.callTool({ name: "battle_continue", arguments: { learn: [2, "no"] } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.learn], ["battle_continue", [2, "no"]]);
  await client.callTool({ name: "run", arguments: { attempts: 3 } });
  assert.equal(seen.at(-1)!.attempts, 3);
  await client.callTool({ name: "use_item", arguments: { item: "POTION", target: 2 } });
  assert.deepEqual([seen.at(-1)!.item, seen.at(-1)!.target], ["POTION", 2]);
  await client.close();
});

test("MCP talk_to, buy and walk_to send their options", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "talk_to", arguments: { x: 3, y: 1, answers: ["yes", "no", 2] } });
  assert.deepEqual(seen.at(-1)!.answers, ["yes", "no", 2]);
  await client.callTool({ name: "buy", arguments: { item: "POKE_BALL", count: 3 } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.item, seen.at(-1)!.count], ["buy", "POKE_BALL", 3]);
  await client.callTool({ name: "walk_to", arguments: { x: 5, y: 6, on_encounter: "run" } });
  const w = seen.at(-1)!;
  assert.deepEqual([w.cmd, w.x, w.y, w.on_encounter, w.max_frames], ["walk_to", 5, 6, "run", 3000]);
  await client.close();
});

test("MCP route_to and travel_to take a map or a key area", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "route_to", arguments: { key_area: "BUGSY", assume: ["SURF"] } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.key_area, seen.at(-1)!.assume], ["route_to", "BUGSY", ["SURF"]]);
  await client.callTool({ name: "travel_to", arguments: { map: "ECRUTEAK_CITY", on_encounter: "run" } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.map, seen.at(-1)!.on_encounter], ["travel_to", "ECRUTEAK_CITY", "run"]);
  const bad = await client.callTool({ name: "fight", arguments: { learn: 9 } });
  assert.equal(bad.isError, true);
  await client.close();
});

test("MCP fight repeat sends repeat, until and max_turns; a bad until is refused", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "fight", arguments: { repeat: true, until: "hp_below:30%", max_turns: 12 } });
  const f = seen.at(-1)!;
  assert.deepEqual([f.cmd, f.repeat, f.until, f.max_turns], ["fight", true, "hp_below:30%", 12]);
  const bad = await client.callTool({ name: "fight", arguments: { repeat: true, until: "forever" } });
  assert.equal(bad.isError, true);
  await client.close();
});

test("MCP route_to is brief by default and takes nearest / trainers_left", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "route_to", arguments: { nearest: "POKECENTER" } });
  assert.deepEqual([seen.at(-1)!.nearest, seen.at(-1)!.brief], ["POKECENTER", true]);
  await client.callTool({ name: "route_to", arguments: { map: "AZALEA_TOWN", brief: false } });
  assert.equal(seen.at(-1)!.brief, false);
  await client.callTool({ name: "route_to", arguments: { trainers_left: true } });
  assert.equal(seen.at(-1)!.trainers_left, true);
  await client.callTool({ name: "travel_to", arguments: { nearest: "POKECENTER", hp_guard: 3, ignore_puzzles: true } });
  const t = seen.at(-1)!;
  assert.deepEqual([t.cmd, t.nearest, t.hp_guard, t.ignore_puzzles], ["travel_to", "POKECENTER", 3, true]);
  await client.close();
});

test("MCP heal go, walk_to hp_guard, solve_puzzle and grind pass their options", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "heal", arguments: { go: true } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.go], ["heal", true]);
  await client.callTool({ name: "walk_to", arguments: { x: 1, y: 2, hp_guard: 0 } });
  assert.equal(seen.at(-1)!.hp_guard, 0);
  await client.callTool({ name: "solve_puzzle", arguments: {} });
  assert.equal(seen.at(-1)!.cmd, "solve_puzzle");
  await client.callTool({ name: "grind", arguments: { until_level: 12, heal: false } });
  const gr = seen.at(-1)!;
  assert.deepEqual([gr.cmd, gr.until_level, gr.heal], ["grind", 12, false]);
  await client.close();
});

test("MCP round 3 options: allow_one_way, centers_only, lethal_risk, nearest HEAL, auto_scenes", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "talk_to", arguments: { x: 2, y: 1, allow_one_way: true } });
  assert.equal(seen.at(-1)!.allow_one_way, true);
  await client.callTool({ name: "heal", arguments: { go: true, centers_only: true } });
  assert.deepEqual([seen.at(-1)!.go, seen.at(-1)!.centers_only], [true, true]);
  await client.callTool({ name: "fight", arguments: { repeat: true, lethal_risk: false } });
  assert.equal(seen.at(-1)!.lethal_risk, false);
  await client.callTool({ name: "route_to", arguments: { nearest: "HEAL" } });
  assert.equal(seen.at(-1)!.nearest, "HEAL");
  await client.callTool({ name: "travel_to", arguments: { map: "VIOLET_CITY", auto_scenes: false } });
  assert.equal(seen.at(-1)!.auto_scenes, false);
  const bad = await client.callTool({ name: "route_to", arguments: { nearest: "MART" } });
  assert.equal(bad.isError, true);
  await client.close();
});

test("MCP ride_elevator sends the floor; debug_party takes pp", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "ride_elevator", arguments: { floor: "5F" } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.floor], ["ride_elevator", "5F"]);
  await client.callTool({ name: "debug_party", arguments: { slot: 1, pp: [0, 5] } });
  assert.deepEqual(seen.at(-1)!.pp, [0, 5]);
  await client.close();
});

test("MCP teach, avoid, grind max_frames and learn as a string", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "teach", arguments: { item: "HM_SURF", slot: 2, forget: "HARDEN" } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.item, seen.at(-1)!.slot, seen.at(-1)!.forget], ["teach", "HM_SURF", 2, "HARDEN"]);
  await client.callTool({ name: "route_to", arguments: { map: "BLACKTHORN_GYM_2F", avoid: ["ICE_PATH_B2F_MAHOGANY_SIDE"] } });
  assert.deepEqual(seen.at(-1)!.avoid, ["ICE_PATH_B2F_MAHOGANY_SIDE"]);
  await client.callTool({ name: "grind", arguments: { battles: 300, max_frames: 900000, learn: "no" } });
  assert.deepEqual([seen.at(-1)!.battles, seen.at(-1)!.max_frames, seen.at(-1)!.learn], [300, 900000, "no"]);
  const f = await client.callTool({ name: "fight", arguments: { learn: "2" } });
  assert.ok(!f.isError);
  const { tools } = await client.listTools();
  const learn = (tools.find((t) => t.name === "fight")!.inputSchema as { properties: Record<string, unknown> }).properties.learn;
  assert.ok(!JSON.stringify(learn).includes("const"), "no JSON Schema const in learn");
  await client.close();
});

test("MCP round 6: on_faint stop, league and PC tools, menu answers, hatch, budget_s", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "fight", arguments: { repeat: true, on_faint: "stop" } });
  assert.equal(seen.at(-1)!.on_faint, "stop");
  // every request carries a wall-clock budget under the tool's own timeout
  const budget = seen.at(-1)!.budget_s as number;
  assert.ok(budget > 0 && budget < 900, `budget_s ${budget}`);
  const bad = await client.callTool({ name: "fight", arguments: { on_faint: "pray" } });
  assert.ok(bad.isError);
  await client.callTool({ name: "advance_dialogue", arguments: { answers: ["SODA POP", 4, "no"] } });
  assert.deepEqual(seen.at(-1)!.answers, ["SODA POP", 4, "no"]);
  await client.callTool({ name: "talk_to", arguments: { x: 9, y: 1, answers: ["CANCEL"] } });
  assert.deepEqual(seen.at(-1)!.answers, ["CANCEL"]);
  await client.callTool({ name: "debug_party", arguments: { slot: 3, hatch: true } });
  assert.deepEqual([seen.at(-1)!.slot, seen.at(-1)!.hatch], [3, true]);
  for (const [name, args] of [["league_next", {}], ["pc_deposit", { slot: 2 }], ["pc_withdraw", { slot: 1, box: 2 }],
    ["pc_box", { box: 1 }], ["grant_audit", {}], ["debug_map", {}]] as const) {
    const r = await client.callTool({ name, arguments: args });
    assert.ok(!r.isError, `${name} failed`);
    assert.equal(seen.at(-1)!.cmd, name);
    for (const [k, v] of Object.entries(args)) assert.equal(seen.at(-1)![k], v);
  }
  const noSlot = await client.callTool({ name: "pc_deposit", arguments: {} });
  assert.ok(noSlot.isError);
  await client.close();
});

test("budgetFor leaves headroom under the tool timeout", () => {
  assert.equal(budgetFor(30_000), 20);
  assert.equal(budgetFor(900_000), 855);
  assert.equal(budgetFor(10_000), 5);
});

test("MCP round 7: level_to_cap, nearest MARKER / marker, debug_exports", async () => {
  const client = await mcpClient();
  const r = await client.callTool({ name: "level_to_cap", arguments: {} });
  assert.ok(!r.isError);
  assert.equal(seen.at(-1)!.cmd, "level_to_cap");
  await client.callTool({ name: "route_to", arguments: { nearest: "MARKER" } });
  assert.equal(seen.at(-1)!.nearest, "MARKER");
  await client.callTool({ name: "route_to", arguments: { marker: "quest" } });
  assert.equal(seen.at(-1)!.marker, "quest");
  await client.callTool({ name: "debug_exports", arguments: { set: { levelCap: 20, levelCapOn: true } } });
  assert.deepEqual(seen.at(-1)!.set, { levelCap: 20, levelCapOn: true });
  await client.close();
});

test("MCP round 8: black_out, level_to_cap learn, trainers_left limit, shift, use_item learn", async () => {
  const client = await mcpClient();
  const b = await client.callTool({ name: "black_out", arguments: {} });
  assert.ok(!b.isError);
  assert.equal(seen.at(-1)!.cmd, "black_out");
  assert.ok((seen.at(-1)!.budget_s as number) > 600, "black_out gets a long budget");
  await client.callTool({ name: "level_to_cap", arguments: { learn: 2 } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.learn], ["level_to_cap", 2]);
  const badLearn = await client.callTool({ name: "level_to_cap", arguments: { learn: 7 } });
  assert.ok(badLearn.isError);
  await client.callTool({ name: "route_to", arguments: { trainers_left: true, limit: 200 } });
  assert.deepEqual([seen.at(-1)!.trainers_left, seen.at(-1)!.limit], [true, 200]);
  await client.callTool({ name: "fight", arguments: { shift: true, next_mon: 2 } });
  assert.deepEqual([seen.at(-1)!.shift, seen.at(-1)!.next_mon], [true, 2]);
  await client.callTool({ name: "use_item", arguments: { item: "ESCAPE_ROPE" } });
  assert.equal(seen.at(-1)!.item, "ESCAPE_ROPE");
  await client.callTool({ name: "solve_puzzle", arguments: {} });
  assert.equal(seen.at(-1)!.cmd, "solve_puzzle");
  const { tools } = await client.listTools();
  const desc = (n: string) => tools.find((t) => t.name === n)!.description ?? "";
  assert.ok(desc("route_to").includes("blackout_only") && desc("route_to").includes("toll"));
  assert.ok(desc("heal").includes("NEXT whiteout"));
  assert.ok(desc("solve_puzzle").includes("emergency switch"));
  assert.ok(desc("fight").includes("switch_offer"));
  await client.close();
});

test("MCP round 9: level_to_cap learn lists and maps, debug_rng, descriptions", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "level_to_cap", arguments: { learn: [2, "no"] } });
  assert.deepEqual(seen.at(-1)!.learn, [2, "no"]);
  await client.callTool({ name: "level_to_cap", arguments: { learn: { FORESIGHT: "no", SYNTHESIS: 2 } } });
  assert.deepEqual(seen.at(-1)!.learn, { FORESIGHT: "no", SYNTHESIS: 2 });
  const bad = await client.callTool({ name: "level_to_cap", arguments: { learn: [9] } });
  assert.ok(bad.isError);
  await client.callTool({ name: "debug_rng", arguments: { n: 5000, move: "STOMP" } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.n, seen.at(-1)!.move], ["debug_rng", 5000, "STOMP"]);
  const { tools } = await client.listTools();
  const desc = (n: string) => tools.find((t) => t.name === n)!.description ?? "";
  assert.ok(desc("route_to").includes("hint stuck"));
  assert.ok(desc("black_out").includes("no_way_to_lose"));
  assert.ok(desc("buy").includes("clerks_tried"));
  assert.ok(desc("fight").includes("checked before each move"));
  const move = JSON.stringify((tools.find((t) => t.name === "fight")!.inputSchema as { properties: Record<string, unknown> }).properties.move);
  assert.ok(move.includes("Selfdestruct") && move.includes("immune"));
  await client.close();
});

test("MCP round 10: catch / learner / wild_here, heal anyway, solve_puzzle on_encounter, descriptions", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "route_to", arguments: { learner: "WATERFALL", limit: 5 } });
  assert.deepEqual([seen.at(-1)!.learner, seen.at(-1)!.limit], ["WATERFALL", 5]);
  await client.callTool({ name: "route_to", arguments: { catch: "POLIWAG" } });
  assert.equal(seen.at(-1)!.catch, "POLIWAG");
  await client.callTool({ name: "route_to", arguments: { wild_here: true } });
  assert.equal(seen.at(-1)!.wild_here, true);
  await client.callTool({ name: "heal", arguments: { go: true, anyway: true } });
  assert.deepEqual([seen.at(-1)!.go, seen.at(-1)!.anyway], [true, true]);
  await client.callTool({ name: "solve_puzzle", arguments: { on_encounter: "run" } });
  assert.equal(seen.at(-1)!.on_encounter, "run");
  const { tools } = await client.listTools();
  const desc = (n: string) => tools.find((t) => t.name === n)!.description ?? "";
  assert.ok(desc("walk_to").includes("WATERFALL"));
  assert.ok(desc("switch").includes("trapped") && desc("run").includes("trapped"));
  assert.ok(desc("route_to").includes("after_win"));
  assert.ok(desc("black_out").includes("not_yet"));
  await client.close();
});

test("MCP phase 2a: debug_give, hm_free in descriptions", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "debug_give", arguments: { items: { HM_SURF: 1 }, badges: ["FOG"] } });
  assert.deepEqual([seen.at(-1)!.items, seen.at(-1)!.badges], [{ HM_SURF: 1 }, ["FOG"]]);
  const bad = await client.callTool({ name: "debug_give", arguments: { items: { HM_SURF: 5000 } } });
  assert.ok(bad.isError);
  const { tools } = await client.listTools();
  const desc = (n: string) => tools.find((t) => t.name === n)!.description ?? "";
  assert.ok(desc("get_state").includes("hm_free") && desc("get_state").includes("layout_warning"));
  assert.ok(desc("walk_to").includes("CUT"));
  await client.close();
});

test("MCP phase 2b: return_home, door_log, state fields described", async () => {
  const client = await mcpClient();
  const r = await client.callTool({ name: "return_home", arguments: {} });
  assert.ok(!r.isError);
  assert.equal(seen.at(-1)!.cmd, "return_home");
  await client.callTool({ name: "door_log", arguments: { map: "ROUTE_29" } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.map], ["door_log", "ROUTE_29"]);
  const { tools } = await client.listTools();
  const desc = (n: string) => tools.find((t) => t.name === n)!.description ?? "";
  assert.ok(desc("get_state").includes("dead_end") && desc("get_state").includes("door_log") && desc("get_state").includes("FIELD MOVE"));
  assert.ok(desc("route_to").includes("return_home"));
  await client.close();
});

test("MCP round 12: no_effective_move, run at use-next, catch odds described", async () => {
  const client = await mcpClient();
  const { tools } = await client.listTools();
  const desc = (n: string) => tools.find((t) => t.name === n)!.description ?? "";
  assert.ok(desc("fight").includes("no_effective_move"));
  assert.ok(desc("run").includes("use_next_mon"));
  assert.ok(desc("use_item").includes("consumed"));
  const props = (tools.find((t) => t.name === "route_to")!.inputSchema as { properties: Record<string, { description?: string }> }).properties;
  assert.ok(String(props.catch!.description).includes("rate_pct") && String(props.wild_here!.description).includes("cells_here"));
  await client.callTool({ name: "run", arguments: {} });
  assert.equal(seen.at(-1)!.cmd, "run");
  await client.close();
});

test("MCP post-run round: swap_party, pace, learn fallback and travel/heal fixes described", async () => {
  const client = await mcpClient();
  const r = await client.callTool({ name: "swap_party", arguments: { a: 1, b: 3 } });
  assert.ok(!r.isError);
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.a, seen.at(-1)!.b], ["swap_party", 1, 3]);
  const bad = await client.callTool({ name: "swap_party", arguments: { a: 0, b: 7 } });
  assert.ok(bad.isError);
  await client.callTool({ name: "pace", arguments: { species: ["MACHOP", "ABRA"], encounters: 30 } });
  assert.equal(seen.at(-1)!.cmd, "pace");
  assert.deepEqual(seen.at(-1)!.species, ["MACHOP", "ABRA"]);
  assert.equal(seen.at(-1)!.encounters, 30);
  await client.callTool({ name: "pace", arguments: { species: "ABRA" } });
  assert.equal(seen.at(-1)!.species, "ABRA");
  const { tools } = await client.listTools();
  const desc = (n: string) => tools.find((t) => t.name === n)!.description ?? "";
  const props = (n: string) => (tools.find((t) => t.name === n)!.inputSchema as { properties: Record<string, { description?: string }> }).properties;
  assert.ok(String(props("level_to_cap").learn!.description).includes("stop at each"));
  assert.ok(desc("travel_to").includes("hidden_item") && desc("travel_to").includes("talked") && desc("travel_to").includes("wore off"));
  assert.ok(desc("heal").includes("return_home") && String(props("heal").go!.description).includes("safer"));
  assert.ok(String(props("fight").lethal_risk!.description).includes("Toxic"));
  assert.ok(String(props("route_to").trainers_left!.description).includes("Red"));
  await client.close();
});

test("MCP playthrough round: level_to_cap learn forms clients send, default stops at the question", async () => {
  const client = await mcpClient();
  for (const [sent, got] of [
    ["no", "no"], ["No", "no"], [false, "no"], [" NO ", "no"],
    ['{"EARTHQUAKE": 1}', { EARTHQUAKE: 1 }], [{ CROSS_CHOP: "No" }, { CROSS_CHOP: "no" }], [[2, "NO"], [2, "no"]],
  ] as Array<[unknown, unknown]>) {
    const r = await client.callTool({ name: "level_to_cap", arguments: { learn: sent } });
    assert.ok(!r.isError, `learn ${JSON.stringify(sent)} is accepted`);
    assert.deepEqual(seen.at(-1)!.learn, got);
  }
  assert.ok((await client.callTool({ name: "level_to_cap", arguments: { learn: "maybe" } })).isError);
  assert.ok((await client.callTool({ name: "level_to_cap", arguments: { learn: { EARTHQUAKE: 5 } } })).isError);
  const { tools } = await client.listTools();
  const t = tools.find((x) => x.name === "level_to_cap")!;
  assert.ok(String(t.description).includes("STOPS by default") && String(t.description).includes("relearner"));
  await client.close();
});

test("MCP playthrough round: fly, pace heal_below, herding, doors and surfing talks described", async () => {
  const client = await mcpClient();
  await client.callTool({ name: "route_to", arguments: { map: "MAHOGANY_TOWN", fly: false } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.fly], ["route_to", false]);
  await client.callTool({ name: "travel_to", arguments: { map: "MAHOGANY_TOWN", fly: true } });
  assert.deepEqual([seen.at(-1)!.cmd, seen.at(-1)!.fly], ["travel_to", true]);
  await client.callTool({ name: "pace", arguments: { species: "DODRIO", heal_below: 40 } });
  assert.equal(seen.at(-1)!.heal_below, 40);
  assert.ok((await client.callTool({ name: "pace", arguments: { heal_below: 140 } })).isError);
  const { tools } = await client.listTools();
  const desc = (n: string) => tools.find((t) => t.name === n)!.description ?? "";
  assert.ok(desc("route_to").includes("Fly") && desc("route_to").includes("walk_steps") && desc("route_to").includes("key_area_requirements"));
  assert.ok(desc("travel_to").includes("password doors") && desc("travel_to").includes("ILEX_CUT"));
  assert.ok(desc("solve_puzzle").includes("Farfetch'd"));
  assert.ok(desc("talk_to").includes("SURF"));
  assert.ok(desc("fight").includes("send-out"));
  await client.close();
});
