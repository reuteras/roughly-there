import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import { beforeEach, test } from "node:test";
import {
  CHECK_TTL,
  createService,
  HISTORY_PAGE,
  HISTORY_TTL,
  INVITE_TTL,
  LIVE_GRACE,
  NEVER_PAIRED_TTL,
  UNUSED_TTL,
} from "../src/service.js";
import { openStore } from "./store.js";

const KEY = Buffer.alloc(32, 7).toString("base64");
const SECRET = Buffer.from("ciphertext").toString("base64");
const HOUR = 3_600_000;
const code = (expected) => (error) => error.code === expected;

const PHONE = "ab".repeat(32);
const LOCATION = "cd".repeat(32);

let clock, pushes, pushResult, service, anna, bo;

function newUser() {
  const { token } = service.register({ publicKey: KEY });
  // Read afresh on use, as each request does.
  return () => service.authenticate(token);
}

function pairUp() {
  const { inviteId } = service.createInvite(anna(), {
    timeZone: "Europe/Stockholm",
  });
  service.acceptInvite(bo(), inviteId);
  return service.approvePair(anna(), { partnerId: bo().id });
}

/** Lets Bo be notified, without which a stored status is never released. */
function connectPhone(more = {}) {
  service.setDevice(bo(), {
    apnsToken: PHONE,
    environment: "sandbox",
    ...more,
  });
}

const settled = () => new Promise(setImmediate);

/** Anna checks Bo, whose phone has left a status with the server. */
async function checkWithStatus() {
  pairUp();
  connectPhone();
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + HOUR });
  const { id } = service.createCheck(anna());
  await settled();
  return id;
}

beforeEach(() => {
  clock = Date.parse("2026-12-22T12:00:00Z");
  pushes = [];
  pushResult = { ok: true };
  service = createService({
    store: openStore(),
    now: () => clock,
    push: async (message) => {
      pushes.push(message);
      return typeof pushResult === "function"
        ? pushResult(message)
        : pushResult;
    },
  });
  anna = newUser();
  bo = newUser();
});

test("an invite works once, and not after it expires", () => {
  const { inviteId } = service.createInvite(anna(), {
    timeZone: "Europe/Stockholm",
  });
  clock += INVITE_TTL;
  assert.throws(
    () => service.acceptInvite(bo(), inviteId),
    code("invite_not_found"),
  );
  assert.equal(pairUp().paired, true);
  assert.throws(
    () => service.createInvite(anna(), { timeZone: "UTC" }),
    code("already_paired"),
  );
});

test("nobody can pair with themselves", () => {
  const { inviteId } = service.createInvite(anna(), { timeZone: "UTC" });
  assert.throws(
    () => service.acceptInvite(anna(), inviteId),
    code("bad_request"),
  );
});

test("the lower maximum applies to both, whoever set it", () => {
  pairUp();
  service.setDailyMax(anna(), { dailyMax: 10 });
  assert.equal(service.pairState(anna()).dailyLimit, 3);
  service.setDailyMax(bo(), { dailyMax: 1 });
  assert.equal(service.pairState(anna()).dailyLimit, 1);
  assert.equal(service.pairState(bo()).dailyLimit, 1);
});

test("checks run out, separately per person, and return at local midnight", () => {
  pairUp();
  service.setDailyMax(anna(), { dailyMax: 1 });
  const { id } = service.createCheck(anna());
  service.answerCheck(bo(), id, { answer: SECRET });
  assert.throws(() => service.createCheck(anna()), code("daily_limit"));
  assert.equal(service.pairState(bo()).remaining, 1);
  clock = Date.parse("2026-12-22T22:59:00Z");
  assert.throws(() => service.createCheck(anna()), code("daily_limit"));
  clock = Date.parse("2026-12-22T23:01:00Z"); // 00:01 in Stockholm
  assert.equal(service.createCheck(anna()).state, "pending");
});

