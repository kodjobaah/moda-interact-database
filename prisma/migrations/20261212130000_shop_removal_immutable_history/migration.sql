BEGIN;

-- The view exposes at most one claim supplied by the invoker. Its trigger
-- rechecks the claim under the lifecycle and row locks before doing any work.
CREATE VIEW commerce.shop_removal_history_command AS
SELECT r.id, r."installationGeneration", r."removalAttemptId",
       r."shopifyShopId", s.id AS "scopeShopId"
FROM commerce."ShopRemoval" r
JOIN commerce."Shop" s ON s.id = r."activeShopId"
JOIN commerce."ShopRemovalCleanupStep" command
  ON command."shopRemovalId" = r.id
 AND command."installationGeneration" = r."installationGeneration"
 AND command.locator ->> 'attemptId' = r."removalAttemptId"
WHERE command.id = 'shop-removal-history:' || pg_backend_pid() || ':' || pg_current_xact_id_if_assigned()::text
  AND command."stepKey" = 'immutable-history-command'
  AND command."completedAt" IS NULL
  AND r.status = 'REMOVING'
  AND r."redactReceivedAt" IS NOT NULL
  AND r."removalDueAt" <= clock_timestamp()
  AND r."removalLeaseExpiresAt" > clock_timestamp()
  AND s.platform = 'SHOPIFY'
  AND s.status = 'UNINSTALLED'
  AND s.domain = r."shopDomain"
  AND s."shopifyShopId" = 'gid://shopify/Shop/' || r."shopifyShopId"
  AND EXISTS (
    SELECT 1
    FROM commerce."ShopRemovalEvent" e
    WHERE e."shopRemovalId" = r.id
      AND e."installationGeneration" = r."installationGeneration"
      AND e."removalAttemptId" = r."removalAttemptId"
      AND e.type = 'REMOVAL_STARTED'
  );

CREATE FUNCTION commerce.shop_removal_history_scope()
RETURNS text LANGUAGE sql VOLATILE
SET search_path = pg_catalog
AS $$
  SELECT "scopeShopId"
  FROM commerce.shop_removal_history_command
  WHERE pg_trigger_depth() = 2
$$;

-- A row can be owned through a relation even when its direct shop column is
-- null. Conflicting shop owners are left for reconciliation.
CREATE FUNCTION commerce.shop_removal_owns_audit(
  event commerce."CommerceAuditEvent", target_shop_id text
)
RETURNS boolean LANGUAGE sql STABLE
SET search_path = pg_catalog
AS $$
  SELECT count(DISTINCT owner) = 1 AND min(owner) = target_shop_id
  FROM (VALUES
    ((event)."shopId"),
    ((SELECT a."shopId" FROM commerce."CommerceStudioMerchantAccess" a WHERE a.id = (event)."actorMerchantAccessId")),
    ((SELECT a."shopId" FROM commerce."CommerceStudioMerchantAccess" a WHERE a.id = (event)."merchantAccessId")),
    ((SELECT c."shopId" FROM commerce."CommerceAgentConfiguration" c WHERE c.id = (event)."agentConfigurationId")),
    ((SELECT a."shopId" FROM commerce."CommerceModelAvailability" a WHERE a.id = (event)."modelAvailabilityId")),
    ((SELECT a."shopId" FROM commerce."CommerceModelCatalogueEntry" m
      JOIN commerce."CommerceModelAvailability" a ON a.id = m."availabilityId"
      WHERE m.id = (event)."modelCatalogueEntryId")),
    ((SELECT p."shopId" FROM commerce."CommerceModelPolicy" p WHERE p.id = (event)."modelPolicyId")),
    ((SELECT p."shopId" FROM commerce."CommerceAgentPrompt" p WHERE p.id = (event)."agentPromptId")),
    ((SELECT p."shopId" FROM commerce."CommerceAgentPromptRevision" r
      JOIN commerce."CommerceAgentPrompt" p ON p.id = r."promptId"
      WHERE r.id = (event)."agentPromptRevisionId"))
  ) AS ownership(owner)
