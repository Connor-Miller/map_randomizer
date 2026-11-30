// Integration smoke test for the player tools against the REAL game, over
// this MCP server on stdio. Segments (SMOKE_PRESET=0 keeps the identity's options.lua
// as it is; the default presets johto seed 12345 first):
//   starter  a new game through Mom, Elm and the Cyndaquil ball: the jingle
//            page ("received CYNDAQUIL!") and the picture box in advance_dialogue
//   battle   a wild battle on Route 29: fight, then run
//   heal     talk_to across the counter: heal at the shuffled Azalea Center door
//   buy      one Poke Ball at the shuffled Mahogany Mart door
//   travel   travel_to across two shuffled doors (Cherrygrove -> Ecruteak ->
//            Earl's Academy)
// The later segments start from playtest checkpoints with a stored layout
// (j12345c-*, j12345d-*, j4242-*; crystal-dev identity). The older j12345-*
// and j12345b-* saves predate stored layouts (every load rebuilds the layout
// with today's logic), so no segment uses them. Run: npm run smoke:play
// (SMOKE_ONLY=heal,buy picks segments). Later segments: poison (hp_low and
// heal go, set up with debug_party), repeat (fight repeat), scaled (trainer
// level previews, trainers_left), brief (route_to sizes), puzzle (manual_step
// then solve_puzzle in the Omanyte chamber, set up from j12345c-01-starter), grind.
// Round 6: faint (stop at the switch prompt in Karen's room), hatch (an Egg
// hatching mid-grind), door (stairs you stand on, the pocket Center 2F), pc,
// menu (a vending machine's script menu), cianwood (path boulders and the
// checkpoint keeping them), icepath (hole boulders), union (boulder past water).
// Round 7: forget (teach drops the move named), cap (level cap, markers and
// grind at_cap via debug_exports), lance (league_next through Lance's scene).
// Round 8 (johto 4242 checkpoints): switchroom (the emergency switch), candy
// (level_to_cap through a learn prompt and an evolution), rope, pocket (the
// Mortar pocket warning, blackout_only, the Route 43 toll), shift (the switch
// offer, trainers_left), blackout (black_out to the respawn).
// Round 9 (j4242r-*): blackthorn (manual_step before the 2F holes), softlock
// (hint stuck, black_out no_way_to_lose, no Lola), healpocket, learnlist,
// guards (until before acting, 0-PP named move), clerks, rng.
// Round 10 (j4242s-*): waterfall (Tohjo Falls climb), pryce (takeover warn,
// ice goal, blackout spot), noreturn (heal from Blackthorn 2F, Clair from
// Mahogany PC), strength (no Ice Path without STRENGTH), indigo (teleport
// hop, Waterfall learners). hmfree (a NEW game with hm_free on: the FIELD
// MOVE row and its HM list through the real UI, Surf and Cut with no
// learner, the door log). wing (RETURN WING and dead_end in the sealed
// Mahogany Gym). Post-run: postrun (Eusine, swap_party, pace). Round 12 (f4242-*): immune (no_effective_move against the
// Mt. Moon rival's Gastly), catchrun (wild_here cells, a catch closes the
// Pokedex entry, run at "Use next POKeMON?"), wingused (used/consumed).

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
  // SMOKE_PRESET=0: leave the identity's options.lua alone (no seed/scope
  // preset, mods kept as stored), for segments that only load checkpoints
  const preset = process.env.SMOKE_PRESET !== "0";
  const base: R = preset ? { port: PORT, speed: 10, seed: 12345, scope: "johto" } : { port: PORT, speed: 10, mods: "keep" };
  const launched = await call("launch_game", base);
  pid = launched.pid as number;
  // segments that need mod options launch the game with them (launch_game
  // options: this launch only, put back on stop_game); the rest run on the
  // identity's stored options
  let current = JSON.stringify([{}, {}]);
  // extra: other launch_game args for this launch only (scope, seed: a NEW
  // game on that seed; put back on stop_game like options)
  async function withOptions(options: R, extra: R = {}): Promise<void> {
    const key = JSON.stringify([options, extra]);
    if (key === current) return;
    const s = await call("stop_game");
    log("relaunch", { options, extra, restored: s.options_restored });
    const l = await call("launch_game", { ...base, ...extra, options });
    pid = l.pid as number;
    current = key;
  }
  log("launch_game", { pid, port: launched.port });

  if (want("starter")) {
    await call("walk_to", { x: 7, y: 0 });                 // stairs down
    await call("walk_to", { x: 8, y: 4 });                 // Mom's scene (coord_event 8,4); walks steer round scene cells otherwise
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
    await call("checkpoint_load", { name: "j12345c-01-starter" });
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

  // heal, buy and travel do not assume a door layout: the seed's layout
  // changes whenever the logic's catalog does.
  if (want("heal")) {
    await call("checkpoint_load", { name: "j12345c-01-starter" });
    await call("debug_party", { slot: 1, hp: 9 });
    // test setup: inside a Center (the route there depends on the layout of
    // the day, and may cross trainers); heal({go}) is covered by healpoint
    await call("debug_teleport", { map: "CHERRYGROVE_POKECENTER_1F", x: 3, y: 5 });
    const h = await call("heal");
    log("heal go", { reason: h.reason, healed: h.healed, map: h.map, travel: h.travel, talked_to: h.talked_to, pages: h.pages });
    assert.equal(h.healed, true);
    assert.equal((h.talked_to as R).across_counter, true);  // talk_to across the counter
  }

  if (want("buy")) {
    await call("checkpoint_load", { name: "j12345c-01-starter" });
    await call("debug_teleport", { map: "MAHOGANY_MART_1F", x: 3, y: 6 });  // test setup: a mart that sells balls
    const b = await call("buy", { item: "POKE_BALL", count: 1 });
    log("buy", { bought: b.bought, spent: b.spent, money: b.money, stock: b.stock, problem: b.problem });
    assert.equal(b.bought, 1);
  }

  if (want("travel")) {
    await call("checkpoint_load", { name: "j12345c-01-starter" });
    let target: string | undefined;
    for (const m of ["ECRUTEAK_CITY", "AZALEA_TOWN", "VIOLET_CITY", "GOLDENROD_CITY", "OLIVINE_CITY", "MAHOGANY_TOWN",
      "BLACKTHORN_CITY", "CIANWOOD_CITY", "ROUTE_32", "ROUTE_31", "ROUTE_34", "ROUTE_35", "ROUTE_36", "ROUTE_37",
      "ROUTE_38", "ROUTE_39", "ROUTE_42", "ROUTE_43", "ROUTE_44", "ROUTE_45", "ROUTE_46", "NATIONAL_PARK", "ILEX_FOREST",
      "TIN_TOWER_1F", "BURNED_TOWER_1F", "RUINS_OF_ALPH_OUTSIDE", "UNION_CAVE_1F", "DARK_CAVE_VIOLET_ENTRANCE"]) {
      const plan = await call("route_to", { map: m });
      const steps = (plan.steps ?? []) as R[];
      const doors = steps.filter((st) => String(st.door).includes("#")).length;
      // no trainer on the way (one-way warnings are fine for this check)
      if (plan.ok && doors >= 2 && steps.length <= 6 && !steps.some((st) => String(st.warn ?? "").includes(" at "))) {
        target = m;
        log("route_to", { target: m, steps });
        break;
      }
    }
    assert.ok(target, "no target 2+ shuffled doors away without trainers on the way");
    // a trainer may still walk into the way (spinners, walkers), or a wild
    // Wrap/Bind may trap you (no run): fight and go on
    let t = await call("travel_to", { map: target, on_encounter: "run" });
    const hops: R[] = [...(t.hops_done as R[])];
    for (let i = 0; i < 3 && ["trainer", "battle", "trapped"].includes(t.reason as string); i++) {
      await call("fight", { repeat: true, lethal_risk: false, on_faint: "next" });
      await call("advance_dialogue");
      t = await call("travel_to", { map: target, on_encounter: "run" });
      hops.push(...(t.hops_done as R[]));
    }
    log("travel_to", { ok: t.ok, reason: t.reason, map: t.map, hops_done: hops });
    assert.equal(t.ok, true);
    const doors = hops.filter((h) => h.kind === "door");
    assert.ok(doors.length >= 2, "crossed at least two shuffled doors");
  }

  if (want("poison")) {
    // poison-aware walking (debug_party sets up the poisoned, low-HP lead)
    // A wild battle can stop the walk first: the run guard won't risk a failed
    // escape when the next hit could faint the lone, poisoned lead. That stop is
    // correct (reason "battle" with run.stopped "lethal_risk"); retry from the
    // checkpoint for a walk without one.
    let w: R = {};
    for (let i = 0; i < 4; i++) {
      await call("checkpoint_load", { name: "j12345c-01-starter" });
      await call("debug_teleport", { map: "ROUTE_29", x: 40, y: 8 });
      await call("debug_party", { slot: 1, hp: 8, status: "poison" });
      w = await call("walk_to", { x: 8, y: 8, on_encounter: "run" });
      log("poisoned walk", { reason: w.reason, hp_low: w.hp_low, party: w.party, run: (w.run as R)?.stopped, note: w.note });
      if (w.reason !== "battle") break;
      assert.equal((w.run as R)?.stopped, "lethal_risk", "a walk's wild battle stops only for the lethal guard");
    }
    assert.equal(w.reason, "hp_low");
    const nearest = await call("route_to", { nearest: "POKECENTER" });
    log("route_to nearest", { target: nearest.target, hops: nearest.hops, to: nearest.to_map });
    const h = await call("heal", { go: true });
    log("heal go", { healed: h.healed, map: h.map, travel: h.travel, party: h.party });
    assert.equal(h.healed, true);
  }

  if (want("repeat")) {
    await call("checkpoint_load", { name: "j12345c-01-starter" });
    await call("debug_teleport", { map: "ROUTE_29", x: 48, y: 12 });
    let met = false;
    for (let i = 0; i < 20 && !met; i++) {
      for (const x of [44, 52]) {
        const w = await call("walk_to", { x, y: 12 });
        if (w.reason === "battle") { met = true; break; }
      }
    }
    assert.ok(met, "no wild battle");
    const f = await call("fight", { repeat: true, until: "hp_below:25%" });
    log("fight repeat", { stopped: f.stopped, stopped_by: f.stopped_by, outcome: f.outcome, turns: f.turns });
    assert.ok((f.turns as R[]).length >= 1);
    if (f.stopped === "action") await call("run", { attempts: 5 });
  }

  if (want("scaled")) {
    await call("checkpoint_load", { name: "j12345c-02-route32" });            // Route 32's Fishers, unbeaten
    const st = await call("get_state");
    const tr = (st.nearby_trainers as R[]).find((t) => !t.beaten && Array.isArray(t.vanilla_levels));
    log("scaled trainer", tr && { name: tr.name, party_levels: tr.party_levels, vanilla_levels: tr.vanilla_levels });
    assert.ok(tr && Math.max(...(tr.party_levels as number[])) < Math.max(...(tr.vanilla_levels as number[])));
    const left = await call("route_to", { trainers_left: true });
    log("trainers_left", { count: left.count, first: (left.trainers_left as R[]).slice(0, 3) });
  }

  if (want("brief")) {
    await call("checkpoint_load", { name: "j12345c-04-natpark" });
    // the first gym the layout lets you reach from here (several hops away)
    let area = "";
    for (const k of ["BUGSY", "WHITNEY", "FALKNER", "MORTY", "CHUCK", "JASMINE", "PRYCE", "CLAIR"]) {
      const p = await call("route_to", { key_area: k });
      if (p.ok && (p.hops as number) >= 3) { area = k; break; }
    }
    assert.ok(area, "no gym 3+ hops away is reachable from j12345c-04");
    const res = await client.callTool({ name: "route_to", arguments: { key_area: area } }, undefined, { timeout: 120_000 });
    const brief = (res.content as Array<{ text: string }>)[0]!.text;
    const full = (await client.callTool({ name: "route_to", arguments: { key_area: area, brief: false } }, undefined, { timeout: 120_000 }).then((r) => (r.content as Array<{ text: string }>)[0]!.text));
    calls += 2;
    const b = JSON.parse(brief) as R;
    assert.equal(b.ok, true, `route_to ${area} failed: ${brief.slice(0, 300)}`);
    log("route_to brief", { hops: b.hops, brief_bytes: brief.length, full_bytes: full.length, first: (b.steps as R[])[0] });
    assert.ok(brief.length < full.length);
  }

  if (want("puzzle")) {
    await call("checkpoint_load", { name: "j12345c-01-starter" });            // Omanyte puzzle unsolved
    await call("debug_teleport", { map: "RUINS_OF_ALPH_OMANYTE_CHAMBER", x: 3, y: 6 });
    const t = await call("travel_to", { map: "RUINS_OF_ALPH_INNER_CHAMBER" });
    log("travel_to before the puzzle", { reason: t.reason, manual: t.manual });
    assert.equal(t.reason, "manual_step");
    const p = await call("solve_puzzle");
    log("solve_puzzle", { solved: p.solved, presses: p.presses, map: p.map, pages: p.pages });
    assert.equal(p.solved, true);
    const f = await call("get_flags", { names: ["EVENT_SOLVED_OMANYTE_PUZZLE"] });
    assert.equal((f.values as R).EVENT_SOLVED_OMANYTE_PUZZLE, true);
  }

  if (want("grind")) {
    await call("checkpoint_load", { name: "j12345c-01-starter" });
    await call("debug_teleport", { map: "ROUTE_29", x: 48, y: 12 });
    const gr = await call("grind", { battles: 2 });
    log("grind", { reason: gr.reason, battles: gr.battles, heals: gr.heals, level_before: gr.level_before, level_after: gr.level_after });
    assert.equal((gr.battles as R[]).length, 2);
  }

  if (want("healpoint")) {
    // the new seed's starting pocket: Elm's lab machine is the nearest heal
    await call("checkpoint_load", { name: "j12345c-01-starter" });
    await call("debug_party", { slot: 1, hp: 5 });
    const center = await call("route_to", { nearest: "POKECENTER" });
    const any = await call("route_to", { nearest: "HEAL" });
    log("nearest heal", { center_hops: center.hops, center: center.to_map, heal_hops: any.hops, heal: any.to_map });
    const h = await call("heal", { go: true });
    log("heal go", { healed: h.healed, heal_point: h.heal_point, map: h.map, travel: h.travel });
    assert.equal(h.heal_point, "machine");
    assert.equal(h.healed, true);
    const np = await call("route_to", { map: "NATIONAL_PARK" });
    log("one-way warning", np.warn);
  }

  if (want("samemap")) {
    await call("checkpoint_load", { name: "j12345c-07-underground-cleared" });
    await call("debug_teleport", { map: "GOLDENROD_UNDERGROUND", x: 21, y: 30 });  // test setup: the south half
    const t = await call("travel_to", { map: "GOLDENROD_UNDERGROUND", x: 18, y: 7 });
    log("same-map warp", { ok: t.ok, reason: t.reason, x: t.x, y: t.y, hops_done: t.hops_done });
    assert.equal(t.ok, true);
  }

  if (want("left")) {
    await call("checkpoint_load", { name: "j12345c-01-starter" });
    const left = await call("route_to", { trainers_left: true });
    const r30 = (left.trainers_left as R[]).filter((t) => t.map === "ROUTE_30");
    log("trainers_left", { count: left.count, route_30: r30, first: (left.trainers_left as R[]).slice(0, 2) });
    assert.equal(r30.length, 0);
  }

  if (want("scene")) {
    await call("checkpoint_load", { name: "j12345c-03-peter-beaten" });
    await call("debug_party", { slot: 1, hp: 99 });  // test setup: the save's lead is at 5 HP
    // a wandering trainer may spot you on the way: fight, then carry on
    let t = await call("travel_to", { map: "VIOLET_CITY", on_encounter: "run" });
    for (let i = 0; i < 4 && (t.reason === "trainer" || t.reason === "battle"); i++) {
      await call("fight", { repeat: true, lethal_risk: false, on_faint: "next" });
      await call("advance_dialogue");
      t = await call("travel_to", { map: "VIOLET_CITY", on_encounter: "run" });
    }
    log("travel through Route 32", { ok: t.ok, reason: t.reason, scenes: t.scenes });
    assert.equal(t.ok, true);
  }

  if (want("lethal")) {
    await call("checkpoint_load", { name: "j12345c-02-route32" });
    const talk = await call("talk_to", { x: 11, y: 82 });  // Bird Keeper Peter
    assert.equal(talk.reason, "battle");
    const f = await call("fight", { repeat: true });
    log("fight repeat (until end, lethal guard)", { stopped_by: f.stopped_by, outcome: f.outcome,
      turns: (f.turns as R[]).map((t) => `${t.you} hit ${t.hit_taken}`) });
    assert.ok(["lethal_risk", "ended"].includes(String(f.stopped_by)));
  }

  if (want("switches")) {
    await call("checkpoint_load", { name: "j12345d-06-switchroom" });  // all switches off
    const p = await call("solve_puzzle");
    log("switch room", { solved: p.solved, flips: p.flips, doors_open: p.doors_open });
    assert.equal(p.solved, true);
    const plan = await call("route_to", { map: "GOLDENROD_UNDERGROUND_WAREHOUSE" });
    assert.ok(!(plan.steps as R[] ?? []).some((st) => String(st.warn ?? "").includes("manual")));
  }

  if (want("intro")) {
    await call("checkpoint_load", { name: "j12345c-02-route32" });
    // step into an unbeaten trainer's sight
    const here = await call("get_state");
    let w: R = {};
    for (const t of (here.nearby_trainers as R[]).filter((t) => !t.beaten)) {
      for (const c of (t.sight_cells as number[][]).slice().reverse()) {
        w = await call("walk_to", { x: c[0]!, y: c[1]!, avoid_trainers: false });
        if (w.reason === "trainer") break;
      }
      if (w.reason === "trainer") break;
    }
    assert.equal(w.reason, "trainer");
    const f = await call("fight", {});  // no advance_dialogue: fight reads the intro itself
    log("fight after a trainer spots you", { stopped: f.stopped, text: (f.text as string[]).slice(0, 4) });
    assert.ok((f.text as string[]).some((t) => t.includes("wants to battle")));
    await call("debug_party", { slot: 1, pp: [0] });
    const fb = await call("fight", { move: "TACKLE" });
    log("0 PP fallback", { chose: fb.chose, stopped: fb.stopped, note: fb.note });
    // TACKLE dry: the fallback is the default pick; with LEER the only move
    // left (no damage), that is no_effective_move rather than a wasted turn
    assert.ok((fb.chose as R | undefined)?.fallback || (fb.stopped === "no_effective_move" && String(fb.note).includes("LEER")));
    await call("debug_party", { slot: 1, pp: 0, hp: 23 });
    const st = await call("fight", {});
    log("all 0 PP", { chose: st.chose, text: st.text });
    assert.equal((st.chose as R).move, "STRUGGLE");
  }

  if (want("elevator")) {
    await call("checkpoint_load", { name: "j12345d-18-fogbadge" });
    await call("debug_teleport", { map: "GOLDENROD_DEPT_STORE_5F", x: 3, y: 2 });  // test setup
    const t = await call("travel_to", { map: "GOLDENROD_DEPT_STORE_B1F" });
    log("travel_to by elevator", { ok: t.ok, map: t.map, hops_done: (t.hops_done as R[]).map((h) => `${h.kind}:${h.to}`) });
    assert.equal(t.ok, true);
    assert.ok((t.hops_done as R[]).some((h) => h.kind === "elevator"));
  }

  if (want("surf")) {
    await call("checkpoint_load", { name: "j12345d-33-clair-gym" });
    await call("debug_teleport", { map: "ROUTE_40", x: 12, y: 12 });  // test setup: the shore south of Olivine
    const w = await call("walk_to", { x: 8, y: 18, on_encounter: "run" });
    const st = await call("get_state");
    log("surf onto the sea", { reason: w.reason, x: w.x, y: w.y, player_state: st.player_state });
    assert.equal(st.player_state, "surf");
    const back = await call("walk_to", { x: 12, y: 11, on_encounter: "run" });
    assert.equal(back.reason, "arrived");
  }

  if (want("teach")) {
    await call("checkpoint_load", { name: "j12345d-33-clair-gym" });
    const t = await call("teach", { item: "HM_WHIRLPOOL", slot: 2, forget: "HARDEN" });
    log("teach", { learned: t.learned, moves: t.moves });
    assert.equal(t.learned, "WHIRLPOOL");
  }

  if (want("boulders")) {
    await call("checkpoint_load", { name: "j12345d-33-clair-gym" });
    const stopAt = await call("travel_to", { key_area: "CLAIR" });
    log("travel_to Clair before the boulders", { reason: stopAt.reason, manual: stopAt.manual });
    assert.equal(stopAt.reason, "manual_step");
    await call("debug_teleport", { map: "BLACKTHORN_GYM_2F", x: 7, y: 8 });  // test setup: 2F (its stairs are shuffled)
    let solved: R | undefined;
    for (let i = 0; i < 6 && !solved; i++) {
      const p = await call("solve_puzzle");
      if (p.solved) { solved = p; break; }
      if (p.reason === "trainer" || p.reason === "battle") {
        await call("fight", { repeat: true });
        await call("advance_dialogue");
      } else break;
    }
    log("boulders", { solved: solved?.solved, pushes: solved?.pushes });
    assert.ok(solved?.solved);
  }

  if (want("pp")) {
    await call("checkpoint_load", { name: "j12345d-33-clair-gym" });
    await call("debug_teleport", { map: "ROUTE_42", x: 6, y: 8 });
    await call("debug_party", { slot: 1, pp: 0 });
    await call("debug_party", { slot: 2, pp: 0 });
    const g = await call("grind", { battles: 2, heal: false });
    log("grind with no PP", { reason: g.reason });
    assert.equal(g.reason, "pp_empty");
  }

  // round 6 ---------------------------------------------------------------

  // solve_puzzle, dealing with battles that interrupt it (run from wild ones)
  async function solveLoop(args: R): Promise<R> {
    let last: R = {};
    for (let i = 0; i < 20; i++) {
      const st = await call("get_state");
      const b = st.battle as R | null;
      if (b) {
        if (b.wild) await call("run", { attempts: 5 });
        else await call("fight", { repeat: true, lethal_risk: false, on_faint: "next" });
        await call("advance_dialogue");
        continue;
      }
      last = await call("solve_puzzle", args);
      if (last.solved || (last.reason !== "trainer" && last.reason !== "battle")) return last;
    }
    return last;
  }

  if (want("faint")) {
    await call("checkpoint_load", { name: "j12345d-50-karen" });
    await call("debug_party", { slot: 1, hp: 3 });  // test setup: the lead faints at once
    const l = await call("league_next");
    log("league_next", { reason: l.reason, league: l.league });
    let f = await call("fight", { repeat: true, move: "FLAME_WHEEL", lethal_risk: false });
    for (let i = 0; i < 5 && f.stopped_by === "enemy_switched"; i++) {
      f = await call("fight", { repeat: true, move: "FLAME_WHEEL", lethal_risk: false });
    }
    log("fight to a faint", { stopped_by: f.stopped_by, waiting: (f.battle as R)?.waiting_for, turns: f.turns });
    assert.equal(f.stopped_by, "fainted");
    assert.ok((f.turns as R[]).some((t) => String(t.text).includes("fainted")), "the faint turn's text is kept");
    const sw = await call("switch", { slot: 2 });
    log("switch at the faint prompt", { chose: sw.chose, stopped: sw.stopped, text: sw.text });
    assert.equal((sw.chose as R).after_faint, true);
    const named = await call("fight", { move: "FLAME_WHEEL" });
    log("a move the new Pokemon lacks", { stopped: named.stopped, note: named.note });
    assert.equal(named.stopped, "move_unavailable");
  }

  if (want("hatch")) {
    await call("checkpoint_load", { name: "j12345d-45-pre-grind" });
    await call("travel_to", { map: "ROUTE_42" });
    await call("debug_party", { slot: 3, hatch: true });  // test setup
    const g = await call("grind", { battles: 1 });
    log("grind through an Egg hatching", { reason: g.reason, party: g.party });
    assert.notEqual(g.reason, "choice");
    assert.ok((g.party as string[]).some((p) => p.startsWith("TOGEPI")), "the Egg hatched and no nickname was asked for");
  }

  if (want("door")) {
    await call("checkpoint_load", { name: "j12345d-45-pre-grind" });
    await call("take_warp", { x: 0, y: 7 });                       // up to the shared 2F
    const back = await call("take_warp", { x: 0, y: 7 });           // standing on the stairs
    log("take_warp from on the stairs", { reason: back.reason, map: back.map });
    assert.equal(back.reason, "warped");
    await call("take_warp", { x: 0, y: 7 });
    const t = await call("travel_to", { map: "ROUTE_42" });         // from the pocket 2F
    log("travel_to from the Center 2F", { ok: t.ok, hops: (t.hops_done as R[]).map((h) => h.kind) });
    assert.equal(t.ok, true);
  }

  if (want("pc")) {
    await call("checkpoint_load", { name: "j12345d-45-pre-grind" });
    const d = await call("pc_deposit", { slot: 2 });
    const w = await call("pc_withdraw", { slot: 1 });
    log("pc", { deposited: d.box_contents, party: w.party });
    assert.equal((w.party as string[]).length, 3);
    const audit = await call("grant_audit");
    log("grant_audit unmapped", audit.unmapped);
    assert.deepEqual(audit.unmapped, []);
  }

  if (want("menu")) {
    await call("checkpoint_load", { name: "j12345d-19-dept-shopped" });
    await call("travel_to", { map: "GOLDENROD_DEPT_STORE_6F" });
    // the machines (8-11,1) are read from y=2, where the Lass walks 9..11:
    // retry until the player stands under one rather than facing her
    // (and the Lass can step between the press and the read: retry the whole
    // approach until the machine's menu is up)
    let m: R = {};
    for (let i = 0; i < 8 && m.reason !== "choice"; i++) {
      const w = await call("walk_to", { x: 9 + (i % 3), y: 2 });
      if (!(w.reason === "arrived" && w.y === 2)) continue;
      await call("press", { buttons: ["up"], wait_frames: 8 });
      const st = await call("get_state");
      if (st.facing !== "up" || st.y !== 2) continue;
      await call("press", { buttons: ["a"] });                       // the vending machine above
      m = await call("advance_dialogue");
    }
    log("vending machine menu", { reason: m.reason, menu: m.menu });
    assert.equal(m.reason, "choice");
    const a = await call("advance_dialogue", { answers: ["SODA POP", "CANCEL"] });
    log("menu answers", { reason: a.reason, answered: a.answered });
    assert.equal(a.reason, "done");
    assert.equal((a.answered as R[]).length, 2);
  }

  if (want("cianwood")) {
    await call("checkpoint_load", { name: "j12345d-38-chuck" });
    const p = await solveLoop({ x: 4, y: 15 });                    // path mode, from Chuck's side
    log("Cianwood Gym boulders", { solved: p.solved, pushes: p.pushes });
    assert.equal(p.solved, true);
    await call("walk_to", { x: 4, y: 5 });
    const saved = await call("checkpoint_save", { name: "smoke-r6-cianwood" });
    assert.equal(saved.name, "smoke-r6-cianwood");
    await call("checkpoint_load", { name: "j12345d-40-jasmine" });
    const back = await call("checkpoint_load", { name: "smoke-r6-cianwood" });
    log("checkpoint keeps boulders", { boulders_restored: back.boulders_restored });
    assert.ok((back.boulders_restored as number) > 0);
    const w = await call("walk_to", { x: 4, y: 15 });
    assert.equal(w.reason, "arrived");
  }

  if (want("icepath")) {
    await call("checkpoint_load", { name: "j12345d-45-pre-grind" });
    await call("debug_teleport", { map: "ICE_PATH_B1F", x: 17, y: 3 });  // test setup
    const p = await solveLoop({});
    log("Ice Path B1F holes", { solved: p.solved, pushes: p.pushes, unsolved: p.unsolved });
    assert.equal(p.solved, true);
    const f = await call("get_flags", { names: ["EVENT_BOULDER_IN_ICE_PATH_*"] });
    log("Ice Path flags", f.values);
  }

  if (want("union")) {
    await call("checkpoint_load", { name: "j12345d-45-pre-grind" });
    await call("debug_teleport", { map: "UNION_CAVE_B1F", x: 7, y: 19 });  // test setup
    const p = await solveLoop({ x: 3, y: 11 });                     // across the water, past (7,10)
    log("Union Cave B1F boulder", { solved: p.solved, pushes: p.pushes });
    assert.equal(p.solved, true);
  }

  // round 7 ---------------------------------------------------------------

  if (want("forget")) {
    await call("checkpoint_load", { name: "j12345d-45-pre-grind" });
    const t = await call("teach", { item: "TM_DYNAMICPUNCH", slot: 1, forget: "EMBER" });
    log("teach forgetting by name", { forgot: t.forgot, moves: t.moves });
    assert.equal(t.forgot, "EMBER");
    assert.ok((t.moves as string[]).includes("IRON_TAIL"), "slot 1 (IRON_TAIL) is kept");
  }

  if (want("cap")) {
    await call("checkpoint_load", { name: "j12345d-45-pre-grind" });
    const before = await call("get_state");
    log("level cap before the mod has one", { level_cap: before.level_cap, markers: before.markers });
    // test setup until the mod publishes them: a cap every member is at, and markers
    await call("debug_exports", { set: { levelCap: 17, levelCapOn: true,
      markers: [{ x: 9, y: 1, kind: "quest", label: "test" }] } });
    const st = await call("get_state");
    log("level cap and markers", { level_cap: st.level_cap, on: st.level_cap_on, brief: st.party_brief, markers: st.markers });
    assert.equal(st.level_cap, 17);
    assert.ok((st.party_brief as string[])[0]?.endsWith("(cap)"));
    const near = await call("route_to", { nearest: "MARKER" });
    assert.equal(near.count, 1);
    const g = await call("grind", { battles: 2 });
    log("grind at the cap", { reason: g.reason, map: g.map });
    assert.equal(g.reason, "at_cap");
    assert.equal((g.battles as R[]).length, 0);
    await call("debug_exports", { set: { levelCap: null, levelCapOn: null, markers: null } });
  }

  if (want("lance")) {
    await call("checkpoint_load", { name: "j12345d-56-karen-beaten" });
    const l = await call("league_next");             // through the walk-up scene in Lance's room
    log("league_next to Lance", { reason: l.reason, map: l.map });
    assert.equal(l.reason, "battle");
    assert.equal(l.map, "LANCES_ROOM");
  }

  // round 8: johto 4242 checkpoints (the identity's level cap is on) ----------

  if (want("switchroom")) {
    await call("checkpoint_load", { name: "j4242-10-blocked-switch-room" });  // warehouse side (22,11)
    const p = await call("solve_puzzle");
    log("switch room from the warehouse side", { solved: p.solved, flips: p.flips, emergency: p.emergency_switch, reason: p.reason });
    assert.equal(p.solved, true);
    // checkpoint_load puts the map blocks back first (World:restoreBlocks), so
    // the shutters opened by an earlier segment are closed again here
    assert.equal(p.emergency_switch, "flipped");
    assert.deepEqual(p.flips, []);
    const w = await call("walk_to", { x: 10, y: 2 });
    assert.equal(w.reason, "arrived");
  }

  // level_to_cap needs LEVEL CAP on: those segments launch with it
  async function capOn(): Promise<boolean> {
    const st = await call("get_state");
    assert.equal(st.level_cap_on, true, "launched with level_cap on");
    return true;
  }

  if (want("candy")) {
    await withOptions({ level_cap: "on" });
    await call("checkpoint_load", { name: "j4242-03-glacierbadge" });          // Chikorita L9, cap 16
  }
  if (want("candy") && await capOn()) {
    const c = await call("level_to_cap", { learn: 2 });
    log("level_to_cap through a learn prompt and an evolution", { ok: c.ok, stopped: c.stopped, party: c.party });
    assert.equal(c.ok, true);
    assert.equal(c.stopped, undefined);
    assert.ok((c.party as string[])[0]?.startsWith("BAYLEEF L16"));
  }

  await withOptions({});  // back to the stored options

  if (want("rope")) {
    await call("checkpoint_load", { name: "j4242-09-burned-rival" });          // Burned Tower 1F, a dungeon
    const r = await call("use_item", { item: "ESCAPE_ROPE" });
    log("Escape Rope", { used: r.used, map: r.map, from: r.from_map, text: r.text });
    assert.equal(r.used, 1);
    assert.notEqual(r.map, "BURNED_TOWER_1F");
  }

  if (want("pocket")) {
    await call("checkpoint_load", { name: "j4242-01-starter" });
    const r = await call("route_to", { key_area: "PRYCE" });
    log("Pryce route warns of the Mortar pocket", r.warn);
    assert.ok((r.warn as string[] ?? []).some((w) => w.includes("no way back")));
    await call("checkpoint_load", { name: "j4242-07-plainbadge" });           // the Whitney pocket
    const st = await call("get_state");
    const out = await call("route_to", { map: (st.respawn as R).map as string });
    log("blackout_only from the Whitney pocket", { reason: out.reason, hint: out.hint, respawn: out.respawn });
    // with the mod's RETURN WING in the bag the hint is return_home first
    assert.ok(out.hint === "blackout_only" || (out.hint === "return_home" && out.blackout_alternative === "blackout_only"),
      `hint ${out.hint} / ${out.blackout_alternative}`);
    await call("checkpoint_load", { name: "j4242-04-pidgey-caught" });        // Route 43
    const gate = await call("route_to", { map: "ROUTE_43_GATE" });
    log("Route 43 Gate toll", gate.warn);
    assert.ok((gate.warn as string[] ?? []).some((w) => w.startsWith("toll:")));
  }

  if (want("shift")) {
    await call("checkpoint_load", { name: "j4242-05-whitney-gym" });
    await call("talk_to", { x: 9, y: 6 });                                       // Lass Bridget, three Pokemon
    let f = await call("fight", { shift: true });
    for (let i = 0; i < 4 && f.stopped === "action"; i++) f = await call("fight", { shift: true });
    log("the switch offer", { stopped: f.stopped, chose: f.chose });
    assert.equal(f.stopped, "switch_offer");
    const sw = await call("switch", { slot: 2 });
    log("switch at the offer", { chose: sw.chose, stopped: sw.stopped });
    assert.equal((sw.chose as R).after_offer, true);
    const left = await call("route_to", { trainers_left: true });
    assert.ok(!(left.trainers_left as R[]).some((t) => t.missing), "listed trainers are all reachable");
  }

  if (want("blackout")) {
    await call("checkpoint_load", { name: "j4242-04-pidgey-caught" });        // Route 43, cap-level party
    const st = await call("get_state");
    const b = await call("black_out");
    log("black_out", { reason: b.reason, battles: b.battles, turns: b.turns, landed: b.landed, respawn: st.respawn });
    assert.equal(b.reason, "blacked_out");
    assert.equal(b.landed, (st.respawn as R).map);
  }

  // round 9: johto 4242 restart checkpoints (j4242r-*, loaded only) ---------

  if (want("blackthorn")) {
    await call("checkpoint_load", { name: "j4242r-15-mineralbadge" });
    await call("debug_teleport", { map: "BLACKTHORN_GYM_2F", x: 3, y: 3 });   // test setup
    const plan = await call("route_to", { key_area: "CLAIR", brief: false });
    const boulderNeeds = (plan.final_needs as R[] ?? []).filter((n) => String(n.need).startsWith("BLACKTHORN_BOULDER"));
    assert.ok(boulderNeeds.length > 0 && boulderNeeds.every((n) => n.held === false), "pending boulders are not held");
    const t = await call("travel_to", { key_area: "CLAIR" });
    log("travel_to Clair from 2F", { reason: t.reason, map: t.map, manual: (t.manual as R)?.id });
    assert.equal(t.reason, "manual_step");
    assert.equal(t.map, "BLACKTHORN_GYM_2F");
  }

  if (want("softlock")) {
    await call("checkpoint_load", { name: "j4242r-16-blocked-blackthorn-1f" });
    const r = await call("route_to", { nearest: "POKECENTER" });
    log("softlock hint", { ok: r.ok, reason: r.reason, hint: r.hint });
    // since a980dc0 the logic keeps Blackthorn Gym's stairs vanilla, so on
    // this older stored layout the planner sees a way out the save's own
    // stairs don't give: the hint can only be checked while it plans none
    if (r.ok !== true) assert.ok(r.hint === "stuck" || (r.hint === "return_home" && r.blackout_alternative === "stuck"), `hint ${r.hint}`);
    else log("skipped", "j4242r-16's layout predates vanilla Blackthorn stairs in the logic");
    const b = await call("black_out");
    assert.equal(b.reason, "no_way_to_lose");
    const left = await call("route_to", { trainers_left: true, map: "BLACKTHORN_GYM_1F" });
    assert.ok(!(left.trainers_left as R[]).some((t) => t.name === "COOLTRAINER LOLA"), "Lola (9,2) is not reachable");
  }

  if (want("healpocket")) {
    await call("checkpoint_load", { name: "j4242r-02-mortar-before-pryce" });
    const r = await call("route_to", { nearest: "HEAL" });
    log("nearest heal from Mt. Mortar", { to: r.to_map, skipped: r.skipped_heal });
    assert.notEqual(r.to_map, "CIANWOOD_POKECENTER_1F");
  }

  if (want("learnlist")) {
    await withOptions({ level_cap: "on" });
    await call("checkpoint_load", { name: "j4242r-10-plainbadge" });          // three below the cap of 25
  }
  if (want("learnlist") && await capOn()) {
    const one = await call("level_to_cap", { learn: 2 });
    log("one learn answer, two prompts", { stopped: one.stopped, learning: one.learning });
    assert.equal(one.stopped, "choice");
    await call("checkpoint_load", { name: "j4242r-10-plainbadge" });
    const map = await call("level_to_cap", { learn: { SYNTHESIS: 2, FORESIGHT: "no", SELFDESTRUCT: "no" } });
    log("per-move answers", { ok: map.ok, party: map.party });
    assert.equal(map.ok, true);
  }

  await withOptions({});  // back to the stored options

  if (want("guards")) {
    await call("checkpoint_load", { name: "j4242r-05-falkner-gym" });
    await call("talk_to", { x: 7, y: 6 });                                       // Bird Keeper Rod
    await call("battle_continue");
    await call("debug_party", { slot: 1, hp: 5 });                              // test setup
    const g = await call("fight", { repeat: true, until: "hp_below:10" });
    log("until checked before acting", { stopped_by: g.stopped_by, acted: g.acted });
    assert.equal(g.stopped_by, "hp_below");
    assert.equal(g.acted, false);
    await call("debug_party", { slot: 1, hp: 200, pp: [0, 9, 9, 9] });
    const f = await call("fight", { repeat: true, move: "TACKLE", lethal_risk: false });
    log("named move at 0 PP in repeat", { stopped_by: f.stopped_by, note: f.note });
    assert.equal(f.stopped_by, "move_unavailable");
  }

  if (want("clerks")) {
    await call("checkpoint_load", { name: "j12345d-19-dept-shopped" });       // Dept Store 2F, two clerks
    const b = await call("buy", { item: "GREAT_BALL" });
    log("buy from whichever clerk sells it", { bought: b.bought, tried: b.clerks_tried });
    assert.equal(b.bought, 1);
  }

  if (want("rng")) {
    const r = await call("debug_rng", { n: 200000 });
    log("battle RNG", { flinch: [r.effect_expected, r.effect_measured], crit: [r.crit_expected, r.crit_measured] });
    assert.ok(Math.abs((r.effect_measured as number) - (r.effect_expected as number)) < 0.01);
    assert.ok(Math.abs((r.crit_measured as number) - (r.crit_expected as number)) < 0.01);
  }

  // round 10: johto 4242 second-restart checkpoints (j4242s-*, loaded only) --

  if (want("waterfall")) {
    await call("checkpoint_load", { name: "j4242s-26-mineralbadge" });         // Poliwhirl knows WATERFALL
    await call("debug_teleport", { map: "TOHJO_FALLS", x: 12, y: 15 });        // test setup: the foot of the falls
    const w = await call("walk_to", { x: 9, y: 5, on_encounter: "run", max_frames: 6000 });
    log("up Tohjo Falls", { reason: w.reason, x: w.x, y: w.y, steps: w.steps });
    assert.equal(w.reason, "arrived");
  }

  if (want("pryce")) {
    await call("checkpoint_load", { name: "j4242s-23-mahogany-gym" });
    await call("step", { frames: 30 });
    const de = (await call("get_state")).dead_end as R;
    log("the mod's gym warning", de);
    assert.equal(de.warning, "PRYCE");
    const plan = await call("route_to", { key_area: "PRYCE" });
    log("Pryce warns of the takeover", { after_win: plan.after_win });
    assert.equal((plan.after_win as R)?.cut_off, true);
    assert.equal((plan.after_win as R)?.takeover, true);
    let t: R = {};
    for (let i = 0; i < 8; i++) {
      t = await call("travel_to", { key_area: "PRYCE" });
      if (t.reason !== "trainer" && t.reason !== "battle") break;
      await call("fight", { repeat: true, lethal_risk: false, on_faint: "next" });
      await call("advance_dialogue");
    }
    log("travel_to Pryce over the ice", { reason: t.reason, x: t.x, y: t.y });
    assert.equal(t.reason, "arrived");
    await call("checkpoint_load", { name: "j4242s-24-glacierbadge" });          // sealed in by the takeover
    const out = await call("route_to", { nearest: "POKECENTER" });
    log("the way out", { hint: out.hint, blackout_map: out.blackout_map, hops: out.blackout_hops });
    // with the mod's RETURN WING in the bag the hint is return_home first
    assert.ok(out.hint === "blackout_only" || (out.hint === "return_home" && out.blackout_alternative === "blackout_only"),
      `hint ${out.hint} / ${out.blackout_alternative}`);
    assert.ok(out.blackout_map, "names a wild area you can walk to");
  }

  if (want("noreturn")) {
    await call("checkpoint_load", { name: "j4242s-09-blackthorn-gym" });
    await call("debug_teleport", { map: "BLACKTHORN_GYM_2F", x: 6, y: 7 });     // test setup
    const h = await call("heal", { go: true });
    log("heal from Blackthorn Gym 2F", { reason: h.reason, note: h.note });
    assert.equal(h.reason, "no_return");
    await call("debug_teleport", { map: "MAHOGANY_POKECENTER_1F", x: 3, y: 6 });
    const c = await call("travel_to", { key_area: "CLAIR", on_encounter: "run", max_hops: 1 });
    log("travel_to Clair from Mahogany PC", { reason: c.reason, map: c.map });
    assert.notEqual(c.reason, "manual_step");
  }

  if (want("strength")) {
    await call("checkpoint_load", { name: "j4242s-05-plainbadge" });
    await call("debug_teleport", { map: "OLIVINE_POKECENTER_1F", x: 3, y: 6 });  // test setup: the respawn
    const r = await call("route_to", { key_area: "HM_STRENGTH" });
    const maps = (r.steps as R[] ?? []).map((st) => st.to);
    log("HM Strength without STRENGTH", { ok: r.ok, maps });
    assert.ok(!maps.includes("ICE_PATH_B1F"), "no route through Ice Path's boulders without STRENGTH");
  }

  if (want("indigo")) {
    await call("checkpoint_load", { name: "j4242s-22-hivebadge" });            // Indigo Plateau PC
    const t = await call("travel_to", { map: "NEW_BARK_TOWN" });
    log("the Indigo teleport", { ok: t.ok, reason: t.reason, map: t.map });
    assert.equal(t.map, "NEW_BARK_TOWN");
    const l = await call("route_to", { learner: "WATERFALL", limit: 3 });
    log("where to catch a Waterfall user", { count: l.count, first: l.sources });
    assert.ok((l.count as number) > 0);
  }

  // round 11 (phase 2a): hm_free, on a fresh game launched with it on -------

  if (want("hmfree")) {
    await withOptions({ hm_free: "on" });                                      // a NEW game (this launch only)
    for (const [name, args] of [["walk_to", { x: 7, y: 0 }], ["walk_to", { x: 8, y: 4 }], ["advance_dialogue", {}],
      ["press", { buttons: ["a"], wait_frames: 30 }], ["press", { buttons: ["a"], wait_frames: 30 }],
      ["advance_dialogue", { answers: ["no", "yes", "yes"] }], ["take_warp", { x: 7, y: 7 }], ["take_warp", { x: 6, y: 3 }],
      ["advance_dialogue", { answers: ["yes"] }], ["talk_to", { x: 6, y: 3, answers: ["yes", "no"] }]] as const) {
      await call(name, args as R);
    }
    const st0 = await call("get_state");
    assert.equal(st0.hm_free, true);
    // test setup: HMs and badges, no party Pokemon that can learn them
    await call("debug_give", { items: { HM_SURF: 1, HM_CUT: 1, HM_STRENGTH: 1, HM_FLASH: 1 }, badges: ["FOG", "HIVE", "PLAIN", "ZEPHYR"] });
    await call("debug_teleport", { map: "NEW_BARK_TOWN", x: 17, y: 7, facing: "right" });  // facing the sea
    // the party menu, through the real UI: four HMs don't fit the cart's 8
    // rows, so the mod shows one FIELD MOVE row that opens the HM list
    await call("press", { buttons: ["start"], wait_frames: 20 });
    await call("press", { buttons: ["a"], wait_frames: 30 });
    await call("press", { buttons: ["a"], wait_frames: 30 });
    const menu = ((await call("get_state")).screen as R).submenu as R;
    log("party submenu under hm_free", menu);
    const rows = menu.rows as string[];
    const fm = rows.indexOf("MAP_RANDOMIZER_FIELD_MOVE");
    assert.ok(fm >= 0, "a FIELD MOVE row");
    assert.equal((menu.labels as string[])[fm], "FIELD MOVE");
    const shot = await client.callTool({ name: "screenshot", arguments: {} }, undefined, { timeout: 60_000 });
    calls++;
    log("screenshot of the submenu", JSON.parse((shot.content as Array<{ type: string; text?: string }>).find((c) => c.type === "text")!.text!).path);
    if (fm > 0) await call("press", { buttons: Array(fm).fill("down"), wait_frames: 6 });
    await call("press", { buttons: ["a"], wait_frames: 30 });
    const list = ((await call("get_state")).screen as R).submenu as R;
    log("the FIELD MOVE list", list);
    const hms = list.rows as string[];
    assert.ok(hms.includes("SURF") && hms.includes("CUT") && hms.includes("FLASH") && hms.includes("CANCEL"));
    const si = hms.indexOf("SURF");
    if (si > 0) await call("press", { buttons: Array(si).fill("down"), wait_frames: 6 });
    await call("press", { buttons: ["a"], wait_frames: 30 });
    await call("advance_dialogue", { answers: ["yes"] });
    await call("step", { frames: 120 });
    const st = await call("get_state");
    log("surf from the FIELD MOVE list, no learner", { player_state: st.player_state, x: st.x, y: st.y, party: st.party_brief });
    assert.equal(st.player_state, "surf");
    await call("walk_to", { x: 16, y: 7 });                                    // ashore, then the walker surfs
    const w = await call("walk_to", { x: 19, y: 8 });
    assert.equal(((await call("get_state")).player_state), "surf", `walker surf: ${w.reason}`);
    await call("debug_teleport", { map: "ROUTE_29", x: 40, y: 8 });
    const c = await call("walk_to", { x: 30, y: 9 });                          // a Cut tree's cell
    log("cut without a learner", { reason: c.reason, x: c.x, y: c.y });
    assert.equal(c.reason, "arrived");
    // the mod's door log (GOALS > DOORS): a shuffled door taken counts
    const before = ((await call("get_state")).door_log as R | null)?.found as number ?? 0;
    const door = await call("take_warp", { x: 27, y: 1 });                    // ROUTE_29#1, shuffled
    const dl = await call("door_log");
    log("door log", { took: door.map, found: dl.found, total: dl.total, first: (dl.doors as R[])[0] });
    assert.ok((dl.found as number) > before, "the door was logged");
    const plan = await call("route_to", { key_area: "CLAIR" });
    assert.ok(!(plan.missing as string[] ?? []).some((m) => m.startsWith("HM_USER")), "no learner asked for");
  }

  // phase 2b: the RETURN WING and the dead-end hint in the sealed Mahogany Gym
  if (want("wing")) {
    await withOptions({});
    await call("checkpoint_load", { name: "j4242s-24-glacierbadge" });          // after Pryce: the takeover sealed it
    await call("step", { frames: 30 });                                         // the hint is worked out on a frame
    const st = await call("get_state");
    log("dead_end in Mahogany Gym", { dead_end: st.dead_end, layout_warning: st.layout_warning });
    assert.equal((st.dead_end as R).stuck, true);
    const r = await call("route_to", { nearest: "POKECENTER" });
    log("the way out", { hint: r.hint, alternative: r.blackout_alternative });
    assert.equal(r.hint, "return_home");
    const h = await call("return_home");
    log("return_home", { ok: h.ok, map: h.map, from: h.from_map, text: h.text });
    assert.equal(h.ok, true);
    assert.equal(h.map, (st.dead_end as R).respawn);
    const again = await call("return_home");
    log("return_home at the Center", { ok: again.ok, reason: again.reason, text: again.text });
    assert.equal(again.reason, "refused");
    assert.ok((again.text as string[]).length > 0, "the refusal's own text is in the reply");
  }

  // round 12: full-scope seed 4242 checkpoints (f4242-*, loaded only) -------

  if (want("immune")) {
    await withOptions({});
    await call("checkpoint_load", { name: "f4242-02-totodile-mtmoon-block" });  // Totodile: Scratch, Rage, Leer
    await call("debug_party", { slot: 1, hp: 99 });                             // test setup: the save has it at 12 HP
    let t: R = {};
    for (let i = 0; i < 4; i++) {
      t = await call("travel_to", { map: "MOUNT_MOON", on_encounter: "run" });
      if (t.reason !== "interrupted") break;
      await call("advance_dialogue");
    }
    await call("battle_continue");
    const f = await call("fight", { repeat: true, lethal_risk: false });
    log("default fight into the rival's Gastly", { stopped: f.stopped_by ?? f.stopped, note: f.note });
    // the rival's team is not the same every launch (Sneasel + Gastly, or a
    // lone Chikorita): the check needs the Gastly
    if ((f.stopped_by ?? f.stopped) === "ended" && !JSON.stringify(f.turns ?? []).includes("GASTLY")) {
      log("skipped", "the rival brought no Gastly this launch");
    } else {
      assert.equal(f.stopped_by ?? f.stopped, "no_effective_move");
      assert.ok(String(f.note).includes("immune") && String(f.note).includes("STRUGGLE"));
    }
  }

  if (want("catchrun")) {
    await withOptions({});
    await call("checkpoint_load", { name: "f4242-17-zephyrbadge" });           // Meganium, Geodude
    await call("debug_give", { items: { POKE_BALL: 20 } });                    // test setup
    await call("debug_party", { slot: 1, hp: 999 });
    await call("debug_teleport", { map: "ROUTE_29", x: 48, y: 12 });
    const here = await call("route_to", { wild_here: true });
    log("wild here", { cells: (here.cells_here as R[]).slice(0, 2), odds: (here.sources as R[])[0]?.odds });
    assert.ok((here.cells_here as R[]).length > 0);
    async function meet(): Promise<boolean> {
      for (let i = 0; i < 30; i++) {
        for (const x of [44, 52]) if ((await call("walk_to", { x, y: 12 })).reason === "battle") return true;
      }
      return false;
    }
    assert.ok(await meet(), "a wild battle");
    let b: R = {};
    for (let i = 0; i < 12; i++) {
      b = await call("use_item", { item: "POKE_BALL" });
      if (b.stopped !== "action") break;
    }
    const st = await call("get_state");
    log("after the catch", { outcome: b.outcome, screen: st.screen, party: st.party_brief });
    assert.equal(b.outcome, "caught");
    assert.equal(st.screen, null, "the Pokedex entry and the nickname prompt are closed");
    // a faint in a wild battle, then run at "Use next POKeMON?"
    await call("debug_party", { slot: 1, hp: 1 });
    assert.ok(await meet(), "another wild battle");
    let f: R = {};
    for (let i = 0; i < 6; i++) {
      f = await call("fight", { move: "REFLECT" });
      if (f.stopped !== "action") break;
    }
    assert.equal(f.stopped, "fainted");
    const r = await call("run");
    log("run at use next", { stopped: r.stopped, outcome: r.outcome, chose: r.chose });
    assert.equal((r.chose as R).at, "use_next_mon");
  }

  if (want("wingused")) {
    await withOptions({});
    await call("checkpoint_load", { name: "j4242s-24-glacierbadge" });
    const h = await call("return_home");
    log("return_home used", { used: h.used, consumed: h.consumed });
    assert.equal(h.used, 1);
    assert.equal(h.consumed, 0);
  }

  // post-run round (full 4242 log): Eusine as a talk blocker, swap_party,
  // pace with the run guard (j4242s-*, loaded only)
  if (want("postrun")) {
    await withOptions({});
    await call("checkpoint_load", { name: "j4242s-15-beasts" });              // Burned Tower B1F, Eusine below
    const t = await call("travel_to", { nearest: "HEAL", on_encounter: "run", max_hops: 2 });
    log("travel past Eusine", { reason: t.reason, talked: (t.talked as R[] ?? []).map((x) => x.id), map: t.map });
    assert.ok((t.talked as R[] ?? []).some((x) => x.id === "burned_tower_eusine"), "talked to Eusine");
    await call("checkpoint_load", { name: "j4242s-24-glacierbadge" });
    const sw = await call("swap_party", { a: 1, b: 3 });
    log("swap_party", { ok: sw.ok, party: sw.party });
    assert.equal(sw.ok, true);
    assert.equal((sw.party as string[])[0], (sw.party_before as string[])[2]);
    await call("debug_teleport", { map: "ROUTE_29", x: 50, y: 8 });             // test setup: grass nearby
    await call("debug_party", { slot: 1, hp: 1 });
    const p = await call("pace", { species: "MEW", encounters: 2 });
    log("pace", { reason: p.reason, encounters: p.encounters });
    assert.ok(["encounters_done", "battle_needs_you"].includes(p.reason as string));
  }

  // Snorlax's 2x2 footprint (logic 08afb7c) on a NEW full-scope game, seed 4242
  if (want("snorlax")) {
    await withOptions({}, { scope: "full", seed: 4242 });
    for (const [name, args] of [["walk_to", { x: 7, y: 0 }], ["walk_to", { x: 8, y: 4 }], ["advance_dialogue", {}],
      ["press", { buttons: ["a"], wait_frames: 30 }], ["press", { buttons: ["a"], wait_frames: 30 }],
      ["advance_dialogue", { answers: ["no", "yes", "yes"] }], ["take_warp", { x: 7, y: 7 }], ["take_warp", { x: 6, y: 3 }],
      ["advance_dialogue", { answers: ["yes"] }], ["talk_to", { x: 6, y: 3, answers: ["yes", "no"] }]] as const) {
      await call(name, args as R);
    }
    await call("debug_teleport", { map: "VERMILION_CITY", x: 38, y: 9 });       // test setup: east of Snorlax
    const w = await call("walk_to", { x: 20, y: 9 });                          // west Vermilion, past him
    log("walk past Snorlax", { reason: w.reason, blocked_by: (w.blocked_by_npc as R)?.name });
    assert.equal(w.reason, "no_path");
    const r = await call("route_to", { map: "VERMILION_CITY", x: 20, y: 9 });
    const first = (r.steps as R[] ?? [])[0];
    log("route_to west Vermilion", { ok: r.ok, hops: r.hops, first, missing: r.missing });
    // the planner never walks through the 2x2: either another way round
    // (leaving this side first) or it says what is missing
    assert.ok(r.ok === false || (first && first.map === "VERMILION_CITY" && first.to !== "VERMILION_CITY"));
    await call("step", { frames: 30 });
    const st = await call("get_state");
    log("dead_end east of Snorlax", st.dead_end);
    assert.equal((st.dead_end as R).stuck, false, "Route 11 is still a way out");
    await withOptions({});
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