test("every check notifies the person checked", async () => {
  pairUp();
  service.setDevice(bo(), {
    apnsToken: "ab".repeat(32),
    environment: "sandbox",
  });
  const { id } = service.createCheck(anna());
  await new Promise(setImmediate);
  assert.deepEqual(pushes, [
    { token: "ab".repeat(32), env: "sandbox", kind: "check", checkId: id },
  ]);
});

test("a check starts the location extension, but only after the notification", async () => {
  pairUp();
  connectPhone({ locationToken: LOCATION });
  const { id } = service.createCheck(anna());
  await settled();
  assert.deepEqual(pushes, [
    { token: PHONE, env: "sandbox", kind: "check", checkId: id },
    { token: LOCATION, env: "sandbox", kind: "locate", checkId: id },
  ]);
});

test("the location extension is not started when the notification fails", async () => {
  pairUp();
  connectPhone({ locationToken: LOCATION });
  pushResult = () => Promise.reject(new Error("Apple is away"));
  service.createCheck(anna());
  await settled();
  clock += CHECK_TTL;
  pushResult = { unregistered: true };
  service.createCheck(anna());
  await settled();
  assert.deepEqual(
    pushes.map(({ kind }) => kind),
    ["check", "check"],
  );
});

test("only a check starts the location extension", async () => {
  connectPhone({ locationToken: LOCATION });
  pairUp(); // tells Bo about the approval
  await settled();
  assert.deepEqual(
    pushes.map(({ kind }) => kind),
    ["approved"],
  );
});

test("a location address that stopped working is forgotten, and the other kept", async () => {
  pairUp();
  connectPhone({ locationToken: LOCATION });
  pushResult = ({ kind }) =>
    kind === "locate" ? { unregistered: true } : { ok: true };
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + HOUR });
  const { id } = service.createCheck(anna());
  await settled();
  assert.equal(bo().location_token, null);
  assert.equal(bo().apns_token, PHONE);
  clock += LIVE_GRACE;
  assert.equal(service.getCheck(anna(), id).source, "status");
});

test("the location address stays until the app takes it away", () => {
  connectPhone({ locationToken: LOCATION });
  connectPhone(); // an app from before location pushes
  assert.equal(bo().location_token, LOCATION);
  connectPhone({ locationToken: null });
  assert.equal(bo().location_token, null);
  for (const locationToken of ["nope", "", 7])
    assert.throws(() => connectPhone({ locationToken }), code("bad_request"));
});

test("nobody can take over the addresses of another phone", () => {
  connectPhone({ locationToken: LOCATION });
  service.setDevice(anna(), {
    apnsToken: PHONE,
    environment: "sandbox",
    locationToken: LOCATION,
  });
  assert.deepEqual([bo().apns_token, bo().location_token], [PHONE, LOCATION]);
});

test("the person checked can say why there is no answer yet", () => {
  pairUp();
  const { id } = service.createCheck(anna());
  assert.equal(service.getCheck(anna(), id).waiting, null);
  assert.throws(
    () => service.markWaiting(anna(), id, { reason: "no_position" }),
    code("check_not_found"),
  );
  assert.throws(
    () => service.markWaiting(bo(), id, { reason: "somewhere" }),
    code("bad_request"),
  );
  service.markWaiting(bo(), id, { reason: "no_position" });
  assert.equal(service.getCheck(anna(), id).waiting, "no_position");
  service.markWaiting(bo(), id, { reason: "by_hand" });
  assert.equal(service.getCheck(anna(), id).waiting, "by_hand");
  service.answerCheck(bo(), id, { answer: SECRET });
  assert.throws(
    () => service.markWaiting(bo(), id, { reason: "no_position" }),
    code("check_closed"),
  );
});

test("only the person checked can answer, and only once", () => {
  pairUp();
  const { id } = service.createCheck(anna());
  assert.throws(
    () => service.answerCheck(anna(), id, { answer: SECRET }),
    code("check_not_found"),
  );
  service.answerCheck(bo(), id, { answer: SECRET });
  assert.throws(
    () => service.answerCheck(bo(), id, { answer: SECRET }),
    code("check_closed"),
  );
  assert.equal(service.getCheck(anna(), id).answer, SECRET);
  assert.equal(
    service.getCheck(bo(), id).answer,
    SECRET,
    "they see what was shown",
  );
});

