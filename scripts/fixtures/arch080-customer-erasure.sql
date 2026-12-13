CREATE FUNCTION pg_temp.expect_failure(statement TEXT, expected TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE statement;
  RAISE EXCEPTION 'Expected SQLSTATE %', expected;
EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE <> expected THEN RAISE; END IF;
END;
$$;

INSERT INTO commerce."CustomerErasure" (
  id, "shopId", source, "installationId", "requestedAt", "eventId", selectors, "deadlineAt"
) VALUES
  ('shopify-erasure', 'arch080-shopify', 'SHOPIFY', NULL, now(), 'event-1', '{}', now() + interval '720 hours'),
  ('woo-erasure', 'arch080-woo', 'WOOCOMMERCE', 'install-1', now(), 'event-1', '{}', now() + interval '720 hours'),
  ('second-erasure', 'arch080-shopify', 'SHOPIFY', NULL, now(), 'event-2', '{}', now() + interval '720 hours');

SELECT pg_temp.expect_failure(
  'UPDATE commerce."CustomerErasure" SET "eventId" = ''event-1'' WHERE id = ''second-erasure''', '23505');
SELECT pg_temp.expect_failure(
  'UPDATE commerce."CustomerErasure" SET "deadlineAt" = "receivedAt" WHERE id = ''shopify-erasure''', '23514');
SELECT pg_temp.expect_failure(
  'UPDATE commerce."CustomerErasure" SET "attemptCount" = -1 WHERE id = ''shopify-erasure''', '23514');
SELECT pg_temp.expect_failure(
  'UPDATE commerce."CustomerErasure" SET "installationId" = NULL WHERE id = ''woo-erasure''', '23514');
SELECT pg_temp.expect_failure(
  'UPDATE commerce."CustomerErasure" SET "installationId" = ''install-1'' WHERE id = ''shopify-erasure''', '23514');
SELECT pg_temp.expect_failure(
  'UPDATE commerce."CustomerErasure" SET status = ''RUNNING'' WHERE id = ''shopify-erasure''', '23514');
SELECT pg_temp.expect_failure(
  'UPDATE commerce."CustomerErasure" SET "leaseExpiresAt" = now() WHERE id = ''shopify-erasure''', '23514');

UPDATE commerce."CustomerErasure"
SET status = 'RUNNING', "leaseToken" = '08000000-0000-4000-8000-000000000001',
    "leaseExpiresAt" = now() + interval '1 minute'
WHERE id IN ('shopify-erasure', 'woo-erasure');
SELECT pg_temp.expect_failure($sql$
  UPDATE commerce."CustomerErasure"
  SET status = 'RUNNING', "leaseToken" = '08000000-0000-4000-8000-000000000002',
      "leaseExpiresAt" = now() + interval '1 minute'
  WHERE id = 'second-erasure'
$sql$, '23505');

INSERT INTO commerce."CustomerErasureStep" ("erasureId", name)
VALUES ('shopify-erasure', 'SNAPSHOT_SCOPE'), ('woo-erasure', 'SNAPSHOT_SCOPE');

-- Deleting the operational shop must not cascade into a running task.
INSERT INTO commerce."Shop" (id, domain, "shopifyShopId", platform, status, "updatedAt")
VALUES ('arch080-shopify', 'arch080-shopify.myshopify.com',
        'gid://shopify/Shop/9800801', 'SHOPIFY', 'ACTIVE', now())
ON CONFLICT (id) DO NOTHING;
DELETE FROM commerce."Shop" WHERE id = 'arch080-shopify';
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM commerce."CustomerErasureStep" WHERE "erasureId" = 'shopify-erasure') THEN
    RAISE EXCEPTION 'Shop deletion removed an erasure checkpoint';
  END IF;
END;
$$;

DELETE FROM commerce."CustomerErasure" WHERE id = 'shopify-erasure';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM commerce."CustomerErasureStep" WHERE "erasureId" = 'shopify-erasure')
     OR NOT EXISTS (SELECT 1 FROM commerce."CustomerErasureStep" WHERE "erasureId" = 'woo-erasure') THEN
    RAISE EXCEPTION 'Completion cleanup crossed an erasure boundary';
  END IF;
END;
$$;

INSERT INTO commerce."CheckoutRecoveryAdmission" (
  id, "shopId", source, "installationId", "checkoutToken", "cartToken", "issuedAt", "expiresAt"
) VALUES
  ('08000000-0000-4000-8000-000000000010', 'arch080-shopify', 'SHOPIFY', NULL, 'checkout-1', 'cart-1', now(), now() + interval '5 minutes'),
  ('08000000-0000-4000-8000-000000000011', 'arch080-woo', 'WOOCOMMERCE', 'install-1', 'checkout-1', 'cart-1', now(), now() + interval '5 minutes'),
  ('08000000-0000-4000-8000-000000000012', 'arch080-woo', 'WOOCOMMERCE', 'install-1', NULL, 'cart-1', now() - interval '2 minutes', now() - interval '1 minute');

SELECT pg_temp.expect_failure(
  'UPDATE commerce."CheckoutRecoveryAdmission" SET "cartToken" = NULL WHERE "checkoutToken" IS NULL', '23514');
SELECT pg_temp.expect_failure(
  'UPDATE commerce."CheckoutRecoveryAdmission" SET "expiresAt" = "issuedAt"', '23514');
SELECT pg_temp.expect_failure(
  'UPDATE commerce."CheckoutRecoveryAdmission" SET "consumedAt" = "expiresAt"', '23514');

DO $$
BEGIN
  IF commerce.consume_checkout_recovery_admission(
      '08000000-0000-4000-8000-000000000010', 'arch080-woo', 'SHOPIFY', NULL, 'checkout-1', 'cart-1')
    OR commerce.consume_checkout_recovery_admission(
      '08000000-0000-4000-8000-000000000011', 'arch080-woo', 'SHOPIFY', NULL, 'checkout-1', 'cart-1')
    OR commerce.consume_checkout_recovery_admission(
      '08000000-0000-4000-8000-000000000011', 'arch080-woo', 'WOOCOMMERCE', 'install-2', 'checkout-1', 'cart-1')
    OR commerce.consume_checkout_recovery_admission(
      '08000000-0000-4000-8000-000000000011', 'arch080-woo', 'WOOCOMMERCE', 'install-1', 'checkout-1', NULL)
    OR commerce.consume_checkout_recovery_admission(
      '08000000-0000-4000-8000-000000000012', 'arch080-woo', 'WOOCOMMERCE', 'install-1', NULL, 'cart-1')
  THEN RAISE EXCEPTION 'Mismatched or expired grant was consumed'; END IF;

  IF NOT commerce.consume_checkout_recovery_admission(
      '08000000-0000-4000-8000-000000000010', 'arch080-shopify', 'SHOPIFY', NULL, 'checkout-1', 'cart-1')
  THEN RAISE EXCEPTION 'Valid Shopify grant was rejected'; END IF;
  IF commerce.consume_checkout_recovery_admission(
      '08000000-0000-4000-8000-000000000010', 'arch080-shopify', 'SHOPIFY', NULL, 'checkout-1', 'cart-1')
  THEN RAISE EXCEPTION 'Grant was consumed twice'; END IF;
END;
$$;
