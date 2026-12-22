ALTER TABLE billing."PlatformBillingPolicy"
  ADD COLUMN "dailyLifetimeFreeRecoveryLimit" INTEGER,
  ADD CONSTRAINT "PlatformBillingPolicy_dailyLifetimeFreeRecoveryLimit_nonnegative"
    CHECK ("dailyLifetimeFreeRecoveryLimit" >= 0);

CREATE TABLE billing."PlatformLifetimeCreditDay" (
  "day" DATE PRIMARY KEY,
  "reservedQuantity" INTEGER NOT NULL DEFAULT 0 CHECK ("reservedQuantity" >= 0),
  "committedQuantity" INTEGER NOT NULL DEFAULT 0 CHECK ("committedQuantity" >= 0)
);

ALTER TABLE billing."UsageReservation"
  ADD COLUMN "lifetimeCreditDay" DATE,
  ADD CONSTRAINT "UsageReservation_lifetimeCreditDay_fkey"
    FOREIGN KEY ("lifetimeCreditDay") REFERENCES billing."PlatformLifetimeCreditDay" ("day")
    ON DELETE RESTRICT ON UPDATE CASCADE;

CREATE INDEX "UsageReservation_lifetimeCreditDay_idx"
  ON billing."UsageReservation" ("lifetimeCreditDay");

-- Settle with the existing reservation so confirmation and proven release
-- update the daily total in the same transaction.
CREATE FUNCTION billing.settle_platform_lifetime_credit_day()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF OLD."lifetimeCreditDay" IS NULL
    OR OLD.status NOT IN ('RESERVED', 'AMBIGUOUS')
    OR NEW.status NOT IN ('COMMITTED', 'RELEASED') THEN
    RETURN NULL;
  END IF;

  UPDATE billing."PlatformLifetimeCreditDay"
  SET "reservedQuantity" = "reservedQuantity" - OLD.quantity,
      "committedQuantity" = "committedQuantity" +
        CASE WHEN NEW.status = 'COMMITTED' THEN OLD.quantity ELSE 0 END
  WHERE "day" = OLD."lifetimeCreditDay";
  RETURN NULL;
END;
$$;

CREATE TRIGGER "UsageReservation_settlePlatformLifetimeCreditDay"
AFTER UPDATE OF status ON billing."UsageReservation"
FOR EACH ROW EXECUTE FUNCTION billing.settle_platform_lifetime_credit_day();