$$;

CREATE FUNCTION commerce.execute_shop_removal_history_command()
RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
DECLARE
  target_shop_id text;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('shopify-shop-removal:' || OLD."shopifyShopId", 0));
  PERFORM 1 FROM commerce."ShopRemoval" WHERE id = OLD.id FOR UPDATE;
  PERFORM 1 FROM commerce."Shop" WHERE id = OLD."scopeShopId" FOR UPDATE;

  SELECT c."scopeShopId" INTO target_shop_id
  FROM commerce.shop_removal_history_command c
  WHERE c.id = OLD.id
    AND c."installationGeneration" = OLD."installationGeneration"
    AND c."removalAttemptId" = OLD."removalAttemptId"
    AND c."shopifyShopId" = OLD."shopifyShopId"
    AND c."scopeShopId" = OLD."scopeShopId";
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shop removal history claim is no longer valid' USING ERRCODE = '23514';
  END IF;

  -- Keep history pointers available while establishing audit ownership.
  DELETE FROM commerce."CommerceAuditEvent" e
  WHERE commerce.shop_removal_owns_audit(e, target_shop_id);
  DELETE FROM commerce."CommerceExternalConnectionAudit"
  WHERE "shopId" = target_shop_id;
  DELETE FROM commerce."WhatsAppConsentEvidence"
  WHERE "shopId" = target_shop_id AND "installationId" IS NULL;

  DELETE FROM commerce."CommerceAgentConfiguration"
  WHERE "shopId" = target_shop_id AND scope = 'SHOP';
  DELETE FROM commerce."CommerceShopProfile" WHERE "shopId" = target_shop_id;
  DELETE FROM commerce."CommerceAgentPromptRevision" r
  USING commerce."CommerceAgentPrompt" p
  WHERE r."promptId" = p.id AND p."shopId" = target_shop_id AND p.scope = 'SHOP';
  DELETE FROM commerce."CommerceAgentPrompt"
  WHERE "shopId" = target_shop_id AND scope = 'SHOP';

  RETURN OLD;
END;
$$;

CREATE TRIGGER shop_removal_history_command
INSTEAD OF DELETE ON commerce.shop_removal_history_command
FOR EACH ROW EXECUTE FUNCTION commerce.execute_shop_removal_history_command();

-- No dynamic SQL, domain input, tenant ID, or definer privilege is exposed.
-- A command record is visible to this backend and transaction, and removed
-- before returning. Rollback discards it if the deletion fails.
CREATE FUNCTION commerce.purge_shop_immutable_history(
  removal_id text, installation_generation integer, attempt_id text
)
RETURNS boolean LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
DECLARE
  affected integer;
  shopify_shop_id text;
  command_id text;
BEGIN
  IF removal_id IS NULL OR installation_generation IS NULL OR attempt_id IS NULL THEN
    RAISE EXCEPTION 'Shop removal history requires a claim' USING ERRCODE = '23514';
  END IF;

  SELECT r."shopifyShopId" INTO shopify_shop_id
  FROM commerce."ShopRemoval" r WHERE r.id = removal_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shop removal history requires a current authenticated claim' USING ERRCODE = '23514';
  END IF;
  -- Match the Background claim lock order before inserting the FK-backed command.
  PERFORM pg_advisory_xact_lock(hashtextextended('shopify-shop-removal:' || shopify_shop_id, 0));
  command_id := 'shop-removal-history:' || pg_backend_pid() || ':' || pg_current_xact_id()::text;
  INSERT INTO commerce."ShopRemovalCleanupStep" (id, "shopRemovalId", "installationGeneration", "stepKey", locator)
  SELECT command_id, r.id, r."installationGeneration", 'immutable-history-command',
         jsonb_build_object('attemptId', attempt_id)
  FROM commerce."ShopRemoval" r
  WHERE r.id = removal_id
    AND r."shopifyShopId" = shopify_shop_id
    AND r."installationGeneration" = installation_generation
    AND r."removalAttemptId" = attempt_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shop removal history requires a current authenticated claim' USING ERRCODE = '23514';
  END IF;

  DELETE FROM commerce.shop_removal_history_command;
  GET DIAGNOSTICS affected = ROW_COUNT;
  IF affected <> 1 THEN
    RAISE EXCEPTION 'Shop removal history requires a current authenticated claim' USING ERRCODE = '23514';
  END IF;
  DELETE FROM commerce."ShopRemovalCleanupStep" WHERE id = command_id;
  RETURN true;
