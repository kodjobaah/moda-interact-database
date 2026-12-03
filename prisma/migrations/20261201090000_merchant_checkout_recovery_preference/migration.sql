-- Checkout Recovery remains plan-eligible, but merchants must explicitly
-- enable it before the feature can create recoveries or show checkout consent.
UPDATE billing."Feature"
SET "activationMode" = 'MERCHANT_OPT_IN',
    "systemRequired" = false,
    "active" = true,
    "updatedAt" = CURRENT_TIMESTAMP
WHERE "key" = 'checkout_recovery';

INSERT INTO billing."BillingPlanFeature" ("id", "planId", "featureId", "enabled")
SELECT 'merchant-checkout-recovery:' || plan.id, plan.id, feature.id, true
FROM billing."BillingPlan" plan
CROSS JOIN billing."Feature" feature
WHERE feature."key" = 'checkout_recovery'
ON CONFLICT ("planId", "featureId") DO UPDATE SET "enabled" = true;

-- A preference row cannot represent merchant permission after this migration.
-- Remove any legacy/manual values so every merchant must explicitly opt in.
DELETE FROM billing."ShopFeaturePreference"
WHERE "featureId" = (SELECT id FROM billing."Feature" WHERE "key" = 'checkout_recovery');

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM billing."Feature"
    WHERE "key" = 'checkout_recovery'
      AND "activationMode" = 'MERCHANT_OPT_IN'
      AND NOT "systemRequired"
      AND "active"
  ) OR EXISTS (
    SELECT 1 FROM billing."BillingPlan" plan
    WHERE NOT EXISTS (
      SELECT 1 FROM billing."BillingPlanFeature" mapping
      JOIN billing."Feature" feature ON feature.id = mapping."featureId"
      WHERE mapping."planId" = plan.id
        AND feature."key" = 'checkout_recovery'
        AND mapping."enabled"
    )
  ) OR EXISTS (
    SELECT 1 FROM billing."ShopFeaturePreference" preference
    JOIN billing."Feature" feature ON feature.id = preference."featureId"
    WHERE feature."key" = 'checkout_recovery'
  ) THEN
    RAISE EXCEPTION 'MERCHANT_CHECKOUT_RECOVERY_PREFERENCE_POSTCONDITION_FAILED';
  END IF;
END;
$$;
