import { authorizedWorkspace, issueDeviceKey } from "./device-accounts.mjs";
import crypto from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

// Separate from the automation endpoints. Only the encrypted snapshot goes here.
const connection = process.env.DATABASE_URL || process.env.POSTGRES_URL || process.env.NEON_DATABASE_URL;
const directory = process.env.DOIT_DATA_DIR || fileURLToPath(new URL("../data", import.meta.url));
const fileFor = owner => path.join(directory, "device-sync-" + owner + ".json");
const maximum = 3_800_000;
let setup;
let writer = Promise.resolve();

async function database() {
  if (!setup) {
    setup = (async () => {
      const { neon } = await import("@neondatabase/serverless");
      const sql = neon(connection);
      await sql.query("create table if not exists do_it_device_sync (owner_id text primary key, revision integer not null, sealed text not null, updated_at timestamptz not null default now())");
      return sql;
    })().catch(error => { setup = undefined; throw error; });
  }
  return setup;
}

async function fileSnapshot(owner) {
  const target = fileFor(owner);
  try { return JSON.parse(await fs.readFile(target, "utf8")); }
  catch (error) {
    if (error.code === "ENOENT") return { revision: 0 };
    throw error;
  }
}

async function read(owner, known) {
  if (!connection) {
    if (process.env.VERCEL) throw new Error("Persistent storage required");
    const snapshot = await fileSnapshot(owner);
    return snapshot.revision === known ? { revision: known } : snapshot;
  }
  const sql = await database();
  const rows = await sql.query(
    'select revision, case when revision <> $2 then sealed end as sealed from do_it_device_sync where owner_id = $1',
    [owner, known]
  );
  if (!rows.length) return { revision: 0 };
  return rows[0].revision === known ? { revision: known } : rows[0];
}

async function compareAndSwap(owner, revision, sealed) {
  if (connection) {
    const sql = await database();
    const rows = revision === 0
      ? await sql.query("insert into do_it_device_sync (owner_id, revision, sealed) values ($1,1,$2) on conflict (owner_id) do nothing returning revision", [owner, sealed])
      : await sql.query("update do_it_device_sync set sealed=$2, revision=revision+1, updated_at=now() where owner_id=$1 and revision=$3 returning revision", [owner, sealed, revision]);
    return rows[0] || null;
  }
  if (process.env.VERCEL) throw new Error("Persistent storage required");
  // The local server runs in a single process. Serialize the read / compare / rename operation.
  const save = writer.then(async () => {
    if ((await fileSnapshot(owner)).revision !== revision) return null;
    await fs.mkdir(directory, { recursive: true });
    const target = fileFor(owner);
    const temporary = target + "." + crypto.randomUUID();
    try {
      await fs.writeFile(temporary, JSON.stringify({ revision: revision + 1, sealed }), { flag: "wx", mode: 0o600 });
      await fs.rename(temporary, target);
    } finally {
      await fs.rm(temporary, { force: true });
    }
    return { revision: revision + 1 };
  });
  writer = save.catch(() => {});
  return save;
}

async function parse(request, limit = maximum + 1024) {
  if (request.body && typeof request.body === "object" && !Buffer.isBuffer(request.body)) return request.body;
  if (request.body) return JSON.parse(String(request.body));
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > limit) return null;
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString("utf8"));
}

export async function handleDeviceSync(request, response, pathname) {
  function send(status, body) {
    response.statusCode = status;
    response.setHeader("Cache-Control", "private, no-store");
    response.setHeader("Content-Type", "application/json");
    response.end(JSON.stringify(body));
  }
  if (pathname === "/v1/device-session") {
    if (request.method !== "POST") return send(405, { error: "Method not allowed" });
    if (!/^application\/json\b/i.test(request.headers["content-type"] || "")) return send(415, { error: "Expected JSON" });
    if (Number(request.headers["content-length"] || 0) > 12_288) return send(413, { error: "Too large" });
    try {
      const account = await issueDeviceKey(await parse(request, 12_288));
      return send(200, account);
    } catch { return send(401, { error: "Verify your Apple account" }); }
  }
  const owner = authorizedWorkspace(request.headers.authorization);
  if (!owner) return send(401, { error: "Pairing required" });
  try {
    if (request.method === "GET") {
      const hint = request.headers["x-do-it-revision"];
      const known = /^[1-9]\d{0,9}$/.test(hint || "") && Number(hint) <= 2_000_000_000 ? Number(hint) : -1;
      return send(200, await read(owner, known));
    }
    if (request.method !== "PUT") return send(405, { error: "Method not allowed" });
    if (!/^application\/json\b/i.test(request.headers["content-type"] || "")) return send(415, { error: "Expected JSON" });
    if (Number(request.headers["content-length"] || 0) > maximum + 1024) return send(413, { error: "Too large" });
    const body = await parse(request);
    if (body === null || body?.sealed?.length > maximum) return send(413, { error: "Too large" });
    const { revision, sealed } = body;
    if (!Number.isSafeInteger(revision) || revision < 0 || revision >= 2_000_000_000 ||
        typeof sealed !== "string" || sealed.length < 40 || sealed.length % 4 || !/^[A-Za-z0-9+/]+={0,2}$/.test(sealed)) {
      return send(400, { error: "Invalid envelope" });
    }
    const value = await compareAndSwap(owner, revision, sealed);
    return value ? send(200, value) : send(409, { error: "Refresh and retry" });
  } catch (error) {
    return send(error instanceof SyntaxError ? 400 : 503, { error: "Could not complete sync" });
  }
}
