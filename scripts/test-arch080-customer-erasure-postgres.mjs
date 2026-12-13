import assert from "node:assert/strict";
import { execFile, execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { readFileSync, readdirSync } from "node:fs";
import { setTimeout as delay } from "node:timers/promises";
import { promisify } from "node:util";

const container = `moda-arch080-${randomUUID()}`;
const target = "20261213000000_customer_erasure";
const migrations = new URL("../prisma/migrations/", import.meta.url);
const fixture = readFileSync(new URL("./fixtures/arch080-customer-erasure.sql", import.meta.url), "utf8");
const names = readdirSync(migrations, { withFileTypes: true })
  .filter((entry) => entry.isDirectory() && entry.name <= target)
  .map((entry) => entry.name)
  .sort();
assert.equal(names.at(-1), target);

function docker(args, options = {}) {
  return execFileSync("docker", args, { encoding: "utf8", maxBuffer: 24 * 1024 ** 2, ...options });
}

function psqlArgs(database) {
  return ["exec", "-i", container, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1",
    "-h", "127.0.0.1", "-U", "postgres", "-d", database];
}

function psql(database, input) {
  return docker(psqlArgs(database), { input }).trim();
}

function apply(database, name) {
  try {
    psql(database, readFileSync(new URL(`${name}/migration.sql`, migrations), "utf8"));
  } catch (cause) {
    throw new Error(`Migration failed in ${database}: ${name}`, { cause });
  }
}

const legacy = `
INSERT INTO commerce."Shop" (id, domain, "shopifyShopId", platform, status, "updatedAt")
VALUES ('arch080-legacy', 'arch080-legacy.myshopify.com',
        'gid://shopify/Shop/9800802', 'SHOPIFY', 'ACTIVE', now());
INSERT INTO commerce."CheckoutRecovery" (
  id, "shopId", "checkoutToken", generation, "lastExternalActivityAt", "updatedAt"
) VALUES ('arch080-legacy-recovery', 'arch080-legacy', 'legacy-checkout', 3, now(), now());
`;
const compete = `SELECT commerce.consume_checkout_recovery_admission(
  '08000000-0000-4000-8000-000000000011', 'arch080-woo', 'WOOCOMMERCE',
  'install-1', 'checkout-1', 'cart-1');`;

docker(["run", "-d", "--pull=never", "--name", container, "--network", "none",
  "-e", "POSTGRES_HOST_AUTH_METHOD=trust", "pgvector/pgvector:pg17"]);
try {
  for (let i = 0; ; i++) {
    try {
      docker(["exec", container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres"], { stdio: "ignore" });
      break;
    } catch (error) {
      if (i === 59) throw error;
      await delay(1000);
    }
  }

  // Template contains the actual complete migration chain through the previous release.
  psql("postgres", "CREATE DATABASE arch080_previous;");
  for (const name of names.slice(0, -1)) apply("arch080_previous", name);

  for (const database of ["arch080_fresh", "arch080_upgrade"]) {
    psql("postgres", `CREATE DATABASE ${database} TEMPLATE arch080_previous;`);
    if (database === "arch080_upgrade") psql(database, legacy);
    apply(database, target);
    if (database === "arch080_upgrade") {
      assert.equal(psql(database, `SELECT generation, "checkoutToken", "recoveryAdmissionId" IS NULL
        FROM commerce."CheckoutRecovery" WHERE id = 'arch080-legacy-recovery';`), "3|legacy-checkout|t");
    } else {
      assert.equal(psql(database, 'SELECT count(*) FROM commerce."CheckoutRecoveryAdmission";'), "0");
    }

    psql(database, fixture);
    const results = await Promise.all(Array.from({ length: 2 }, () =>
      promisify(execFile)("docker", [...psqlArgs(database), "-c", compete], { encoding: "utf8" })));
    assert.deepEqual(results.map(({ stdout }) => stdout.trim()).sort(), ["f", "t"]);
    apply(database, "20261213010000_customer_erasure_consent_purge");
    psql(database, readFileSync(new URL("./fixtures/arch080-customer-erasure-consent-purge.sql", import.meta.url), "utf8"));
    console.log(`PASS ${database} erasure schema, scopes, leases, concurrent admission and scoped consent purge`);
  }
} finally {
  docker(["rm", "-f", container]);
}
