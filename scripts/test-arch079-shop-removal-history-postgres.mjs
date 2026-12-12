import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { readFileSync, readdirSync } from "node:fs";
import { setTimeout as delay } from "node:timers/promises";

const container = `moda-arch079-history-${randomUUID()}`;
const database = "arch079_history_fixture";
const history = "20261212130000_shop_removal_immutable_history";
const target = "20261212140000_shop_removal_incident_history";
const migrations = new URL("../prisma/migrations/", import.meta.url);
const docker = (args, options = {}) =>
  execFileSync("docker", args, { encoding: "utf8", maxBuffer: 24 * 1024 ** 2, ...options });
const psql = (input) =>
  docker(["exec", "-i", container, "psql", "-X", "-q", "-v", "ON_ERROR_STOP=1",
    "-h", "127.0.0.1", "-U", "postgres", "-d", database], { input });
const names = readdirSync(migrations, { withFileTypes: true })
  .filter((entry) => entry.isDirectory() && entry.name <= target)
  .map((entry) => entry.name)
  .sort();
assert.equal(names.at(-1), target);
const migration = readFileSync(new URL(`${history}/migration.sql`, migrations), "utf8");
const incidents = readFileSync(new URL(`${target}/migration.sql`, migrations), "utf8");
assert.doesNotMatch(migration + incidents, /DISABLE\s+TRIGGER|session_replication_role|SECURITY\s+DEFINER/i);
assert.match(migration, /e\.type = 'REMOVAL_STARTED'/);
assert.match(migration, /pg_trigger_depth\(\) = 2/);
assert.doesNotMatch(migration, /\b(?:set_config|current_setting)\s*\(|\bSET\s+moda\./i);
if (process.argv[2] === "--static") {
  console.log("PASS immutable history migration guard contract");
  process.exit(0);
}

docker(["run", "-d", "--pull=never", "--name", container, "--network", "none",
  "-e", "POSTGRES_HOST_AUTH_METHOD=trust", "-e", `POSTGRES_DB=${database}`, "pgvector/pgvector:pg17"]);
try {
  for (let i = 0; ; i++) {
    try {
      docker(["exec", container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres"],
        { stdio: "ignore" });
      break;
    } catch (error) {
      if (i === 59) throw error;
      await delay(1000);
    }
  }
  for (const name of names) {
    try {
      psql(readFileSync(new URL(`${name}/migration.sql`, migrations), "utf8"));
    } catch (cause) {
      throw new Error(`Disposable PostgreSQL migration failed: ${name}`, { cause });
    }
  }
  psql(readFileSync(new URL("./fixtures/arch079-shop-removal-history.sql", import.meta.url), "utf8"));
  console.log("PASS immutable history purge with claims, retries and two shop fixtures");
} finally {
  docker(["rm", "-f", container]);
}
