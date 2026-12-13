BEGIN;

-- Use the same transaction lock as customer-erasure intake.
CREATE FUNCTION commerce.lock_customer_erasure_shop(target_shop text)
RETURNS boolean LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
  shopify_id text;
BEGIN
  SELECT substring("shopifyShopId" FROM '^(?:gid://shopify/Shop/)?([1-9][0-9]{0,19})$')
    INTO shopify_id FROM commerce."Shop" WHERE id = target_shop AND platform = 'SHOPIFY';
  IF shopify_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('shopify-shop-removal:' || shopify_id, 0));
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('customer-erasure:' || target_shop, 0));
  RETURN true;
END;
$$;

-- The claim and marker must belong to this transaction and a scoped live customer.
CREATE VIEW commerce.customer_erasure_consent_command AS
SELECT e.id, e."shopId", e."installationId", c.id AS "customerId"
FROM commerce."CustomerErasure" e
JOIN commerce."CustomerErasureStep" step ON step."erasureId" = e.id
JOIN commerce."Customer" c ON c."shopId" = e."shopId"
  AND c.id = e.selectors ->> 'resolvedCustomerId'
JOIN commerce."Shop" s ON s.id = e."shopId" AND s.platform::text = e.source::text
WHERE e.status = 'RUNNING' AND e."leaseExpiresAt" > clock_timestamp()
  AND step.name = 'consent-command:' || pg_backend_pid() || ':' || pg_current_xact_id_if_assigned()::text
  AND step.checkpoint ->> 'leaseToken' = e."leaseToken"::text
  AND c."createdAt" < e."requestedAt" AT TIME ZONE 'UTC';

CREATE FUNCTION commerce.execute_customer_erasure_consent_command()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  DELETE FROM commerce."WhatsAppConsentEvidence"
  WHERE "shopId" = OLD."shopId" AND "customerId" = OLD."customerId"
    AND "installationId" IS NOT DISTINCT FROM OLD."installationId";
  RETURN OLD;
END;
$$;

CREATE TRIGGER customer_erasure_consent_command
INSTEAD OF DELETE ON commerce.customer_erasure_consent_command
FOR EACH ROW EXECUTE FUNCTION commerce.execute_customer_erasure_consent_command();

CREATE FUNCTION commerce.purge_customer_consent(erasure_id text, claim_token uuid)
RETURNS boolean LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
  marker text;
  affected integer;
  target_shop text;
BEGIN
  SELECT "shopId" INTO STRICT target_shop FROM commerce."CustomerErasure" WHERE id = erasure_id;
  PERFORM commerce.lock_customer_erasure_shop(target_shop);
  PERFORM 1 FROM commerce."CustomerErasure" WHERE id = erasure_id FOR UPDATE;
  marker := 'consent-command:' || pg_backend_pid() || ':' || pg_current_xact_id()::text;
  INSERT INTO commerce."CustomerErasureStep" ("erasureId", name, checkpoint)
  VALUES (erasure_id, marker, jsonb_build_object('leaseToken', claim_token::text));
  DELETE FROM commerce.customer_erasure_consent_command WHERE id = erasure_id;
  GET DIAGNOSTICS affected = ROW_COUNT;
  IF affected <> 1 THEN
    RAISE EXCEPTION 'Consent purge requires a current scoped customer erasure claim' USING ERRCODE = '23514';
  END IF;
  DELETE FROM commerce."CustomerErasureStep" WHERE "erasureId" = erasure_id AND name = marker;
  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION "commerce".arch045_woo_evidence_guard()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  previous_digest BYTEA;
  valid BOOLEAN;
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF (OLD."installationId" IS NULL AND OLD."shopId" = commerce.shop_removal_history_scope())
       OR EXISTS (
         SELECT 1 FROM commerce.customer_erasure_consent_command AS claim
         WHERE pg_trigger_depth() = 2 AND claim."shopId" = OLD."shopId"
           AND claim."customerId" = OLD."customerId"
           AND claim."installationId" IS NOT DISTINCT FROM OLD."installationId"
       ) THEN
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

COMMIT;
