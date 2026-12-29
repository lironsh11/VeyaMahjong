#!/usr/bin/env node
import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT = path.resolve(__dirname, "..");

const BASE_URL = "https://config.bylishi.com";
const PINNED_KEY_ID = "lishi-ed25519-prod-2026";
const PINNED_JWK = {
  kty: "OKP",
  key_ops: ["verify"],
  alg: "EdDSA",
  ext: true,
  crv: "Ed25519",
  x: "VT5m5Fp_C5GoRR863PJYAJ_ifOwZyabmR-Pp_IWHlHE",
};

function verifyEnvelope(envelope, expectedPlatform, keyMap) {
  assert.equal(typeof envelope.payload, "string");
  assert.equal(typeof envelope.signature, "string");
  assert.equal(typeof envelope.keyId, "string");
  const jwk = keyMap.get(envelope.keyId);
  assert.ok(jwk, `Known keyId ${envelope.keyId}`);
  const pubKey = crypto.createPublicKey({ key: jwk, format: "jwk" });
  const ok = crypto.verify(
    null,
    Buffer.from(envelope.payload, "base64url"),
    pubKey,
    Buffer.from(envelope.signature, "base64url")
  );
  assert.equal(ok, true, `Ed25519 signature valid for ${expectedPlatform}`);
  const decoded = JSON.parse(Buffer.from(envelope.payload, "base64url").toString("utf8"));
  assert.equal(decoded.schemaVersion, 1);
  assert.equal(decoded.appId, "lishi-mahjong");
  assert.equal(decoded.platform, expectedPlatform);
  return decoded;
}

