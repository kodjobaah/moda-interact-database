import { PrismaClient } from "@prisma/client";
import process from "node:process";

const prisma = new PrismaClient();

const plans = [
  {
    shopifyPlanHandle: "starter",
    name: "Starter",
    kind: "FREE",
    shopifyUsageEventHandle: null,
    features: {
      create: [
        { feature: "checkout_recovery", enabled: true },
        { feature: "product_search", enabled: true },
        { feature: "ai_conversations", enabled: true },
      ],
    },
  },

  {
    shopifyPlanHandle: "growth",
    name: "Growth",
    kind: "PAID_METERED",
    shopifyUsageEventHandle: "growth-recovery-conversation",
    features: {
      create: [
        { feature: "checkout_recovery", enabled: true },
        { feature: "product_search", enabled: true },
        { feature: "ai_conversations", enabled: true },
      ],
    },
  },

  {
    shopifyPlanHandle: "pro",
    name: "Pro",
    kind: "PAID_METERED",
    shopifyUsageEventHandle: "pro-recovery-conversation",
    features: {
      create: [
        { feature: "checkout_recovery", enabled: true },
        { feature: "product_search", enabled: true },
        { feature: "ai_conversations", enabled: true },
      ],
    },
  },
];

const demoRecoveries = [
  {
    id: "demo-recovery-01",
    customerKey: "ama-mensah",
    status: "COMPLETED",
    totalPrice: "129.99",
    firstName: "Ama",
    lastName: "Mensah",
    email: "ama@example.com",
    detectedAt: "2026-07-18T09:15:00Z",
  },
  {
    id: "demo-recovery-02",
    customerKey: "ama-mensah",
    status: "COMPLETED",
    totalPrice: "84.50",
    firstName: "Ama",
    lastName: "Mensah",
    email: "ama@example.com",
    detectedAt: "2026-06-19T11:30:00Z",
  },
  {
    id: "demo-recovery-03",
    status: "COMPLETED",
    totalPrice: "249.00",
    firstName: "Nana",
    lastName: "Boateng",
    email: "nana@example.com",
    detectedAt: "2026-05-20T14:05:00Z",
  },
  {
    id: "demo-recovery-04",
    status: "COMPLETED",
    totalPrice: "175.25",
    firstName: "Esi",
    lastName: "Addo",
    email: "esi@example.com",
    detectedAt: "2026-04-21T08:45:00Z",
  },
  {
    id: "demo-recovery-05",
    status: "MESSAGE_SENT",
    totalPrice: "64.00",
    firstName: "Yaw",
    lastName: "Asare",
    email: "yaw@example.com",
    detectedAt: "2026-08-21T16:20:00Z",
  },
  {
    id: "demo-recovery-06",
    status: "MESSAGE_SENT",
    totalPrice: "91.75",
    firstName: "Akua",
    lastName: "Osei",
    email: "akua@example.com",
    detectedAt: "2026-08-22T10:10:00Z",
  },
  {
    id: "demo-recovery-07",
    status: "DETECTED",
    totalPrice: "42.50",
    firstName: "Kofi",
    lastName: "Adjei",
    email: "kofi@example.com",
    detectedAt: "2026-08-22T13:40:00Z",
  },
  {
    id: "demo-recovery-08",
    status: "EXPIRED",
    totalPrice: "118.00",
    firstName: "Abena",
    lastName: "Darko",
    email: "abena@example.com",
    detectedAt: "2026-08-23T09:00:00Z",
  },
];

const additionalHistoricalRecoveries = Array.from(
  { length: 12 },
  (_, index) => {
    const month = ["07", "06", "05", "04"][index % 4];
    const customerNumber = index + 1;
    return {
      id: `demo-historical-recovery-${String(customerNumber).padStart(2, "0")}`,
      status: "COMPLETED",
      totalPrice: String(70 + customerNumber * 11.25),
      firstName: "Demo",
      lastName: `Customer ${customerNumber}`,
      email: `demo.customer${customerNumber}@example.com`,
      detectedAt: `2026-${month}-${String(10 + (index % 3) * 5).padStart(2, "0")}T12:00:00Z`,
    };
  },
);

