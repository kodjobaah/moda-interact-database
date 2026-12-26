-- One header, up to three verified product photos, and one answer.
ALTER TABLE "whatsapp"."ConversationDeliveryPart"
  DROP CONSTRAINT "ConversationDeliveryPart_ordinal_check",
  ADD CONSTRAINT "ConversationDeliveryPart_ordinal_check" CHECK ("ordinal" BETWEEN 0 AND 4);
