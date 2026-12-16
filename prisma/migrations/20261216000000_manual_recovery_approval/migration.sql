ALTER TABLE "commerce"."Shop"
  ADD COLUMN "manualRecoveryApproval" boolean NOT NULL DEFAULT false;

ALTER TABLE "commerce"."CheckoutRecovery"
  ADD COLUMN "manualApprovalRequestedAt" timestamp(3),
  ADD COLUMN "manualApprovalGrantedAt" timestamp(3),
  ADD COLUMN "manualApprovalQueuedAt" timestamp(3),
  ADD CONSTRAINT "CheckoutRecovery_manualApprovalOrder_check" CHECK (
    ("manualApprovalGrantedAt" IS NULL OR
      ("manualApprovalRequestedAt" IS NOT NULL AND
       "manualApprovalGrantedAt" >= "manualApprovalRequestedAt")) AND
    ("manualApprovalQueuedAt" IS NULL OR
      ("manualApprovalGrantedAt" IS NOT NULL AND
       "manualApprovalQueuedAt" >= "manualApprovalGrantedAt"))
  );

CREATE INDEX "CheckoutRecovery_manualApprovalAwaiting_idx"
  ON "commerce"."CheckoutRecovery" ("shopId", "detectedAt" DESC, "id" DESC)
  WHERE "status" = 'DETECTED'
    AND "manualApprovalRequestedAt" IS NOT NULL AND "manualApprovalGrantedAt" IS NULL;

CREATE INDEX "CheckoutRecovery_manualApprovalDispatch_idx"
  ON "commerce"."CheckoutRecovery" ("manualApprovalGrantedAt", "id")
  WHERE "status" = 'DETECTED'
    AND "manualApprovalGrantedAt" IS NOT NULL AND "manualApprovalQueuedAt" IS NULL;
