BEGIN;

CREATE TABLE commerce."RecoveryOutreachRetryAutomaticRepairEvidence" (
  "id" TEXT NOT NULL,
  "intentId" TEXT NOT NULL,
  "providerFailureCode" VARCHAR(64) NOT NULL,
  "configurationId" TEXT NOT NULL,
  "configurationVersion" INTEGER NOT NULL,
  "configurationUpdatedAt" TIMESTAMP(3) NOT NULL,
  "evidenceMessageId" TEXT NOT NULL,
  "evidenceReceiptId" TEXT NOT NULL,
  "resolvedAt" TIMESTAMPTZ(3) NOT NULL,
  CONSTRAINT "RecoveryOutreachRetryAutomaticRepairEvidence_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "RecoveryRetryAutoRepair_intent_fkey" FOREIGN KEY ("intentId")
    REFERENCES commerce."RecoveryOutreachRetryIntent"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "RecoveryRetryAutoRepair_scope_check" CHECK (
    "providerFailureCode" = '190' AND "configurationVersion" > 0
    AND length(btrim("configurationId")) > 0 AND length(btrim("evidenceMessageId")) > 0
    AND length(btrim("evidenceReceiptId")) > 0
  )
);
CREATE UNIQUE INDEX "RecoveryRetryAutoRepair_evidence_key"
  ON commerce."RecoveryOutreachRetryAutomaticRepairEvidence"("intentId", "configurationId", "configurationVersion", "evidenceReceiptId");
CREATE INDEX "RecoveryRetryAutoRepair_latest_idx"
  ON commerce."RecoveryOutreachRetryAutomaticRepairEvidence"("intentId", "resolvedAt", "id");
CREATE INDEX "ConversationMessage_sender_admitted_idx"
  ON whatsapp."ConversationMessage"("dispatchProviderAccountId", "dispatchProviderPhoneNumberId", "providerDispatchAdmittedAt");

-- The existing administrator audit also supports explicit review of an
-- otherwise unknown, non-null provider code. Existing rows retain meaning.
ALTER TABLE commerce."RecoveryOutreachRetryRepairResolution"
  ADD COLUMN "disposition" VARCHAR(32) NOT NULL DEFAULT 'REPAIR_VERIFIED',
  ADD CONSTRAINT "RecoveryRetryResolution_disposition_check" CHECK (
    "disposition" IN ('REPAIR_VERIFIED','REVIEW_TEMPORARY','REVIEW_TERMINAL')
  );
ALTER TABLE commerce."RecoveryOutreachRetryIntent"
  DROP CONSTRAINT "RecoveryOutreachRetryIntent_due_check",
  ADD CONSTRAINT "RecoveryOutreachRetryIntent_due_check" CHECK (
    ("policy" IN ('AFTER_COOLDOWN','PROVIDER_POLICY_HOLD') AND "notBeforeAt" IS NOT NULL)
    OR ("policy" = 'DO_NOT_RETRY' AND "notBeforeAt" IS NULL)
    OR "policy" IN ('REPAIR_REQUIRED','REVIEW_REQUIRED')
  );

COMMIT;
