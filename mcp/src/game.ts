// Starting and stopping the real game: spawns tools/bridge/run.sh (which
// execs love, so the child PID is the game) and waits for the bridge port.

import { spawn, type ChildProcess } from "node:child_process";
import { fileURLToPath } from "node:url";
import { BridgeClient, BridgeError } from "./bridge.ts";

export type LaunchOptions = {
  version?: string;
  identity?: string;
  port?: number;
  speed?: number;
  background?: boolean;
  seed?: number;
  scope?: "full" | "johto";
  mods?: "on" | "off" | "keep";
  /** map_randomizer options for this launch only (any key: scaling, level_cap, npc_markers, hm_free, ...). */
  options?: Record<string, string | number | boolean>;
};

export const DEFAULT_PORT = Number(process.env.BRIDGE_PORT ?? 8765);

/** tools/bridge/run.sh, from mcp/src or mcp/dist alike. */
export function runScriptPath(): string {
  return process.env.MAP_RANDOMIZER_RUN_SH ?? fileURLToPath(new URL("../../tools/bridge/run.sh", import.meta.url));
}

export function runArgs(opts: LaunchOptions): string[] {
  const args: string[] = [];
  if (opts.version) args.push("--version", opts.version);
  if (opts.identity) args.push("--identity", opts.identity);
  args.push("--port", String(opts.port ?? DEFAULT_PORT));
  if (opts.speed !== undefined) args.push("--speed", String(opts.speed));
  args.push("--background", opts.background === false ? "off" : "on");
  if (opts.seed !== undefined) args.push("--seed", String(opts.seed));
  if (opts.scope) args.push("--scope", opts.scope);
  if (opts.mods) args.push("--mods", opts.mods);
  for (const [key, value] of Object.entries(opts.options ?? {})) {
    if (!/^[A-Za-z0-9_]+$/.test(key)) throw new BridgeError("bad_request", `option key ${key} is not [A-Za-z0-9_]`);
    args.push("--option", `${key}=${String(value)}`);
  }
  return args;
}

/** run.sh --restore for a launch's identity and port: puts options.lua back. */
export function restoreArgs(opts: LaunchOptions): string[] {
  const args = ["--restore"];
  if (opts.identity) args.push("--identity", opts.identity);
  args.push("--port", String(opts.port ?? DEFAULT_PORT));
  return args;
}

/** Put back the options a launch preset (run.sh --restore). Never throws. */
export async function restoreOptions(opts: LaunchOptions): Promise<string> {
  return new Promise((resolve) => {
    const child = spawn("bash", [runScriptPath(), ...restoreArgs(opts)], { stdio: ["ignore", "pipe", "pipe"], env: process.env });
    let out = "";
    child.stdout?.on("data", (c: Buffer) => { out += c.toString("utf8"); });
    child.stderr?.on("data", (c: Buffer) => { out += c.toString("utf8"); });
    child.once("error", (err) => resolve(`restore failed: ${err.message}`));
    child.once("exit", () => resolve(out.trim()));
  });
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

export class GameProcess {
  readonly child: ChildProcess;
  readonly port: number;
  private output: string[] = [];
  exitCode: number | null = null;
  exitSignal: NodeJS.Signals | null = null;
  readonly exited: Promise<void>;

  private constructor(child: ChildProcess, port: number) {
    this.child = child;
    this.port = port;
    const keep = (chunk: Buffer) => {
      for (const line of chunk.toString("utf8").split("\n")) {
        if (line.trim()) this.output.push(line);
      }
      if (this.output.length > 200) this.output.splice(0, this.output.length - 200);
    };
    child.stdout?.on("data", keep);
    child.stderr?.on("data", keep);
    this.exited = new Promise((resolve) => {
      child.once("exit", (code, signal) => {
        this.exitCode = code;
        this.exitSignal = signal;
        resolve();
      });
    });
  }

  get running(): boolean {
    return this.exitCode === null && this.exitSignal === null;
  }

  tail(lines = 30): string {
    return this.output.slice(-lines).join("\n");
  }

  /** Spawn run.sh and wait until the bridge accepts a connection. */
  static async launch(opts: LaunchOptions, timeoutMs = 90_000): Promise<{ game: GameProcess; client: BridgeClient }> {
    const port = opts.port ?? DEFAULT_PORT;
    // Refuse to fight over a port: a bridge already listening there is not ours.
    try {
      const other = await BridgeClient.connect(port, "127.0.0.1", 500);
      other.close();
      throw new BridgeError("port_busy", `something already answers on port ${port}; stop it or pick another port`);
    } catch (err) {
      if (err instanceof BridgeError && err.code === "port_busy") throw err;
    }
    const child = spawn("bash", [runScriptPath(), ...runArgs(opts)], {
      stdio: ["ignore", "pipe", "pipe"],
      env: process.env,
    });
    const game = new GameProcess(child, port);
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      if (!game.running) {
        throw new BridgeError("launch_failed",
          `run.sh exited (code ${game.exitCode}, signal ${game.exitSignal}) before the bridge came up:\n${game.tail()}`);
      }
      try {
        const client = await BridgeClient.connect(port, "127.0.0.1", 1000);
        return { game, client };
      } catch {
        await sleep(250);
      }
    }
    await game.kill();
    throw new BridgeError("launch_timeout", `the bridge did not open port ${port} within ${timeoutMs} ms:\n${game.tail()}`);
  }

  /** SIGTERM, then SIGKILL if the game is still up after graceMs. */
  async kill(graceMs = 5000): Promise<void> {
    if (!this.running) return;
    this.child.kill("SIGTERM");
    await Promise.race([this.exited, sleep(graceMs)]);
    if (this.running) {
      this.child.kill("SIGKILL");
      await Promise.race([this.exited, sleep(graceMs)]);
    }
  }
}
