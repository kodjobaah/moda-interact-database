\set ON_ERROR_STOP on
BEGIN;

DO $$
BEGIN
  IF current_database() <> 'arch079_history_fixture' THEN
    RAISE EXCEPTION 'Use the disposable arch079_history_fixture database';
  END IF;
END;
$$;

INSERT INTO commerce."Shop" (id, domain, "shopifyShopId", platform, status, "updatedAt")
VALUES
  ('arch079-a', 'arch079-a.myshopify.com', 'gid://shopify/Shop/9700791', 'SHOPIFY', 'UNINSTALLED', now()),
  ('arch079-b', 'arch079-b.myshopify.com', 'gid://shopify/Shop/9700792', 'SHOPIFY', 'ACTIVE', now());

INSERT INTO commerce."ShopRemoval" (
  id, "shopifyShopId", "shopDomain", "activeShopId", status, "installationGeneration",
  "uninstalledAt", "redactReceivedAt", "removalDueAt", "removalDeadlineAt",
  "removalAttemptId", "removalLeaseExpiresAt", "updatedAt"
) VALUES (
  'arch079-removal-a', '9700791', 'arch079-a.myshopify.com', 'arch079-a', 'REMOVING', 3,
  now() - interval '3 days', now() - interval '1 hour', now() - interval '1 day', now() + interval '27 days',
  'arch079-attempt', now() + interval '10 minutes', now()
);
INSERT INTO commerce."ShopRemovalEvent" (
  id, "shopRemovalId", type, "installationGeneration", "deduplicationKey", "occurredAt", "removalAttemptId"
) VALUES ('arch079-event', 'arch079-removal-a', 'REMOVAL_STARTED', 3, 'removal-started:arch079-attempt', now(), 'arch079-attempt');

INSERT INTO commerce."Customer" (id, "shopId", "updatedAt")
VALUES ('arch079-a-customer', 'arch079-a', now()), ('arch079-b-customer', 'arch079-b', now());
INSERT INTO commerce."CustomerPhone" (
  id, "customerId", phone, "whatsappCanonicalPhone", "whatsappPhoneVerifiedAt", "updatedAt"
) VALUES
  ('arch079-a-phone', 'arch079-a-customer', '+12025550125', '12025550125', now(), now()),
  ('arch079-b-phone', 'arch079-b-customer', '+12025550125', '12025550125', now(), now());
UPDATE commerce."CustomerPhone"
SET "whatsappConsentSource" = 'SHOPIFY_NATIVE',
    "whatsappConsentDecision" = 'GRANTED',
    "whatsappConsentProviderObservedAt" = now(),
    "whatsappConsentVerifiedAt" = now(),
    "whatsappConsentRevision" = 1,
    "whatsappConsentDecisionSequence" = 1
WHERE id IN ('arch079-a-phone', 'arch079-b-phone');
INSERT INTO commerce."WhatsAppConsentEvidence" (
  id, "shopId", "eventId", "payloadDigest", "customerId", "customerPhoneId", "canonicalPhone",
  decision, "decisionSequence", "phoneConsentRevision", "decisionAt",
  "disclosureText", "disclosureVersion", "disclosureLocale"
) VALUES
  ('arch079-a-evidence', 'arch079-a', 'arch079-a-receipt', decode(repeat('ab', 32), 'hex'),
   'arch079-a-customer', 'arch079-a-phone', '12025550125', 'GRANT', 1, 1, now(),
   'Send me WhatsApp shopping updates, reminders and offers.', '1', 'en-GB'),
  ('arch079-b-evidence', 'arch079-b', 'arch079-b-receipt', decode(repeat('cd', 32), 'hex'),
   'arch079-b-customer', 'arch079-b-phone', '12025550125', 'GRANT', 1, 1, now(),
   'Send me WhatsApp shopping updates, reminders and offers.', '1', 'en-GB');
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;

INSERT INTO commerce."CommerceAgentPrompt" (id, scope, "shopId")
VALUES ('arch079-a-prompt', 'SHOP', 'arch079-a'), ('arch079-b-prompt', 'SHOP', 'arch079-b');
INSERT INTO commerce."CommerceAgentPromptRevision" (id, "promptId", "revisionNumber", "promptText", "updatedAt")
VALUES
  ('arch079-a-revision', 'arch079-a-prompt', 1, 'Disposable test prompt', now()),
  ('arch079-b-revision', 'arch079-b-prompt', 1, 'Disposable test prompt', now());

INSERT INTO support."OperationalIncident" (
  id, "incidentKey", "sourceService", environment, category, "reasonCode", "resourceKey",
  "shopId", severity, "firstOccurredAt", "lastOccurredAt", "lastCorrelationId"
) VALUES
  ('arch079-a-incident', 'arch079-a-test', 'background', 'test', 'fixture', 'SYNTHETIC',
    'resource-a', 'arch079-a', 'HIGH', now(), now(), 'test-a'),
  ('arch079-b-incident', 'arch079-b-test', 'background', 'test', 'fixture', 'SYNTHETIC',
    'resource-b', 'arch079-b', 'HIGH', now(), now(), 'test-b');
