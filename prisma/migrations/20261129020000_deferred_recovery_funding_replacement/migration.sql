-- Preserve the canonical reservation ID while recording its previous funding owner.
CREATE TABLE billing."DeferredRecoveryFundingReplacement" (
  id TEXT PRIMARY KEY,
  "reservationId" TEXT NOT NULL,
  "shopId" TEXT NOT NULL,
  "outreachAttemptId" TEXT NOT NULL,
  "outboundMessageId" TEXT,
  "previousSourceKey" TEXT NOT NULL,
  "replacementSourceKey" TEXT NOT NULL,
  "previousOwnership" JSONB NOT NULL,
  "replacementOwnership" JSONB NOT NULL,
  "previousUsageBillingPeriodId" TEXT,
  "replacementUsageBillingPeriodId" TEXT,
  "deferredAt" TIMESTAMPTZ(3) NOT NULL,
  "replacedAt" TIMESTAMPTZ(3) NOT NULL,
  CONSTRAINT "DeferredRecoveryFundingReplacement_reservationId_shopId_fkey"
    FOREIGN KEY ("reservationId", "shopId") REFERENCES billing."UsageReservation" (id, "shopId") ON DELETE CASCADE ON UPDATE NO ACTION,
  CONSTRAINT "DeferredRecoveryFundingReplacement_changed_check" CHECK (
    jsonb_typeof("previousOwnership") = 'object' AND jsonb_typeof("replacementOwnership") = 'object'
    AND ("previousSourceKey" <> "replacementSourceKey" OR "previousOwnership" <> "replacementOwnership")
    AND "replacedAt" >= "deferredAt"
  )
);
CREATE INDEX "DeferredRecoveryFundingReplacement_reservationId_replacedAt_idx"
  ON billing."DeferredRecoveryFundingReplacement" ("reservationId", "replacedAt");
CREATE INDEX "DeferredRecoveryFundingReplacement_shopId_previousSourceKey_idx"
  ON billing."DeferredRecoveryFundingReplacement" ("shopId", "previousSourceKey");

-- A marked reservation may change owner only via an audited, atomic rebind.
-- Ordinary reservation ownership and its existing transitions are untouched.
CREATE FUNCTION billing.guard_deferred_recovery_funding_replacement() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD."marketingDeferredAt" IS NOT NULL AND ROW(OLD."sourceKey", OLD."counterId", OLD."billingPeriodEntitlementCounterId", OLD."purchasedCreditPurchaseId", OLD."promotionalCreditGrantId")
    IS DISTINCT FROM ROW(NEW."sourceKey", NEW."counterId", NEW."billingPeriodEntitlementCounterId", NEW."purchasedCreditPurchaseId", NEW."promotionalCreditGrantId") THEN
    IF NEW.status <> 'RESERVED' OR NEW."marketingDeferredAt" IS NOT NULL OR NEW."shopId" <> OLD."shopId" OR NEW.quantity <> OLD.quantity
      OR NOT EXISTS (SELECT 1 FROM billing."DeferredRecoveryFundingReplacement" e
        WHERE e."reservationId" = OLD.id AND e."shopId" = OLD."shopId"
          AND e."deferredAt" = OLD."marketingDeferredAt"
          AND e."previousSourceKey" = OLD."sourceKey" AND e."replacementSourceKey" = NEW."sourceKey"
          AND e."previousOwnership" = jsonb_build_object('counterId', OLD."counterId", 'billingPeriodEntitlementCounterId', OLD."billingPeriodEntitlementCounterId", 'purchasedCreditPurchaseId', OLD."purchasedCreditPurchaseId", 'promotionalCreditGrantId', OLD."promotionalCreditGrantId")
          AND e."replacementOwnership" = jsonb_build_object('counterId', NEW."counterId", 'billingPeriodEntitlementCounterId', NEW."billingPeriodEntitlementCounterId", 'purchasedCreditPurchaseId', NEW."purchasedCreditPurchaseId", 'promotionalCreditGrantId', NEW."promotionalCreditGrantId")) THEN
      RAISE EXCEPTION 'DEFERRED_RECOVERY_FUNDING_REPLACEMENT_REQUIRES_AUDIT' USING ERRCODE='23514';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER "UsageReservation_deferred_funding_replacement_guard"
  BEFORE UPDATE ON billing."UsageReservation" FOR EACH ROW EXECUTE FUNCTION billing.guard_deferred_recovery_funding_replacement();

-- Keep the original source evidence intact across subsequent replacements.
-- Deletion still follows the existing canonical reservation retention policy.
CREATE FUNCTION billing.reject_deferred_recovery_funding_audit_update() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'DEFERRED_RECOVERY_FUNDING_REPLACEMENT_AUDIT_IMMUTABLE' USING ERRCODE='23514';
END $$;
CREATE TRIGGER "DeferredRecoveryFundingReplacement_immutable"
  BEFORE UPDATE ON billing."DeferredRecoveryFundingReplacement" FOR EACH ROW EXECUTE FUNCTION billing.reject_deferred_recovery_funding_audit_update();