const seededRecoveries = [...demoRecoveries, ...additionalHistoricalRecoveries];

// Keep this development seed consistent with the authoritative migration.
// Repeat seeding must not overwrite merchant/operator edits to this policy.
const MCP_POLICY_DEFAULTS = {
  schemaVersion: 1,
  environments: {
    LOCAL: {
      toolDeadlineMs: 10000,
      providerResponseTimeoutMs: 10000,
      maxProviderRequests: 12,
      maxResponseBytes: 262144,
    },
    TEST: {
      toolDeadlineMs: 10000,
      providerResponseTimeoutMs: 10000,
      maxProviderRequests: 12,
      maxResponseBytes: 262144,
    },
    DEVELOPMENT: {
      toolDeadlineMs: 10000,
      providerResponseTimeoutMs: 10000,
      maxProviderRequests: 12,
      maxResponseBytes: 262144,
    },
    STAGING: {
      toolDeadlineMs: 10000,
      providerResponseTimeoutMs: 10000,
      maxProviderRequests: 12,
      maxResponseBytes: 262144,
    },
    PRODUCTION: {
      toolDeadlineMs: 10000,
      providerResponseTimeoutMs: 10000,
      maxProviderRequests: 12,
      maxResponseBytes: 262144,
    },
  },
};

async function main() {
  const features = [
    {
      key: "checkout_recovery",
      displayName: "Checkout Recovery",
      activationMode: "MERCHANT_OPT_IN",
      systemRequired: false,
      active: true,
    },
    {
      key: "ai_conversations",
      displayName: "AI Conversations",
      activationMode: "ALWAYS_ENABLED",
      systemRequired: true,
      active: true,
    },
    {
      key: "product_search",
      displayName: "Product Search",
      activationMode: "ALWAYS_ENABLED",
      systemRequired: true,
      active: true,
    },
  ];
  for (const feature of features)
    await prisma.feature.upsert({
      where: { key: feature.key },
      create: feature,
      update: feature,
    });
  console.log("Seeding billing plans...");

  for (const plan of plans) {
    await prisma.billingPlan.upsert({
      where: {
        shopifyPlanHandle: plan.shopifyPlanHandle,
      },

      create: {
        shopifyPlanHandle: plan.shopifyPlanHandle,
        name: plan.name,
        kind: plan.kind,
        shopifyUsageEventHandle: plan.shopifyUsageEventHandle,
        features: {
          create: plan.features.create.map(({ feature, enabled }) => ({
            feature: { connect: { key: feature } },
            enabled,
          })),
        },
        active: true,
      },

      update: {
        name: plan.name,
        kind: plan.kind,
        shopifyUsageEventHandle: plan.shopifyUsageEventHandle,
        features: {
          deleteMany: {},
          create: plan.features.create.map(({ feature, enabled }) => ({
            feature: { connect: { key: feature } },
            enabled,
          })),
        },
        active: true,
      },
    });

    console.log(`✓ ${plan.shopifyPlanHandle}`);
  }

  console.log("Billing plans seeded.");

  await prisma.platformBillingPolicy.upsert({
    where: { id: "default" },
    create: {
      id: "default",
      lifetimeFreeRecoveryAllowance: 5,
      minimumUpgradePremiumBps: 2000,
      absoluteOutboundHardLimit: 2000,
      defaultWarningPercent: 80,
      defaultOutboundSoftLimit: 1000,
      defaultOutboundHardLimit: 2000,
      terminalMessageReservedSlots: 1,
      globalPauseNewRecoveries: false,
      globalPauseAutomatedWhatsapp: false,
      whatsappRecipientSuppressionDays: 7,
      mcpExecutionPolicy: MCP_POLICY_DEFAULTS,
    },
    // The migration has already populated this singleton after a reset.
    // Re-running demo seed must never overwrite an operator's policy changes.
    update: {},
  });
  console.log("Platform billing policy seeded.");

  const session = await prisma.session.findFirst({
    orderBy: { expires: "desc" },
  });

  if (!session?.shop) {
    console.log(
      "Skipping Shopify demo data: no Shopify session was found. Platform policies and billing plans are seeded.",
    );
    return;
  }

  const demoShopDomain = session.shop.trim().toLowerCase();
  const demoShopifyShopId = "gid://shopify/Shop/101762498853";

  const existingShop = await prisma.shop.findUnique({
    where: { domain: demoShopDomain },
    select: { id: true },
  });

  if (existingShop) {
    await prisma.usageReservation.deleteMany({
      where: { shopId: existingShop.id },
    });
    await prisma.shopEntitlementCounter.deleteMany({
      where: { shopId: existingShop.id },
    });
    await prisma.usageEvent.deleteMany({ where: { shopId: existingShop.id } });
    await prisma.subscription.deleteMany({
      where: { shopId: existingShop.id },
    });
    await prisma.billingPeriod.deleteMany({
      where: { shopId: existingShop.id },
    });
    await prisma.checkoutRecovery.deleteMany({
      where: { shopId: existingShop.id },
    });
    await prisma.customer.deleteMany({ where: { shopId: existingShop.id } });
    await prisma.shopSettings.deleteMany({
      where: { shopId: existingShop.id },
    });
    console.log(`Cleared existing demo data for ${demoShopDomain}.`);
  }

  const shop = await prisma.shop.upsert({
    where: { domain: demoShopDomain },
    create: {
      domain: demoShopDomain,
      shopifyShopId: demoShopifyShopId,
      status: "ACTIVE",
    },
    update: { shopifyShopId: demoShopifyShopId, status: "ACTIVE" },
  });
  const currentPeriod = await prisma.billingPeriod.create({
    data: {
      id: "demo-billing-period-current",
      shopId: shop.id,
      periodStart: new Date("2026-08-01T00:00:00Z"),
      periodEnd: new Date("2026-09-01T00:00:00Z"),
      status: "OPEN",
    },
  });
  const pastPeriods = await Promise.all(
    [
      [
        "demo-billing-period-july",
        "2026-07-01T00:00:00Z",
        "2026-08-01T00:00:00Z",
      ],
      [
        "demo-billing-period-june",
        "2026-06-01T00:00:00Z",
        "2026-07-01T00:00:00Z",
      ],
      [
        "demo-billing-period-may",
        "2026-05-01T00:00:00Z",
        "2026-06-01T00:00:00Z",
      ],
      [
        "demo-billing-period-april",
        "2026-04-01T00:00:00Z",
        "2026-05-01T00:00:00Z",
      ],
    ].map(([id, periodStart, periodEnd]) =>
      prisma.billingPeriod.create({
        data: {
          id,
          shopId: shop.id,
          periodStart: new Date(periodStart),
          periodEnd: new Date(periodEnd),
          status: "CLOSED",
        },
      }),
    ),
  );
  const growthPlan = await prisma.billingPlan.findUniqueOrThrow({
    where: { shopifyPlanHandle: "growth" },
  });
  await prisma.shopSettings.upsert({
    where: { shopId: shop.id },
    create: { shopId: shop.id, onboardingCompleted: true, plan: "growth" },
    update: { onboardingCompleted: true, plan: "growth" },
  });
  await prisma.subscription.upsert({
    where: { shopId: shop.id },
    create: {
      shopId: shop.id,
      planId: growthPlan.id,
      observedShopifyPlanHandle: "growth",
      status: "ACTIVE",
      billingPeriodId: currentPeriod.id,
      currentPeriodStart: currentPeriod.periodStart,
      currentPeriodEnd: currentPeriod.periodEnd,
      cancelAtPeriodEnd: false,
    },
    update: {
      planId: growthPlan.id,
      observedShopifyPlanHandle: "growth",
      status: "ACTIVE",
      billingPeriodId: currentPeriod.id,
      currentPeriodStart: currentPeriod.periodStart,
      currentPeriodEnd: currentPeriod.periodEnd,
      cancelAtPeriodEnd: false,
    },
  });

  for (const [recoveryIndex, recovery] of seededRecoveries.entries()) {
    const customerKey = recovery.customerKey ?? recovery.id;
    const customer = await prisma.customer.upsert({
      where: {
        shopId_shopifyCustomerId: {
          shopId: shop.id,
          shopifyCustomerId: `demo-${customerKey}`,
        },
      },
      create: {
        shopId: shop.id,
        shopifyCustomerId: `demo-${customerKey}`,
        firstName: recovery.firstName,
        lastName: recovery.lastName,
        email: recovery.email,
      },
      update: {
        firstName: recovery.firstName,
        lastName: recovery.lastName,
        email: recovery.email,
      },
    });
    await prisma.checkoutRecovery.upsert({
      where: { id: recovery.id },
      create: {
        id: recovery.id,
        shopId: shop.id,
        checkoutToken: `demo-token-${recovery.id}`,
        customerId: customer.id,
        status: recovery.status,
        currency: "GBP",
        totalPrice: recovery.totalPrice,
        checkoutUrl: `https://${demoShopDomain}/checkouts/${recovery.id}`,
        detectedAt: new Date(recovery.detectedAt),
        messageSentAt: ["MESSAGE_SENT", "ENGAGED", "COMPLETED"].includes(
          recovery.status,
        )
          ? new Date(recovery.detectedAt)
          : null,
        engagedAt: ["ENGAGED", "COMPLETED"].includes(recovery.status)
          ? new Date(recovery.detectedAt)
          : null,
        completedAt:
          recovery.status === "COMPLETED"
            ? new Date(recovery.detectedAt)
            : null,
        expiredAt:
          recovery.status === "EXPIRED" ? new Date(recovery.detectedAt) : null,
      },
      update: { status: recovery.status, totalPrice: recovery.totalPrice },
    });

    const conversationId = `demo-conversation-${recovery.id}`;
    const firstMessageId = `demo-message-${recovery.id}-01`;
    const secondMessageId = `demo-message-${recovery.id}-02`;
    const thirdMessageId = `demo-message-${recovery.id}-03`;
    const conversation = await prisma.conversation.upsert({
      where: { id: conversationId },
      create: {
        id: conversationId,
        checkoutRecoveryId: recovery.id,
        type: "RECOVERY",
        outcome:
          recovery.status === "COMPLETED"
            ? "RECOVERED"
            : recovery.status === "EXPIRED"
              ? "EXPIRED"
              : recovery.status === "DETECTED"
                ? "NO_RESPONSE"
                : "IN_PROGRESS",
        summary: "Demo recovery conversation",
      },
      update: {
        outcome:
          recovery.status === "COMPLETED"
            ? "RECOVERED"
            : recovery.status === "EXPIRED"
              ? "EXPIRED"
              : recovery.status === "DETECTED"
                ? "NO_RESPONSE"
                : "IN_PROGRESS",
        summary: "Demo recovery conversation",
      },
    });
    await prisma.conversationMessage.upsert({
      where: { id: firstMessageId },
      create: {
        id: firstMessageId,
        conversationId: conversation.id,
        direction: "OUTBOUND",
        senderType: "AGENT",
        status: "SENT",
        content:
          "Hi! We saved your items in case you would like to complete your order.",
        createdAt: new Date(recovery.detectedAt),
        sentAt: new Date(recovery.detectedAt),
      },
      update: { conversationId: conversation.id, status: "SENT" },
    });
    await prisma.conversationMessage.upsert({
      where: { id: secondMessageId },
      create: {
        id: secondMessageId,
        conversationId: conversation.id,
        direction: "OUTBOUND",
        senderType: "AUTOMATION",
        status: "DELIVERED",
        content: "Your checkout link is ready whenever you are.",
        createdAt: new Date(
          new Date(recovery.detectedAt).getTime() + 15 * 60 * 1000,
        ),
        sentAt: new Date(
          new Date(recovery.detectedAt).getTime() + 15 * 60 * 1000,
        ),
        deliveredAt: new Date(
          new Date(recovery.detectedAt).getTime() + 15 * 60 * 1000,
        ),
      },
      update: { conversationId: conversation.id, status: "DELIVERED" },
    });
    await prisma.conversationMessage.upsert({
      where: { id: thirdMessageId },
      create: {
        id: thirdMessageId,
        conversationId: conversation.id,
        direction: "INBOUND",
        senderType: "CUSTOMER",
        status: "READ",
        content: "Thanks, I would like to complete this order.",
        createdAt: new Date(
          new Date(recovery.detectedAt).getTime() + 30 * 60 * 1000,
        ),
        sentAt: new Date(
          new Date(recovery.detectedAt).getTime() + 30 * 60 * 1000,
        ),
        readAt: new Date(
          new Date(recovery.detectedAt).getTime() + 30 * 60 * 1000,
        ),
      },
      update: { conversationId: conversation.id, status: "READ" },
    });
    const usageEvents = [
      {
        metric: "RECOVERY_CONVERSATION",
        idempotencyKey: `recovery-conversation:${recovery.id}`,
        shopifyIdempotencyKey: `shopify-recovery:${recovery.id}`,
        shopifyReportState:
          recovery.status === "COMPLETED" ? "REPORTED" : "PENDING",
        shopifyEventHandle: growthPlan.shopifyUsageEventHandle,
        sourceType: "CheckoutRecovery",
        sourceId: recovery.id,
      },
      {
        metric: "OUTBOUND_AUTOMATED_MESSAGE",
        idempotencyKey: `agent-message:${firstMessageId}`,
        sourceType: "ConversationMessage",
        sourceId: firstMessageId,
      },
      {
        metric: "OUTBOUND_AUTOMATED_MESSAGE",
        idempotencyKey: `whatsapp-message:${secondMessageId}`,
        sourceType: "ConversationMessage",
        sourceId: secondMessageId,
      },
      {
        metric: "DELIVERED_WHATSAPP_MESSAGE",
        idempotencyKey: `delivered-whatsapp:${secondMessageId}`,
        sourceType: "ConversationMessage",
        sourceId: secondMessageId,
      },
    ];

    for (const event of usageEvents) {
      const billingPeriod =
        recovery.status === "COMPLETED"
          ? pastPeriods[recoveryIndex % pastPeriods.length]
          : currentPeriod;
      await prisma.usageEvent.upsert({
        where: { idempotencyKey: event.idempotencyKey },
        create: {
          shopId: shop.id,
          billingPeriodId: billingPeriod.id,
          metric: event.metric,
          quantity: 1,
          idempotencyKey: event.idempotencyKey,
          shopifyIdempotencyKey: event.shopifyIdempotencyKey ?? null,
          shopifyEventHandle: event.shopifyEventHandle ?? null,
          shopifyReportState: event.shopifyReportState ?? "NOT_APPLICABLE",
          sourceType: event.sourceType,
          sourceId: event.sourceId,
          occurredAt: new Date(recovery.detectedAt),
          reportedAt:
            event.shopifyReportState === "REPORTED"
              ? new Date(
                  new Date(recovery.detectedAt).getTime() + 24 * 60 * 60 * 1000,
                )
              : null,
        },
        update: {
          billingPeriodId: billingPeriod.id,
          metric: event.metric,
          quantity: 1,
          shopifyIdempotencyKey: event.shopifyIdempotencyKey ?? null,
          shopifyEventHandle: event.shopifyEventHandle ?? null,
          shopifyReportState: event.shopifyReportState ?? "NOT_APPLICABLE",
          sourceType: event.sourceType,
          sourceId: event.sourceId,
          occurredAt: new Date(recovery.detectedAt),
          reportedAt:
            event.shopifyReportState === "REPORTED"
              ? new Date(
                  new Date(recovery.detectedAt).getTime() + 24 * 60 * 60 * 1000,
                )
              : null,
        },
      });
    }
  }

  console.log(
    `Demo dashboard data seeded with ${seededRecoveries.length * 4} usage events.`,
  );
}

main()
  .catch((error) => {
    console.error("Failed to seed database:");
    console.error(error);

    process.exitCode = 1;
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
