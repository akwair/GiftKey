import assert from 'node:assert/strict';
import test from 'node:test';

import {
  TavilyProductSearchAdapter,
  DemoProductSearchAdapter,
  PriceNormalizationTool,
  JsonModelTool,
  RecommendationOrchestrator,
  type ProductSearchAdapter,
} from '../src/recommendation-agents.js';

const profile = {
  relationship: 'partner',
  ageRange: '25-35',
  occasions: ['birthday'],
  interests: ['reading', 'coffee'],
  budgetMin: 300,
  budgetMax: 1000,
  freeText: 'likes calm practical gifts',
  importedText: 'PRIVATE CHAT TRANSCRIPT: do not expose this text',
};

test('normalizes payable cents, removes duplicate offers, and sorts by total payable amount', async () => {
  const tool = new PriceNormalizationTool();
  const offers = await tool.execute([
    { giftId: 'a', title: 'A', source: 'Fictional Market', url: 'https://market.example.invalid/a', priceCents: 10000, shippingCents: 900, discountCents: 1200, isDemo: true },
    { giftId: 'a', title: 'A', source: 'Fictional Market', url: 'https://market.example.invalid/a', priceCents: 10000, shippingCents: 900, discountCents: 1200, isDemo: true },
    { giftId: 'b', title: 'B', source: 'Fictional Bazaar', url: 'https://bazaar.example.invalid/b', priceCents: 4000, shippingCents: 300, discountCents: 9999, isDemo: true },
  ]);

  assert.equal(offers.length, 2);
  assert.equal(offers[0].giftId, 'b');
  assert.equal(offers[0].payableCents, 0);
  assert.equal(offers[1].payableCents, 9700);
});

test('ranks candidates using the documented suitability, budget, value, and risk weights', async () => {
  const orchestrator = new RecommendationOrchestrator({
    model: new JsonModelTool(async () => ({ profileSummary: 'thoughtful', ideas: [] })),
    search: new DemoProductSearchAdapter(),
  });
  const ranked = orchestrator.rankCandidates([
    { giftId: 'fit', title: 'Fit', reason: 'r', emotionalAngle: 'e', suitabilityScore: 100, bestOffer: { payableCents: 50000 }, riskScore: 0 },
    { giftId: 'cheap', title: 'Cheap', reason: 'r', emotionalAngle: 'e', suitabilityScore: 80, bestOffer: { payableCents: 10000 }, riskScore: 0 },
  ], { minCents: 30000, maxCents: 60000 });

  assert.equal(ranked[0].giftId, 'fit');
  assert.equal(ranked[0].matchScore, 92);
});

test('orchestrates six ideas through product search into exactly three user recommendations', async () => {
  const events: Array<{ sequence: number; status: string; label: string }> = [];
  const result = await new RecommendationOrchestrator({
    model: workingModel(),
    search: new DemoProductSearchAdapter(),
  }).run(profile, { onEvent: (event) => events.push(event) });

  assert.equal(result.recommendations.length, 3);
  assert.equal(result.offline, false);
  assert.equal(result.dataMode, 'demo');
  assert.equal(result.recommendations.every((item) => item.offers.length > 0 && item.bestOffer?.isDemo), true);
  assert.equal(events.some((event) => event.label === '\u641c\u7d22\u53ef\u9009\u5546\u54c1'), true);
});

test('falls back deterministically and marks the snapshot offline when the model fails', async () => {
  const result = await new RecommendationOrchestrator({
    model: new JsonModelTool(async () => { throw new Error('unavailable'); }),
    search: new DemoProductSearchAdapter(),
  }).run(profile);

  assert.equal(result.recommendations.length, 3);
  assert.equal(result.offline, true);
  assert.equal(result.dataMode, 'offline');
  assert.equal(result.warnings.length > 0, true);
});

