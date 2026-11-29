// TCP client for the bridge driver's newline-delimited JSON protocol
// (tools/bridge/driver.lua, docs/bridge.md). One request in flight at a time:
// the driver runs commands in order and a long one (walk_to, step) holds the
// line until it finishes.

import net from "node:net";

export class BridgeError extends Error {
  readonly code: string;
  constructor(code: string, message: string) {
    super(message);
    this.name = "BridgeError";
    this.code = code;
  }
}

type Pending = {
  id: number;
  resolve: (value: unknown) => void;
  reject: (err: Error) => void;
  timer: NodeJS.Timeout;
};

type Reply = {
  id: number | null;
  ok: boolean;
  result?: unknown;
  error?: { code?: string; message?: string };
};

export class BridgeClient {
  private socket: net.Socket;
  private buffer = "";
  private nextId = 1;
  private pending = new Map<number, Pending>();
  private chain: Promise<unknown> = Promise.resolve();
  private closed = false;

  private constructor(socket: net.Socket) {
    this.socket = socket;
    socket.setEncoding("utf8");
    socket.setNoDelay(true);
    socket.on("data", (chunk: string) => this.onData(chunk));
    socket.on("close", () => this.failAll(new BridgeError("disconnected", "the bridge closed the connection")));
    socket.on("error", (err) => this.failAll(new BridgeError("disconnected", err.message)));
  }

  static connect(port: number, host = "127.0.0.1", timeoutMs = 2000): Promise<BridgeClient> {
    return new Promise((resolve, reject) => {
      const socket = net.connect({ port, host });
      const timer = setTimeout(() => {
        socket.destroy();
        reject(new BridgeError("connect_timeout", `no bridge answered on ${host}:${port}`));
      }, timeoutMs);
      socket.once("connect", () => {
        clearTimeout(timer);
        resolve(new BridgeClient(socket));
      });
      socket.once("error", (err) => {
        clearTimeout(timer);
        reject(new BridgeError("connect_failed", `${host}:${port}: ${err.message}`));
      });
    });
  }

  get isClosed(): boolean {
    return this.closed;
  }

  /** Send one command; resolves with its `result`, rejects with BridgeError. */
  request<T = Record<string, unknown>>(
    cmd: string,
    args: Record<string, unknown> = {},
    timeoutMs = 120_000,
  ): Promise<T> {
    // Serialize: the driver answers in order anyway, and queuing here keeps
    // a timeout from firing on a request that is merely waiting its turn.
    const run = this.chain.then(() => this.send(cmd, args, timeoutMs));
    this.chain = run.catch(() => undefined);
    return run as Promise<T>;
  }

  private send(cmd: string, args: Record<string, unknown>, timeoutMs: number): Promise<unknown> {
    if (this.closed) return Promise.reject(new BridgeError("disconnected", "not connected to the bridge"));
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new BridgeError("timeout", `${cmd} got no reply within ${timeoutMs} ms`));
      }, timeoutMs);
      this.pending.set(id, { id, resolve, reject, timer });
      this.socket.write(JSON.stringify({ ...args, id, cmd }) + "\n");
    });
  }

  close(): void {
    this.closed = true;
    this.socket.destroy();
  }

  private onData(chunk: string): void {
    this.buffer += chunk;
    let nl: number;
    while ((nl = this.buffer.indexOf("\n")) >= 0) {
      const line = this.buffer.slice(0, nl).trim();
      this.buffer = this.buffer.slice(nl + 1);
      if (!line) continue;
      let reply: Reply;
      try {
        reply = JSON.parse(line) as Reply;
      } catch {
        continue;
      }
      const p = typeof reply.id === "number" ? this.pending.get(reply.id) : undefined;
      if (!p) continue;
      this.pending.delete(p.id);
      clearTimeout(p.timer);
      if (reply.ok) p.resolve(reply.result);
      else p.reject(new BridgeError(reply.error?.code ?? "error", reply.error?.message ?? "bridge error"));
    }
  }

  private failAll(err: Error): void {
    this.closed = true;
    for (const p of this.pending.values()) {
      clearTimeout(p.timer);
      p.reject(err);
    }
    this.pending.clear();
  }
}
