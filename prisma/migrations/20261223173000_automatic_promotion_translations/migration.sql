ALTER TYPE "billing"."MerchantPricingTranslationEntityKind" ADD VALUE 'PROMOTION';

ALTER TABLE "billing"."MerchantPricingTranslationRun"
  ALTER COLUMN "shopifyPlanHandle" DROP NOT NULL,
  ADD COLUMN "promotionCampaignId" TEXT,
  ADD CONSTRAINT "MerchantPricingTranslationRun_campaign_fkey"
    FOREIGN KEY ("promotionCampaignId") REFERENCES "billing"."PromotionCampaign" ("id")
    ON DELETE CASCADE ON UPDATE CASCADE,
  ADD CONSTRAINT "MerchantPricingTranslationRun_target_check"
    CHECK (num_nonnulls("shopifyPlanHandle", "promotionCampaignId") = 1);

CREATE INDEX "MerchantPricingTranslationRun_campaign_requested_idx"
  ON "billing"."MerchantPricingTranslationRun" ("promotionCampaignId", "requestedAt");

CREATE UNIQUE INDEX "MerchantPricingTranslationRun_active_campaign_key"
  ON "billing"."MerchantPricingTranslationRun" ("promotionCampaignId")
  WHERE "promotionCampaignId" IS NOT NULL
    AND "status" IN ('PENDING', 'PROCESSING', 'READY_TO_APPLY');

ALTER TABLE "billing"."MerchantPricingTranslationItem"
  DROP CONSTRAINT "MerchantPricingTranslationItem_entity_field_check",
  ADD CONSTRAINT "MerchantPricingTranslationItem_entity_field_check"
    CHECK (
      ("sourceEntityKind" = 'PLAN' AND "sourceContentKey" IS NULL AND "sourceField" = 'DESCRIPTION')
      OR ("sourceEntityKind" = 'HIGHLIGHT' AND "sourceContentKey" IS NOT NULL)
      OR ("sourceEntityKind"::text = 'PROMOTION' AND "sourceContentKey" IS NULL)
    );

CREATE UNIQUE INDEX "MerchantPricingTranslationItem_unkeyed_field_locale_key"
  ON "billing"."MerchantPricingTranslationItem"
    ("runId", "sourceEntityKind", "sourceField", "targetLanguageTag")
  WHERE "sourceContentKey" IS NULL;