test('uses local search fallback when product search fails', async () => {
  const failingSearch: ProductSearchAdapter = {
    async search() { throw new Error('search unavailable'); },
  };
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: failingSearch }).run(profile);

  assert.equal(result.recommendations.length, 3);
  assert.equal(result.offline, true);
  assert.equal(result.recommendations.every((item) => item.bestOffer?.isDemo), true);
  assert.equal(result.warnings.some((warning) => warning.includes('search')), true);
});

test('publishes ordered user-facing events without imported text in events or snapshot', async () => {
  const events: unknown[] = [];
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: new DemoProductSearchAdapter() })
    .run(profile, { onEvent: (event) => events.push(event) });
  const serialized = JSON.stringify({ events, result });
  const typedEvents = events as Array<{ sequence: number; label: string; status: string }>;

  assert.doesNotMatch(serialized, /PRIVATE CHAT TRANSCRIPT/);
  assert.deepEqual([...new Set(typedEvents.map((event) => event.sequence))], typedEvents.map((event) => event.sequence));
  assert.equal(typedEvents.every((event, index) => event.sequence === index + 1), true);
  assert.equal(typedEvents.some((event) => event.status === 'queued'), true);
  assert.equal(typedEvents.some((event) => event.status === 'running'), true);
  assert.equal(typedEvents.some((event) => event.status === 'completed'), true);
});

test('uses imported text in the private profile model call without exposing it later', async () => {
  const payloads: unknown[] = [];
  const model = new JsonModelTool(async (_system, payload) => {
    payloads.push(payload);
    if (payloads.length === 1) return { profileSummary: 'learned from the imported chat' };
    return (await workingModel().execute({ systemPrompt: 'ideas', payload })) as unknown;
  });

  const result = await new RecommendationOrchestrator({
    model: model,
    search: new DemoProductSearchAdapter(),
  }).run(profile);

  assert.match(JSON.stringify(payloads[0]), /PRIVATE CHAT TRANSCRIPT/);
  assert.doesNotMatch(JSON.stringify(result), /PRIVATE CHAT TRANSCRIPT/);
});

function workingModel() {
  return new JsonModelTool(async (_system, payload) => {
    if ('profile' in (payload as object)) return { profileSummary: 'thoughtful person' };
    return {
      ideas: [
        { giftId: 'reading-light', title: 'Reading light', reason: 'comfortable reading', emotionalAngle: 'warm evenings', suitabilityScore: 92 },
        { giftId: 'coffee-set', title: 'Coffee set', reason: 'daily ritual', emotionalAngle: 'slow mornings', suitabilityScore: 88 },
        { giftId: 'photo-album', title: 'Photo album', reason: 'shared memories', emotionalAngle: 'keep moments close', suitabilityScore: 90 },
        { giftId: 'tea-set', title: 'Tea set', reason: 'quiet rest', emotionalAngle: 'a pause together', suitabilityScore: 82 },
        { giftId: 'plant-kit', title: 'Plant kit', reason: 'living detail', emotionalAngle: 'watch it grow', suitabilityScore: 78 },
        { giftId: 'custom-notebook', title: 'Custom notebook', reason: 'capture plans', emotionalAngle: 'new pages ahead', suitabilityScore: 80 },
      ],
    };
  });
}




test('marks profile and idea model failures as degraded with stage warnings and events', async () => {
  const events: Array<{ stage: string; status: string }> = [];
  const model = new JsonModelTool(async (_system, payload) => {
    if ('profile' in (payload as object)) throw new Error('profile down');
    throw new Error('ideas down');
  });
  const result = await new RecommendationOrchestrator({ model, search: new DemoProductSearchAdapter() }).run(profile, { onEvent: (event) => events.push(event) });
  assert.equal(result.offline, true);
  assert.equal(result.warnings.some((warning) => warning.includes('profile')), true);
  assert.equal(result.warnings.some((warning) => warning.includes('ideas')), true);
  assert.equal(events.some((event) => event.stage === 'profile' && event.status === 'degraded'), true);
  assert.equal(events.some((event) => event.stage === 'ideas' && event.status === 'degraded'), true);
});

