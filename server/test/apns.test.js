import assert from "node:assert/strict";
import { generateKeyPairSync, verify } from "node:crypto";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { createApns } from "../src/apns.js";

const keys = generateKeyPairSync("ec", { namedCurve: "P-256" });

function setUp(answer) {
  const seen = [];
  let saved;
  const clock = { now: Date.parse("2026-12-23T12:00:00Z") };
  const create = () =>
    createApns({
      key: keys.privateKey.export({ type: "pkcs8", format: "pem" }),
      keyId: "KEY",
      teamId: "TEAM",
      topic: "net.reuteras.roughlythere",
      cache: {
        get: async () => saved,
        set: async (value) => {
          saved = value;
        },
      },
      now: () => clock.now,
      fetch: async (url, options) => {
        seen.push({ url, ...options });
        const [status, reason] = answer(url);
        return new Response(reason ? JSON.stringify({ reason }) : "", {
          status,
        });
      },
    });
  return { create, seen, clock };
}

test("Apple gets a valid token and a message without private details", async () => {
  const { create, seen } = setUp(() => [200]);
  assert.deepEqual(
    await create().push({
      token: "beef",
      env: "sandbox",
      kind: "check",
      checkId: "c1",
    }),
    { ok: true },
  );
  assert.equal(seen[0].url, "https://api.sandbox.push.apple.com/3/device/beef");
  assert.equal(seen[0].headers["apns-topic"], "net.reuteras.roughlythere");
  assert.equal(seen[0].headers["apns-push-type"], "alert");
  const [head, claims, signature] = seen[0].headers.authorization
    .slice("bearer ".length)
    .split(".");
  assert.ok(
    verify(
      "sha256",
      Buffer.from(`${head}.${claims}`),
      { key: keys.publicKey, dsaEncoding: "ieee-p1363" },
      Buffer.from(signature, "base64url"),
    ),
  );
  const body = JSON.parse(seen[0].body);
  assert.deepEqual(
    [body.checkId, body.aps.category, body.aps["content-available"]],
    ["c1", "CHECK", 1],
  );
});

test("a location push has its own type and topic, and says nothing", async () => {
  const { create, seen } = setUp(() => [200]);
  await create().push({
    token: "beef",
    env: "sandbox",
    kind: "locate",
    checkId: "c1",
  });
  const { headers, body } = seen[0];
  assert.equal(headers["apns-push-type"], "location");
  assert.equal(
    headers["apns-topic"],
    "net.reuteras.roughlythere.location-query",
  );
  assert.deepEqual(JSON.parse(body), { aps: {}, checkId: "c1" });
});

test("a request for the exact position starts nothing in the background", async () => {
  const { create, seen } = setUp(() => [200]);
  await create().push({ token: "beef", env: "sandbox", kind: "exact" });
  const { aps } = JSON.parse(seen[0].body);
  assert.deepEqual(
    [aps.category, aps["content-available"]],
    ["EXACT", undefined],
  );
});

test("the phone can take the sound from what a partner asks", async () => {
  const { create, seen } = setUp(() => [200]);
  const apns = create();
  for (const kind of ["check", "exact"])
    await apns.push({ token: "beef", env: "sandbox", kind });
  for (const { body } of seen) {
    const { aps } = JSON.parse(body);
    assert.deepEqual([aps.sound, aps["mutable-content"]], ["default", 1]);
  }
});

test("only what a partner asks replaces the app's own notification", async () => {
  const { create, seen } = setUp(() => [200]);
  const apns = create();
  for (const kind of ["check", "exact", "answer", "locate"])
    await apns.push({ token: "beef", env: "sandbox", kind, checkId: "c1" });
  assert.deepEqual(
    seen.map(({ headers }) => headers["apns-collapse-id"]),
    ["c1", "c1", undefined, undefined],
  );
});

test("a check is announced also to a phone that was offline for long", async () => {
  const { create, seen, clock } = setUp(() => [200]);
  const apns = create();
  for (const kind of ["check", "exact", "locate", "answer"])
    await apns.push({ token: "beef", env: "sandbox", kind });
  const minutes = seen.map(
    ({ headers }) => (headers["apns-expiration"] - clock.now / 1000) / 60,
  );
  assert.deepEqual(minutes, [30 * 24 * 60, 30 * 24 * 60, 15, 15]);
});

test("the phone has every notification in both languages", async () => {
  const { create, seen } = setUp(() => [200]);
  const apns = create();
  for (const kind of ["check", "exact", "answer", "joined", "approved"])
    await apns.push({ token: "beef", env: "sandbox", kind });
  const names = seen.flatMap(({ body }) =>
    Object.values(JSON.parse(body).aps.alert),
  );
  assert.equal(names.length, 10);
  for (const language of ["en", "sv"]) {
    const file = `../../ios/App/${language}.lproj/Localizable.strings`;
    const texts = readFileSync(new URL(file, import.meta.url), "utf8");
    for (const name of names)
      assert.ok(texts.includes(`\n"${name}" = "`), name);
  }
});

test("the token is reused after a restart, but not when old", async () => {
  const { create, seen, clock } = setUp(() => [200]);
  const message = {
    token: "beef",
    env: "production",
    kind: "answer",
    checkId: "c1",
  };
  await create().push(message);
  clock.now += 30 * 60 * 1000;
  await create().push(message);
  clock.now += 30 * 60 * 1000;
  await create().push(message);
  const [a, b, c] = seen.map((request) => request.headers.authorization);
  assert.equal(a, b);
  assert.notEqual(b, c);
});

test("dead devices are told apart from real errors", async () => {
  const message = {
    token: "beef",
    env: "production",
    kind: "check",
    checkId: "c1",
  };
  assert.deepEqual(
    await setUp(() => [410, "Unregistered"])
      .create()
      .push(message),
    { unregistered: true },
  );
  await assert.rejects(
    setUp(() => [403, "InvalidProviderToken"])
      .create()
      .push(message),
    /403 InvalidProviderToken/,
  );
});

test("the push check tells whether the key works", async () => {
  const { create } = setUp((url) =>
    url.includes("sandbox")
      ? [400, "BadDeviceToken"]
      : [403, "InvalidProviderToken"],
  );
  assert.deepEqual(await create().check(), {
    sandbox: "ok",
    production: "403 InvalidProviderToken",
  });
});
