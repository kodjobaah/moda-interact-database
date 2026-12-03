-- Provider event chronology remains in createdAt. Readiness is an independent
-- internal admission clock. No historical backfill or data deletion.
ALTER TABLE whatsapp."ConversationMessage"
  ADD COLUMN "processableAt" TIMESTAMP(3),
  ADD CONSTRAINT "ConversationMessage_processable_inbound_check" CHECK (
    "processableAt" IS NULL OR (
      direction = 'INBOUND' AND "senderType" = 'CUSTOMER'
      AND ("contentType" <> 'AUDIO' OR "transcriptionStatus" = 'COMPLETED')
    )
  );

CREATE INDEX "ConversationMessage_processable_idx"
  ON whatsapp."ConversationMessage" ("conversationId", "processableAt");
