import { z } from 'zod';

export const recipientProfileSchema = z
  .object({
    relationship: z.string().min(1).max(20),
    ageRange: z.string().min(1).max(20),
    occasions: z.array(z.string().min(1).max(20)).min(1).max(6),
    interests: z.array(z.string().min(1).max(30)).max(12),
    budgetMin: z.number().int().min(0).max(100000),
    budgetMax: z.number().int().min(0).max(100000),
    freeText: z.string().max(2000).default(''),
    importedText: z.string().max(20000).default(''),
  })
  .superRefine((value, context) => {
    if (value.budgetMax < value.budgetMin) {
      context.addIssue({
        code: 'custom',
        message: '\u9884\u7b97\u4e0a\u9650\u4e0d\u80fd\u4f4e\u4e8e\u4e0b\u9650',
        path: ['budgetMax'],
      });
    }
  });


export const productOfferSchema = z.object({
  giftId: z.string().min(1), title: z.string().min(1), source: z.string().min(1), url: z.string().url(),
  priceCents: z.number().finite().int().nonnegative().max(1000000000), shippingCents: z.number().finite().int().nonnegative().max(1000000000),
  discountCents: z.number().finite().int().nonnegative().max(1000000000), payableCents: z.number().finite().int().nonnegative().max(1000000000), isDemo: z.boolean(),
});

export const giftRecommendationSchema = z.object({
  giftId: z.string().min(1),
  reason: z.string().min(1).max(160),
  emotionalAngle: z.string().min(1).max(120),
  matchScore: z.number().int().min(0).max(100),
  dataMode: z.enum(['live', 'demo', 'mixed', 'offline']).optional(),
  offers: z.array(productOfferSchema).optional(),
  bestOffer: productOfferSchema.optional(),
  riskLevel: z.enum(['low', 'medium', 'high']).optional(),
  riskNotes: z.array(z.string()).optional(),
  warnings: z.array(z.string()).optional(),
});

export const recommendationPayloadSchema = z.object({
  summary: z.string().min(1).max(160),
  recommendations: z.array(giftRecommendationSchema).length(3).superRefine((items, context) => { if (new Set(items.map((item) => item.giftId)).size !== items.length) context.addIssue({ code: 'custom', message: 'giftId must be unique' }); }),
  dataMode: z.enum(['live', 'demo', 'mixed', 'offline']).optional(),
  warnings: z.array(z.string()).optional(),
});

export const storyInputSchema = z.object({
  title: z.string().min(1).max(80),
  body: z.string().min(1).max(4000),
  tone: z.string().min(1).max(30),
});

export const polishedStorySchema = z.object({
  title: z.string().min(1).max(80),
  body: z.string().min(1).max(4000),
});

export type RecipientProfile = z.infer<typeof recipientProfileSchema>;
export type RecommendationPayload = z.infer<typeof recommendationPayloadSchema>;
export type StoryInput = z.infer<typeof storyInputSchema>;
export type PolishedStory = z.infer<typeof polishedStorySchema>;






