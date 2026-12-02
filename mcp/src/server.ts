// The MCP tools an AI player uses to see and drive the real game.

import { readFile } from "node:fs/promises";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import type { CallToolResult } from "@modelcontextprotocol/sdk/types.js";
import { z } from "zod";
import { BridgeClient, BridgeError } from "./bridge.ts";
import { DEFAULT_PORT, GameProcess, restoreOptions, type LaunchOptions } from "./game.ts";

const BUTTON = z.enum(["a", "b", "start", "select", "up", "down", "left", "right"]);
const CHECKPOINT = z.string().regex(/^[A-Za-z0-9_-]{1,64}$/).describe("1-64 characters of A-Z a-z 0-9 _ -");

/** The bridge's own wall-clock budget (seconds) for a call we wait `ms` for:
 * a little under it, so a long command always answers (reason time_budget)
 * before we give up on it. */
export function budgetFor(ms: number): number {
  const s = Math.floor(ms / 1000);
  return Math.max(5, s - Math.max(10, Math.floor(s / 20)));
}

/** One game at a time: the one we launched, or a bridge someone started by hand. */
export class Session {
  game: GameProcess | undefined;
  private bridge: BridgeClient | undefined;
  port = DEFAULT_PORT;
  /** The launch's options, to put options.lua back on stop (identity, port). */
  launched: LaunchOptions | undefined;

  async client(): Promise<BridgeClient> {
    if (this.bridge && !this.bridge.isClosed) return this.bridge;
    try {
      this.bridge = await BridgeClient.connect(this.port, "127.0.0.1", 1500);
      return this.bridge;
    } catch {
      throw new BridgeError("no_game",
        `no game is running on port ${this.port}. Call launch_game first.`);
    }
  }

  async request<T = Record<string, unknown>>(cmd: string, args: Record<string, unknown> = {}, timeoutMs?: number): Promise<T> {
    const c = await this.client();
    const ms = timeoutMs ?? 120_000;
    return c.request<T>(cmd, { ...args, budget_s: budgetFor(ms) }, ms);
  }

  async launch(opts: LaunchOptions): Promise<Record<string, unknown>> {
    if (this.game?.running) {
      throw new BridgeError("already_running", `a game is already running (pid ${this.game.child.pid}); call stop_game first`);
    }
    this.port = opts.port ?? DEFAULT_PORT;
    let launched;
    try {
      launched = await GameProcess.launch(opts);
    } catch (err) {
      // a launch that never came up must not leave its presets behind
      // (a port_busy refusal never ran run.sh, so there is nothing of ours)
      if (!(err instanceof BridgeError && err.code === "port_busy")) await restoreOptions(opts);
      throw err;
    }
    const { game, client } = launched;
    this.game = game;
    this.bridge = client;
    this.launched = opts;
    const state = await client.request("state", {}, 30_000);
    return { pid: game.child.pid, port: this.port, state };
  }

  async stop(): Promise<Record<string, unknown>> {
    let quitAck = false;
    try {
      const c = await this.client();
      await c.request("quit", {}, 5000);
      quitAck = true;
    } catch {
      // nothing listening, or it hung; the kill below covers ours
    }
    this.bridge?.close();
    this.bridge = undefined;
    const game = this.game;
    this.game = undefined;
    if (!game) return { stopped: quitAck, note: quitAck ? "asked a bridge we did not launch to quit" : "no game was running" };
    await Promise.race([game.exited, new Promise((r) => setTimeout(r, 10_000))]);
    const graceful = !game.running;
    if (!graceful) await game.kill();
    // the per-launch options go back the moment the game is gone
    const restored = this.launched ? await restoreOptions(this.launched) : undefined;
    this.launched = undefined;
    return { stopped: !game.running, graceful, exit_code: game.exitCode, signal: game.exitSignal, options_restored: restored };
  }

  /** Called when the MCP server itself is going away. */
  async shutdown(): Promise<void> {
    if (this.game?.running) await this.stop();
  }
}

function ok(value: unknown): CallToolResult {
  return { content: [{ type: "text", text: JSON.stringify(value) }] };
}

function fail(err: unknown): CallToolResult {
  const message = err instanceof BridgeError ? `${err.code}: ${err.message}`
    : err instanceof Error ? err.message : String(err);
  return { isError: true, content: [{ type: "text", text: message }] };
}

async function guard(fn: () => Promise<CallToolResult>): Promise<CallToolResult> {
  try {
    return await fn();
  } catch (err) {
    return fail(err);
  }
}

// Rough wall-clock allowance for a command that runs `frames` game frames.
const framesTimeout = (frames: number) => 30_000 + Math.ceil(frames / 60) * 1000 * 2;

