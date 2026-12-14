#!/usr/bin/env node
// CodingMate MCP server: lets Claude type Expression 2 / Starfall code live in Garry's Mod.
import path from "node:path";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { Bridge, type BridgeLike } from "./bridge.ts";
import { runCheck } from "./check.ts";
import { findGmodDir } from "./gmodPath.ts";
import { Presence, sweepStalePresence } from "./presence.ts";
import { createTools, SERVER_INSTRUCTIONS } from "./tools.ts";

function errorBridge(error: string): BridgeLike {
  return {
    send: async () => ({ ok: false, error }),
    heartbeat: () => null,
  };
}

// Setup check for AI apps installing CodingMate: print plain lines and stop, without starting the server.
if (process.argv.includes("--check")) {
  const { ok, lines } = runCheck();
  for (const line of lines) console.log(line);
  process.exit(ok ? 0 : 1);
}

const found = findGmodDir();
const bridge = "dir" in found ? new Bridge(path.join(found.dir, "data", "codingmate")) : errorBridge(found.error);

const server = new McpServer({ name: "codingmate", version: "0.1.0" }, { instructions: SERVER_INSTRUCTIONS });
for (const tool of createTools(bridge)) {
  server.registerTool(tool.name, { description: tool.description, inputSchema: tool.inputSchema }, (args: any) =>
    tool.handler(args),
  );
}

// Let the game's robot know an AI app is connected, for as long as this server runs.
let presence: Presence | null = null;
if ("dir" in found) {
  const aiDir = path.join(found.dir, "data", "codingmate", "ai");
  sweepStalePresence(aiDir);
  presence = new Presence(aiDir, { client: () => server.server.getClientVersion()?.name });
  presence.start();
  server.server.oninitialized = () => presence?.refresh();
}
let stopped = false;
function shutdown(): void {
  if (stopped) return;
  stopped = true;
  presence?.stop();
}
process.on("exit", shutdown);
for (const signal of ["SIGINT", "SIGTERM"] as const) {
  process.on(signal, () => {
    shutdown();
    process.exit(0);
  });
}
// The AI app closed our stdin: it's gone, so we are too.
for (const event of ["end", "close"] as const) {
  process.stdin.on(event, () => {
    shutdown();
    process.exit(0);
  });
}

await server.connect(new StdioServerTransport());
