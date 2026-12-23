CREATE TYPE "billing"."PromotionEligibilityType" AS ENUM ('STANDARD', 'FIRST_PAID_BILLING_CYCLE');

ALTER TABLE "billing"."PromotionCampaign"
  DROP CONSTRAINT "PromotionCampaign_firstPaidCycle_plan_scope",
  ALTER COLUMN "firstPaidCycleOnly" DROP DEFAULT,
  ALTER COLUMN "firstPaidCycleOnly" TYPE "billing"."PromotionEligibilityType"
    USING (CASE WHEN "firstPaidCycleOnly" THEN 'FIRST_PAID_BILLING_CYCLE' ELSE 'STANDARD' END)::"billing"."PromotionEligibilityType";

ALTER TABLE "billing"."PromotionCampaign" RENAME COLUMN "firstPaidCycleOnly" TO "eligibilityType";

ALTER TABLE "billing"."PromotionCampaign"
  ALTER COLUMN "eligibilityType" SET DEFAULT 'STANDARD',
  ADD CONSTRAINT "PromotionCampaign_eligibility_plan_scope"
    CHECK ("eligibilityType" <> 'FIRST_PAID_BILLING_CYCLE' OR "scope" = 'PLAN');

CREATE OR REPLACE FUNCTION "billing"."require_promotion_grant_period"()
RETURNS TRIGGER LANGUAGE plpgsql
AS $$
DECLARE
  period_required BOOLEAN;
BEGIN
  SELECT "eligibilityType" = 'FIRST_PAID_BILLING_CYCLE' INTO period_required
  FROM "billing"."PromotionCampaign"
  WHERE "id" = NEW."campaignId";

  IF period_required IS DISTINCT FROM (NEW."billingPeriodId" IS NOT NULL) THEN
    RAISE EXCEPTION 'Promotional grant does not match its campaign expiry mode'
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
