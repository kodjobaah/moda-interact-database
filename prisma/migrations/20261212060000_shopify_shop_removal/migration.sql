BEGIN;

CREATE TYPE "commerce"."ShopRemovalStatus" AS ENUM ('INSTALLED', 'UNINSTALLED', 'PENDING_REMOVAL', 'REMOVING', 'REMOVED');

CREATE TYPE "commerce"."ShopRemovalEventType" AS ENUM ('UNINSTALLED', 'REDACT_RECEIVED', 'REDACT_IGNORED', 'REINSTALLED', 'REMOVAL_CANCELLED', 'REMOVAL_STARTED', 'REMOVAL_FAILED', 'REMOVAL_COMPLETED', 'LIFETIME_CREDITS_ASSIGNED');

CREATE TABLE "commerce"."ShopRemoval" (
    "id" TEXT NOT NULL,
    CONSTRAINT "ShopRemoval_pkey" PRIMARY KEY ("id"),
    "shopifyShopId" TEXT NOT NULL,
    "shopDomain" TEXT NOT NULL,
    "activeShopId" TEXT,
    "status" "commerce"."ShopRemovalStatus" NOT NULL DEFAULT 'INSTALLED',
    "installationGeneration" INTEGER NOT NULL DEFAULT 1,
    "uninstallCount" INTEGER NOT NULL DEFAULT 0,
    "remainingLifetimeCredits" INTEGER,
    "uninstalledAt" TIMESTAMPTZ(3),
    "redactReceivedAt" TIMESTAMPTZ(3),
    "removalDueAt" TIMESTAMPTZ(3),
    "removalDeadlineAt" TIMESTAMPTZ(3),
    "lastRemovalCompletedAt" TIMESTAMPTZ(3),
    "removalAttemptId" TEXT,
    "removalLeaseExpiresAt" TIMESTAMPTZ(3),
    "nextRemovalAttemptAt" TIMESTAMPTZ(3),
    "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMPTZ(3) NOT NULL,
    CONSTRAINT "ShopRemoval_check_1" CHECK ("shopifyShopId" ~ '^[1-9][0-9]*$'),
    CONSTRAINT "ShopRemoval_check_2" CHECK ("installationGeneration" >= 1),
    CONSTRAINT "ShopRemoval_check_3" CHECK ("uninstallCount" >= 0),
    CONSTRAINT "ShopRemoval_check_4" CHECK ("remainingLifetimeCredits" >= 0),
    CONSTRAINT "ShopRemoval_check_5" CHECK (("removalDueAt" IS NULL AND "removalDeadlineAt" IS NULL) OR ("uninstalledAt" IS NOT NULL AND "removalDueAt" IS NOT NULL AND "removalDeadlineAt" IS NOT NULL AND "uninstalledAt" <= "removalDueAt" AND "removalDueAt" <= "removalDeadlineAt")),
    CONSTRAINT "ShopRemoval_check_6" CHECK ("status" NOT IN ('PENDING_REMOVAL', 'REMOVING') OR ("uninstalledAt" IS NOT NULL AND "redactReceivedAt" IS NOT NULL AND "removalDueAt" IS NOT NULL AND "removalDeadlineAt" IS NOT NULL)),
    CONSTRAINT "ShopRemoval_check_7" CHECK (("removalAttemptId" IS NULL) = ("removalLeaseExpiresAt" IS NULL))
);

CREATE UNIQUE INDEX "ShopRemoval_shopifyShopId_key" ON "commerce"."ShopRemoval" ("shopifyShopId");

CREATE UNIQUE INDEX "ShopRemoval_activeShopId_key" ON "commerce"."ShopRemoval" ("activeShopId");

CREATE INDEX "ShopRemoval_shopDomain_idx" ON "commerce"."ShopRemoval" ("shopDomain");

CREATE INDEX "ShopRemoval_status_removalDueAt_idx" ON "commerce"."ShopRemoval" ("status", "removalDueAt");

CREATE INDEX "ShopRemoval_status_removalDeadlineAt_idx" ON "commerce"."ShopRemoval" ("status", "removalDeadlineAt");

