import assert from "node:assert/strict";
import { createHmac, randomBytes } from "node:crypto";
import { mkdtemp, readdir, rm } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";

test("Vercel route isolates pairing, only accepts encrypted envelopes and rejects stale writes", async t => {
  // Always run against a fresh directory, even inside a developer's production shell.
  for (const key of ["DATABASE_URL", "NEON_DATABASE_URL", "POSTGRES_URL", "VERCEL"]) delete process.env[key];
  const dir = await mkdtemp(join(tmpdir(), "do-it-sync-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  process.env.DOIT_DATA_DIR = dir;
  const automation = process.env.DOIT_API_TOKEN = randomBytes(32).toString("hex");
  const credential = process.env.DOIT_SYNC_BEARER = randomBytes(32).toString("hex");
  const { default: route } = await import("../api/[...route].mjs");
  const server = createServer(route);
  await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const base = "http://127.0.0.1:" + server.address().port;
  const headers = { Authorization: "Bearer " + credential, "Content-Type": "application/json" };
  const path = "/api/v1/device-sync";
  const read = (extra = {}) => fetch(base + path, { headers: { ...headers, ...extra } });
  const put = (body, extra) => fetch(base + path, {
    method: "PUT", headers: { ...headers, ...extra }, body: typeof body === "string" ? body : JSON.stringify(body)
  });
  const sealed = randomBytes(80).toString("base64");
  assert.equal((await fetch(base + "/v1/health")).status, 200);
  assert.equal((await fetch(base + path)).status, 401);
  assert.equal((await read({ Authorization: "Bearer " + automation })).status, 401);
  assert.equal((await fetch(base + "/v1/reminders", { headers })).status, 401);
  delete process.env.DOIT_SYNC_BEARER;
  assert.equal((await read()).status, 401);
  process.env.DOIT_SYNC_BEARER = credential;
  assert.equal((await put("{}", { "Content-Type": "text/plain" })).status, 415);
  assert.equal((await put("{")).status, 400);
  assert.equal((await put({ revision: -1, sealed })).status, 400);
  assert.equal((await put({ revision: 1.1, sealed })).status, 400);
  assert.equal((await put({ revision: 0, sealed: "plain text" })).status, 400);
  assert.equal((await put({ revision: 0, sealed: "a".repeat(3_801_200) })).status, 413);
  assert.equal((await put({ revision: 1, sealed })).status, 409);
  assert.deepEqual(await readdir(dir), []);
  const first = await read();
  assert.equal(first.headers.get("cache-control"), "private, no-store");
  assert.deepEqual(await first.json(), { revision: 0 });
  const concurrent = await Promise.all(Array.from({ length: 6 }, () => put({ revision: 0, sealed })));
  assert.deepEqual(concurrent.map(r => r.status).sort(), [200, 409, 409, 409, 409, 409]);
  assert.deepEqual(await (await read()).json(), { revision: 1, sealed });
  assert.deepEqual(await (await read({ "X-Do-It-Revision": "1" })).json(), { revision: 1 });
  assert.deepEqual(await (await read({ "X-Do-It-Revision": "9000000000" })).json(), { revision: 1, sealed });
  const replacement = randomBytes(40).toString("base64");
  assert.deepEqual(await (await put({ revision: 1, sealed: replacement })).json(), { revision: 2 });
  assert.equal((await put({ revision: 1, sealed })).status, 409);
  assert.deepEqual(await (await read()).json(), { revision: 2, sealed: replacement });
  assert.match((await readdir(dir)).join(","), /^device-sync-private-[0-9a-f]{64}\.json$/);
  const root = process.env.DOIT_SYNC_ACCOUNT_SECRET = randomBytes(32).toString("hex");
  function account() {
    const access = randomBytes(32).toString("hex");
    const proof = createHmac("sha256", Buffer.from(root, "hex")).update("do-it-done.session.v1/" + access).digest("hex");
    return { Authorization: "Bearer " + access + "." + proof };
  }
  const phone = account(), tablet = account();
  assert.deepEqual(await (await read(phone)).json(), { revision: 0 });
  assert.deepEqual(await (await put({ revision: 0, sealed }, phone)).json(), { revision: 1 });
  assert.deepEqual(await (await read(tablet)).json(), { revision: 0 });
  assert.deepEqual(await (await read(phone)).json(), { revision: 1, sealed });
  assert.deepEqual(await (await read()).json(), { revision: 2, sealed: replacement });
  assert.equal((await fetch(base + "/api/v1/device-session", {
    method: "POST", headers, body: JSON.stringify({ account: "known-id" })
  })).status, 401);
  assert.equal((await fetch(base + "/api/v1/reminders", { headers: phone })).status, 401);
  process.env.VERCEL = "1";
  assert.equal((await read()).status, 503);
  assert.equal((await put({ revision: 2, sealed })).status, 503);
});
