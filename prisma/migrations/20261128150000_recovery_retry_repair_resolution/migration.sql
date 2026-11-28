-- Repair release is a recorded attestation, never a direct send authorization.
-- Preserve existing intent identities, provider codes, policy and billing rows.
BEGIN;

CREATE TABLE commerce."RecoveryOutreachRetryRepairResolution" (
  "intentId" TEXT NOT NULL,
  "providerFailureCode" VARCHAR(64) NOT NULL,
  "actorPlatformAdminId" TEXT NOT NULL,
  "evidenceReference" VARCHAR(256) NOT NULL,
  "reason" VARCHAR(1000) NOT NULL,
  "resolvedAt" TIMESTAMPTZ(3) NOT NULL,
  CONSTRAINT "RecoveryOutreachRetryRepairResolution_pkey" PRIMARY KEY ("intentId"),
  CONSTRAINT "RecoveryRetryRepairResolution_intent_fkey"
    FOREIGN KEY ("intentId") REFERENCES commerce."RecoveryOutreachRetryIntent"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "RecoveryRetryRepairResolution_actor_fkey"
    FOREIGN KEY ("actorPlatformAdminId") REFERENCES public."PlatformAdmin"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT "RecoveryRetryRepairResolution_evidence_check" CHECK (
    length(btrim("providerFailureCode")) > 0 AND length(btrim("evidenceReference")) > 0 AND length(btrim("reason")) > 0
  )
);
CREATE INDEX "RecoveryRetryRepairResolution_actor_resolved_idx"
  ON commerce."RecoveryOutreachRetryRepairResolution"("actorPlatformAdminId", "resolvedAt");

-- REPAIR_REQUIRED alone is still held. A non-null timestamp is only a
-- discovery hint; Background requires the exact matching resolution as well.
ALTER TABLE commerce."RecoveryOutreachRetryIntent"
  DROP CONSTRAINT "RecoveryOutreachRetryIntent_due_check",
  ADD CONSTRAINT "RecoveryOutreachRetryIntent_due_check" CHECK (
    ("policy" IN ('AFTER_COOLDOWN', 'PROVIDER_POLICY_HOLD') AND "notBeforeAt" IS NOT NULL)
    OR ("policy" IN ('REVIEW_REQUIRED', 'DO_NOT_RETRY') AND "notBeforeAt" IS NULL)
    OR "policy" = 'REPAIR_REQUIRED'
  );

COMMIT;