test("strangers cannot read a check", () => {
  pairUp();
  const { id } = service.createCheck(anna());
  const stranger = newUser();
  assert.throws(
    () => service.getCheck(stranger(), id),
    code("check_not_found"),
  );
  assert.deepEqual(service.listChecks(stranger()).checks, []);
});

test("a stored status is released by a check, and only after the phone had its chance", async () => {
  pairUp();
  connectPhone();
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + HOUR });
  assert.ok(!JSON.stringify(service.pairState(anna())).includes(SECRET));
  const { id } = service.createCheck(anna());
  await settled();
  assert.equal(service.getCheck(anna(), id).state, "pending");
  clock += LIVE_GRACE;
  const check = service.getCheck(anna(), id);
  assert.deepEqual(
    [check.state, check.source, check.answer],
    ["answered", "status", SECRET],
  );
  assert.equal(
    service.listChecks(bo()).checks.length,
    1,
    "it is still in their log",
  );
});

test("a status is not released, or kept, once the phone says that its owner answers by hand", async () => {
  const id = await checkWithStatus();
  service.markWaiting(bo(), id, { reason: "by_hand" });
  assert.equal(bo().status, null);
  // An older request that arrives late, from a build that doesn't number them.
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + HOUR });
  clock += LIVE_GRACE;
  assert.equal(service.getCheck(anna(), id).state, "pending");
});

test("a status older than the phone's last word is refused", async () => {
  const id = await checkWithStatus();
  const leave = (revision) =>
    service.setStatus(bo(), {
      status: SECRET,
      expiresAt: clock + HOUR,
      revision,
    });
  leave(2);
  service.clearStatus(bo(), { revision: 3 });
  for (const old of [1, 2, 3, undefined])
    assert.throws(() => leave(old), code("old_status"));
  assert.equal(bo().status, null);
  leave(4);
  // The extension only knows the number of the last status that the app sent.
  service.markWaiting(bo(), id, { reason: "by_hand", revision: 5 });
  assert.throws(() => leave(5), code("old_status"));
  assert.equal(service.pairState(bo()).statusRevision, 5);
  service.clearStatus(bo(), { revision: 1 });
  assert.equal(service.pairState(bo()).statusRevision, 5);
  for (const wrong of [0, -1, 1.5, "7", null, Number.NaN])
    assert.throws(() => leave(wrong), code("bad_request"));
});

test("a phone without a position still has its status released", async () => {
  const id = await checkWithStatus();
  service.markWaiting(bo(), id, { reason: "no_position" });
  clock += LIVE_GRACE;
  assert.equal(service.getCheck(anna(), id).source, "status");
});

test("a cleared or expired status is never released", async () => {
  pairUp();
  connectPhone();
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + 5000 });
  const { id } = service.createCheck(anna());
  await settled();
  clock += LIVE_GRACE;
  assert.equal(service.getCheck(anna(), id).state, "pending");
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + HOUR });
  service.clearStatus(bo());
  assert.equal(service.getCheck(anna(), id).state, "pending");
});

test("one check at a time, and an unanswered one expires", () => {
  pairUp();
  const { id } = service.createCheck(anna());
  assert.throws(() => service.createCheck(anna()), code("check_pending"));
  clock += CHECK_TTL;
  assert.throws(
    () => service.answerCheck(bo(), id, { answer: SECRET }),
    code("check_closed"),
  );
  assert.equal(service.createCheck(anna()).state, "pending");
  assert.equal(
    service.pairState(anna()).remaining,
    1,
    "unanswered checks count too",
  );
});