CREATE TABLE "commerce"."ShopRemovalEvent" (
    "id" TEXT NOT NULL,
    CONSTRAINT "ShopRemovalEvent_pkey" PRIMARY KEY ("id"),
    "shopRemovalId" TEXT NOT NULL,
    "type" "commerce"."ShopRemovalEventType" NOT NULL,
    "installationGeneration" INTEGER NOT NULL,
    "deduplicationKey" TEXT NOT NULL,
    "occurredAt" TIMESTAMPTZ(3) NOT NULL,
    "recordedAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "shopifyEventId" TEXT,
    "removalAttemptId" TEXT,
    "failureCode" TEXT,
    "previousLifetimeCredits" INTEGER,
    "configuredAllowance" INTEGER,
    "assignedLifetimeCredits" INTEGER,
    CONSTRAINT "ShopRemovalEvent_shopRemovalId_fkey" FOREIGN KEY ("shopRemovalId") REFERENCES "commerce"."ShopRemoval"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT "ShopRemovalEvent_check_1" CHECK ("installationGeneration" >= 1),
    CONSTRAINT "ShopRemovalEvent_check_2" CHECK ("previousLifetimeCredits" >= 0 AND "configuredAllowance" >= 0 AND "assignedLifetimeCredits" >= 0),
    CONSTRAINT "ShopRemovalEvent_check_3" CHECK ("failureCode" ~ '^[A-Z][A-Z0-9_]{0,63}$')
);

CREATE UNIQUE INDEX "ShopRemovalEvent_shopRemovalId_deduplicationKey_key" ON "commerce"."ShopRemovalEvent" ("shopRemovalId", "deduplicationKey");

CREATE INDEX "ShopRemovalEvent_generation_time_idx" ON "commerce"."ShopRemovalEvent" ("shopRemovalId", "installationGeneration", "occurredAt");

CREATE TABLE "commerce"."ShopRemovalCleanupStep" (
    "id" TEXT NOT NULL,
    CONSTRAINT "ShopRemovalCleanupStep_pkey" PRIMARY KEY ("id"),
    "shopRemovalId" TEXT NOT NULL,
    "installationGeneration" INTEGER NOT NULL,
    "stepKey" TEXT NOT NULL,
    "locator" JSONB NOT NULL,
    "completedAt" TIMESTAMPTZ(3),
    "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "ShopRemovalCleanupStep_shopRemovalId_fkey" FOREIGN KEY ("shopRemovalId") REFERENCES "commerce"."ShopRemoval"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT "ShopRemovalCleanupStep_check_1" CHECK ("installationGeneration" >= 1)
);

CREATE UNIQUE INDEX "ShopRemovalCleanupStep_generation_step_key" ON "commerce"."ShopRemovalCleanupStep" ("shopRemovalId", "installationGeneration", "stepKey");

CREATE TABLE "commerce"."ShopRemovalPolicy" (
    "id" TEXT NOT NULL DEFAULT 'default',
    CONSTRAINT "ShopRemovalPolicy_pkey" PRIMARY KEY ("id"),
    "removalDelaySeconds" INTEGER NOT NULL DEFAULT 2505600,
    "schedulerIntervalMinutes" INTEGER NOT NULL DEFAULT 60,
    "updatedAt" TIMESTAMPTZ(3) NOT NULL,
    CONSTRAINT "ShopRemovalPolicy_check_1" CHECK ("id" = 'default'),
    CONSTRAINT "ShopRemovalPolicy_check_2" CHECK ("removalDelaySeconds" BETWEEN 0 AND 2505600),
    CONSTRAINT "ShopRemovalPolicy_check_3" CHECK ("schedulerIntervalMinutes" BETWEEN 1 AND 1440)
);

CREATE FUNCTION "commerce"."reject_shop_removal_history_change"() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog
AS $$
BEGIN
    RAISE EXCEPTION 'Shop removal history is retained' USING ERRCODE = '23514';
END;
$$;

CREATE TRIGGER shop_removal_no_delete
BEFORE DELETE ON "commerce"."ShopRemoval"
FOR EACH ROW EXECUTE FUNCTION "commerce"."reject_shop_removal_history_change"();

CREATE TRIGGER shop_removal_event_append_only
BEFORE UPDATE OR DELETE ON "commerce"."ShopRemovalEvent"
FOR EACH ROW EXECUTE FUNCTION "commerce"."reject_shop_removal_history_change"();

CREATE TRIGGER shop_removal_no_truncate
BEFORE TRUNCATE ON "commerce"."ShopRemoval"
FOR EACH STATEMENT EXECUTE FUNCTION "commerce"."reject_shop_removal_history_change"();

CREATE TRIGGER shop_removal_event_no_truncate
BEFORE TRUNCATE ON "commerce"."ShopRemovalEvent"
FOR EACH STATEMENT EXECUTE FUNCTION "commerce"."reject_shop_removal_history_change"();

INSERT INTO "commerce"."ShopRemovalPolicy" ("id", "updatedAt")
VALUES ('default', CURRENT_TIMESTAMP);
COMMIT;
