-- Keep the original allowance repair deadline immutable. A released, unused
-- physical automated follow-up retry may receive a fresh funded repair window.
ALTER TABLE billing."ConversationAllowanceBlock"
  ADD COLUMN "resumedFundingRepairDeadlineAt" TIMESTAMPTZ(3),
  ADD CONSTRAINT "Allowance_resumed_funding_deadline_check" CHECK (
    "resumedFundingRepairDeadlineAt" IS NULL OR (
      left(id, length('allowance_retry_')) = 'allowance_retry_'
      AND "fundingKind" = 'FOLLOW_UP' AND "creditReservationId" IS NOT NULL
      AND "repairDeadlineAt" IS NOT NULL
      AND "resumedFundingRepairDeadlineAt" > "repairDeadlineAt"
    )
  );

CREATE FUNCTION billing.guard_follow_up_resumed_funding_deadline() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW."resumedFundingRepairDeadlineAt" IS NOT NULL THEN
      RAISE EXCEPTION 'ALLOWANCE_RESUMED_FUNDING_REQUIRES_DEFERRED_SOURCE' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW."resumedFundingRepairDeadlineAt" IS DISTINCT FROM OLD."resumedFundingRepairDeadlineAt" THEN
    IF OLD.state <> 'PENDING' OR NEW.state <> 'PENDING'
      OR NEW."resumedFundingRepairDeadlineAt" IS NULL
      OR NEW."resumedFundingRepairDeadlineAt" <= COALESCE(OLD."resumedFundingRepairDeadlineAt", OLD."repairDeadlineAt")
      OR NOT EXISTS (SELECT 1 FROM billing."UsageReservation" r
        WHERE r.id = OLD."creditReservationId" AND r."shopId" = OLD."shopId"
          AND r.status = 'RELEASED' AND r."marketingDeferredAt" IS NOT NULL)
      OR EXISTS (SELECT 1 FROM whatsapp."ConversationMessage" m WHERE m."allowanceBlockId" = OLD.id
        AND (m.status <> 'PENDING' OR m.direction <> 'OUTBOUND' OR m."senderType" <> 'AUTOMATION'
          OR m."providerDispatchKey" IS NOT NULL OR m."providerDispatchAdmittedAt" IS NOT NULL
          OR m."providerDispatchControlRevision" IS NOT NULL OR m."dispatchProviderAccountId" IS NOT NULL
          OR m."dispatchProviderPhoneNumberId" IS NOT NULL OR m."providerMessageId" IS NOT NULL
          OR m."sentAt" IS NOT NULL OR m."deliveredAt" IS NOT NULL OR m."readAt" IS NOT NULL
          OR m."failedAt" IS NOT NULL OR m."providerFailureCode" IS NOT NULL)) THEN
      RAISE EXCEPTION 'ALLOWANCE_RESUMED_FUNDING_REQUIRES_DEFERRED_SOURCE' USING ERRCODE='23514';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER "ConversationAllowanceBlock_resumed_funding_guard"
  BEFORE INSERT OR UPDATE ON billing."ConversationAllowanceBlock"
  FOR EACH ROW EXECUTE FUNCTION billing.guard_follow_up_resumed_funding_deadline();