test('uses unique labels for the six user-facing stages', async () => {
  const events: Array<{ label: string }> = [];
  await new RecommendationOrchestrator({ model: workingModel(), search: new DemoProductSearchAdapter() }).run(profile, { onEvent: (event) => events.push(event) });
  const labels = [...new Set(events.map((event) => event.label))];
  assert.equal(labels.length, 7);
  assert.equal(labels.includes('\u7b5b\u9009\u6700\u4f73\u7ec4\u5408'), true);
  assert.equal(labels.includes('\u6574\u7406\u63a8\u8350\u7b54\u6848'), true);
});


test('reports live data mode for a non-demo search adapter', async () => {
  const liveSearch: ProductSearchAdapter = {
    async search(idea) {
      return [{ giftId: idea.giftId, title: idea.title, source: 'Real Store', url: `https://store.example.invalid/${idea.giftId}`, priceCents: 30000, shippingCents: 0, discountCents: 0, payableCents: 30000, isDemo: false }];
    },
  };
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: liveSearch }).run({ ...profile, importedText: '' });
  assert.equal(result.dataMode, 'live');
});

test('publishes every run event through both context event channels', async () => {
  let onEventCount = 0;
  let emitCount = 0;
  await new RecommendationOrchestrator({ model: workingModel(), search: new DemoProductSearchAdapter() }).run(profile, { onEvent: () => { onEventCount += 1; }, emit: () => { emitCount += 1; } });
  assert.equal(onEventCount > 0, true);
  assert.equal(emitCount, onEventCount);
});



test('sanitizes imported text before product search adapter receives the profile', async () => {
  let received: unknown;
  const search: ProductSearchAdapter = {
    async search(idea, adapterProfile) {
      received = adapterProfile;
      return await new DemoProductSearchAdapter().search(idea, adapterProfile);
    },
  };
  await new RecommendationOrchestrator({ model: workingModel(), search }).run(profile);
  assert.doesNotMatch(JSON.stringify(received), /PRIVATE CHAT TRANSCRIPT/);
  assert.equal((received as { importedText?: string }).importedText, undefined);
});

test('ignores event callback exceptions and still returns recommendations', async () => {
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: new DemoProductSearchAdapter() }).run(profile, {
    onEvent: () => { throw new Error('observer failed'); },
    emit: () => { throw new Error('observer failed'); },
  });
  assert.equal(result.recommendations.length, 3);
});

test('falls back when the model returns duplicate or invalid ideas', async () => {
  const model = new JsonModelTool(async () => ({ ideas: [
    { giftId: 'same', title: '', reason: 'r', emotionalAngle: 'e', suitabilityScore: 99 },
    { giftId: 'same', title: 'Same', reason: 'r', emotionalAngle: 'e', suitabilityScore: 99 },
    { giftId: 'x3', title: 'X', reason: 'r', emotionalAngle: 'e', suitabilityScore: 99 },
    { giftId: 'x4', title: 'X', reason: 'r', emotionalAngle: 'e', suitabilityScore: 99 },
    { giftId: 'x5', title: 'X', reason: 'r', emotionalAngle: 'e', suitabilityScore: 99 },
    { giftId: 'x6', title: 'X', reason: 'r', emotionalAngle: 'e', suitabilityScore: 99 },
  ] }));
  const events: Array<{ stage: string; status: string }> = [];
  const result = await new RecommendationOrchestrator({ model, search: new DemoProductSearchAdapter() }).run(profile, { onEvent: (event) => events.push(event) });
  assert.equal(result.offline, true);
  assert.equal(result.warnings.some((warning) => warning.includes('ideas')), true);
  assert.equal(events.some((event) => event.stage === 'ideas' && event.status === 'degraded'), true);
});

