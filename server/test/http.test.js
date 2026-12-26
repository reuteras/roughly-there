import assert from "node:assert/strict";
import { test } from "node:test";
import { createHandler, network } from "../src/http.js";
import { createService } from "../src/service.js";
import { openStore } from "./store.js";

const publicKey = Buffer.alloc(32, 7).toString("base64");

async function register(handle, address) {
  const response = await handle(
    new Request("https://server/v1/register", {
      method: "POST",
      headers: { "cf-connecting-ip": address },
      body: JSON.stringify({ publicKey }),
    }),
  );
  return { status: response.status, body: await response.json() };
}

test("addresses in one IPv6 network count as one", () => {
  assert.equal(network("192.0.2.1"), "192.0.2.1");
  assert.equal(network("::ffff:192.0.2.1"), "192.0.2.1");
  assert.equal(network("2001:db8::1"), "2001:db8:0:0");
  assert.equal(network("2001:0DB8:0:0:ffff:1:2:3"), "2001:db8:0:0");
  assert.equal(network("2001:db8:0:1::1"), "2001:db8:0:1");
  assert.equal(network(null), "unknown");
});

test("one network, and everyone together, can register only so many", async () => {
  const handle = createHandler(createService({ store: openStore() }), {
    registrationsPerHour: 2,
    allRegistrationsPerHour: 3,
  });
  const statuses = [];
  for (const address of [
    "2001:db8::1",
    "2001:db8::2",
    "2001:db8::3",
    "192.0.2.1",
    "192.0.2.2",
  ])
    statuses.push((await register(handle, address)).status);
  assert.deepEqual(statuses, [200, 200, 429, 200, 429]);
});

test("one account can only make so many requests a minute", async () => {
  const handle = createHandler(createService({ store: openStore() }), {
    requestsPerMinute: 2,
  });
  const [a, b] = [
    (await register(handle, "192.0.2.1")).body,
    (await register(handle, "192.0.2.1")).body,
  ];
  const statuses = [];
  for (const { token } of [a, a, a, b]) {
    const headers = { authorization: `Bearer ${token}` };
    const url = "https://server/v1/checks?before=x";
    statuses.push((await handle(new Request(url, { headers }))).status);
  }
  assert.deepEqual(statuses, [200, 200, 429, 200]);
});

test("the push check closes when a phone is connected", async () => {
  const service = createService({ store: openStore() });
  const handle = createHandler(service, {
    pushCheck: async () => ({ sandbox: "ok" }),
  });
  const pushCheck = async () =>
    (await handle(new Request("https://server/push-check"))).json();
  assert.deepEqual(await pushCheck(), { sandbox: "ok" });
  const { token } = (await register(handle, "192.0.2.1")).body;
  service.setDevice(service.authenticate(token), {
    apnsToken: "ab".repeat(32),
    environment: "sandbox",
  });
  assert.equal((await pushCheck()).error, "setup_done");
});

test("security.txt redirects to the site, if there is one", async () => {
  const service = createService({ store: openStore() });
  const url = "https://server/.well-known/security.txt";
  const securityTxt = "https://example.com/.well-known/security.txt";
  const handle = createHandler(service, { securityTxt });
  for (const method of ["GET", "HEAD"]) {
    const response = await handle(new Request(url, { method }));
    assert.equal(response.status, 301);
    assert.equal(response.headers.get("location"), securityTxt);
  }
  assert.equal(
    (await handle(new Request(url, { method: "POST" }))).status,
    401,
  );
  assert.equal((await createHandler(service)(new Request(url))).status, 401);
});
