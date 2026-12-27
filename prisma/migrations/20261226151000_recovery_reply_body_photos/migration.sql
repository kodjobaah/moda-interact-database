-- Delivery manifests enforce their part limits in the application.
ALTER TABLE "whatsapp"."ConversationDeliveryPart"
  DROP CONSTRAINT "ConversationDeliveryPart_ordinal_check";