test('drops malformed offers and never emits non-finite amounts', async () => {
  const malformed: ProductSearchAdapter = {
    async search(idea) {
      return [{ giftId: idea.giftId, title: idea.title, source: 'Bad', url: 'not-a-url', priceCents: Number.NaN, shippingCents: -1, discountCents: 0, payableCents: Number.NaN, isDemo: false }];
    },
  };
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: malformed }).run(profile);
  assert.equal(result.recommendations.length, 3);
  assert.equal(JSON.stringify(result).includes('NaN'), false);
  assert.equal(result.offline, true);
});

test('live offers do not receive demo-only risk notes', async () => {
  const live: ProductSearchAdapter = { async search(idea) { return [{ giftId: idea.giftId, title: idea.title, source: 'Real Store', url: `https://real.example.invalid/${idea.giftId}`, priceCents: 30000, shippingCents: 0, discountCents: 0, payableCents: 30000, isDemo: false }]; } };
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: live }).run({ ...profile, importedText: '' });
  assert.equal(result.recommendations.every((item) => item.riskNotes.every((note) => !note.includes('Demo'))), true);
});

test('treats an empty search result as degraded offline search', async () => {
  const empty: ProductSearchAdapter = { async search() { return []; } };
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: empty }).run(profile);
  assert.equal(result.offline, true);
  assert.equal(result.warnings.some((warning) => warning.includes('search')), true);
});

test('rejects duplicate recommendation giftIds in the public schema', async () => {
  const { recommendationPayloadSchema } = await import('../src/schemas.js');
  assert.throws(() => recommendationPayloadSchema.parse({ summary: 'x', recommendations: [
    { giftId: 'same', reason: 'r', emotionalAngle: 'e', matchScore: 80 },
    { giftId: 'same', reason: 'r', emotionalAngle: 'e', matchScore: 70 },
    { giftId: 'third', reason: 'r', emotionalAngle: 'e', matchScore: 60 },
  ] }), /unique/);
});

test('does not create unhandled rejections when async event callbacks reject', async () => {
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: new DemoProductSearchAdapter() }).run(profile, {
    onEvent: async () => { throw new Error('async observer failed'); },
    emit: async () => { throw new Error('async observer failed'); },
  });
  assert.equal(result.recommendations.length, 3);
});

test('mixed offers do not receive a pure demo risk note', async () => {
  const mixed: ProductSearchAdapter = { async search(idea) { const base = await new DemoProductSearchAdapter().search(idea, profile); return [base[0], { ...base[1], isDemo: false, source: 'Real Store', url: `https://real.example.invalid/${idea.giftId}` }]; } };
  const result = await new RecommendationOrchestrator({ model: workingModel(), search: mixed }).run({ ...profile, importedText: '' });
  assert.equal(result.dataMode, 'mixed');
  assert.equal(result.recommendations.every((item) => item.riskNotes.every((note) => !note.startsWith('Demo source'))), true);
});
test('maps priced Tavily candidates to live offers without inventing missing prices', async () => {
  const adapter = new TavilyProductSearchAdapter({
    async execute() {
      return {
        query: 'coffee gift',
        results: [
          {
            title: 'Coffee set', source: 'shop.example', url: 'https://shop.example/coffee',
            snippet: 'RMB 199', score: 0.9, priceCents: 19900, priceStatus: 'snippet' as const,
            observedAt: new Date().toISOString(),
          },
          {
            title: 'Unknown price', source: 'other.example', url: 'https://other.example/item',
            snippet: 'See seller', score: 0.8, priceStatus: 'unavailable' as const,
            observedAt: new Date().toISOString(),
          },
        ],
      };
    },
  });

  const offers = await adapter.search(
    { giftId: 'coffee-set', title: 'Coffee set', reason: 'Daily ritual', emotionalAngle: 'Together', suitabilityScore: 90 },
    { relationship: 'friend', ageRange: '25-35', occasions: ['birthday'], interests: ['coffee'], budgetMin: 100, budgetMax: 500, freeText: '' },
  );

  assert.equal(offers.length, 1);
  assert.equal(offers[0]?.url, 'https://shop.example/coffee');
  assert.equal(offers[0]?.payableCents, 19900);
  assert.equal(offers[0]?.isDemo, false);
});
