CREATE TABLE "commerce"."ShopifyCustomerDataRequest" (
    "shopId" TEXT NOT NULL,
    "requestId" TEXT NOT NULL,
    "shopifyCustomerId" TEXT,
    "customerEmail" TEXT,
    "orderIds" TEXT[] NOT NULL,
    "receivedAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "exportedAt" TIMESTAMPTZ(3),
    "fulfilledAt" TIMESTAMPTZ(3),
    CONSTRAINT "ShopifyCustomerDataRequest_pkey" PRIMARY KEY ("shopId", "requestId"),
    CONSTRAINT "ShopifyCustomerDataRequest_shopId_fkey"
      FOREIGN KEY ("shopId") REFERENCES "commerce"."Shop"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE INDEX "ShopifyCustomerDataRequest_fulfilledAt_receivedAt_idx"
    ON "commerce"."ShopifyCustomerDataRequest"("fulfilledAt", "receivedAt");