END;
$$;

-- Preserve existing trigger names and enabled states. Only the nested delete
-- command can enter these exceptions; updates retain the original checks.
CREATE OR REPLACE FUNCTION "commerce".arch045_woo_evidence_guard()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  previous_digest BYTEA;
  valid BOOLEAN;
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD."installationId" IS NULL AND OLD."shopId" = commerce.shop_removal_history_scope() THEN
      RETURN OLD;
    END IF;
  END IF;
  -- Both Shopify and Woo evidence are immutable; preserve existing replay
  -- semantics even if a subsequent consent decision has superseded this one.
  IF TG_OP = 'UPDATE' OR TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'WhatsApp consent evidence is append-only' USING ERRCODE = '23514';
  END IF;
  SELECT e."payloadDigest" INTO previous_digest FROM "commerce"."WhatsAppConsentEvidence" e
    WHERE e."shopId" = NEW."shopId" AND e."eventId" = NEW."eventId" FOR SHARE;
  IF FOUND THEN
    IF previous_digest IS DISTINCT FROM NEW."payloadDigest" THEN
      RAISE EXCEPTION 'same eventId with different consent payload' USING ERRCODE = '23514';
    END IF;
    RETURN NULL;
  END IF;

  IF NEW."installationId" IS NOT NULL THEN
    -- Preserve the original ARCH-045/046 WooCommerce authentication path.
    PERFORM 1 FROM "woocommerce"."WooCommerceInstallation" i
      WHERE i."id" = NEW."installationId" AND i."shopId" = NEW."shopId"
        AND i."status" = 'ACTIVE' FOR SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'evidence requires active authenticated installation' USING ERRCODE = '23514';
    END IF;
  END IF;

  -- Serialize a state check with consent decision updates on the exact phone.
  PERFORM 1 FROM "commerce"."CustomerPhone" cp
    WHERE cp."id" = NEW."customerPhoneId" FOR SHARE;

  IF NEW."installationId" IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM "commerce"."CustomerPhone" cp
      JOIN "commerce"."Customer" c ON c."id" = cp."customerId"
      JOIN "commerce"."Shop" s ON s."id" = c."shopId"
      WHERE cp."id" = NEW."customerPhoneId" AND c."id" = NEW."customerId"
        AND c."shopId" = NEW."shopId" AND s."platform" = 'WOOCOMMERCE'
        AND cp."endedAt" IS NULL AND cp."whatsappCanonicalPhone" = NEW."canonicalPhone"
        AND cp."whatsappConsentSource" = 'WOO_MODA_CHECKBOX'
        AND cp."whatsappConsentPurpose" = NEW."purpose"
        AND cp."whatsappConsentRevision" = NEW."phoneConsentRevision"
        AND cp."whatsappConsentDecisionSequence" = NEW."decisionSequence"
        AND cp."whatsappConsentProviderObservedAt" = NEW."decisionAt"
        AND ((NEW."decision" = 'GRANT' AND cp."whatsappConsentDecision" = 'GRANTED')
          OR (NEW."decision" = 'REVOKE' AND cp."whatsappConsentDecision" = 'REVOKED'))
    ) INTO valid;
    IF NOT valid THEN
      RAISE EXCEPTION 'Woo evidence must match exact current phone decision' USING ERRCODE = '23514';
    END IF;
  ELSE
    -- A Shopify receipt is verified by Background against Shopify's checkout.
    -- No Woo installation identity is invented or accepted on this branch.
    SELECT EXISTS (
      SELECT 1 FROM "commerce"."CustomerPhone" cp
      JOIN "commerce"."Customer" c ON c."id" = cp."customerId"
      JOIN "commerce"."Shop" s ON s."id" = c."shopId"
      WHERE cp."id" = NEW."customerPhoneId" AND c."id" = NEW."customerId"
        AND c."shopId" = NEW."shopId" AND s."platform" = 'SHOPIFY'
        AND cp."endedAt" IS NULL AND cp."whatsappCanonicalPhone" = NEW."canonicalPhone"
        AND cp."whatsappConsentSource" = 'SHOPIFY_NATIVE'
        AND cp."whatsappConsentPurpose" = NEW."purpose"
        AND cp."whatsappConsentRevision" = NEW."phoneConsentRevision"
        AND cp."whatsappConsentDecisionSequence" = NEW."decisionSequence"
        AND cp."whatsappConsentProviderObservedAt" = NEW."decisionAt"
        AND ((NEW."decision" = 'GRANT' AND cp."whatsappConsentDecision" = 'GRANTED')
          OR (NEW."decision" = 'REVOKE' AND cp."whatsappConsentDecision" = 'REVOKED'))
    ) INTO valid;
    IF NOT valid THEN
      RAISE EXCEPTION 'Shopify evidence must match exact current phone decision' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION commerce.arch020_immutable() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' AND TG_TABLE_SCHEMA = 'commerce' AND TG_TABLE_NAME = 'CommerceAuditEvent' THEN
    IF commerce.shop_removal_owns_audit(OLD::commerce."CommerceAuditEvent", commerce.shop_removal_history_scope()) THEN
      RETURN OLD;
    END IF;
  END IF;
  RAISE EXCEPTION 'ARCH020 immutable %',TG_TABLE_NAME USING ERRCODE='23514'; END $$;

