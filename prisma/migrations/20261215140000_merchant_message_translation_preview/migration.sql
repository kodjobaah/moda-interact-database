CREATE TABLE "support"."MerchantMessageTranslationPreview" (
    "id" VARCHAR(64) NOT NULL,
    "conversationMessageId" TEXT,
    "supportMessageId" TEXT,
    "targetLanguageTag" VARCHAR(8) NOT NULL,
    "sourceDigest" VARCHAR(64) NOT NULL,
    "translatedBody" TEXT NOT NULL,
    CONSTRAINT "MerchantMessageTranslationPreview_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "MessageTranslationPreview_one_parent_check"
        CHECK (num_nonnulls("conversationMessageId", "supportMessageId") = 1),
    CONSTRAINT "MessageTranslationPreview_conversation_fkey"
        FOREIGN KEY ("conversationMessageId") REFERENCES "whatsapp"."ConversationMessage"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "MessageTranslationPreview_support_fkey"
        FOREIGN KEY ("supportMessageId") REFERENCES "support"."MerchantSupportMessage"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE INDEX "MessageTranslationPreview_conversation_idx"
    ON "support"."MerchantMessageTranslationPreview" ("conversationMessageId");
CREATE INDEX "MessageTranslationPreview_support_idx"
    ON "support"."MerchantMessageTranslationPreview" ("supportMessageId");

CREATE FUNCTION "support"."invalidateMerchantMessageTranslationPreview"() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_TABLE_SCHEMA = 'whatsapp' THEN
        DELETE FROM "support"."MerchantMessageTranslationPreview" WHERE "conversationMessageId" = NEW."id";
    ELSE
        DELETE FROM "support"."MerchantMessageTranslationPreview" WHERE "supportMessageId" = NEW."id";
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER "invalidateConversationMessageTranslationPreview"
    AFTER UPDATE OF "content" ON "whatsapp"."ConversationMessage"
    FOR EACH ROW WHEN (OLD."content" IS DISTINCT FROM NEW."content")
    EXECUTE FUNCTION "support"."invalidateMerchantMessageTranslationPreview"();

CREATE TRIGGER "invalidateSupportMessageTranslationPreview"
    AFTER UPDATE OF "originalBody" ON "support"."MerchantSupportMessage"
    FOR EACH ROW WHEN (OLD."originalBody" IS DISTINCT FROM NEW."originalBody")
    EXECUTE FUNCTION "support"."invalidateMerchantMessageTranslationPreview"();
