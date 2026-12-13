BEGIN;

CREATE TYPE commerce."CustomerErasureSource" AS ENUM ('SHOPIFY', 'WOOCOMMERCE');
CREATE TYPE commerce."CustomerErasureStatus" AS ENUM ('PENDING', 'RUNNING', 'NEEDS_REVIEW');

CREATE TABLE commerce."CustomerErasure" (
  id TEXT PRIMARY KEY,
  "shopId" TEXT NOT NULL,
  source commerce."CustomerErasureSource" NOT NULL,
  "installationId" TEXT,
  "requestedAt" TIMESTAMPTZ(3) NOT NULL,
  "eventId" TEXT NOT NULL,
  status commerce."CustomerErasureStatus" NOT NULL DEFAULT 'PENDING',
  selectors JSONB NOT NULL,
  "receivedAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "deadlineAt" TIMESTAMPTZ(3) NOT NULL,
  "nextAttemptAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "attemptCount" INTEGER NOT NULL DEFAULT 0,
  "leaseToken" UUID,
  "leaseExpiresAt" TIMESTAMPTZ(3),
  "lastFailureCode" TEXT,
  CONSTRAINT "CustomerErasure_installation_check" CHECK (
    (source = 'SHOPIFY' AND "installationId" IS NULL)
    OR (source = 'WOOCOMMERCE' AND NULLIF(btrim("installationId"), '') IS NOT NULL)
  ),
  CONSTRAINT "CustomerErasure_selectors_check" CHECK (jsonb_typeof(selectors) = 'object'),
  CONSTRAINT "CustomerErasure_deadline_check" CHECK ("deadlineAt" = "receivedAt" + INTERVAL '720 hours'),
  CONSTRAINT "CustomerErasure_attempt_count_check" CHECK ("attemptCount" >= 0),
  CONSTRAINT "CustomerErasure_lease_check" CHECK (
    (status = 'RUNNING' AND "leaseToken" IS NOT NULL AND "leaseExpiresAt" IS NOT NULL)
    OR (status <> 'RUNNING' AND "leaseToken" IS NULL AND "leaseExpiresAt" IS NULL)
  )
);

CREATE UNIQUE INDEX "CustomerErasure_shopId_source_eventId_key"
  ON commerce."CustomerErasure" ("shopId", source, "eventId");
CREATE UNIQUE INDEX "CustomerErasure_running_shop_key"
  ON commerce."CustomerErasure" ("shopId") WHERE status = 'RUNNING';
CREATE INDEX "CustomerErasure_shopId_status_idx" ON commerce."CustomerErasure" ("shopId", status);
CREATE INDEX "CustomerErasure_status_nextAttemptAt_idx"
  ON commerce."CustomerErasure" (status, "nextAttemptAt");
CREATE INDEX "CustomerErasure_deadlineAt_idx" ON commerce."CustomerErasure" ("deadlineAt");

CREATE TABLE commerce."CustomerErasureStep" (
  "erasureId" TEXT NOT NULL,
  name TEXT NOT NULL,
  checkpoint JSONB,
  "doneAt" TIMESTAMPTZ(3),
  CONSTRAINT "CustomerErasureStep_pkey" PRIMARY KEY ("erasureId", name),
  CONSTRAINT "CustomerErasureStep_erasureId_fkey" FOREIGN KEY ("erasureId")
    REFERENCES commerce."CustomerErasure" (id) ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE commerce."CheckoutRecoveryAdmission" (
  id UUID PRIMARY KEY,
  "shopId" TEXT NOT NULL,
  source commerce."CustomerErasureSource" NOT NULL,
  "installationId" TEXT,
  "checkoutToken" TEXT,
  "cartToken" TEXT,
  "issuedAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "expiresAt" TIMESTAMPTZ(3) NOT NULL,
  "consumedAt" TIMESTAMPTZ(3),
  CONSTRAINT "CheckoutRecoveryAdmission_installation_check" CHECK (
    (source = 'SHOPIFY' AND "installationId" IS NULL)
    OR (source = 'WOOCOMMERCE' AND NULLIF(btrim("installationId"), '') IS NOT NULL)
  ),
  CONSTRAINT "CheckoutRecoveryAdmission_checkout_check" CHECK (
    ("checkoutToken" IS NULL OR btrim("checkoutToken") <> '')
    AND ("cartToken" IS NULL OR btrim("cartToken") <> '')
    AND ("checkoutToken" IS NOT NULL OR "cartToken" IS NOT NULL)
  ),
  CONSTRAINT "CheckoutRecoveryAdmission_expiry_check" CHECK ("expiresAt" > "issuedAt"),
  CONSTRAINT "CheckoutRecoveryAdmission_consumed_check" CHECK (
    "consumedAt" IS NULL OR ("consumedAt" >= "issuedAt" AND "consumedAt" < "expiresAt")
  )
);

CREATE INDEX "CheckoutRecoveryAdmission_checkout_scope_idx"
  ON commerce."CheckoutRecoveryAdmission" ("shopId", source, "installationId", "checkoutToken");
CREATE INDEX "CheckoutRecoveryAdmission_cart_scope_idx"
  ON commerce."CheckoutRecoveryAdmission" ("shopId", source, "installationId", "cartToken");
CREATE INDEX "CheckoutRecoveryAdmission_expiresAt_idx"
  ON commerce."CheckoutRecoveryAdmission" ("expiresAt");

ALTER TABLE commerce."CheckoutRecovery" ADD COLUMN "recoveryAdmissionId" UUID;

-- Call in the same transaction as the shared erasure guard and materialization.
-- Check the clock after obtaining the row lock, so a grant that expires while
-- another transaction holds the lock cannot be consumed.
CREATE FUNCTION commerce.consume_checkout_recovery_admission(
  grant_id UUID, shop_id TEXT, grant_source commerce."CustomerErasureSource",
  installation_id TEXT, checkout_token TEXT, cart_token TEXT
) RETURNS BOOLEAN LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
  consumed_at TIMESTAMPTZ(3);
BEGIN
  PERFORM 1 FROM commerce."CheckoutRecoveryAdmission" AS grant_row
  WHERE grant_row.id = grant_id AND grant_row."shopId" = shop_id
    AND grant_row.source = grant_source
    AND grant_row."installationId" IS NOT DISTINCT FROM installation_id
    AND grant_row."checkoutToken" IS NOT DISTINCT FROM checkout_token
    AND grant_row."cartToken" IS NOT DISTINCT FROM cart_token
    AND grant_row."consumedAt" IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN FALSE;
  END IF;

  consumed_at := clock_timestamp();
  UPDATE commerce."CheckoutRecoveryAdmission"
  SET "consumedAt" = consumed_at
  WHERE id = grant_id AND "consumedAt" IS NULL
    AND consumed_at >= "issuedAt" AND consumed_at < "expiresAt";
  RETURN FOUND;
END;
$$;

COMMIT;
