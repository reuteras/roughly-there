// The rules both people share. The server never sees a position, a place name or
// a message: answers and statuses arrive already encrypted for the partner.
import { createHash, randomBytes, randomUUID } from "node:crypto";

const SECOND = 1000;
const MINUTE = 60 * SECOND;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

export const INVITE_TTL = DAY;
/** How long the partner's phone gets to answer before its stored status is used. */
export const LIVE_GRACE = 20 * SECOND;
export const CHECK_TTL = 15 * MINUTE;
export const HISTORY_TTL = 30 * DAY;
/** How many checks the history gives at a time. */
export const HISTORY_PAGE = 200;
export const MAX_STATUS_TTL = DAY;
/** How long an account is kept when its phone is never heard from. */
export const UNUSED_TTL = 365 * DAY;
export const NEVER_PAIRED_TTL = 30 * DAY;
export const MAX_DAILY = 20;
/** Why a phone left a check open: it had no position, or its owner answers by hand. */
export const WAITING_REASONS = ["no_position", "by_hand"];

/** A usual check, or a request for the exact position, which only the owner can answer. */
const CHECK_KINDS = ["usual", "exact"];

export class ApiError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

const bad = (message) => new ApiError(400, "bad_request", message);
const hash = (token) => createHash("sha256").update(token).digest("hex");

export function dayIn(timeZone, ms) {
  // en-CA formats as YYYY-MM-DD.
  return new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(ms);
}

function requireBase64(value, name, { bytes, maxLength = 8192 } = {}) {
  if (
    typeof value !== "string" ||
    !value ||
    value.length > maxLength ||
    !/^[A-Za-z0-9+/]+={0,2}$/.test(value) ||
    value.length % 4 !== 0
  ) {
    throw bad(`${name} must be base64`);
  }
  if (bytes && Buffer.from(value, "base64").length !== bytes) {
    throw bad(`${name} must be ${bytes} bytes`);
  }
  return value;
}

/** Left out by builds of the app that don't number their statuses. */
function requireRevision(value) {
  if (value !== undefined && !(Number.isSafeInteger(value) && value > 0))
    throw bad("revision must be a positive whole number");
  return value;
}

/** An address at Apple for one app on one phone. */
function requireToken(value, name) {
  if (typeof value !== "string" || !/^[0-9a-f]{32,200}$/i.test(value))
    throw bad(`${name} must be hex`);
}