/** Anna asks for Bo's exact position. Bo's phone has a status with the server, and can be woken. */
async function askForExact(allowed = true) {
  pairUp();
  connectPhone({ locationToken: LOCATION });
  service.setExactRequests(bo(), { allowed });
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + HOUR });
  const { id } = service.createCheck(anna(), { kind: "exact" });
  await settled();
  return id;
}

test("nothing but the owner answers a request for the exact position", async () => {
  const id = await askForExact();
  assert.deepEqual(
    pushes.map(({ kind, checkId }) => [kind, checkId]),
    [["exact", id]],
    "the location extension is not started",
  );
  clock += LIVE_GRACE;
  const seen = service.getCheck(anna(), id);
  assert.deepEqual([seen.kind, seen.state], ["exact", "pending"]);
  const { state, source } = service.answerCheck(bo(), id, { answer: SECRET });
  assert.deepEqual([state, source], ["answered", "live"]);
});

test("who asks for the exact position can't tell no, turned off and never seen apart", async () => {
  const views = [];
  for (const [allowed, sayNo] of [
    [true, false],
    [true, true],
    [false, false],
  ]) {
    anna = newUser();
    bo = newUser();
    const id = await askForExact(allowed);
    if (sayNo)
      for (const reason of ["by_hand", "no_position"])
        assert.throws(
          () => service.markWaiting(bo(), id, { reason }),
          code("bad_request"),
        );
    const start = clock;
    const view = [service.pairState(anna()).remaining];
    for (const wait of [0, LIVE_GRACE, CHECK_TTL]) {
      clock = start + wait;
      const seen = service.getCheck(anna(), id);
      // Different for every check, whatever happens to it.
      delete seen.id;
      delete seen.createdAt;
      view.push(seen);
    }
    clock = start;
    views.push(view);
  }
  assert.equal(views[0].at(-1).state, "expired");
  assert.deepEqual(views[1], views[0]);
  assert.deepEqual(views[2], views[0]);
});

test("a request that is turned off sends no notification, but is in the owner's history", async () => {
  const id = await askForExact(false);
  assert.deepEqual(pushes, []);
  const [check] = service.listChecks(bo()).checks;
  assert.deepEqual([check.id, check.kind], [id, "exact"]);
});

test("an unanswered request for the exact position doesn't block a usual check, but counts", async () => {
  await askForExact();
  assert.throws(
    () => service.createCheck(anna(), { kind: "exact" }),
    code("check_pending"),
  );
  assert.equal(service.createCheck(anna()).kind, "usual");
  assert.equal(service.pairState(anna()).remaining, 1);
  clock += CHECK_TTL;
  service.createCheck(anna(), { kind: "exact" });
  assert.throws(
    () => service.createCheck(anna(), { kind: "exact" }),
    code("check_pending"),
  );
  clock += CHECK_TTL;
  assert.throws(
    () => service.createCheck(anna(), { kind: "exact" }),
    code("daily_limit"),
  );
});

test("an app that doesn't know what an exact position request is never gets one", () => {
  pairUp();
  assert.throws(
    () => service.createCheck(anna(), { kind: "exact" }),
    code("partner_app_old"),
  );
  assert.equal(service.pairState(anna()).remaining, 3);
  assert.throws(
    () => service.createCheck(anna(), { kind: "always" }),
    code("bad_request"),
  );
  assert.throws(
    () => service.setExactRequests(bo(), { allowed: "yes" }),
    code("bad_request"),
  );
});

test("either person can leave at once, and it erases the history", () => {
  pairUp();
  service.setStatus(anna(), { status: SECRET, expiresAt: clock + HOUR });
  service.createCheck(anna());
  service.unpair(bo());
  assert.equal(service.pairState(anna()).paired, false);
  assert.deepEqual(service.listChecks(anna()).checks, []);
  assert.equal(anna().status, null);
});

test("deleting an account frees the partner and drops both statuses", () => {
  pairUp();
  service.setStatus(anna(), { status: SECRET, expiresAt: clock + HOUR });
  service.deleteAccount(bo());
  assert.throws(() => bo(), code("unauthorized"));
  assert.equal(service.pairState(anna()).paired, false);
  assert.equal(anna().status, null);
});

