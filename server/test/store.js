// The same SQL as on Cloudflare, on Node's own SQLite, so that rules are quick to test.
import { DatabaseSync } from "node:sqlite";
import { prepare } from "../src/schema.js";

export function openStore(db = new DatabaseSync(":memory:")) {
  prepare(
    (sql) => db.exec(sql),
    (sql) => db.prepare(sql).all(),
  );
  return {
    get: (sql, ...args) => db.prepare(sql).get(...args),
    all: (sql, ...args) => db.prepare(sql).all(...args),
    run: (sql, ...args) => {
      db.prepare(sql).run(...args);
    },
    transaction(fn) {
      db.exec("BEGIN");
      try {
        const result = fn();
        db.exec("COMMIT");
        return result;
      } catch (error) {
        db.exec("ROLLBACK");
        throw error;
      }
    },
  };
}