export function createService({
  store,
  push = async () => {},
  now = Date.now,
  background = () => {},
}) {
  const user = (id) => store.get("SELECT * FROM users WHERE id = ?", id);
  const pairOf = (id) =>
    store.get("SELECT * FROM pairs WHERE a = ? OR b = ?", id, id);

  function requirePair(me) {
    const pair = pairOf(me.id);
    if (!pair?.approved)
      throw new ApiError(409, "not_paired", "You are not paired");
    return { pair, partner: user(pair.a === me.id ? pair.b : pair.a) };
  }

  /** Tells whether Apple accepted it. Forgets an address that has stopped working. */
  async function sendTo(target, column, message) {
    const token = target[column];
    if (!token) return false;
    const result = await push({ token, env: target.apns_env, ...message });
    if (result?.unregistered)
      store.run(
        `UPDATE users SET ${column} = NULL WHERE id = ? AND ${column} = ?`,
        target.id,
        token,
      );
    return Boolean(result?.ok);
  }

  /**
   * A check also starts the phone's location extension, which can answer when the app is
   * closed. Only once Apple has accepted the notification, so that no check is silent.
   */
  async function deliver(target, message) {
    const accepted = await sendTo(target, "apns_token", message);
    const { kind, checkId } = message;
    if (!accepted || !["check", "exact"].includes(kind)) return;
    store.run("UPDATE checks SET notified = 1 WHERE id = ?", checkId);
    if (kind !== "check") return;
    await sendTo(target, "location_token", { kind: "locate", checkId });
  }

  function notify(target, message) {
    background(
      deliver(target, message).catch((error) =>
        console.error("push failed:", error.message),
      ),
    );
  }

  const usedToday = (pair, requesterId) =>
    store.get(
      "SELECT COUNT(*) AS n FROM checks WHERE pair_id = ? AND requester = ? AND day = ?",
      pair.id,
      requesterId,
      dayIn(pair.time_zone, now()),
    ).n;

  /**
   * Brings one check up to date: use the stored status, or give up. The status is
   * released only to the person who asked, so that the other can still decline, and
   * only once Apple has accepted the notification, so that no check is silent. Never when
   * the phone has said that its owner answers by hand, or for a request for the exact position.
   */
  function settle(check, reader) {
    if (check.state !== "pending") return check;
    const age = now() - check.created_at;
    if (age >= LIVE_GRACE && age < CHECK_TTL) {
      const mayRelease =
        !check.exact &&
        check.notified &&
        check.waiting !== "by_hand" &&
        reader.id === check.requester;
      const target = mayRelease ? user(check.target) : undefined;
      if (target?.status && target.status_expires_at > now()) {
        store.run(
          `UPDATE checks SET state = 'answered', source = 'status', answer = ?, answered_at = ?
          WHERE id = ? AND state = 'pending'`,
          target.status,
          now(),
          check.id,
        );
      }
    } else if (age >= CHECK_TTL) {
      store.run(
        "UPDATE checks SET state = 'expired' WHERE id = ? AND state = 'pending'",
        check.id,
      );
    }
    return store.get("SELECT * FROM checks WHERE id = ?", check.id);
  }

  /** A check that `me` was asked, and that still waits for an answer. */
  function openCheckFor(me, id) {
    const check = store.get(
      "SELECT * FROM checks WHERE id = ? AND target = ?",
      id,
      me.id,
    );
    if (!check) throw new ApiError(404, "check_not_found", "No such check");
    if (settle(check, me).state !== "pending") {
      throw new ApiError(
        409,
        "check_closed",
        "This check already has an answer or has expired",
      );
    }
    return check;
  }

  /**
   * Always obeyed. The phone numbers what it sends about its status, so an older status that
   * arrives after this is refused.
   */
  function clearStatus(me, { revision } = {}) {
    store.run(
      `UPDATE users SET status = NULL, status_expires_at = NULL,
      status_revision = MAX(status_revision, ?) WHERE id = ?`,
      requireRevision(revision) ?? 0,
      me.id,
    );
  }

  /** A partner whose pair is gone has nobody to leave a status for. */
  function clearLeftoverStatuses() {
    store.run(`UPDATE users SET status = NULL, status_expires_at = NULL
      WHERE status IS NOT NULL AND id NOT IN (SELECT a FROM pairs UNION SELECT b FROM pairs)`);
  }

  const present = (check, me) => ({
    id: check.id,
    direction: check.requester === me.id ? "outgoing" : "incoming",
    kind: check.exact ? "exact" : "usual",
    state: check.state,
    source: check.source,
    answer: check.answer,
    createdAt: check.created_at,
    answeredAt: check.answered_at,
    waiting: check.waiting,
    // So that the phone can tell its owner itself. Never for the person who asked, who would learn that the
    // owner has turned requests off.
    ...(check.target === me.id && { notified: Boolean(check.notified) }),
  });

  function pairState(me) {
    const pair = pairOf(me.id);
    if (!pair) return { paired: false };
    const partner = user(pair.a === me.id ? pair.b : pair.a);
    if (!pair.approved) {
      return {
        paired: false,
        waiting: pair.a === me.id ? "yourApproval" : "partnerApproval",
        partnerId: partner.id,
        partnerPublicKey: partner.public_key,
      };
    }
    const dailyLimit = Math.min(me.daily_max, partner.daily_max);
    return {
      paired: true,
      partnerId: partner.id,
      partnerPublicKey: partner.public_key,
      timeZone: pair.time_zone,
      myDailyMax: me.daily_max,
      dailyLimit,
      remaining: Math.max(0, dailyLimit - usedToday(pair, me.id)),
      // For a phone that has lost its count.
      statusRevision: me.status_revision,
    };
  }

  return {
    authenticate(token) {
      const me =
        token &&
        store.get("SELECT * FROM users WHERE token_hash = ?", hash(token));
      if (!me)
        throw new ApiError(401, "unauthorized", "Unknown or missing token");
      // The day is enough to tell which accounts are unused.
      if (now() - (me.last_seen ?? 0) >= DAY)
        store.run("UPDATE users SET last_seen = ? WHERE id = ?", now(), me.id);
      return me;
    },

    register({ publicKey }) {
      requireBase64(publicKey, "publicKey", { bytes: 32 });
      const id = randomUUID();
      const token = randomBytes(32).toString("base64url");
      store.run(
        `INSERT INTO users (id, token_hash, public_key, created_at, last_seen, was_paired)
        VALUES (?, ?, ?, ?, ?, 0)`,
        id,
        hash(token),
        publicKey,
        now(),
        now(),
      );
      return { userId: id, token };
    },

    deleteAccount(me) {
      store.run("DELETE FROM users WHERE id = ?", me.id);
      // The cascade removes the pair and its checks, but not the partner's stored status.
      clearLeftoverStatuses();
    },

    /**
     * `locationToken` is for location pushes. The app sends null when they are not allowed, and
     * leaves it out when it doesn't know, which changes nothing.
     *
     * Nothing proves that an address belongs to the caller, so another account that has the same
     * one keeps it. Otherwise anyone who knew it could silence that phone.
     */
    setDevice(me, { apnsToken, environment, locationToken }) {
      requireToken(apnsToken, "apnsToken");
      if (locationToken) requireToken(locationToken, "locationToken");
      else if (locationToken !== undefined && locationToken !== null)
        throw bad("locationToken must be hex or null");
      if (!["sandbox", "production"].includes(environment))
        throw bad("Unknown environment");
      store.transaction(() => {
        store.run(
          "UPDATE users SET apns_token = ?, apns_env = ? WHERE id = ?",
          apnsToken,
          environment,
          me.id,
        );
        if (locationToken === undefined) return;
        store.run(
          "UPDATE users SET location_token = ? WHERE id = ?",
          locationToken,
          me.id,
        );
      });
    },

    createInvite(me, { timeZone }) {
      try {
        if (typeof timeZone !== "string") throw new Error();
        dayIn(timeZone, now());
      } catch {
        throw bad("timeZone must be an IANA time zone");
      }
      if (pairOf(me.id))
        throw new ApiError(409, "already_paired", "You are already paired");
      const id = randomBytes(16).toString("base64url");
      const expiresAt = now() + INVITE_TTL;
      store.run(
        "INSERT OR REPLACE INTO invites (id, inviter, time_zone, expires_at) VALUES (?, ?, ?, ?)",
        id,
        me.id,
        timeZone,
        expiresAt,
      );
      return { inviteId: id, expiresAt };
    },

    /** Nothing can be checked until the inviter has approved who joined. */
    acceptInvite(me, inviteId) {
      const inviter = store.transaction(() => {
        const invite = store.get(
          "SELECT * FROM invites WHERE id = ? AND expires_at > ?",
          inviteId,
          now(),
        );
        if (!invite)
          throw new ApiError(
            404,
            "invite_not_found",
            "This invite is used or has expired",
          );
        if (invite.inviter === me.id)
          throw bad("You cannot accept your own invite");
        if (pairOf(me.id) || pairOf(invite.inviter)) {
          throw new ApiError(
            409,
            "already_paired",
            "One of you is already paired",
          );
        }
        store.run(
          "INSERT INTO pairs (id, a, b, time_zone, created_at) VALUES (?, ?, ?, ?, ?)",
          randomUUID(),
          invite.inviter,
          me.id,
          invite.time_zone,
          now(),
        );
        store.run(
          "DELETE FROM invites WHERE inviter IN (?, ?)",
          me.id,
          invite.inviter,
        );
        return user(invite.inviter);
      });
      notify(inviter, { kind: "joined" });
      return pairState(me);
    },

    /** Names the partner, so that nobody else can slip in between look and tap. */
    approvePair(me, { partnerId }) {
      const pair = pairOf(me.id);
      if (!pair || pair.a !== me.id || pair.b !== partnerId) {
        throw new ApiError(
          409,
          "nobody_waiting",
          "They are no longer waiting for you",
        );
      }
      if (!pair.approved) {
        store.transaction(() => {
          store.run("UPDATE pairs SET approved = 1 WHERE id = ?", pair.id);
          store.run(
            "UPDATE users SET was_paired = 1 WHERE id IN (?, ?)",
            pair.a,
            pair.b,
          );
        });
        notify(user(pair.b), { kind: "approved" });
      }
      return pairState(me);
    },

    pairState,

    /** Also turns down someone who is waiting, or stops waiting. */
    unpair(me) {
      const pair = pairOf(me.id);
      if (!pair) throw new ApiError(409, "not_paired", "You are not paired");
      store.transaction(() => {
        store.run(
          "UPDATE users SET status = NULL, status_expires_at = NULL WHERE id IN (?, ?)",
          pair.a,
          pair.b,
        );
        store.run("DELETE FROM pairs WHERE id = ?", pair.id);
      });
    },

    /** The lower of the two maximums applies, so raising the limit takes both people. */
    setDailyMax(me, { dailyMax }) {
      if (!Number.isInteger(dailyMax) || dailyMax < 0 || dailyMax > MAX_DAILY) {
        throw bad(`dailyMax must be 0 to ${MAX_DAILY}`);
      }
      store.run("UPDATE users SET daily_max = ? WHERE id = ?", dailyMax, me.id);
      return pairState(user(me.id));
    },

    /** The person who asks is never told that the owner has turned them off. */
    setExactRequests(me, { allowed }) {
      if (typeof allowed !== "boolean")
        throw bad("allowed must be true or false");
      store.run(
        "UPDATE users SET exact_requests = ? WHERE id = ?",
        Number(allowed),
        me.id,
      );
    },

    /**
     * One of each kind can be open, so that a request for the exact position that is never
     * answered doesn't get in the way of a usual check.
     */
    createCheck(me, { kind = "usual" } = {}) {
      if (!CHECK_KINDS.includes(kind))
        throw bad(`kind must be one of ${CHECK_KINDS.join(", ")}`);
      const exact = Number(kind === "exact");
      const { check, partner } = store.transaction(() => {
        const { pair, partner } = requirePair(me);
        // An older app would answer it as a usual check.
        if (exact && partner.exact_requests === null)
          throw new ApiError(
            409,
            "partner_app_old",
            "Your partner needs to update and open the app first",
          );
        for (const open of store.all(
          "SELECT * FROM checks WHERE pair_id = ? AND requester = ? AND state = 'pending' AND exact = ?",
          pair.id,
          me.id,
          exact,
        )) {
          if (settle(open, me).state === "pending") {
            throw new ApiError(
              409,
              "check_pending",
              "Your last check is still waiting for an answer",
            );
          }
        }
        if (
          usedToday(pair, me.id) >= Math.min(me.daily_max, partner.daily_max)
        ) {
          throw new ApiError(429, "daily_limit", "No checks left today");
        }
        const id = randomUUID();
        store.run(
          `INSERT INTO checks (id, pair_id, requester, target, day, state, created_at, exact)
          VALUES (?, ?, ?, ?, ?, 'pending', ?, ?)`,
          id,
          pair.id,
          me.id,
          partner.id,
          dayIn(pair.time_zone, now()),
          now(),
          exact,
        );
        return {
          check: store.get("SELECT * FROM checks WHERE id = ?", id),
          partner,
        };
      });
      if (!exact) notify(partner, { kind: "check", checkId: check.id });
      else if (partner.exact_requests)
        notify(partner, { kind: "exact", checkId: check.id });
      return present(check, me);
    },

    getCheck(me, id) {
      const check = store.get(
        `SELECT * FROM checks
        WHERE id = ? AND (requester = ? OR target = ?) AND created_at > ?`,
        id,
        me.id,
        me.id,
        now() - HISTORY_TTL,
      );
      if (!check) throw new ApiError(404, "check_not_found", "No such check");
      return present(settle(check, me), me);
    },

    /** The newest checks, or those older than the check `before`. One removed since has none older. */
    listChecks(me, { before } = {}) {
      const rows = store.all(
        `SELECT * FROM checks WHERE (requester = ? OR target = ?) AND created_at > ?
        AND (? IS NULL OR (created_at, rowid) < (SELECT created_at, rowid FROM checks WHERE id = ?))
        ORDER BY created_at DESC, rowid DESC LIMIT ?`,
        me.id,
        me.id,
        now() - HISTORY_TTL,
        before ?? null,
        before ?? null,
        HISTORY_PAGE + 1,
      );
      return {
        checks: rows
          .slice(0, HISTORY_PAGE)
          .map((check) => present(settle(check, me), me)),
        more: rows.length > HISTORY_PAGE,
      };
    },

    answerCheck(me, id, { answer }) {
      requireBase64(answer, "answer");
      const check = openCheckFor(me, id);
      store.run(
        "UPDATE checks SET state = 'answered', source = 'live', answer = ?, answered_at = ? WHERE id = ?",
        answer,
        now(),
        id,
      );
      notify(user(check.requester), { kind: "answer", checkId: id });
      return present(store.get("SELECT * FROM checks WHERE id = ?", id), me);
    },

    /**
     * Tells the person who asked why there is no answer yet. Says nothing about where. An owner
     * who answers by hand wants no stored status either, and the phone may have failed to remove it.
     */
    markWaiting(me, id, { reason, revision }) {
      if (!WAITING_REASONS.includes(reason))
        throw bad(`reason must be one of ${WAITING_REASONS.join(", ")}`);
      // That the owner has seen it, and said no, is nobody else's business.
      if (openCheckFor(me, id).exact)
        throw bad("A request for the exact position is left without a reason");
      store.transaction(() => {
        store.run("UPDATE checks SET waiting = ? WHERE id = ?", reason, id);
        if (reason === "by_hand") clearStatus(me, { revision });
      });
      return present(store.get("SELECT * FROM checks WHERE id = ?", id), me);
    },

    /** Left in advance for when the phone is underground. Released only by a check. */
    setStatus(me, { status, expiresAt, revision }) {
      requirePair(me);
      requireBase64(status, "status");
      if (!Number.isSafeInteger(expiresAt) || expiresAt <= now())
        throw bad("expiresAt must be in the future");
      // A phone that has numbered what it says always does. So one without a number is from an older app.
      const number = requireRevision(revision) ?? 0;
      if (me.status_revision > 0 && number <= me.status_revision)
        throw new ApiError(
          409,
          "old_status",
          "The phone has said something newer about its status",
        );
      store.run(
        `UPDATE users SET status = ?, status_expires_at = ?, status_revision = ?
        WHERE id = ?`,
        status,
        Math.min(expiresAt, now() + MAX_STATUS_TTL),
        number,
        me.id,
      );
    },

    clearStatus,

    hasDevices: () =>
      Boolean(
        store.get(
          "SELECT 1 AS n FROM users WHERE apns_token IS NOT NULL LIMIT 1",
        ),
      ),

    cleanUp() {
      store.run(
        "DELETE FROM checks WHERE created_at <= ?",
        now() - HISTORY_TTL,
      );
      store.run("DELETE FROM invites WHERE expires_at <= ?", now());
      store.run(
        "DELETE FROM pairs WHERE approved = 0 AND created_at <= ?",
        now() - INVITE_TTL,
      );
      store.run(
        "UPDATE users SET status = NULL, status_expires_at = NULL WHERE status_expires_at <= ?",
        now(),
      );
      store.run(
        "UPDATE users SET last_seen = ? WHERE last_seen IS NULL",
        now(),
      );
      // A day extra, since `last_seen` can be a day behind.
      store.run(
        "DELETE FROM users WHERE last_seen <= CASE was_paired WHEN 1 THEN ? ELSE ? END",
        now() - UNUSED_TTL - DAY,
        now() - NEVER_PAIRED_TTL - DAY,
      );
      clearLeftoverStatuses();
    },
  };
}
