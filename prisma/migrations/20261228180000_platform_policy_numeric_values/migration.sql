BEGIN;

ALTER TABLE "billing"."PlatformBillingPolicy"
  DROP CONSTRAINT "PlatformBillingPolicy_minimumUpgradePremiumBps_check",
  DROP CONSTRAINT "PlatformBillingPolicy_lifetimeFreeRecoveryAllowance_non_negative",
  DROP CONSTRAINT "PlatformBillingPolicy_default_soft_positive",
  DROP CONSTRAINT "PlatformBillingPolicy_default_hard_minimum",
  DROP CONSTRAINT "PlatformBillingPolicy_default_soft_le_hard",
  DROP CONSTRAINT "PlatformBillingPolicy_default_hard_le_absolute",
  DROP CONSTRAINT "PlatformBillingPolicy_terminal_reserved_valid",
  DROP CONSTRAINT "PlatformBillingPolicy_whatsappRecipientSuppressionDays_check",
  DROP CONSTRAINT "PlatformBillingPolicy_dailyLifetimeFreeRecoveryLimit_nonnegative";

-- Platform values can be signed integers. Keep JSON shape and exact integer
-- representation checks, and preserve the existing scoped override contract.
CREATE OR REPLACE FUNCTION "commerce".arch038_valid_model_budget(
  payload jsonb, schema_version integer, policy_scope "commerce"."CommerceModelPolicyScope"
) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE field record; numeric_text text; key_count integer;
BEGIN
  IF payload IS NULL OR jsonb_typeof(payload) <> 'object' OR schema_version <> 1 THEN
    RETURN false;
  END IF;
  SELECT count(*) INTO key_count FROM jsonb_object_keys(payload);
  IF (policy_scope = 'PLATFORM' AND
      (NOT payload ? 'deadlineMs' OR NOT payload ? 'outputTokens' OR key_count NOT IN (2, 3)))
     OR (policy_scope <> 'PLATFORM' AND payload = '{}'::jsonb) THEN
    RETURN false;
  END IF;
  FOR field IN SELECT key, value FROM jsonb_each(payload) LOOP
    IF field.key NOT IN ('deadlineMs', 'outputTokens', 'initialOutreachToolCalls') OR jsonb_typeof(field.value) <> 'number' THEN
      RETURN false;
    END IF;
    numeric_text := field.value::text;
    IF length(numeric_text) > 17 OR numeric_text !~ (CASE WHEN policy_scope = 'PLATFORM' THEN '^-?(0|[1-9][0-9]*)$' ELSE '^[1-9][0-9]*$' END) THEN
      RETURN false;
    END IF;
    IF abs(numeric_text::numeric) > 9007199254740991 THEN
      RETURN false;
    END IF;
  END LOOP;
  RETURN true;
END $$;

COMMIT;
