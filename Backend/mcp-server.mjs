import readline from "node:readline";
import { handleMCPEnvelope } from "./lib/mcp-tools.mjs";

const input = readline.createInterface({
  input: process.stdin,
  crlfDelay: Infinity
});

input.on("line", async (line) => {
  if (!line.trim()) return;

  let message;
  try {
    message = JSON.parse(line);
  } catch {
    return respond({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "Parse error." } });
  }

  const envelope = await handleMCPEnvelope(message);
  if (envelope) {
    respond(envelope);
  }
});

function respond(payload) {
  process.stdout.write(`${JSON.stringify(payload)}\n`);
}