test("history is removed after 30 days", () => {
  pairUp();
  service.createCheck(anna());
  clock += HISTORY_TTL;
  service.cleanUp();
  assert.deepEqual(service.listChecks(anna()).checks, []);
});

test("the whole history can be read, a page at a time", () => {
  pairUp();
  for (const person of [anna, bo])
    service.setDailyMax(person(), { dailyMax: 20 });
  const made = [];
  while (made.length < HISTORY_PAGE + 20) {
    for (let i = 0; i < 20; i += 1) {
      const { id } = service.createCheck(anna());
      service.answerCheck(bo(), id, { answer: SECRET });
      made.unshift(id); // all twenty at the same moment
    }
    clock += 24 * HOUR;
  }
  const first = service.listChecks(bo());
  assert.deepEqual([first.checks.length, first.more], [HISTORY_PAGE, true]);
  const before = first.checks.at(-1).id;
  const second = service.listChecks(bo(), { before });
  assert.equal(second.more, false);
  assert.deepEqual(
    [...first.checks, ...second.checks].map(({ id }) => id),
    made,
  );
  assert.deepEqual(service.listChecks(bo(), { before: "gone" }), {
    checks: [],
    more: false,
  });
});

test("a check older than 30 days cannot be read, also before it is removed", () => {
  pairUp();
  const { id } = service.createCheck(anna());
  clock += HISTORY_TTL;
  assert.throws(() => service.getCheck(anna(), id), code("check_not_found"));
  assert.deepEqual(service.listChecks(anna()).checks, []);
});

test("accounts that are never used are removed, sooner if they never paired", () => {
  const carl = newUser();
  pairUp();
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + HOUR });
  clock += NEVER_PAIRED_TTL;
  service.cleanUp();
  carl(); // still there, and now used again
  clock += NEVER_PAIRED_TTL + 24 * HOUR;
  service.cleanUp();
  assert.throws(carl, code("unauthorized"));
  bo();
  clock += UNUSED_TTL - NEVER_PAIRED_TTL;
  bo();
  service.cleanUp();
  assert.throws(anna, code("unauthorized"));
  assert.deepEqual(service.pairState(bo()), { paired: false });
  assert.equal(bo().status, null);
});

test("nothing is shared until the inviter approves who joined", async () => {
  service.setDevice(anna(), {
    apnsToken: "cd".repeat(32),
    environment: "sandbox",
  });
  const { inviteId } = service.createInvite(anna(), { timeZone: "UTC" });
  const joined = service.acceptInvite(bo(), inviteId);
  assert.deepEqual([joined.paired, joined.waiting], [false, "partnerApproval"]);
  assert.equal(service.pairState(anna()).waiting, "yourApproval");
  await settled();
  assert.deepEqual(
    pushes.map(({ kind }) => kind),
    ["joined"],
  );

  for (const person of [anna, bo]) {
    assert.throws(() => service.createCheck(person()), code("not_paired"));
    assert.throws(
      () =>
        service.setStatus(person(), {
          status: SECRET,
          expiresAt: clock + HOUR,
        }),
      code("not_paired"),
    );
  }
  assert.throws(
    () => service.approvePair(bo(), { partnerId: anna().id }),
    code("nobody_waiting"),
    "the one who joined cannot approve",
  );
  assert.throws(
    () => service.approvePair(anna(), { partnerId: newUser()().id }),
    code("nobody_waiting"),
    "only the person who was shown can be approved",
  );
  assert.equal(
    service.approvePair(anna(), { partnerId: bo().id }).paired,
    true,
  );
  assert.equal(service.createCheck(bo()).state, "pending");
});

