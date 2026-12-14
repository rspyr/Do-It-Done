import assert from "node:assert/strict";
import { createHash, createHmac, randomBytes } from "node:crypto";
import { generateKeyPair, SignJWT } from "jose";
import { test } from "node:test";
import { authorizedWorkspace, issueDeviceKey } from "../lib/device-accounts.mjs";

const digest = value => createHash("sha256").update(value).digest("hex");

test("Only a fresh Apple assertion for this app can establish the same user's device session", async () => {
  process.env.DOIT_SYNC_ACCOUNT_SECRET = randomBytes(32).toString("hex");
  const { publicKey, privateKey } = await generateKeyPair("RS256");
  const other = await generateKeyPair("RS256");
  const nonce = randomBytes(32).toString("hex");
  const now = Math.trunc(Date.now() / 1000);
  const mint = async (claims = {}, signingKey = privateKey) => {
    const payload = { nonce: digest(nonce), aud: "com.aaronmakhoffman.doitdone",
      iss: "https://appleid.apple.com", sub: "synthetic-user-1", iat: now, exp: now + 300, ...claims };
    const identityToken = await new SignJWT(payload).setProtectedHeader({ alg: "RS256" }).sign(signingKey);
    return { nonce, identityToken };
  };
  const credentials = await mint();
  const first = await issueDeviceKey(credentials, publicKey);
  const again = await issueDeviceKey(await mint({ email: "different@example.invalid" }), publicKey);
  assert.deepEqual(first, again);
  const second = await issueDeviceKey(await mint({ sub: "synthetic-user-2" }), publicKey);
  assert.notEqual(first.key, second.key);
  assert.equal(first.account, digest("synthetic-user-1"));
  const auth = value => {
    const [, encoded, proof] = value.key.split(".");
    const bearer = createHmac("sha256", Buffer.from(encoded, "base64")).update("do-it-done.device-auth.v1").digest("hex");
    return "Bearer " + bearer + "." + proof;
  };
  const a = auth(first), b = auth(second);
  assert.match(authorizedWorkspace(a), /^apple-[0-9a-f]{64}$/);
  assert.notEqual(authorizedWorkspace(a), authorizedWorkspace(b));
  assert.equal(authorizedWorkspace(a.split(".")[0] + "." + b.split(".")[1]), null);
  assert.equal(authorizedWorkspace(a + "x"), null);
  assert.equal(authorizedWorkspace("Bearer " + first.key), null);
  for (const bad of [{ aud: "another.app" }, { iss: "https://example.invalid" }, { sub: "" },
                     { nonce: "wrong" }, { iat: now - 3600 }, { exp: now - 100 }]) {
    await assert.rejects(issueDeviceKey(await mint(bad), publicKey));
  }
  await assert.rejects(issueDeviceKey(await mint({}, other.privateKey), publicKey));
  await assert.rejects(issueDeviceKey({ ...credentials, nonce: randomBytes(32).toString("hex") }, publicKey));
  delete process.env.DOIT_SYNC_ACCOUNT_SECRET;
  await assert.rejects(issueDeviceKey(credentials, publicKey));
  assert.equal(authorizedWorkspace(a), null);
});
