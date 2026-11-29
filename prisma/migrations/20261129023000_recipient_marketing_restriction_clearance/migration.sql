-- Local recipient coordination only. Do not rewrite retry intents, billing
-- events or provider failure evidence. Existing failures remain open until a
-- verified subsequent controlled marketing delivery closes them.
CREATE TABLE whatsapp."RecoveryRecipientMarketingClearance" (
  "failedMessageId" TEXT PRIMARY KEY,
  "failedAt" TIMESTAMPTZ(3) NOT NULL,
  "evidenceMessageId" TEXT NOT NULL,
  "evidenceUsageEventId" TEXT NOT NULL,
  "evidenceAdmittedAt" TIMESTAMPTZ(3) NOT NULL,
  "evidenceDeliveredAt" TIMESTAMPTZ(3) NOT NULL,
  "clearedAt" TIMESTAMPTZ(3) NOT NULL,
  CONSTRAINT "RecoveryRecipientMarketingClearance_failed_fkey"
    FOREIGN KEY ("failedMessageId") REFERENCES whatsapp."ConversationMessage" (id) ON DELETE CASCADE ON UPDATE NO ACTION,
  CONSTRAINT "RecoveryRecipientMarketingClearance_evidence_check" CHECK (
    "failedMessageId" <> "evidenceMessageId" AND length("evidenceMessageId") > 0
    AND length("evidenceUsageEventId") > 0
    AND "evidenceAdmittedAt" >= "failedAt" + interval '24 hours'
    AND "evidenceDeliveredAt" >= date_trunc('second', "evidenceAdmittedAt")
    AND "clearedAt" >= GREATEST("evidenceAdmittedAt", "evidenceDeliveredAt")
  )
);

-- Evidence is append-only; deletion follows the failed message's retention.
CREATE FUNCTION whatsapp.reject_recipient_marketing_clearance_update() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'RECIPIENT_MARKETING_CLEARANCE_IMMUTABLE' USING ERRCODE='23514';
END $$;
CREATE TRIGGER "RecoveryRecipientMarketingClearance_immutable"
  BEFORE UPDATE ON whatsapp."RecoveryRecipientMarketingClearance"
  FOR EACH ROW EXECUTE FUNCTION whatsapp.reject_recipient_marketing_clearance_update();