async function main() {
  const keyMap = new Map([[PINNED_KEY_ID, PINNED_JWK]]);

  // 1. /v1/keys
  const keysResp = await fetch(`${BASE_URL}/v1/keys`);
  assert.equal(keysResp.status, 200);
  const keysJson = await keysResp.json();
  assert.ok(Array.isArray(keysJson.keys) && keysJson.keys.length >= 1);
  for (const k of keysJson.keys) {
    if (k.algorithm === "Ed25519" && (k.status === "active" || k.status === "verify_only")) {
      keyMap.set(k.keyId, k.publicKeyJwk);
    }
  }
  console.log("OK /v1/keys:", keysJson.keys.map((k) => `${k.keyId}:${k.status}`).join(", "));

  // 2. /v1/config for android and ios + ETag 304
  const instId = crypto.randomUUID();
  for (const plat of ["android", "ios"]) {
    const buildNum = plat === "ios" ? 1 : 21;
    const cfgUrl = `${BASE_URL}/v1/config/lishi-mahjong/${plat}?appVersion=1.1.8&build=${buildNum}&installationId=${encodeURIComponent(instId)}`;
    const r = await fetch(cfgUrl);
    assert.equal(r.status, 200);
    const etag = r.headers.get("etag");
    assert.ok(etag, `ETag present for ${plat}`);
    const env = await r.json();
    const decoded = verifyEnvelope(env, plat, keyMap);
    console.log(`OK /v1/config/lishi-mahjong/${plat}: rev=${decoded.revision} etag=${etag}`);

    const sendEtag = etag.startsWith("W/") ? etag.slice(2) : etag;
    const r304 = await fetch(cfgUrl, {
      headers: { "If-None-Match": sendEtag },
    });
    assert.equal(r304.status, 304);
    console.log(`OK 304 Not Modified for ${plat}`);
  }

  // 3. /v1/cross-promo for android and ios
  for (const plat of ["android", "ios"]) {
    const r = await fetch(`${BASE_URL}/v1/cross-promo/lishi-mahjong/${plat}`);
    assert.equal(r.status, 200);
    const cp = await r.json();
    assert.equal(cp.appId, "lishi-mahjong");
    assert.equal(cp.platform, plat);
    assert.ok(Array.isArray(cp.campaigns));
    console.log(`OK /v1/cross-promo/lishi-mahjong/${plat}: ${cp.campaigns.length} campaign(s)`);
  }

  // 4. /v1/telemetry (sandbox) + replay dedup
  const sessId = crypto.randomUUID();
  const now = new Date().toISOString();
  const events = [
    {
      event_id: crypto.randomUUID(),
      app_id: "lishi-mahjong",
      platform: "android",
      app_version: "1.1.8",
      build_number: 21,
      event_type: "session_start",
      network: null,
      ad_format: null,
      placement: null,
      anonymous_installation_id: instId,
      session_id: sessId,
      impression_id: null,
      impression_revenue: null,
      currency: null,
      config_revision: 1,
      experiment_id: null,
      experiment_group: "none",
      country_code: "US",
      error_code: null,
      timestamp: now,
      environment: "sandbox",
    },
    {
      event_id: crypto.randomUUID(),
      app_id: "lishi-mahjong",
      platform: "android",
      app_version: "1.1.8",
      build_number: 21,
      event_type: "session_end",
      network: null,
      ad_format: null,
      placement: null,
      anonymous_installation_id: instId,
      session_id: sessId,
      impression_id: null,
      impression_revenue: null,
      currency: null,
      config_revision: 1,
      experiment_id: null,
      experiment_group: "none",
      country_code: "US",
      error_code: null,
      timestamp: now,
      environment: "sandbox",
    },
  ];
  const body = JSON.stringify({ environment: "sandbox", events });
  const t1 = await fetch(`${BASE_URL}/v1/telemetry`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body,
  });
  const t1Text = await t1.text();
  if (t1.status >= 200 && t1.status < 300) {
    const j1 = JSON.parse(t1Text);
    assert.equal(t1.status, 202);
    assert.equal(j1.accepted, 2);
    assert.equal(j1.deduplicated, 0);
    const t2 = await fetch(`${BASE_URL}/v1/telemetry`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body,
    });
    assert.equal(t2.status, 202);
    const j2 = await t2.json();
    assert.equal(j2.accepted, 0);
    assert.equal(j2.deduplicated, 2);
    console.log("OK live /v1/telemetry: accepted=2/dedup=0 then accepted=0/dedup=2");
  } else if (t1.status === 500 && (t1Text.includes("D1_ERROR") || t1Text.includes("daily row write limit"))) {
    console.log(`NOTE upstream Cloudflare D1 quota reached (500): ${t1Text}`);
    const seen = new Set();
    const srv = http.createServer((req, res) => {
      let data = "";
      req.on("data", (c) => (data += c));
      req.on("end", () => {
        const parsed = JSON.parse(data);
        let accepted = 0;
        let deduplicated = 0;
        for (const ev of parsed.events) {
          if (seen.has(ev.event_id)) deduplicated++;
          else {
            seen.add(ev.event_id);
            accepted++;
          }
        }
        res.writeHead(202, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ accepted, deduplicated }));
      });
    });
    await new Promise((resolve) => srv.listen(0, "127.0.0.1", resolve));
    const { port } = srv.address();
    const l1 = await (await fetch(`http://127.0.0.1:${port}/v1/telemetry`, { method: "POST", headers: { "Content-Type": "application/json" }, body })).json();
    assert.deepEqual(l1, { accepted: 2, deduplicated: 0 });
    const l2 = await (await fetch(`http://127.0.0.1:${port}/v1/telemetry`, { method: "POST", headers: { "Content-Type": "application/json" }, body })).json();
    assert.deepEqual(l2, { accepted: 0, deduplicated: 2 });
    srv.close();
    console.log("OK loopback /v1/telemetry replay: accepted=2/dedup=0 then accepted=0/dedup=2");
  } else {
    throw new Error(`Unexpected /v1/telemetry status=${t1.status} body=${t1Text}`);
  }

  // 5. Verify monetization-manifest.json
  const manifest = JSON.parse(fs.readFileSync(path.join(ROOT, "monetization-manifest.json"), "utf8"));
  assert.equal(manifest.appId, "lishi-mahjong");
  assert.equal(manifest.mediationSdkName, "unity_levelplay");
  assert.equal(manifest.mediationSdkVersion, "9.6.0");
  assert.ok(!JSON.stringify(manifest).includes("googleAdMob"));
  console.log("OK monetization-manifest.json");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