export function createServer(session = new Session()): McpServer {
  const server = new McpServer(
    { name: "map-randomizer", version: "0.1.0" },
    {
      instructions: [
        "Play Pokémon Crystal (gen1recomp, with the map_randomizer mod) through these tools.",
        "Start with launch_game, then get_state. Coordinates are map cells: x grows right, y grows down, (0,0) is the map's top-left.",
        "Getting around: route_to plans door-by-door over the RANDOMIZED world (with trainers and requirements on the way) and travel_to walks that plan; walk_to moves inside the current map; take_warp goes through one door, stair or exit mat.",
        "People: talk_to(x, y) walks next to someone (across a counter too), faces them and reads the conversation; heal (inside a Pokemon Center) and buy (inside a mart) do the whole service.",
        "Battles: fight(move), run(), switch(slot), use_item(item, target) each play one turn out and return the battle text and both sides' HP; fight(repeat=true) plays turns until the battle ends; battle_continue plays to the next decision. get_state.battle.waiting_for says what the battle wants.",
        "Health and levels: walks stop with hp_low when poison is about to faint a Pokemon; heal(go=true) travels to the nearest Pokemon Center and heals; grind fights wild battles for EXP; pace walks the grass until a wild battle (or one species) without fighting; swap_party reorders the party; route_to(trainers_left=true) lists the trainers you can still fight (scaled levels).",
        "Puzzles: travel_to stops with manual_step before an Unown slider or a Strength boulder puzzle; solve_puzzle solves it through the real UI.",
        "Text: when get_state.dialogue is set, call advance_dialogue (answers answers YES/NO boxes and script menus such as a vending machine, in order; nickname and phone-number questions get no by default); use press for other menus.",
        "Your Pokemon fainting stops a battle command with stopped fainted at the switch prompt: pick the next one with switch(slot).",
        "Long commands carry a wall-clock budget and return reason time_budget before the tool call times out; the game is left where it stopped, so call again.",
        "Elite Four: travel_to(key_area=\"ELITE_FOUR\") or league_next walks to the next member you have not beaten.",
        "The game runs at 60 frames per second of game time and keeps running between calls.",
        "Save a checkpoint before anything risky and checkpoint_load to retry.",
      ].join(" "),
    },
  );

  server.registerTool("launch_game", {
    title: "Launch the game",
    description:
      "Start the real game with the bridge and wait until it answers. Under the bridge Crystal skips the title " +
      "screen and drops you into a NEW game in the player's bedroom (PLAYERS_HOUSE_2F). Returns the first state. " +
      "Only one game runs at a time; call stop_game before launching another. A launch never leaves the identity's options.lua changed: " +
      "whatever it presets (seed, scope, mods, options) is put back when the game stops.",
    inputSchema: {
      version: z.enum(["crystal", "gold", "silver"]).optional().describe("Which game. Default crystal."),
      identity: z.string().optional().describe("LOVE save identity that holds the imported ROM cache. Default crystal-dev."),
      port: z.number().int().min(1024).max(65535).optional().describe(`Bridge TCP port. Default ${DEFAULT_PORT}.`),
      speed: z.number().int().min(1).max(200).optional()
        .describe("Game updates per rendered frame. 1 is real time; 4 is a good default for play; snaps to 1,2,3,4,10,20,30,50,75,100,200. Default 4."),
      background: z.boolean().optional().describe("true (default): hidden window and muted audio. false: a visible window a human can watch."),
      seed: z.number().int().min(0).optional().describe("Preset the randomizer's seed option before boot (0 = random). Omit to keep the stored value."),
      scope: z.enum(["full", "johto"]).optional()
        .describe("Preset the randomizer's scope before boot: full (goal Red, 22 battles incl. Kanto) or johto (goal Champion Lance, 13 battles; Kanto and post-league areas stay vanilla and out of the shuffle). Omit to keep the stored value. A save keeps the scope it started with."),
      mods: z.enum(["on", "off", "keep"]).optional().describe("on (default): map_randomizer enabled; off: vanilla game; keep: leave as stored."),
      options: z.record(z.string().regex(/^[A-Za-z0-9_]+$/), z.union([z.string(), z.number(), z.boolean()])).optional()
        .describe("map_randomizer options for THIS launch only, any key the mod has, e.g. {\"level_cap\": \"on\", \"scaling\": \"on\", \"npc_markers\": \"off\", \"hm_free\": \"off\"}. Written to the identity's options.lua before boot (the mod reads them while loading) and put back by stop_game, or by the next launch if the game crashed. seed, scope and mods are restored the same way."),
    },
  }, (args) => guard(async () => ok(await session.launch({ ...args, speed: args.speed ?? 4 }))));

  server.registerTool("stop_game", {
    title: "Stop the game",
    description: "Ask the game to quit and wait for it to exit (killing it if it hangs). Unsaved progress is lost; use checkpoint_save first if you want to come back.",
    inputSchema: {},
  }, () => guard(async () => ok(await session.stop())));

  server.registerTool("get_state", {
    title: "Read the game state",
    description:
      "Everything visible about the game right now: map_id, x, y, facing, party (species, level, HP, status, moves with PP), " +
      "bag, badges, money, the current map's warps (door/stair cells and where they lead in the unrandomized game), " +
      "dialogue (the text box lines on screen, and choice labels/cursor when a YES/NO box is up), battle (phase, message, " +
      "your active mon and the enemy), screen (the name and cursor of any open menu), busy (true when a script, text, " +
      "menu or battle owns the controls), and seed (the randomizer seed, or null if the mod has not published one). " +
      "Also: party_brief (one line per Pokemon: name, level, HP), level_band (the randomizer's expected wild/trainer level " +
      "for your badge count, null if the mod publishes none), nearby_trainers (trainers on this map: position, facing, sight " +
      "cells, party levels, beaten), battle.waiting_for (action, move, button, yes_no, forget_slot, party, animation...) and " +
      "battle.enemy_slot (which of the trainer's Pokemon is out). With the mod's level cap: level_cap and level_cap_on " +
      "(null when the mod has none), and party_brief marks Pokemon at the cap with (cap). markers: the mod's \"!\" markers " +
      "on this map ({x, y, kind, label}; [] when it publishes none). respawn: where your next whiteout lands ({map, x, y, source}). " +
      "hm_free: the save's FIELD MOVES option (true: an HM field move needs only the HM and its badge, no party learner; " +
      "walks and plans use it). layout_warning: the mod's warning when a stored layout fails today's logic. " +
      "screen.submenu: the party list's per-Pokemon rows ({rows: ids, labels: what shows}; hm_free adds HM rows, or one " +
      "FIELD MOVE row, id MAP_RANDOMIZER_FIELD_MOVE, that opens the HM list). dead_end: the mod's dead-end hint ({stuck, " +
      "respawn, reason, warning: a gym whose win starts the takeover}). door_log: {found, total} doors this save has used " +
      "(door_log lists them). return_item: the mod's RETURN WING id (return_home uses it).",
    inputSchema: {
      flags: z.array(z.string()).optional()
        .describe("Event/engine flag names to read, e.g. EVENT_GOT_A_POKEMON_FROM_ELM. A trailing * matches a prefix (EVENT_GOT_*)."),
      seed_detail: z.boolean().optional().describe("Include the randomizer's full summary and warp layout (large)."),
    },
  }, (args) => guard(async () => ok(await session.request("state", args, 30_000))));

  server.registerTool("get_flags", {
    title: "Read event flags",
    description:
      "Read story/event flags by name (EVENT_* or ENGINE_*). A trailing * matches every flag with that prefix. " +
      "Returns values (name -> true/false) and unknown (names the game does not have).",
    inputSchema: {
      names: z.array(z.string()).min(1).describe("Flag names, e.g. [\"EVENT_BEAT_FALKNER\", \"ENGINE_ZEPHYRBADGE\", \"EVENT_GOT_*\"]."),
    },
  }, (args) => guard(async () => ok(await session.request("flags", { names: args.names }, 30_000))));

  server.registerTool("press", {
    title: "Press buttons",
    description:
      "Press one or more Game Boy buttons in order: a, b, start, select, up, down, left, right. Each press holds the " +
      "button for hold_frames then releases it and waits wait_frames. A direction you are not facing only turns you; " +
      "pressing it again steps one cell. Use this for menus, YES/NO boxes and talking (face someone and press a). " +
      "Returns a brief state (map, x, y, facing, busy, dialogue lines, choice, in_battle).",
    inputSchema: {
      buttons: z.array(BUTTON).min(1).max(64).describe("Buttons to press, in order."),
      hold_frames: z.number().int().min(1).max(600).optional().describe("Frames to hold each button. Default 2."),
      wait_frames: z.number().int().min(0).max(600).optional().describe("Frames to wait after each release. Default 8."),
    },
  }, (args) => guard(async () => {
    const frames = (args.hold_frames ?? 2) + (args.wait_frames ?? 8);
    return ok(await session.request("press",
      { buttons: args.buttons, frames: args.hold_frames ?? 2, wait: args.wait_frames ?? 8 },
      framesTimeout(frames * args.buttons.length)));
  }));

  server.registerTool("step", {
    title: "Let frames pass",
    description: "Run the game for N frames (60 per second) without pressing anything, then return a brief state. Use it to wait for an animation or a script to finish.",
    inputSchema: {
      frames: z.number().int().min(0).max(36000).describe("Frames to run."),
    },
  }, (args) => guard(async () => ok(await session.request("step", { frames: args.frames }, framesTimeout(args.frames)))));

  server.registerTool("walk_to", {
    title: "Walk to a cell",
    description:
      "Walk to (x, y) on the CURRENT map by pathfinding around walls, NPCs and ledges. Water is crossed by SURF when a " +
      "party Pokemon knows it and you hold the FOG badge (the surf is started for you), and a waterfall is climbed with " +
      "WATERFALL (RISING badge) the same way; Cut trees and whirlpools on the way are cleared with CUT / WHIRLPOOL. Under " +
      "hm_free the HM and the badge are enough for all of these. A goal someone stands on, on a floor you can't step into it from (ice), is " +
      "reached from a free cell next to it (reason facing_goal). " +
      "Results: ok=true with reason arrived; warped (the target was a door/stair and you went through: read the new map); " +
      "facing_goal (the target cell is occupied, e.g. an NPC or sign: you stand next to it facing it, so press a to talk). " +
      "ok=false with reason interrupted (a script, text box or battle took over: see busy_reason, then advance_dialogue), " +
      "no_path (unreachable on foot; 'around' describes your neighbouring cells), blocked (the same step kept failing; see blocker), " +
      "map_changed (you left the map some other way) or timeout; battle (a wild battle started: fight/run; with on_encounter=run " +
      "wild battles are run from and the walk goes on, see encounters); trainer (a trainer spotted you; see trainer). " +
      "Paths avoid unbeaten trainers' sight lines when another way exists.",
    inputSchema: {
      x: z.number().int().describe("Target cell x on the current map."),
      y: z.number().int().describe("Target cell y on the current map."),
      max_frames: z.number().int().min(1).max(36000).optional().describe("Give up after this many frames. Default 3000."),
      on_encounter: z.enum(["stop", "run"]).optional().describe("stop (default): return at a wild battle. run: run from wild battles and keep walking."),
      avoid_trainers: z.boolean().optional().describe("Prefer paths outside trainers' sight. Default true."),
      hp_guard: z.number().int().min(0).optional()
        .describe("Stop with reason hp_low when a POISONED Pokemon is at or under this HP (poison drains 1 HP every 4 steps and can faint it). Default 5; 0 = off."),
    },
  }, (args) => guard(async () => {
    const budget = args.max_frames ?? 3000;
    return ok(await session.request("walk_to", { ...args, max_frames: budget }, framesTimeout(budget + 600) + 60_000));
  }));

  server.registerTool("take_warp", {
    title: "Go through a door",
    description:
      "Walk onto the warp at (x, y) and go through it: a door, stair or cave mouth fires on arrival; an exit mat is held " +
      "toward its edge until it fires. Standing on the door already (you just came out of it)? It steps off and back on. " +
      "Returns reason warped (with the new map and position) or why not.",
    inputSchema: {
      x: z.number().int().min(0), y: z.number().int().min(0),
      on_encounter: z.enum(["stop", "run"]).optional(),
    },
  }, (args) => guard(async () => ok(await session.request("take_warp", args, 180_000))));

  server.registerTool("talk_to", {
    title: "Talk to someone",
    description:
      "Walk next to the person or object at (x, y) (or to the far side of a counter in front of it, like a nurse or clerk), " +
      "face it, press A, and read the whole conversation. answers answers YES/NO boxes and script menus in order (\"yes\", " +
      "\"no\", a row number, or a menu label); without one it stops at the first choice (reason choice; menu lists a script " +
      "menu's rows). With SURF usable it surfs to a cell beside the target when that is the way (the Lake of Rage Gyarados). " +
      "A person who walks about is followed: with nobody on (x, y) it aims at the person whose listed (home) cell that is, " +
      "wherever they stand now (talked_to.listed is the cell you gave). " +
      "Returns pages (all the text), reason (done, choice, battle, screen) and talked_to.",
    inputSchema: {
      x: z.number().int().min(0), y: z.number().int().min(0),
      answers: z.array(z.union([z.string(), z.number().int().min(1)])).optional(),
      on_encounter: z.enum(["stop", "run"]).optional(),
      allow_one_way: z.boolean().optional()
        .describe("Allow the walk to drop down one-way ledges (default false: reason one_way_only when a drop is the only way). With it, warn says when the drop puts the nearest heal much further away."),
    },
  }, (args) => guard(async () => ok(await session.request("talk_to", args, 240_000))));

  server.registerTool("heal", {
    title: "Heal at a Pokemon Center",
    description: "At a heal point (a Pokemon Center nurse, Elm's lab healing machine, the Route 26 heal house): use it, say yes, and read the flow. Returns healed (true when every Pokemon is at full HP), heal_point, party_before, party, respawn (where your NEXT whiteout lands: the mod's last safe Center, else home; respawn_at has the cell) and last_whiteout (where the last one landed). With go=true it first travels to the nearest heal point (over the randomized doors); when the trip can't get there and the RETURN WING would, it says hint return_home. When the walk there can't steer round an unbeaten trainer's sight (a spinner counts every way it can turn), it stops first with reason trainers_on_way and trainers (map, x, y, name, levels): heal with items, beat them, or pass anyway. Inside the Elite Four rooms go returns reason in_league (heal with items: leaving ends the league run).",
    inputSchema: {
      go: z.boolean().optional().describe("Not at a heal point? Travel to the nearest one first (a Center nurse, Elm's lab healing machine or the Route 26 heal house; running from wild battles, but switching to a safer Pokemon or stopping first when a failed run could faint the lead; poison is treated with a cure, then the smallest potion, from the bag on the way, or not at all when the Center is close enough to make on the HP left), then heal."),
      centers_only: z.boolean().optional().describe("With go: only Pokemon Centers."),
      on_encounter: z.enum(["stop", "run"]).optional().describe("With go: what to do with wild battles on the way. Default run."),
      anyway: z.boolean().optional().describe("With go: go even when no heal point lets you come back to this map afterwards (otherwise it stops with reason no_return and says whether a whiteout's respawn leads back), or when the walk can't avoid an unbeaten trainer's sight (otherwise reason trainers_on_way)."),
    },
  }, (args) => guard(async () => ok(await session.request("heal", args, 900_000))));

  server.registerTool("buy", {
    title: "Buy at a mart",
    description:
      "Inside a mart: talk to the clerk (or the one at x, y; with several clerks, each in turn until one sells the item, " +
      "clerks_tried), buy count of item, and leave the menu. Returns bought, spent, " +
      "money, stock (every item the mart sells with its price) and problem (not sold here, not enough money).",
    inputSchema: {
      item: z.string().describe("Item id, e.g. POKE_BALL, POTION, ANTIDOTE, REPEL."),
      count: z.number().int().min(1).max(99).optional().describe("How many. Default 1."),
      x: z.number().int().min(0).optional(), y: z.number().int().min(0).optional(),
    },
  }, (args) => guard(async () => ok(await session.request("buy", args, 240_000))));

  // level_to_cap's learn. Clients differ in how they send a union-typed
  // argument: "No", false, or the table as a JSON string have all reached
  // the server, and zod refused them ("Invalid input at learn"). Normalize
  // those first; the bridge validates move names and slots itself.
  const learnAnswer = z.union([z.enum(["no", "1", "2", "3", "4"]), z.number().int().min(1).max(4)]);
  const normLearnValue = (v: unknown): unknown =>
    v === false ? "no" : typeof v === "string" && /^\s*no\s*$/i.test(v) ? "no" : typeof v === "string" ? v.trim() : v;
  const learnField = z.preprocess((v: unknown) => {
    if (typeof v === "string" && /^\s*[[{]/.test(v)) {
      try { v = JSON.parse(v); } catch { return v; }
    }
    if (Array.isArray(v)) return v.map(normLearnValue);
    if (v && typeof v === "object") {
      return Object.fromEntries(Object.entries(v as Record<string, unknown>).map(([k, x]) => [k, normLearnValue(x)]));
    }
    return normLearnValue(v);
  }, z.union([learnAnswer, z.array(learnAnswer), z.record(z.string(), learnAnswer)]));

  const battleArgs = {
    // an enum, not a literal: a literal becomes a JSON Schema `const`, which
    // some MCP clients refuse to validate against
    learn: learnField.optional()
      .describe("A level-up's new move when the four slots are full (a free slot is filled by the game). Omitted " +
        "(default): stop at \"delete an older move to make room?\" with stopped choice, learning, mon {slot, name, moves} " +
        "and a note, the question left open; call fight or battle_continue again with learn {MOVE: slot 1-4 or \"no\"} " +
        "to answer it (keys are move ids or printed names; an unknown key is refused; a move it doesn't name stops). " +
        "\"no\" declines every new move on purpose; a slot 1-4 answers the first prompt; a list answers in order."),
    shift: z.boolean().optional().describe("The trainer's \"Will you change POKéMON?\" as they send out the next Pokemon: false (default) answers no; true stops with stopped switch_offer (or sends next_mon) so you can pick. At a switch_offer, switch(slot) accepts it and any other action (fight, use_item) declines it and goes ahead."),
    on_faint: z.enum(["stop", "next", "run"]).optional()
      .describe("Your Pokemon fainted: stop (default) returns stopped fainted at the switch prompt (answer with switch(slot)); next sends the first healthy one (or next_mon); run tries to flee a wild battle."),
    next_mon: z.number().int().min(1).max(6).optional().describe("Party slot to send in after a faint (default: first healthy)."),
  };
  const battleNote =
    " It first plays the battle forward to the action menu (intro lines, send-outs), so the choice always lands on a " +
    "menu that takes input. Returns text (every battle line in order), battle (both sides with HP, waiting_for), party, " +
    "stopped (action = your next turn; ended = the battle is over, see outcome win/lose/run/caught/fled; choice = a " +
    "level-up's new move wants a slot and learn doesn't answer it (learning, mon, note); switch_offer = " +
    "with shift=true the trainer's \"Will you change POKéMON?\" is up: switch(slot) answers it; fainted = your " +
    "Pokemon fainted and the game asks for the next one: switch(slot); move_unavailable = the named move is not on the " +
    "Pokemon that is out now, see note; no_effective_move = with no move named, nothing with PP can damage this enemy " +
    "(immune to all of it): note names the immunity, the status moves left and how far STRUGGLE is; trapped; " +
    "time_budget = out of wall-clock time, call again) and outcome.";

  server.registerTool("fight", {
    title: "Battle: use a move",
    description: "Use a move this turn and play the turn out. A trainer's intro text and the battle transition are read first, so call it straight after a trainer spots you. A move with no PP falls back to the strongest move with PP (STRUGGLE when every move is dry). With repeat=true it keeps fighting turn after turn until the battle " +
      "ends or the until guard trips, and returns one line per turn in turns (move, your HP, enemy HP, text) instead of text; " +
      "stopped_by says why it stopped: the stopped value, or enemy_switched (with a named move, the trainer switched while its " +
      "Pokemon still stood, or sent in one immune to the move: choose again; a plain send-out after a faint carries on with the same move, sent_out on the turn), lethal_risk, hp_below, hp_below_next, status, max_turns, time_budget. A named move is looked " +
      "up on whichever Pokemon is out each turn; with repeat, a named move with no PP left stops with move_unavailable " +
      "instead of switching to another move. The until guard is checked before each move too (already under the line: " +
      "no move is made, acted false)." + battleNote,
    inputSchema: {
      move: z.union([z.string(), z.number().int().min(1).max(4)]).optional()
        .describe("Move name/id (\"EMBER\") or slot 1-4. Default: the move with PP expected to hit this enemy hardest (the battle's damage formula on both Pokemon's stats, type matchup and STAB; Seismic Toss, Night Shade, Sonic Boom, Dragon Rage and Super Fang by their fixed damage; capped at the HP it has left, x accuracy); never Selfdestruct/Explosion, an OHKO move, a Disabled move or one the target is immune to."),
      repeat: z.boolean().optional().describe("Keep fighting until the battle ends or until trips."),
      until: z.string().regex(/^(end|status|hp_below:\d+%?)$/).optional()
        .describe("With repeat: end (default), status (your Pokemon got a status), hp_below:N or hp_below:N% (your active Pokemon's HP)."),
      max_turns: z.number().int().min(1).max(200).optional().describe("With repeat: at most this many turns. Default 30."),
      lethal_risk: z.boolean().optional()
        .describe("With repeat (default true): stop before your next move when the enemy's next turn could faint your Pokemon (stopped_by lethal_risk, with threat {move, hit, dot}): its strongest move with PP left at the top damage roll, no crit, for the matchup out now (Dream Eater only against a sleeping Pokemon; a normal hit it landed on this same Pokemon with that move raises the figure, a critical hit never does), plus poison/burn/Toxic/Curse/Leech Seed/Nightmare damage. A newly sent-out enemy is covered too. hp_below also stops one turn early when another hit like the last would take you under half the line (hp_below_next)."),
      ...battleArgs,
    },
  }, (args) => guard(async () => ok(await session.request("fight", args, 900_000))));

  server.registerTool("run", {
    title: "Battle: run away",
    description: "Run from a wild battle (each failure costs a turn). attempts retries until it works or attempts run out. At the wild \"Use next POKéMON?\" after a faint it answers NO, which is the game's own run (chose.at use_next_mon; a failed one opens the forced party list). Trapped (Wrap, Bind, Mean Look) it doesn't try: stopped trapped. A catch's new Pokedex entry is paged through by every battle command." + battleNote,
    inputSchema: { attempts: z.number().int().min(1).max(20).optional().describe("Default 1."), ...battleArgs },
  }, (args) => guard(async () => ok(await session.request("run", args, 240_000))));

  server.registerTool("switch", {
    title: "Battle: switch Pokemon",
    description: "Send in the party Pokemon in slot (1-6) this turn; at the prompt after your Pokemon fainted (stopped fainted), as the next one; at a trainer's switch offer (stopped switch_offer), accepting it. Trapped (Wrap, Bind, Mean Look): stopped trapped, nothing chosen; a refused switch closes the party list." + battleNote,
    inputSchema: { slot: z.number().int().min(1).max(6), ...battleArgs },
  }, (args) => guard(async () => ok(await session.request("switch", args, 240_000))));

  server.registerTool("use_item", {
    title: "Use an item",
    description:
      "Use a bag item. In battle it is this turn's action: a ball is thrown, a potion goes to target (party slot, default " +
      "the first healthy). Outside battle a potion-like item (or a key item such as the mod's level-cap candy) is used " +
      "on target (default slot 1); levels lists level changes and level_cap the cap; used = 1 when it took effect " +
      "(a key item such as the RETURN WING too), consumed = how many left the bag. Field items (ESCAPE_ROPE, REPEL, " +
      "BICYCLE, SQUIRTBOTTLE, ITEMFINDER, rods) go through the PACK's field arm; a refusal says why (reason refused, note: " +
      "e.g. an Escape Rope only works in a cave or dungeon). Level-up prompts on the way (\"delete an older move?\", the " +
      "forget list, an evolution) are played through per learn; outside battle, with no learn, a full-moveset " +
      "question stops the call (stopped choice, learning, mon) and stays open, as in level_to_cap." + battleNote,
    inputSchema: {
      item: z.string().describe("Item id, e.g. POKE_BALL, POTION."),
      target: z.number().int().min(1).max(6).optional(),
      ...battleArgs,
    },
  }, (args) => guard(async () => ok(await session.request("use_item", args, 240_000))));

  server.registerTool("battle_continue", {
    title: "Battle: continue",
    description: "Play the battle forward to the next decision (or its end) without choosing anything: intro lines, level-ups, the end-of-battle text." + battleNote,
    inputSchema: { ...battleArgs },
  }, (args) => guard(async () => ok(await session.request("battle_continue", args, 240_000))));

  server.registerTool("solve_puzzle", {
    title: "Solve a puzzle",
    description:
      "TESTING AID: Strength boulders, with real walks and pushes (needs STRENGTH): with x, y on a map with boulders, push " +
      "them until (x, y) can be walked to (a path puzzle: Cianwood Gym's row, Union Cave B1F; it crosses water with SURF); " +
      "without x, y, push each flagged boulder down its own hole (Ice Path B1F, Blackthorn Gym 2F; on Blackthorn 1F it goes " +
      "up first). Stops with reason trainer or battle when one interrupts (deal with it, call again); when stuck, unsolved " +
      "lists the boulders left and whether you can get next to them from here. " +
      "In the Goldenrod Underground switch room, flip the switches (3, 2, 1 from all off) until the warehouse doors are open. " +
      "In Ilex Forest (no x, y): herd the Farfetch'd home, talking to it from the side each of its spots needs (wild " +
      "battles on the way are run from unless on_encounter stop), then take HM01 from the charcoal master (herded, got_hm01). " +
      "Elsewhere: solve the Unown slider puzzle through its own inputs (cursor moves and A presses, the real UI). " +
      "From the warehouse side (the Route 38 door at 22,11) the switches are behind the shutters, so it flips the " +
      "emergency switch at (20,11) once instead (never twice: a second flip closes every shutter). flips lists only " +
      "presses that really changed a switch; reason switch_unreachable or emergency_switch_used says why it stopped. " +
      "If it is not open yet it talks to the panel at x, y (default 3, 2 in a Ruins of Alph chamber). Returns solved, the " +
      "inputs used and the text after. get_state.screen shows the board (grid, cursor, held) while it is open.",
    inputSchema: {
      x: z.number().int().min(0).optional(), y: z.number().int().min(0).optional(),
      on_encounter: z.enum(["stop", "run"]).optional().describe("Boulders: run from wild battles on the walks between pushes (default stop: reason battle)."),
    },
  }, (args) => guard(async () => ok(await session.request("solve_puzzle", args, 600_000))));

  server.registerTool("grind", {
    title: "Grind wild battles",
    description:
      "Walk back and forth on the nearest encounter cells (this map, else the nearest wild area), fight every wild battle " +
      "(fight repeat), run when your Pokemon drops under flee_below %, heal at the nearest Pokemon Center when it drops " +
      "under heal_below % or when no damaging move has PP left (heal=false: stop with hp_low / pp_empty instead), until the " +
      "lead reaches until_level or battles battles are done. Only encounter cells you can walk to count. An Egg hatching " +
      "on the way is read out (no nickname). Ends with reason choice or screen when something asks a question it has no " +
      "safe answer for, stuck when the game will not let go, and time_budget when out of wall-clock time. " +
      "Returns battles (species, level, outcome, turns), heals, level_before/level_after and the level band. Under level " +
      "scaling trainers give most of the EXP: see route_to trainers_left. With the mod's level cap on it stops with " +
      "at_cap (before any battle) once every party Pokemon is at the cap.",
    inputSchema: {
      until_level: z.number().int().min(2).max(100).optional(),
      battles: z.number().int().min(1).max(500).optional().describe("Default 5 (30 with until_level)."),
      max_frames: z.number().int().min(1000).max(6000000).optional().describe("Game-frame budget for the whole grind (60/s). Default 600000."),
      heal: z.boolean().optional().describe("Heal at a Center when low. Default true."),
      heal_below: z.number().int().min(0).max(100).optional().describe("Percent. Default 35."),
      flee_below: z.number().int().min(0).max(100).optional().describe("Percent. Default 25."),
      learn: battleArgs.learn,
    },
  }, (args) => guard(async () => ok(await session.request("grind", args, 1_800_000))));

  server.registerTool("pace", {
    title: "Pace for an encounter",
    description:
      "Walk back and forth on two neighbouring encounter cells you can reach on this map (grass, cave floor, water with " +
      "SURF) until a wild battle starts, and stop in it without fighting: for catching. species (a name or a list) runs " +
      "from any other species and keeps pacing, up to encounters battles (default 20 with species, else 1), only on the cells " +
      "whose encounter table lists the species (grass or surfing water; cells says which). Under level scaling it also stops " +
      "for the forms the species takes at today's wild levels (MAGNEMITE as MAGNETON at L35-37; scaled and note say so). " +
      "It stops hp_low when the lead " +
      "drops under heal_below % (failed runs let wild Pokemon hit). When a run isn't sure (a slower lead) and a move " +
      "knocks the other species out in one hit for fewer expected hits than running (Quick Attack first, or very poor " +
      "run odds), it fights instead (knocked_out on the encounter). Runs check " +
      "the next hit first (a slow or paralyzed lead switches to one that survives two hits, or stops). Reasons: battle (the one you " +
      "want is out), encounters_done (still in the last battle), hp_low, trainer, no_area, lost_area, " +
      "battle_needs_you (a run failed), choice/screen, stuck, time_budget. Returns encounters (species, level) and battle.",
    inputSchema: {
      species: z.union([z.string(), z.array(z.string())]).optional().describe("Species id(s) to wait for, e.g. \"MACHOP\"."),
      encounters: z.number().int().min(1).max(200).optional(),
      hp_guard: z.number().int().min(0).max(999).optional().describe("Stop (hp_low) when a poisoned Pokemon is at or under this HP. Default 5; 0 = off."),
      heal_below: z.number().int().min(0).max(100).optional().describe("Stop (hp_low) before walking on when the lead is under this % of its max HP. Default 25; 0 = off."),
    },
  }, (args) => guard(async () => ok(await session.request("pace", args, 600_000))));

  server.registerTool("swap_party", {
    title: "Swap two party slots",
    description:
      "Reorder the party outside battle through the real menus: START > POKEMON > slot a > SWITCH > slot b, then close " +
      "everything. Slot 1 leads the next battle. Returns party_before, party and ok (false with note when the slots did not swap).",
    inputSchema: {
      a: z.number().int().min(1).max(6),
      b: z.number().int().min(1).max(6),
    },
  }, (args) => guard(async () => ok(await session.request("swap_party", args, 60_000))));

  server.registerTool("teach", {
    title: "Teach a TM or HM",
    description:
      "Teach the move on a TM or HM in the bag to the party Pokemon in slot (the PACK's own teach path: it checks the " +
      "species can learn it). When it already knows four moves, pass forget = the move slot (1-4) or move name to drop " +
      "(HM moves can't be dropped). The move is found by name in the forget list, never by position; if another move " +
      "went anyway ok is false with problem. A TM is used up; an HM is not. Returns learned, forgot, the new move list and the text.",
    inputSchema: {
      item: z.string().describe("HM_SURF, HM_STRENGTH, TM_ROCK_SMASH, ..."),
      slot: z.number().int().min(1).max(6),
      forget: z.union([z.number().int().min(1).max(4), z.string()]).optional(),
    },
  }, (args) => guard(async () => ok(await session.request("teach", args, 240_000))));

  server.registerTool("ride_elevator", {
    title: "Ride an elevator",
    description:
      "Inside a department-store elevator car: open the panel, pick the floor (\"3F\", \"B1F\" or the floor's map id), ride, " +
      "and walk out onto that floor. travel_to rides elevators by itself when its plan crosses one. get_state.screen lists " +
      "the floors while the panel is open.",
    inputSchema: { floor: z.string() },
  }, (args) => guard(async () => ok(await session.request("ride_elevator", args, 240_000))));

  server.registerTool("debug_party", {
    title: "Debug: set HP/status",
    description: "DEV/TEST ONLY: set a party Pokemon's HP and/or status (poison, sleep, burn, freeze, paralyze, none) or PP, or make an Egg hatch on the next step (hatch), to set up a test. Never part of real play.",
    inputSchema: {
      slot: z.number().int().min(1).max(6).optional(),
      hp: z.number().int().min(0).optional(),
      status: z.string().optional(),
      pp: z.union([z.number().int().min(0), z.array(z.number().int().min(0))]).optional().describe("PP for every move, or a list per move slot."),
      hatch: z.boolean().optional().describe("The Egg in slot hatches on your next step."),
    },
  }, (args) => guard(async () => ok(await session.request("debug_party", args, 30_000))));

  const routeTarget = {
    nearest: z.enum(["POKECENTER", "HEAL", "MARKER"]).optional().describe("Or the nearest Pokemon Center (POKECENTER) or any heal point (HEAL: also Elm's lab machine and the Route 26 heal house) reachable with what you hold. route_to only: MARKER lists the mod's \"!\" markers on this map, nearest first by steps (no route)."),
    map: z.string().optional().describe("Destination map id, e.g. AZALEA_TOWN."),
    x: z.number().int().min(0).optional().describe("Optional cell on that map."),
    y: z.number().int().min(0).optional(),
    key_area: z.string().optional().describe("Or a logic key area id: a gym (FALKNER, BUGSY, WHITNEY, MORTY, CHUCK, JASMINE, PRYCE, CLAIR), ELITE_FOUR (travel_to: on to the next Elite Four member, as league_next), STARTER, HM_SURF, ..."),
    assume: z.array(z.string()).optional().describe("Requirement names to treat as held (e.g. [\"SURF\"]), to see a route you are about to unlock."),
    fly: z.boolean().optional().describe("Default true: when FLY can be used (STORM badge, and HM_FLY under hm_free or a party Pokemon that knows it), plans may fly from any outdoor map to a visited town (a fly step: FLY to <town>; warn says so; travel_to flies). false plans on foot only."),
  };

  server.registerTool("route_to", {
    title: "Plan a route",
    description:
      "Plan the way from here to a map or key area over the randomized door layout, using what you hold now (badges, " +
      "items, story flags, your party's field moves, and Fly to a visited town when it can be used). Returns steps in order: kind (door, warp, connection, fly), from_map, " +
      "exit (the cell to walk to; mat = the direction to push on an exit mat; dir = the edge to step off), to_map, arrival, " +
      "trainers (unbeaten trainers whose sight the walk to that exit can't steer round, with levels), wild (wild Pokemon on the way), " +
      "needs_before (in-map requirements like CUT or SURF). warn names one-way drops with no way back (leaving needs a " +
      "whiteout, with the next respawn), tolls (the Route 43 Gate's 1000, whether you can pay; charged again each time " +
      "the way passes Route 43 first), Strength boulders that go back on every visit (Slowpoke Well: such crossings cost " +
      "extra, so routes avoid them when they can) and flights. nearest HEAL/POKECENTER also gives walk_steps (the walk in " +
      "steps: a poisoned Pokemon loses 1 HP per 4). If no route exists with " +
      "what you hold, ok=false with missing (the requirements in the way, fewest first) and the route that would work once you have them; " +
      "from a pocket that route may start with a whiteout step (via_whiteout: black out or use the RETURN WING, then it still needs missing). " +
      "A key area you can walk to but whose own requirement you lack is ok=false, reason key_area_requirements, with missing " +
      "(a key area you can't reach lists its own unmet requirement in missing and key_area_missing too). " +
      "Inside an Elite Four room any target outside the chain is reason in_league (the doors lock behind you; leaving ends the league run). " +
      "after_win (and a warn) when winning a key area changes the world so you can't get back (Pryce's 7th badge starts " +
      "the takeover). " +
      "hint blackout_only (with respawn) when a whiteout would put you on a working route and black_out can lose a battle " +
      "here, or hint stuck when there is nothing here to lose to (a softlock: reload a checkpoint); hint return_home " +
      "first when the RETURN WING is in the bag and would take you to the same safe Center (blackout_alternative says " +
      "what the hint would be without it). A puzzle the route " +
      "still needs (Blackthorn's boulders) is never shown as held.",
    inputSchema: {
      ...routeTarget,
      avoid_wild: z.boolean().optional().describe("Prefer routes through fewer wild areas."),
      avoid: z.array(z.string()).optional().describe("Map ids the route must not enter (a puzzle to go round, e.g. ICE_PATH_B2F_MAHOGANY_SIDE)."),
      brief: z.boolean().optional().describe("true (default here): one short line per hop { map, door, to, exit, arrival, warn }. false: full step detail."),
      marker: z.string().optional().describe("Like nearest MARKER, only markers of this kind."),
      trainers_left: z.boolean().optional()
        .describe("Instead of a route: every unbeaten trainer you can reach now, nearest first, with scaled levels (and vanilla_levels). Each one listed is checked with route_to's own plan; those it would refuse go to blocked with missing. Red is listed too once he stands in Silver Cave. Trainers give most of the EXP under level scaling."),
      limit: z.number().int().min(1).max(500).optional().describe("With trainers_left (default 40) or a catch query (default 20): how many to list."),
      catch: z.string().optional().describe("Instead of a route: where to catch this species (the logic's encounter sources: map, method grass/water/fish ROD), nearest first, with hops, at (a cell there), odds (per time of day for grass: slot_pct, rate_pct, levels; water: any) and needs (CAN_CATCH = Poke Balls, a rod), plus cells_here: encounter cells on this map you can walk to."),
      learner: z.string().optional().describe("Instead of a route: where to catch a species whose family learns this move (\"WATERFALL\"), from the logic's Catch.learnerSources; starter_family_learns says if the starter line does."),
      wild_here: z.boolean().optional().describe("Instead of a route: the encounter sources on this map with their species and odds, and cells_here: the nearest encounter cells (grass, cave floor, water with SURF) you can walk to."),
    },
  }, (args) => guard(async () => ok(await session.request("route_to", { ...args, brief: args.brief ?? true }, 60_000))));

  server.registerTool("travel_to", {
    title: "Travel to a map",
    description:
      "Plan (as route_to) and walk it hop by hop, re-planning after each hop. Stops at battles (unless on_encounter=run " +
      "for wild ones), trainers, dialogue, a requirement you do not hold, or a hop that did not go where the plan said, and " +
      "returns where it stopped (reason) with hops_done. Call it again after dealing with the interruption. reason is the real " +
      "cause: battle, trainer, interrupted (a script or text), timeout, blocked, no_path, hp_low (a poisoned Pokemon is about " +
      "to faint: heal first), manual_step (a puzzle must be solved first, also one needed further on past a one-way hop: manual.how says how, e.g. solve_puzzle({x, y}) for " +
      "boulders), needs, unexpected_map, no_route, choice (a scene asks something), scene_loop (a scene keeps sending you " +
      "back: a story step is missing), time_budget. It leaves a pocket room (a Pokemon Center 2F) by its stairs first. A person the logic says leaves when talked to (Eusine on " +
      "Burned Tower B1F) is talked to (talked); a text on the way like \"REPEL's effect wore off.\" is read (walk messages); " +
      "a hidden item as the goal (MACHINE_PART) is picked up by facing it (hidden_item); a fly step flies (the FLY field move and " +
      "its town map); the Rocket Hideout's password doors are read open when the passwords are known (else manual_step with " +
      "how); on Rocket Hideout B1F with the security cameras on it reads the secret switch at (19,11) first (talked; a camera " +
      "that fires on the way stops the call like any battle, and the next travel_to goes for the switch again); " +
      "key_area ILEX_CUT stops with manual_step until the Farfetch'd is herded (solve_puzzle does it). " +
      "warn lists one-way drops that put the nearest heal much further away or out of reach; scenes lists the scenes read out on the way.",
    inputSchema: {
      ...routeTarget,
      hp_guard: z.number().int().min(0).optional().describe("As walk_to: stop with hp_low when a poisoned Pokemon is at or under this HP. Default 5."),
      ignore_puzzles: z.boolean().optional().describe("Do not stop before manual puzzle steps."),
      avoid: z.array(z.string()).optional().describe("Map ids the route must not enter."),
      auto_scenes: z.boolean().optional().describe("Default true: a scene that takes over on the way and asks nothing (Route 32's \"Wait up!\") is read out and the trip goes on; listed in scenes."),
      on_encounter: z.enum(["stop", "run"]).optional().describe("stop (default) or run from wild battles and keep going."),
      max_hops: z.number().int().min(1).max(500).optional(),
    },
  }, (args) => guard(async () => ok(await session.request("travel_to", args, 900_000))));

  server.registerTool("get_progress", {
    title: "Completion progress",
    description:
      "How complete this run is, for the run's scope: full = all 16 gym leaders, the four Elite Four members, Champion Lance and Red (22 battles); johto = the 8 Johto gym leaders, the Elite Four and Lance (13). Any order. " +
      "Returns done, total, complete and one item per battle with done true/false. Order does not matter; this is not a logic gate.",
    inputSchema: {},
  }, () => guard(async () => ok(await session.request("progress", {}))));

  server.registerTool("debug_teleport", {
    title: "Debug: teleport",
    description:
      "DEV/TEST ONLY: jump to (x, y) on map id `map` without going through a door. It bypasses the randomizer's warp hook, " +
      "so it never counts as progress or proof; use it only to set up a test next to a door. Returns a brief state.",
    inputSchema: {
      map: z.string().describe("Map id, e.g. AZALEA_TOWN."),
      x: z.number().int().min(0).describe("Cell x."),
      y: z.number().int().min(0).describe("Cell y."),
      facing: z.enum(["up", "down", "left", "right"]).optional(),
    },
  }, (args) => guard(async () => ok(await session.request("debug_teleport", { map: args.map, x: args.x, y: args.y, facing: args.facing }, framesTimeout(1200)))));

  server.registerTool("advance_dialogue", {
    title: "Advance dialogue",
    description:
      "Read through the open text box: presses A whenever a page is waiting and holds A while text types. Stops at a " +
      "YES/NO box or a script menu it has no answer for (reason choice; menu lists the menu's rows), a battle (battle), " +
      "the forget-a-move list answered by a row number in answers (\"yes\", 2: delete, then drop move 2), " +
      "another menu or screen (screen), or when the conversation is over (done). Returns every page of text it saw, in " +
      "order, and answered (each question and answer). Jingle pages, picture boxes, phone caller boxes and an Egg's " +
      "hatch animation are waited or pressed through. Safe defaults: \"Give a nickname?\" and phone-number questions " +
      "are answered no unless answers says otherwise.",
    inputSchema: {
      max_presses: z.number().int().min(1).max(500).optional().describe("Stop after this many A presses. Default 40."),
      answers: z.array(z.union([z.string(), z.number().int().min(1)])).optional()
        .describe("Answers in order: \"yes\" / \"no\" or a row number for YES/NO boxes; a row number or label (or its start, e.g. \"SODA POP\") for a script menu (a vending machine, the Dragon Shrine quiz). Without them it stops at the first choice."),
    },
  }, (args) => guard(async () => ok(await session.request("advance_dialogue",
    { max_presses: args.max_presses ?? 40, answers: args.answers }, framesTimeout(3000) + 120_000))));

  server.registerTool("screenshot", {
    title: "Take a screenshot",
    description: "Capture the game window as a PNG. Returns the image and the file path.",
    inputSchema: {},
  }, () => guard(async () => {
    const r = await session.request<{ path: string } & Record<string, unknown>>("screenshot", {}, 30_000);
    const data = await readFile(r.path);
    return {
      content: [
        { type: "image", data: data.toString("base64"), mimeType: "image/png" },
        { type: "text", text: JSON.stringify(r) },
      ],
    };
  }));

  server.registerTool("checkpoint_save", {
    title: "Save a checkpoint",
    description:
      "In the Hall of Fame (the ceremony or the credits, which keep the game busy) it saves the game's own Hall of Fame " +
      "save, which loads at the post-game spawn (hall_of_fame true); it reads Oak's lines to the ceremony first. " +
      "Save the whole game (position, party, bag, flags, randomizer state) under a name, plus where you pushed this map's " +
      "Strength boulders (the game's own save forgets that; checkpoint_load puts them back, boulders_restored). Refused while " +
      "a script, text box or battle is running, because those are not part of a save; pass force=true to save anyway (they are lost on load).",
    inputSchema: {
      name: CHECKPOINT,
      force: z.boolean().optional().describe("Save even while busy."),
    },
  }, (args) => guard(async () => ok(await session.request("checkpoint_save", args, 30_000))));

  server.registerTool("checkpoint_load", {
    title: "Load a checkpoint",
    description: "Restore a checkpoint saved earlier (in this or a previous session) and return the brief state once the map is up. This is CONTINUE on that save.",
    inputSchema: { name: CHECKPOINT },
  }, (args) => guard(async () => ok(await session.request("checkpoint_load", args, 60_000))));

  server.registerTool("list_checkpoints", {
    title: "List checkpoints",
    description: "Names of the saved checkpoints for this save identity.",
    inputSchema: {},
  }, () => guard(async () => ok(await session.request("checkpoints", {}, 10_000))));

  server.registerTool("return_home", {
    title: "Return Wing: back to the safe Center",
    description:
      "Use the mod's RETURN WING (a key item, get_state.return_item): it Teleports you to the mod's safe respawn Center " +
      "(get_state.respawn), indoors too, with no heal and no money lost. Prefer it to black_out to leave a pocket " +
      "(route_to says hint return_home when it would help). It refuses, with its own text (reason refused, text), before " +
      "a safe Center exists or when you are already there. Returns ok, map, from_map, text.",
    inputSchema: {},
  }, () => guard(async () => ok(await session.request("return_home", {}, 120_000))));

  server.registerTool("door_log", {
    title: "Doors used so far",
    description: "The mod's door log (GOALS > DOORS): every door this save has used, paired with where it leads in the randomized layout ({from, to, from_map, to_map}), plus found and total. map filters to doors from or to that map.",
    inputSchema: { map: z.string().optional() },
  }, (args) => guard(async () => ok(await session.request("door_log", args, 30_000))));

  server.registerTool("level_to_cap", {
    title: "Level the party to the cap",
    description:
      "With the mod's level cap on and its level-cap candy (a reusable key item: exports.levelCapItem, or the bag item " +
      "named SUPER_RARE_CANDY) in the bag: use it until every party Pokemon is at the cap. Evolutions are played through; " +
      "a new move with a free slot is learned (the game does that itself). When a Pokemon with four moves wants a new one " +
      "it STOPS by default (stopped choice, with learning = the move, mon = {slot, name, moves} and a note) and leaves the " +
      "question open: Gen 2 has no move relearner, so a declined move is gone. Call level_to_cap again with learn " +
      "{MOVE: slot to drop, or \"no\"} and it answers the open question, then goes on. Returns uses, below_cap, ok, text, " +
      "stopped. A learn key that is no move is refused before anything is used.",
    inputSchema: {
      learn: learnField.optional().describe("Omitted (default): stop at each \"delete a move to make room?\" question. " +
        "{MOVE: slot 1-4 or \"no\"} answers by the move being learned (keys are move ids or the names the game prints: " +
        "PSYCHIC_M or PSYCHIC; an unknown key is refused; a move it doesn't name stops the call). \"no\" declines every " +
        "new move on purpose. A slot 1-4 answers the first prompt only; a list answers prompts in order (stops when it runs out)."),
    },
  }, (args) => guard(async () => ok(await session.request("level_to_cap", args, 600_000))));

  server.registerTool("black_out", {
    title: "Black out on purpose",
    description:
      "Leave a pocket whose only way out is a whiteout (route_to hint blackout_only): walk this map's encounter cells (or, " +
      "with none, talk to an unbeaten trainer you can reach) and lose every battle without attacking (a damage-free status " +
      "move, else switching, else the weakest move) until the whole party faints and you land at the next respawn " +
      "(get_state.respawn). It costs money, like any whiteout. Slow with an over-levelled party: on reason time_budget, " +
      "call again. Trainers on ice are reached by stepping into their sight. Reasons: blacked_out (with landed), " +
      "no_way_to_lose (nothing here to lose to: route_to's blackout_map names the nearest wild area you can walk to, or " +
      "hint stuck), trainer_would_not_battle, time_budget, not_yet (no whiteout after very many battles: call again).",
    inputSchema: {},
  }, () => guard(async () => ok(await session.request("black_out", {}, 900_000))));

  server.registerTool("league_next", {
    title: "Elite Four: next room",
    description:
      "In the Indigo Plateau (from the Pokemon Center 1F on): walk through the Elite Four rooms to the next member you have " +
      "not beaten and talk to them, which starts the battle (reason battle; fight it out); reason champion once Lance is beaten too. " +
      "Rooms whose member is beaten are walked through. league lists each room and whether it is beaten.",
    inputSchema: {},
  }, () => guard(async () => ok(await session.request("league_next", {}, 600_000))));

  server.registerTool("pc_deposit", {
    title: "PC: deposit a Pokemon",
    description:
      "At a Pokemon Center (or your bedroom PC): put the party Pokemon in slot into the current box (not your last healthy " +
      "Pokemon). Returns box_contents and the party.",
    inputSchema: { slot: z.number().int().min(1).max(6) },
  }, (args) => guard(async () => ok(await session.request("pc_deposit", args, 30_000))));

  server.registerTool("pc_withdraw", {
    title: "PC: withdraw a Pokemon",
    description: "At a Pokemon Center (or your bedroom PC): take the Pokemon in slot of box (default the current box) into the party (6 at most).",
    inputSchema: {
      slot: z.number().int().min(1).max(20),
      box: z.number().int().min(1).max(14).optional(),
    },
  }, (args) => guard(async () => ok(await session.request("pc_withdraw", args, 30_000))));

  server.registerTool("pc_box", {
    title: "PC: list a box",
    description: "List the Pokemon in box (default the current box): slot, species, level.",
    inputSchema: { box: z.number().int().min(1).max(14).optional() },
  }, (args) => guard(async () => ok(await session.request("pc_box", args, 30_000))));

  server.registerTool("grant_audit", {
    title: "Debug: grant audit",
    description: "DEV/TEST ONLY: every story grant the logic uses, and which of them the bridge cannot read from the game's flags (unmapped). Unmapped grants are guessed from progress, so routes past them may be wrong.",
    inputSchema: {},
  }, () => guard(async () => ok(await session.request("grant_audit", {}, 30_000))));

  server.registerTool("debug_give", {
    title: "Debug: give items and badges",
    description: "DEV/TEST ONLY: set bag item counts (0 removes) and add badges, to set up a fixture (an HM without a learner for hm_free). Never part of real play.",
    inputSchema: {
      items: z.record(z.string(), z.number().int().min(0).max(999)).optional(),
      badges: z.array(z.string()).optional(),
    },
  }, (args) => guard(async () => ok(await session.request("debug_give", args, 30_000))));

  server.registerTool("debug_exports", {
    title: "Debug: set mod exports",
    description: "DEV/TEST ONLY: set keys on the mod's exports table (levelCap, levelCapOn, markers, ...) to try the tools' handling of a mod feature before the mod publishes it. The mod may overwrite them.",
    inputSchema: { set: z.record(z.string(), z.unknown()) },
  }, (args) => guard(async () => ok(await session.request("debug_exports", args, 30_000))));

  server.registerTool("debug_rng", {
    title: "Debug: battle RNG check",
    description: "DEV/TEST ONLY: draw n bytes from the battle RNG (love.math, BattleRandom 0..n-1) and compare their rate with a move's effect chance byte (default STOMP's flinch) and the level-0 critical-hit threshold from the game data. The RNG state is put back afterwards.",
    inputSchema: { n: z.number().int().min(100).max(5_000_000).optional(), move: z.string().optional() },
  }, (args) => guard(async () => ok(await session.request("debug_rng", args, 120_000))));

  server.registerTool("debug_map", {
    title: "Debug: map as text",
    description: "DEV/TEST ONLY: the current map as text rows, one character a cell: @ you, . floor, ~ water, # wall, W warp, B boulder, N person, ? anything else (collision byte in other).",
    inputSchema: {},
  }, () => guard(async () => ok(await session.request("debug_map", {}, 30_000))));

  server.registerTool("set_speed", {
    title: "Set game speed",
    description: "Game updates per rendered frame (1 = real time). Snaps to 1,2,3,4,10,20,30,50,75,100,200. Faster makes waits and walks take less wall time; game logic is the same.",
    inputSchema: { speed: z.number().int().min(1).max(200) },
  }, (args) => guard(async () => ok(await session.request("set_speed", args, 10_000))));

  return server;
}
