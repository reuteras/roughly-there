const SCHEMA = `
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  token_hash TEXT NOT NULL UNIQUE,
  public_key TEXT NOT NULL,
  daily_max INTEGER NOT NULL DEFAULT 3,
  apns_token TEXT,
  apns_env TEXT,
  location_token TEXT,
  status TEXT,
  status_expires_at INTEGER,
  status_revision INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  last_seen INTEGER,
  was_paired INTEGER NOT NULL DEFAULT 1,
  exact_requests INTEGER
);
CREATE TABLE IF NOT EXISTS invites (
  id TEXT PRIMARY KEY,
  inviter TEXT NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  time_zone TEXT NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS pairs (
  id TEXT PRIMARY KEY,
  a TEXT NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  b TEXT NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  time_zone TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  approved INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS checks (
  id TEXT PRIMARY KEY,
  pair_id TEXT NOT NULL REFERENCES pairs(id) ON DELETE CASCADE,
  requester TEXT NOT NULL,
  target TEXT NOT NULL,
  day TEXT NOT NULL,
  state TEXT NOT NULL,
  source TEXT,
  answer TEXT,
  created_at INTEGER NOT NULL,
  answered_at INTEGER,
  notified INTEGER NOT NULL DEFAULT 0,
  waiting TEXT,
  exact INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS checks_by_day ON checks (pair_id, requester, day);
`;

// Columns added after the first version. A database made before then lacks them.
const ADDED = [
  ["pairs", "approved", "INTEGER NOT NULL DEFAULT 0"],
  ["checks", "notified", "INTEGER NOT NULL DEFAULT 0"],
  ["checks", "waiting", "TEXT"],
  ["users", "location_token", "TEXT"],
  ["users", "status_revision", "INTEGER NOT NULL DEFAULT 0"],
  // Not known for accounts from before, so they count as seen at the next clean-up, and get the longer time.
  ["users", "last_seen", "INTEGER"],
  ["users", "was_paired", "INTEGER NOT NULL DEFAULT 1"],
  // Whether the owner allows them. Null for an app that is too old to know what they are.
  ["users", "exact_requests", "INTEGER"],
  ["checks", "exact", "INTEGER NOT NULL DEFAULT 0"],
];

/** Creates or updates the tables. Safe to run at every start. */
export function prepare(exec, all) {
  exec(SCHEMA);
  for (const [table, column, type] of ADDED) {
    const columns = all(`PRAGMA table_info(${table})`);
    if (!columns.some(({ name }) => name === column))
      exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${type}`);
  }
}