INSERT INTO support."OperationalIncidentEvent" (id, "incidentId", "eventType")
VALUES ('07900000-0000-4000-8000-000000000001', 'arch079-a-incident', 'OCCURRED'),
       ('07900000-0000-4000-8000-000000000002', 'arch079-b-incident', 'OCCURRED');

DO $$
BEGIN
  BEGIN
    PERFORM commerce.purge_shop_immutable_history('arch079-removal-a', 2, 'arch079-attempt');
    RAISE EXCEPTION 'Stale generation was allowed';
  EXCEPTION WHEN check_violation THEN
    IF SQLERRM <> 'Shop removal history requires a current authenticated claim' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM commerce.purge_shop_immutable_history('arch079-removal-a', 3, 'stale-attempt');
    RAISE EXCEPTION 'Stale attempt was allowed';
  EXCEPTION WHEN check_violation THEN
    IF SQLERRM <> 'Shop removal history requires a current authenticated claim' THEN RAISE; END IF;
  END;

  INSERT INTO commerce."ShopRemovalCleanupStep" (id, "shopRemovalId", "installationGeneration", "stepKey", locator)
  VALUES ('shop-removal-history:' || pg_backend_pid() || ':' || pg_current_xact_id()::text,
          'arch079-removal-a', 3, 'immutable-history-command', '{"attemptId":"arch079-attempt"}');
  IF NOT EXISTS (SELECT 1 FROM commerce.shop_removal_history_command WHERE id = 'arch079-removal-a') THEN
    RAISE EXCEPTION 'The valid command fixture was not visible';
  END IF;
  BEGIN
    DELETE FROM commerce."WhatsAppConsentEvidence" WHERE id = 'arch079-a-evidence';
    RAISE EXCEPTION 'Direct deletion with a command record was allowed';
  EXCEPTION WHEN check_violation THEN
    IF SQLERRM <> 'WhatsApp consent evidence is append-only' THEN RAISE; END IF;
  END;
  DELETE FROM commerce."ShopRemovalCleanupStep"
  WHERE id = 'shop-removal-history:' || pg_backend_pid() || ':' || pg_current_xact_id()::text;

  IF commerce.shop_removal_owns_audit(
     jsonb_populate_record(NULL::commerce."CommerceAuditEvent", '{"agentPromptId":"arch079-a-prompt"}'),
     'arch079-a') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'An indirectly owned audit row was missed';
  END IF;
  IF commerce.shop_removal_owns_audit(
     jsonb_populate_record(NULL::commerce."CommerceAuditEvent", '{"shopId":"arch079-b","agentPromptId":"arch079-a-prompt"}'),
     'arch079-a') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'A conflicting audit row was selected';
  END IF;

  IF commerce.purge_shop_immutable_history('arch079-removal-a', 3, 'arch079-attempt') IS DISTINCT FROM true
     OR commerce.purge_shop_immutable_history('arch079-removal-a', 3, 'arch079-attempt') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'The valid claim or its retry failed';
  END IF;
  IF EXISTS (
    SELECT 1 FROM commerce."ShopRemovalCleanupStep"
    WHERE "shopRemovalId" = 'arch079-removal-a' AND "stepKey" = 'immutable-history-command'
  ) THEN
    RAISE EXCEPTION 'The purge leaked its transaction command record';
  END IF;
  IF EXISTS (SELECT 1 FROM commerce."WhatsAppConsentEvidence" WHERE id = 'arch079-a-evidence')
     OR NOT EXISTS (SELECT 1 FROM commerce."WhatsAppConsentEvidence" WHERE id = 'arch079-b-evidence') THEN
    RAISE EXCEPTION 'Wrong consent history was removed';
  END IF;
  IF EXISTS (SELECT 1 FROM commerce."CommerceAgentPromptRevision" WHERE id = 'arch079-a-revision')
     OR NOT EXISTS (SELECT 1 FROM commerce."CommerceAgentPromptRevision" WHERE id = 'arch079-b-revision') THEN
    RAISE EXCEPTION 'Wrong prompt revision was removed';
  END IF;
  IF EXISTS (SELECT 1 FROM support."OperationalIncidentEvent" WHERE "incidentId" = 'arch079-a-incident')
     OR NOT EXISTS (SELECT 1 FROM support."OperationalIncidentEvent" WHERE "incidentId" = 'arch079-b-incident') THEN
    RAISE EXCEPTION 'Wrong incident history was removed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM commerce."ShopRemovalEvent" WHERE id = 'arch079-event')
     OR NOT EXISTS (SELECT 1 FROM commerce."Shop" WHERE id = 'arch079-a') THEN
    RAISE EXCEPTION 'The removal command deleted permanent history or the operational shop';
  END IF;
END;
$$;

ROLLBACK;
