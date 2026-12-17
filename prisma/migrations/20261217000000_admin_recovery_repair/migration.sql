ALTER TYPE billing."BillingAuditAction" ADD VALUE 'RECOVERY_REPAIR_REQUESTED';
ALTER TYPE billing."BillingAuditAction" ADD VALUE 'RECOVERY_REPAIR_OUTCOME';

CREATE TABLE billing."AdminRecoveryRepair" (
  "recoveryId" text PRIMARY KEY REFERENCES commerce."CheckoutRecovery"(id) ON DELETE CASCADE ON UPDATE CASCADE,
  "shopId" text NOT NULL,
  "attemptId" text NOT NULL,
  "outboundMessageId" text NOT NULL,
  "reservationId" text NOT NULL,
  "platformAdminId" text NOT NULL,
  reason varchar(1000) NOT NULL,
  state text NOT NULL DEFAULT 'REQUESTED'
    CHECK (state IN ('REQUESTED', 'REPAIRED', 'QUEUED', 'DELIVERED', 'NOT_SENT', 'HELD')),
  "requestedAt" timestamp(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "repairedAt" timestamp(3),
  "queuedAt" timestamp(3),
  "finishedAt" timestamp(3),
  "checkedAt" timestamp(3)
);

CREATE INDEX "AdminRecoveryRepair_state_requestedAt_idx"
  ON billing."AdminRecoveryRepair" (state, "requestedAt");
