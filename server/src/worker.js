// Cloudflare's side: receives requests, and gives the service its database,
// its notifications and a daily clean-up.
import { DurableObject } from "cloudflare:workers";
import { createApns } from "./apns.js";
import { createHandler, network, tooManyRequests } from "./http.js";
import { prepare } from "./schema.js";
import { createService } from "./service.js";

const DAY = 24 * 60 * 60 * 1000;

function createStore({ sql, transactionSync }) {
  return {
    get: (query, ...args) => sql.exec(query, ...args).toArray()[0],
    all: (query, ...args) => sql.exec(query, ...args).toArray(),
    run: (query, ...args) => {
      sql.exec(query, ...args).toArray();
    },
    transaction: transactionSync,
  };
}

export class Hub extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    const { storage } = ctx;
    prepare(
      (sql) => storage.sql.exec(sql),
      (sql) => storage.sql.exec(sql).toArray(),
    );
    const store = createStore({
      sql: storage.sql,
      transactionSync: (fn) => storage.transactionSync(fn),
    });

    const apns = env.APNS_KEY
      ? createApns({
          key: env.APNS_KEY,
          keyId: env.APNS_KEY_ID,
          teamId: env.APNS_TEAM_ID,
          topic: env.APNS_TOPIC,
          // Apple refuses new tokens made too often, and this object is often unloaded.
          cache: {
            get: () => storage.get("apns-jwt"),
            set: (value) => storage.put("apns-jwt", value),
          },
        })
      : undefined;

    this.service = createService({
      store,
      push: apns?.push,
      background: (promise) => ctx.waitUntil(promise),
    });
    this.handle = createHandler(this.service, {
      pushCheck: apns?.check,
      securityTxt: env.SECURITY_TXT,
    });
    ctx.blockConcurrencyWhile(async () => {
      if ((await storage.getAlarm()) === null)
        await storage.setAlarm(Date.now() + DAY);
    });
  }

  fetch(request) {
    return this.handle(request);
  }

  async alarm() {
    this.service.cleanUp();
    await this.ctx.storage.setAlarm(Date.now() + DAY);
  }
}

export default {
  async fetch(request, env) {
    // Before the one object that everyone shares, so that a flood from one network stops here.
    const key = network(request.headers.get("cf-connecting-ip"));
    if (env.REQUESTS && !(await env.REQUESTS.limit({ key })).success)
      return tooManyRequests();
    // A hint only: Cloudflare creates the database in Western Europe if it can.
    return env.HUB.get(env.HUB.idFromName("hub"), {
      locationHint: "weur",
    }).fetch(request);
  },
};