CREATE OR REPLACE FUNCTION "commerce"."reject_external_connection_immutable_change"()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF TG_OP = 'DELETE' AND TG_TABLE_SCHEMA = 'commerce' AND TG_TABLE_NAME = 'CommerceExternalConnectionAudit' THEN
    IF OLD."shopId" = commerce.shop_removal_history_scope() THEN
      RETURN OLD;
    END IF;
  END IF;
  RAISE EXCEPTION 'immutable external connection row: %', TG_TABLE_NAME
        USING ERRCODE = '23000';
END;
$$;

CREATE OR REPLACE FUNCTION commerce.arch021_agent_prompt_guard() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.scope = 'SHOP' AND OLD."shopId" = commerce.shop_removal_history_scope() THEN
      RETURN OLD;
    END IF;
  END IF;
  IF TG_OP = 'UPDATE' OR TG_OP = 'DELETE' THEN RAISE EXCEPTION 'ARCH021 agent prompt lineages immutable'; END IF;
  IF (NEW."scope" = 'PLATFORM' AND NEW."shopId" IS NOT NULL) OR (NEW."scope" = 'SHOP' AND NEW."shopId" IS NULL) THEN RAISE EXCEPTION 'ARCH021 agent prompt scope mismatch'; END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION commerce.arch021_agent_prompt_revision_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF EXISTS (
      SELECT 1 FROM commerce."CommerceAgentPrompt" p
      WHERE p.id = OLD."promptId" AND p.scope = 'SHOP'
        AND p."shopId" = commerce.shop_removal_history_scope()
    ) THEN
      RETURN OLD;
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'ARCH021 agent prompt revisions cannot be deleted'; END IF;
  IF TG_OP = 'UPDATE' AND (NEW."id" IS DISTINCT FROM OLD."id" OR NEW."promptId" IS DISTINCT FROM OLD."promptId" OR NEW."revisionNumber" IS DISTINCT FROM OLD."revisionNumber") THEN RAISE EXCEPTION 'ARCH021 agent revision identity immutable'; END IF;
  IF TG_OP = 'UPDATE' AND OLD."status" = 'PUBLISHED' THEN RAISE EXCEPTION 'ARCH021 published agent revisions immutable'; END IF;
  RETURN COALESCE(NEW, OLD);
END $$;

COMMIT;
