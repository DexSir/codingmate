// Starts the real MCP server over stdio and lists its tools.
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";

const here = path.dirname(fileURLToPath(import.meta.url));
const transport = new StdioClientTransport({ command: process.execPath, args: [path.join(here, "..", "src", "index.ts")] });
const client = new Client({ name: "codingmate-smoke", version: "0.0.0" });
await client.connect(transport);
const { tools } = await client.listTools();
console.log(tools.map((t) => t.name).join(", "));
const status = await client.callTool({ name: "status", arguments: {} });
console.log("status ->", JSON.stringify(status.content));
await client.close();
