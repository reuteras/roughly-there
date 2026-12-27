// The whole server in Cloudflare's own runtime, with an empty database.
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import { unstable_startWorker as startWorker } from "wrangler";

const publicKey = Buffer.alloc(32, 7).toString("base64");
const folder = mkdtempSync(join(tmpdir(), "roughlythere-"));
let worker;

before(async () => {
  worker = await startWorker({
    config: new URL("../wrangler.jsonc", import.meta.url).pathname,
    dev: {
      persist: folder,
      server: { port: 0 },
      inspector: false,
      logLevel: "error",
      watch: false,
    },
  });
  await worker.ready;
});
after(async () => {
  await worker?.dispose();
  rmSync(folder, { recursive: true, force: true });
});

async function call(method, path, { token, body } = {}) {
  const response = await worker.fetch(`http://localhost${path}`, {
    method,
    headers: token ? { authorization: `Bearer ${token}` } : {},
    body:
      typeof body === "string" || body === undefined
        ? body
        : JSON.stringify(body),
  });
  return { status: response.status, body: await response.json() };
}

const register = async () =>
  (await call("POST", "/v1/register", { body: { publicKey } })).body;

const approve = (inviter, joiner) =>
  call("POST", "/v1/pair/approve", {
    token: inviter.token,
    body: { partnerId: joiner.userId },
  });

test("a whole check, and leaving", async () => {
  const [a, b] = [await register(), await register()];
  const invite = (
    await call("POST", "/v1/invites", {
      token: a.token,
      body: { timeZone: "Europe/Stockholm" },
    })
  ).body;
  const pair = await call("POST", `/v1/invites/${invite.inviteId}/accept`, {
    token: b.token,
  });
  assert.equal(pair.body.partnerId, a.userId);
  assert.equal(
    (await call("POST", "/v1/checks", { token: b.token })).body.error,
    "not_paired",
  );
  await approve(a, b);
  await call("PUT", "/v1/pair/limit", {
    token: b.token,
    body: { dailyMax: 1 },
  });

  const check = (await call("POST", "/v1/checks", { token: a.token })).body;
  assert.equal(
    (
      await call("POST", `/v1/checks/${check.id}/answer`, {
        token: b.token,
        body: { answer: "AAAA" },
      })
    ).status,
    200,
  );
  const list = (await call("GET", "/v1/checks", { token: a.token })).body
    .checks;
  assert.deepEqual([list[0].direction, list[0].answer], ["outgoing", "AAAA"]);
  assert.equal(
    (await call("POST", "/v1/checks", { token: a.token })).body.error,
    "daily_limit",
  );

  assert.equal(
    (await call("DELETE", "/v1/me", { token: b.token })).status,
    200,
  );
  assert.equal((await call("GET", "/v1/pair", { token: b.token })).status, 401);
  assert.equal(
    (await call("GET", "/v1/pair", { token: a.token })).body.paired,
    false,
  );
  assert.deepEqual(
    (await call("GET", "/v1/checks", { token: a.token })).body.checks,
    [],
  );
});

test("a request for the exact position", async () => {
  const [a, b] = [await register(), await register()];
  const { inviteId } = (
    await call("POST", "/v1/invites", {
      token: a.token,
      body: { timeZone: "UTC" },
    })
  ).body;
  await call("POST", `/v1/invites/${inviteId}/accept`, { token: b.token });
  await approve(a, b);
  const ask = () =>
    call("POST", "/v1/checks", { token: a.token, body: { kind: "exact" } });
  assert.equal((await ask()).body.error, "partner_app_old");
  const allowed = await call("PUT", "/v1/exact-requests", {
    token: b.token,
    body: { allowed: true },
  });
  assert.equal(allowed.status, 200);
  assert.equal((await ask()).body.kind, "exact");
  const [seen] = (await call("GET", "/v1/checks", { token: b.token })).body
    .checks;
  assert.deepEqual([seen.kind, seen.direction], ["exact", "incoming"]);
});

test("ten checks at once still respect the limit", async () => {
  const [a, b] = [await register(), await register()];
  const invite = (
    await call("POST", "/v1/invites", {
      token: a.token,
      body: { timeZone: "UTC" },
    })
  ).body;
  await call("POST", `/v1/invites/${invite.inviteId}/accept`, {
    token: b.token,
  });
  await approve(a, b);
  const results = await Promise.all(
    Array.from({ length: 10 }, () =>
      call("POST", "/v1/checks", { token: a.token }),
    ),
  );
  assert.equal(results.filter(({ status }) => status === 200).length, 1);
});

test("bad requests are refused", async () => {
  assert.deepEqual((await call("GET", "/health")).body, {
    ok: true,
    push: false,
  });
  assert.equal((await call("GET", "/push-check")).body.error, "push_off");
  assert.equal((await call("GET", "/v1/pair")).status, 401);
  assert.equal(
    (await call("POST", "/v1/register", { body: "{nope" })).status,
    400,
  );
  assert.equal(
    (await call("POST", "/v1/register", { body: "x".repeat(20_000) })).status,
    413,
  );
  const { token } = await register();
  assert.equal(
    (await call("DELETE", "/v1/status?revision=x", { token })).status,
    400,
  );
  assert.equal(
    (await call("DELETE", "/v1/status?revision=2", { token })).status,
    200,
  );
  assert.equal((await call("GET", "/v1/nothing", { token })).status, 404);
  assert.equal(
    (await call("POST", "/v1/checks", { token })).body.error,
    "not_paired",
  );
});

test("one address cannot register without end", async () => {
  let status;
  for (let i = 0; i < 25 && status !== 429; i += 1)
    ({ status } = await call("POST", "/v1/register", { body: { publicKey } }));
  assert.equal(status, 429);
});

// Last, since the tests all come from the same address.
test("a flood without a token is stopped", async () => {
  const seen = new Set();
  for (let i = 0; i < 14 && !seen.has(429); i += 1) {
    const flood = Array.from({ length: 50 }, () => call("GET", "/v1/pair"));
    for (const { status } of await Promise.all(flood)) seen.add(status);
  }
  assert.deepEqual([...seen], [401, 429]);
});