test("the inviter can turn someone down and invite again", () => {
  const { inviteId } = service.createInvite(anna(), { timeZone: "UTC" });
  const stranger = newUser();
  service.acceptInvite(stranger(), inviteId);
  service.unpair(anna());
  assert.deepEqual(service.pairState(stranger()), { paired: false });
  assert.equal(pairUp().paired, true);
});

test("someone who is never approved does not block either person forever", () => {
  const { inviteId } = service.createInvite(anna(), { timeZone: "UTC" });
  service.acceptInvite(bo(), inviteId);
  clock += INVITE_TTL;
  service.cleanUp();
  assert.deepEqual(service.pairState(anna()), { paired: false });
  pairUp();
  clock += INVITE_TTL;
  service.cleanUp();
  assert.equal(service.pairState(anna()).paired, true);
});

test("no stored status is released when the notification did not get through", async () => {
  pairUp();
  service.setStatus(bo(), { status: SECRET, expiresAt: clock + HOUR });
  const first = service.createCheck(anna()).id; // no phone to notify
  await settled();
  clock += LIVE_GRACE;
  assert.equal(service.getCheck(anna(), first).state, "pending");

  clock += CHECK_TTL;
  connectPhone();
  pushResult = { unregistered: true }; // the app was removed
  const second = service.createCheck(anna()).id;
  await settled();
  clock += LIVE_GRACE;
  assert.equal(service.getCheck(anna(), second).state, "pending");
});

test("declining late, or looking, does not release the stored status", async () => {
  const id = await checkWithStatus();
  clock += LIVE_GRACE * 2;
  assert.equal(service.listChecks(bo()).checks[0].state, "pending");
  const decline = Buffer.from("not available").toString("base64");
  service.answerCheck(bo(), id, { answer: decline });
  const seen = service.getCheck(anna(), id);
  assert.deepEqual([seen.source, seen.answer], ["live", decline]);
});

test("a database from the first version is updated", () => {
  const db = new DatabaseSync(":memory:");
  openStore(db);
  db.exec("ALTER TABLE pairs DROP COLUMN approved");
  db.exec("ALTER TABLE checks DROP COLUMN notified");
  db.exec("ALTER TABLE checks DROP COLUMN waiting");
  db.exec("ALTER TABLE checks DROP COLUMN exact");
  service = createService({ store: openStore(db), now: () => clock });
  const old = newUser();
  for (const column of [
    "location_token",
    "last_seen",
    "was_paired",
    "status_revision",
    "exact_requests",
  ])
    db.exec(`ALTER TABLE users DROP COLUMN ${column}`);
  const store = openStore(db);
  assert.deepEqual(
    {
      ...store.get(
        "SELECT location_token, last_seen, was_paired, status_revision, exact_requests FROM users",
      ),
    },
    {
      location_token: null,
      last_seen: null,
      was_paired: 1,
      status_revision: 0,
      exact_requests: null,
    },
  );
  clock += NEVER_PAIRED_TTL * 2;
  service.cleanUp();
  old(); // counts as seen at the first clean-up
  assert.deepEqual(store.all("SELECT approved FROM pairs"), []);
  assert.deepEqual(
    store.all("SELECT notified, waiting, exact FROM checks"),
    [],
  );
});

test("only the one who is asked learns whether the notification was accepted", async () => {
  pairUp();
  connectPhone();
  service.setExactRequests(bo(), { allowed: true });
  for (const kind of ["usual", "exact"]) {
    const { id } = service.createCheck(anna(), { kind });
    assert.equal(service.getCheck(bo(), id).notified, false, "not yet");
    await settled();
    assert.equal(service.getCheck(bo(), id).notified, true);
    assert.equal("notified" in service.getCheck(anna(), id), false);
    service.answerCheck(bo(), id, { answer: SECRET });
  }
  pushResult = () => Promise.reject(new Error("Apple is away"));
  const { id } = service.createCheck(anna());
  await settled();
  assert.equal(service.getCheck(bo(), id).notified, false);
  const [listed] = service.listChecks(bo()).checks;
  assert.deepEqual([listed.id, listed.notified], [id, false]);
});
