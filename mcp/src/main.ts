#!/usr/bin/env node
// stdio entry point. A game this server launched never outlives it.

import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { createServer, Session } from "./server.ts";

const session = new Session();
const server = createServer(session);

let closing = false;
async function close(code: number): Promise<void> {
  if (closing) return;
  closing = true;
  try {
    await session.shutdown();
  } finally {
    process.exit(code);
  }
}

process.on("SIGINT", () => void close(130));
process.on("SIGTERM", () => void close(143));
process.stdin.on("close", () => void close(0));

await server.connect(new StdioServerTransport());
