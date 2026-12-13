#!/usr/bin/env node
// LiveChip MCP server: lets Claude type Expression 2 / Starfall code live in Garry's Mod.
import path from "node:path";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { Bridge, type BridgeLike } from "./bridge.ts";
import { findGmodDir } from "./gmodPath.ts";
import { createTools } from "./tools.ts";

function errorBridge(error: string): BridgeLike {
  return {
    send: async () => ({ ok: false, error }),
    heartbeat: () => null,
  };
}

const found = findGmodDir();
const bridge = "dir" in found ? new Bridge(path.join(found.dir, "data", "livechip")) : errorBridge(found.error);

const server = new McpServer({ name: "livechip", version: "0.1.0" });
for (const tool of createTools(bridge)) {
  server.registerTool(tool.name, { description: tool.description, inputSchema: tool.inputSchema }, (args: any) =>
    tool.handler(args),
  );
}
await server.connect(new StdioServerTransport());
