-- Existing promotions keep their campaign-based expiration.
ALTER TABLE "billing"."PromotionCampaign"
  ADD COLUMN "firstPaidCycleOnly" BOOLEAN NOT NULL DEFAULT FALSE,
  ADD CONSTRAINT "PromotionCampaign_firstPaidCycle_plan_scope"
    CHECK (NOT "firstPaidCycleOnly" OR "scope" = 'PLAN');

ALTER TABLE "billing"."BillingPeriod"
  ADD COLUMN "openingPlanId" TEXT,
  ADD CONSTRAINT "BillingPeriod_id_shopId_key" UNIQUE ("id", "shopId");

ALTER TABLE "billing"."PromotionalCreditGrant"
  ADD COLUMN "billingPeriodId" TEXT,
  ADD CONSTRAINT "PromotionalCreditGrant_billingPeriodId_shopId_fkey"
    FOREIGN KEY ("billingPeriodId", "shopId")
    REFERENCES "billing"."BillingPeriod" ("id", "shopId")
    ON DELETE RESTRICT ON UPDATE CASCADE;

CREATE UNIQUE INDEX "PromotionalCreditGrant_billingPeriodId_key"
  ON "billing"."PromotionalCreditGrant" ("billingPeriodId");

-- Reject claims from older app versions that do not bind first-cycle grants.
CREATE FUNCTION "billing"."require_promotion_grant_period"()
RETURNS TRIGGER LANGUAGE plpgsql
AS $$
DECLARE
  period_required BOOLEAN;
BEGIN
  SELECT "firstPaidCycleOnly" INTO period_required
  FROM "billing"."PromotionCampaign"
  WHERE "id" = NEW."campaignId";

  IF period_required IS DISTINCT FROM (NEW."billingPeriodId" IS NOT NULL) THEN
    RAISE EXCEPTION 'Promotional grant does not match its campaign expiry mode'
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER "PromotionalCreditGrant_require_period"
BEFORE INSERT OR UPDATE OF "campaignId", "billingPeriodId"
ON "billing"."PromotionalCreditGrant"
FOR EACH ROW EXECUTE FUNCTION "billing"."require_promotion_grant_period"();

-- Woo plan changes may update the current plan on the same period. Keep the
-- opening plan as separate evidence. Existing periods with no evidence stay
-- ineligible for a first-cycle promotion.
CREATE FUNCTION "billing"."snapshot_billing_period_opening_plan"()
RETURNS TRIGGER LANGUAGE plpgsql
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW."openingPlanId" := NEW."planId";
  ELSIF NEW."openingPlanId" IS DISTINCT FROM OLD."openingPlanId" THEN
    RAISE EXCEPTION 'The billing period opening plan is immutable'
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER "BillingPeriod_opening_plan_snapshot"
BEFORE INSERT OR UPDATE OF "openingPlanId"
ON "billing"."BillingPeriod"
FOR EACH ROW EXECUTE FUNCTION "billing"."snapshot_billing_period_opening_plan"();
