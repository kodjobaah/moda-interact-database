BEGIN;
INSERT INTO commerce."Shop" (id, domain, "shopifyShopId", platform, status, "updatedAt")
VALUES
  ('arch080-purge-a', 'arch080-purge-a.myshopify.com', 'gid://shopify/Shop/9800807', 'SHOPIFY', 'ACTIVE', now()),
  ('arch080-purge-b', 'arch080-purge-b.myshopify.com', 'gid://shopify/Shop/9800808', 'SHOPIFY', 'ACTIVE', now());
INSERT INTO commerce."Customer" (id, "shopId", "updatedAt")
VALUES ('arch080-purge-a-customer', 'arch080-purge-a', now()), ('arch080-purge-b-customer', 'arch080-purge-b', now());
INSERT INTO commerce."CustomerPhone" (
  id, "customerId", phone, "whatsappCanonicalPhone", "whatsappPhoneVerifiedAt", "updatedAt"
) VALUES
  ('arch080-purge-a-phone', 'arch080-purge-a-customer', '+12025550125', '12025550125', now(), now()),
  ('arch080-purge-b-phone', 'arch080-purge-b-customer', '+12025550125', '12025550125', now(), now());
UPDATE commerce."CustomerPhone"
SET "whatsappConsentSource" = 'SHOPIFY_NATIVE',
    "whatsappConsentDecision" = 'GRANTED',
    "whatsappConsentProviderObservedAt" = now(),
    "whatsappConsentVerifiedAt" = now(),
    "whatsappConsentRevision" = 1,
    "whatsappConsentDecisionSequence" = 1
WHERE id IN ('arch080-purge-a-phone', 'arch080-purge-b-phone');
INSERT INTO commerce."WhatsAppConsentEvidence" (
  id, "shopId", "eventId", "payloadDigest", "customerId", "customerPhoneId", "canonicalPhone",
  decision, "decisionSequence", "phoneConsentRevision", "decisionAt",
  "disclosureText", "disclosureVersion", "disclosureLocale"
) VALUES
  ('arch080-purge-a-evidence', 'arch080-purge-a', 'arch080-purge-a-receipt', decode(repeat('ab', 32), 'hex'),
   'arch080-purge-a-customer', 'arch080-purge-a-phone', '12025550125', 'GRANT', 1, 1, now(),
   'Send me WhatsApp shopping updates, reminders and offers.', '1', 'en-GB'),
  ('arch080-purge-b-evidence', 'arch080-purge-b', 'arch080-purge-b-receipt', decode(repeat('cd', 32), 'hex'),
   'arch080-purge-b-customer', 'arch080-purge-b-phone', '12025550125', 'GRANT', 1, 1, now(),
   'Send me WhatsApp shopping updates, reminders and offers.', '1', 'en-GB');
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;


INSERT INTO commerce."CustomerErasure" (
  id, "shopId", source, "requestedAt", "eventId", selectors, "deadlineAt",
  status, "leaseToken", "leaseExpiresAt"
) VALUES (
  'arch080-consent-purge', 'arch080-purge-a', 'SHOPIFY', now() + interval '1 second',
  'erase-fixture', '{"resolvedCustomerId":"arch080-purge-a-customer"}',
  now() + interval '720 hours', 'RUNNING', '08000000-0000-4000-8000-000000000091',
  now() + interval '5 minutes'
);

DO $$
BEGIN
  BEGIN
    DELETE FROM commerce."WhatsAppConsentEvidence" WHERE id = 'arch080-purge-a-evidence';
    RAISE EXCEPTION 'Unauthorized direct delete succeeded';
  EXCEPTION WHEN check_violation THEN
    IF SQLERRM <> 'WhatsApp consent evidence is append-only' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM commerce.purge_customer_consent(
      'arch080-consent-purge', '08000000-0000-4000-8000-000000000092'
    );
    RAISE EXCEPTION 'Invalid token succeeded';
  EXCEPTION WHEN check_violation THEN
    IF SQLERRM <> 'Consent purge requires a current scoped customer erasure claim' THEN RAISE; END IF;
  END;
  IF NOT commerce.purge_customer_consent(
    'arch080-consent-purge', '08000000-0000-4000-8000-000000000091'
  ) THEN
    RAISE EXCEPTION 'Consent purge did not complete';
  END IF;
  IF EXISTS (SELECT FROM commerce."WhatsAppConsentEvidence" WHERE id = 'arch080-purge-a-evidence')
     OR NOT EXISTS (SELECT FROM commerce."WhatsAppConsentEvidence" WHERE id = 'arch080-purge-b-evidence') THEN
    RAISE EXCEPTION 'Consent purge escaped its scope or failed to remove target evidence';
  END IF;
END;
$$;
ROLLBACK;
