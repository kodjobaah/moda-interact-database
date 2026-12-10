ALTER TABLE "support"."MerchantSupportMessage"
  ADD COLUMN "archivedAt" TIMESTAMP(3),
  ADD CONSTRAINT "MerchantSupportMessage_archived_system_read_check"
    CHECK ("archivedAt" IS NULL OR ("kind" = 'SYSTEM' AND "readAt" IS NOT NULL));
