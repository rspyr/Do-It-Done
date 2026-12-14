import crypto from "node:crypto";
import { createRemoteJWKSet, jwtVerify } from "jose";

const appleKeys = createRemoteJWKSet(new URL("https://appleid.apple.com/auth/keys"), {
  timeoutDuration: 5000, cooldownDuration: 60_000, cacheMaxAge: 6 * 3600_000
});
const hex = /^[a-f0-9]{64}$/;
const bytes = value => Buffer.from(value, "hex");
const mac = (key, value) => crypto.createHmac("sha256", key).update(value).digest();
const hash = value => crypto.createHash("sha256").update(value).digest("hex");

function secret() {
  const value = process.env.DOIT_SYNC_ACCOUNT_SECRET;
  if (typeof value !== "string" || !hex.test(value)) return null;
  return bytes(value);
}

// The device proves possession of the nonce used for this Apple request. Only the
// subject from a signed token may select an account. Never use an email or request ID.
export async function issueDeviceKey({ identityToken, nonce } = {}, keys = appleKeys) {
  const root = secret();
  if (!root || typeof identityToken !== "string" || identityToken.length > 8192 ||
      typeof nonce !== "string" || !hex.test(nonce)) throw new Error("Invalid credentials");
  const { payload } = await jwtVerify(identityToken, keys, {
    issuer: "https://appleid.apple.com",
    audience: "com.aaronmakhoffman.doitdone",
    algorithms: ["RS256"],
    requiredClaims: ["exp", "iat", "sub", "nonce"],
    maxTokenAge: "5m",
    clockTolerance: 5
  });
  if (typeof payload.sub !== "string" || !payload.sub || payload.sub.length > 256 ||
      payload.nonce !== hash(nonce)) throw new Error("Invalid credentials");
  const key = mac(root, "do-it-done.account.v1/" + payload.sub);
  const access = mac(key, "do-it-done.device-auth.v1").toString("hex");
  const proof = mac(root, "do-it-done.session.v1/" + access).toString("hex");
  return { key: "did2." + key.toString("base64") + "." + proof, account: hash(payload.sub) };
}

// Reject unauthenticated reads and writes before any database call. The Apple
// account space and a private installation provisioned out of band are disjoint.
export function authorizedWorkspace(header) {
  if (typeof header !== "string" || !header.startsWith("Bearer ")) return null;
  const value = header.slice(7);
  const personal = process.env.DOIT_SYNC_BEARER;
  if (hex.test(value) && personal && hex.test(personal) && crypto.timingSafeEqual(bytes(value), bytes(personal))) {
    return "private-" + hash(value);
  }
  const parts = value.split(".");
  if (parts.length !== 2 || !parts.every(item => hex.test(item))) return null;
  const [access, proof] = parts;
  const root = secret();
  if (!root || !crypto.timingSafeEqual(mac(root, "do-it-done.session.v1/" + access), bytes(proof))) return null;
  return "apple-" + hash(access);
}
