const MINUTE = 60;
const DAY = 24 * 60 * MINUTE;

const HOSTS = {
  production: "https://api.push.apple.com",
  sandbox: "https://api.sandbox.push.apple.com",
};

// Lock screens are public, so no names, places or positions here. The phone shows these texts
// in its own language, from ios/App/*.lproj/Localizable.strings.
const MESSAGES = {
  check: {
    aps: {
      alert: {
        "title-loc-key": "Location check",
        "loc-key": "Your partner asked where you are.",
      },
      sound: "default",
      category: "CHECK",
      // Lets the phone take the sound away during private time, which the server doesn't know about.
      "mutable-content": 1,
      "content-available": 1,
    },
  },
  // Only the owner can answer it, in the app, so nothing is started in the background.
  exact: {
    aps: {
      alert: {
        "title-loc-key": "Exact position",
        "loc-key": "Your partner asks for your exact position.",
      },
      sound: "default",
      category: "EXACT",
      "mutable-content": 1,
    },
  },
  answer: {
    aps: {
      alert: {
        "title-loc-key": "Answer",
        "loc-key": "Your check has an answer.",
      },
      category: "ANSWER",
    },
  },
  joined: {
    aps: {
      alert: {
        "title-loc-key": "Your invite was used",
        "loc-key": "Open the app to approve or turn down.",
      },
      sound: "default",
      category: "PAIR",
    },
  },
  approved: {
    aps: {
      alert: {
        "title-loc-key": "You are paired",
        "loc-key": "Your partner approved you.",
      },
      category: "PAIR",
    },
  },
  // Starts the app's location push extension, also when the app is closed. The person sees
  // nothing, so the service sends it only after the notification about the same check.
  locate: { aps: {} },
};

const base64url = (bytes) => Buffer.from(bytes).toString("base64url");

/** `fetch` must speak HTTP/2, which Cloudflare's does and Node's does not. */
export function createApns({
  key,
  keyId,
  teamId,
  topic,
  cache,
  fetch = globalThis.fetch,
  now = Date.now,
}) {
  async function bearer() {
    // Apple wants a token reused for 20 to 60 minutes.
    const saved = await cache.get();
    if (
      saved &&
      saved.keyId === keyId &&
      saved.teamId === teamId &&
      now() - saved.at < 40 * 60 * 1000
    )
      return saved.value;
    const der = Buffer.from(key.replace(/-----[^-]+-----|\s/g, ""), "base64");
    const algorithm = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
    const privateKey = await crypto.subtle.importKey(
      "pkcs8",
      der,
      algorithm,
      false,
      ["sign"],
    );
    const unsigned = [
      { alg: "ES256", kid: keyId },
      { iss: teamId, iat: Math.floor(now() / 1000) },
    ]
      .map((part) => base64url(JSON.stringify(part)))
      .join(".");
    const signature = await crypto.subtle.sign(
      algorithm,
      privateKey,
      Buffer.from(unsigned),
    );
    const value = `${unsigned}.${base64url(signature)}`;
    await cache.set({ at: now(), keyId, teamId, value });
    return value;
  }

  async function send(env, token, kind, checkId) {
    const locates = kind === "locate";
    const response = await fetch(`${HOSTS[env]}/3/device/${token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${await bearer()}`,
        "apns-topic": locates ? `${topic}.location-query` : topic,
        "apns-push-type": locates ? "location" : "alert",
        "apns-priority": "10",
        // The same ID as when the app shows it by itself, so that the owner never sees two.
        ...(["check", "exact"].includes(kind) &&
          checkId && { "apns-collapse-id": checkId }),
        // A phone may be without a connection for longer than a check is open, and its owner should still
        // be told. Apple keeps a notification for at most 30 days, as long as the history. The others
        // are only of use at once.
        "apns-expiration": String(
          Math.floor(now() / 1000) +
            (["check", "exact"].includes(kind) ? 30 * DAY : 15 * MINUTE),
        ),
      },
      body: JSON.stringify({ ...MESSAGES[kind], checkId }),
      signal: AbortSignal.timeout(10_000),
    });
    const text = await response.text();
    let reason;
    try {
      ({ reason } = JSON.parse(text));
    } catch {
      /* no reason given */
    }
    return { status: response.status, reason };
  }

  return {
    async push({ token, env, kind, checkId }) {
      const { status, reason } = await send(env, token, kind, checkId);
      if (status === 200) return { ok: true };
      if (status === 410 || reason === "BadDeviceToken")
        return { unregistered: true };
      throw new Error(`APNs answered ${status} ${reason ?? ""}`);
    },

    /** Sends to a device that does not exist. Apple checks the key before the device. */
    async check() {
      const result = {};
      for (const env of ["sandbox", "production"]) {
        try {
          const { status, reason } = await send(env, "0".repeat(64), "answer");
          result[env] =
            reason === "BadDeviceToken"
              ? "ok"
              : `${status} ${reason ?? ""}`.trim();
        } catch (error) {
          result[env] = `could not reach Apple: ${error.message}`;
        }
      }
      return result;
    },
  };
}
