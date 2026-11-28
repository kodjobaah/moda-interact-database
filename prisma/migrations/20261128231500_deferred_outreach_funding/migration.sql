-- A deferred pre-provider credit is released, not a committed debit.
-- Older writers cannot reactivate a marked reservation without the new
-- locked re-funding path clearing the marker in the same transaction.
ALTER TABLE billing."UsageReservation"
  ADD COLUMN "marketingDeferredAt" TIMESTAMPTZ(3),
  ADD CONSTRAINT "UsageReservation_marketingDeferred_check" CHECK (
    "marketingDeferredAt" IS NULL OR (
      status = 'RELEASED' AND "releaseReason" IS NULL
      AND "committedUsageEventId" IS NULL AND "compensationUsageEventId" IS NULL
      AND "compensationReason" IS NULL AND "compensationDisposition" IS NULL
      AND "compensatedAt" IS NULL
    )
  );
