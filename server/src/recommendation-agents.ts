import { randomUUID } from 'node:crypto';
import { z } from 'zod';

import type { JsonModel } from './openai-client.js';
import { giftIdeasPrompt, profilePrompt } from './prompts.js';
import { productOfferSchema, recipientProfileSchema, type RecipientProfile } from './schemas.js';

//一些基本状态
export type RunStatus = 'queued' | 'running' | 'completed' | 'degraded' | 'failed';
export type StepStatus = RunStatus;
export const RUN_STAGES = ['profile', 'ideas', 'search', 'compare', 'risk', 'ranking', 'answer'] as const;
export type RunStage = (typeof RUN_STAGES)[number];

export interface RunEvent {
  sequence: number;
  runId: string;
  stage: RunStage;
  status: RunStatus;
  label: string;
  progress?: number;
  warning?: string;
}

export type EventCallback = (event: RunEvent) => void | PromiseLike<void>;
export type StageCallback = (stage: RunStage, status: RunStatus, warning?: string) => void | PromiseLike<void>;
export interface AgentContext {
  runId?: string;
  onEvent?: EventCallback;
  emit?: StageCallback;
}

export interface Agent<I, O> {
  run(input: I, context: AgentContext): Promise<O>;
}

export interface Tool<I, O> {
  execute(input: I): Promise<O>;
}

export type DataMode = 'live' | 'demo' | 'mixed' | 'offline';
export type RiskLevel = 'low' | 'medium' | 'high';

export interface ProductOffer {
  giftId: string;
  title: string;
  source: string;
  url: string;
  priceCents: number;
  shippingCents: number;
  discountCents: number;
  payableCents: number;
  isDemo: boolean;
}

export interface RankedCandidate {
  giftId: string;
  title: string;
  reason: string;
  emotionalAngle: string;
  suitabilityScore: number;
  bestOffer?: ProductOffer;
  offers: ProductOffer[];
  riskScore: number;
  riskLevel: RiskLevel;
  riskNotes: string[];
  matchScore: number;
}

export interface RecommendationRunSnapshot {
  runId: string;
  summary: string;
  recommendations: RankedCandidate[];
  offline: boolean;
  dataMode: DataMode;
  warnings: string[];
}

export type PublicRecipientProfile = Omit<RecipientProfile, 'importedText'>;

export interface ProductSearchAdapter {
  search(idea: GiftIdea, profile: PublicRecipientProfile): Promise<ProductOffer[]>;
}

export interface GiftIdea {
  giftId: string;
  title: string;
  reason: string;
  emotionalAngle: string;
  suitabilityScore: number;
}

type ModelRequest = { systemPrompt: string; payload: unknown; schema?: z.ZodType<unknown> };
type JsonGenerator = (systemPrompt: string, payload: unknown) => Promise<unknown>;

//工具
export class JsonModelTool implements Tool<ModelRequest, unknown> {
  constructor(private readonly generate: JsonGenerator) {}

  async execute(input: ModelRequest): Promise<unknown> {
    const value = await this.generate(input.systemPrompt, input.payload);
    return input.schema ? input.schema.parse(value) : value;
  }
}

export class CatalogTool implements Tool<string, ProductOffer[]> {
  async execute(giftId: string): Promise<ProductOffer[]> {
    const names: Record<string, string> = {
      'reading-light': 'Reading light',
      'coffee-set': 'Coffee set',
      'photo-album': 'Photo album',
      'tea-set': 'Tea set',
      'plant-kit': 'Plant kit',
      'custom-notebook': 'Custom notebook',
      'memory-lamp': 'Memory lamp',
      'film-camera': 'Film camera',
    };
    const title = names[giftId] ?? 'Thoughtful gift';
    return [{ giftId, title, source: 'Fictional Market', url: `https://market.example.invalid/${giftId}`, priceCents: 29900, shippingCents: 0, discountCents: 0, payableCents: 29900, isDemo: true }];
  }
}

export class DemoProductSearchAdapter implements ProductSearchAdapter {
  private readonly catalog = new CatalogTool();

  async search(idea: GiftIdea): Promise<ProductOffer[]> {
    const [primary] = await this.catalog.execute(idea.giftId);
    return [primary, { ...primary, source: 'Fictional Bazaar', url: `https://bazaar.example.invalid/${idea.giftId}`, priceCents: primary.priceCents + 1200, shippingCents: 900, payableCents: primary.priceCents + 2100 }];
  }
}

type TavilyCandidateSearch = {
  execute(args: { query: string }): Promise<{
    results: Array<{
      title: string; source: string; url: string; priceCents?: number;
      priceStatus: 'unavailable' | 'snippet';
    }>;
  }>;
};

export class TavilyProductSearchAdapter implements ProductSearchAdapter {
  constructor(private readonly searchTool: TavilyCandidateSearch) {}

  async search(idea: GiftIdea, profile: PublicRecipientProfile): Promise<ProductOffer[]> {
    const interests = profile.interests.slice(0, 4).join(' ');
    const result = await this.searchTool.execute({
      query: `${idea.title} ${interests} gift buy price`.trim(),
    });
    return result.results.flatMap((candidate): ProductOffer[] => {
      if (candidate.priceCents == null || candidate.priceCents < 0) return [];
      return [{
        giftId: idea.giftId,
        title: candidate.title,
        source: candidate.source,
        url: candidate.url,
        priceCents: candidate.priceCents,
        shippingCents: 0,
        discountCents: 0,
        payableCents: candidate.priceCents,
        isDemo: false,
      }];
    });
  }
}
export class PriceNormalizationTool implements Tool<ProductOffer[], ProductOffer[]> {
  async execute(offers: ProductOffer[]): Promise<ProductOffer[]> {
    const unique = new Map<string, ProductOffer>();
    for (const offer of offers) {
      const normalized = { ...offer, priceCents: Math.max(0, Math.trunc(offer.priceCents)), shippingCents: Math.max(0, Math.trunc(offer.shippingCents)), discountCents: Math.max(0, Math.trunc(offer.discountCents)) };
      const payableCents = Math.max(0, normalized.priceCents + normalized.shippingCents - normalized.discountCents);
      const value = { ...normalized, payableCents };
      const key = `${value.giftId}|${value.source}|${value.url}`;
      if (!unique.has(key)) unique.set(key, value);
    }
    return [...unique.values()].sort((a, b) => a.payableCents - b.payableCents || a.giftId.localeCompare(b.giftId));
  }
}

const fallbackIdeas: GiftIdea[] = [
  ['reading-light', 'Reading light', 'Comfortable reading', 'Keep quiet time together', 92],
  ['coffee-set', 'Coffee set', 'Daily ritual', 'Share slow mornings', 88],
  ['photo-album', 'Photo album', 'Shared memories', 'Keep moments close', 90],
  ['tea-set', 'Tea set', 'Rest together', 'Make room for a pause', 82],
  ['plant-kit', 'Plant kit', 'Grow together', 'Watch the relationship grow', 78],
  ['custom-notebook', 'Custom notebook', 'Capture plans', 'Write the next page', 80],
].map(([giftId, title, reason, emotionalAngle, suitabilityScore]) => ({ giftId: String(giftId), title: String(title), reason: String(reason), emotionalAngle: String(emotionalAngle), suitabilityScore: Number(suitabilityScore) }));

export class ProfileAgent implements Agent<RecipientProfile, { profileSummary: string; degraded: boolean }> {
  constructor(private readonly model: JsonModelTool) {}
  async run(profile: RecipientProfile): Promise<{ profileSummary: string; degraded: boolean }> {
    try {
      const result = await this.model.execute({ systemPrompt: profilePrompt, payload: { profile }, schema: z.object({ profileSummary: z.string().min(1).max(600) }) });
      return { profileSummary: String((result as { profileSummary?: string }).profileSummary ?? 'Practical and heartfelt gift preferences'), degraded: false };
    } catch { return { profileSummary: 'Practical and heartfelt gift preferences', degraded: true }; }
  }
}

export interface GiftIdeaResult { ideas: GiftIdea[]; degraded: boolean; }

//agent
export class GiftIdeaAgent implements Agent<{ profile: RecipientProfile; profileSummary: string }, GiftIdeaResult> {
  constructor(private readonly model: JsonModelTool) {}
  async run(input: { profile: RecipientProfile; profileSummary: string }): Promise<GiftIdeaResult> {
    try {
      const ideaSchema = z.object({ giftId: z.string().min(1).max(80), title: z.string().min(1).max(120), reason: z.string().min(1).max(160), emotionalAngle: z.string().min(1).max(120), suitabilityScore: z.number().finite().min(0).max(100) });
      const ideasSchema = z.array(ideaSchema).length(6).superRefine((items, context) => { if (new Set(items.map((item) => item.giftId)).size !== items.length) context.addIssue({ code: 'custom', message: 'giftId must be unique' }); });
      const result = await this.model.execute({ systemPrompt: giftIdeasPrompt, payload: { profileSummary: input.profileSummary }, schema: z.object({ ideas: ideasSchema }) });
      return { ideas: (result as { ideas: GiftIdea[] }).ideas, degraded: false };
    } catch { return { ideas: fallbackIdeas, degraded: true }; }
  }
}

export class ProductSearchAgent implements Agent<{ ideas: GiftIdea[]; profile: RecipientProfile }, Map<string, ProductOffer[]>> {
  constructor(private readonly search: ProductSearchAdapter) {}
  async run(input: { ideas: GiftIdea[]; profile: RecipientProfile }): Promise<Map<string, ProductOffer[]>> {
    let failed = false;
    const safeProfile = sanitizeProfile(input.profile);
    const found = await Promise.all(input.ideas.map(async (idea) => {
      try { const raw = await this.search.search(idea, safeProfile); const parsed = raw.map((offer) => productOfferSchema.safeParse(offer)); const valid = parsed.flatMap((item) => item.success ? [item.data as ProductOffer] : []); if (valid.length === 0 || valid.length !== raw.length) failed = true; return [idea.giftId, valid] as const; }
      catch { failed = true; return [idea.giftId, [] as ProductOffer[]] as const; }
    }));
    if (failed) throw new Error('search unavailable');
    return new Map(found);
  }
}
export class PriceComparisonAgent implements Agent<{ ideas: GiftIdea[]; offers: Map<string, ProductOffer[]> }, Map<string, ProductOffer[]>> {
  constructor(private readonly normalizer = new PriceNormalizationTool()) {}
  async run(input: { ideas: GiftIdea[]; offers: Map<string, ProductOffer[]> }): Promise<Map<string, ProductOffer[]>> {
    const entries = await Promise.all(input.ideas.map(async (idea) => [idea.giftId, await this.normalizer.execute(input.offers.get(idea.giftId) ?? [])] as const));
    return new Map(entries);
  }
}

export class RiskReviewAgent implements Agent<{ ideas: GiftIdea[]; offers: Map<string, ProductOffer[]> }, RankedCandidate[]> {
  async run(input: { ideas: GiftIdea[]; offers: Map<string, ProductOffer[]> }): Promise<RankedCandidate[]> {
    return input.ideas.map((idea) => { const offers = input.offers.get(idea.giftId) ?? []; const high = offers.length === 0; const demo = offers.length > 0 && offers.every((offer) => offer.isDemo); return { ...idea, offers, bestOffer: offers[0], riskScore: high ? 70 : 10, riskLevel: high ? 'high' : 'low', riskNotes: high ? ['No verifiable offer found'] : demo ? ['Demo source; verify before purchase'] : ['Verify seller and return policy before purchase'], matchScore: 0 }; });
  }
}

export class RankingAgent implements Agent<{ candidates: RankedCandidate[]; minCents: number; maxCents: number }, RankedCandidate[]> {
  async run(input: { candidates: RankedCandidate[]; minCents: number; maxCents: number }): Promise<RankedCandidate[]> {
    return rankCandidates(input.candidates, { minCents: input.minCents, maxCents: input.maxCents });
  }
}

export class AnswerAgent implements Agent<RankedCandidate[], { summary: string; recommendations: RankedCandidate[] }> {
  async run(candidates: RankedCandidate[]): Promise<{ summary: string; recommendations: RankedCandidate[] }> { return { summary: 'Three gift options were selected from the available clues.', recommendations: candidates.slice(0, 3) }; }
}

export interface OrchestratorOptions { model: JsonModelTool; search: ProductSearchAdapter; runId?: string; }

export class RecommendationOrchestrator implements Agent<RecipientProfile, RecommendationRunSnapshot> {
  private readonly options: OrchestratorOptions;
  constructor(options: OrchestratorOptions) { this.options = options; }
  rankCandidates(candidates: RankedCandidate[], budget: { minCents: number; maxCents: number }): RankedCandidate[] { return rankCandidates(candidates, budget); }

  async run(input: RecipientProfile, context: AgentContext = {}): Promise<RecommendationRunSnapshot> {
    const profile = recipientProfileSchema.parse(input);
    const runId = context.runId ?? this.options.runId ?? randomUUID();
    let sequence = 0; const warnings: string[] = []; let offline = false;
    const emit = (stage: RunStage, status: RunStatus, warning?: string) => { const event = { sequence: ++sequence, runId, stage, status, label: labels[stage], ...(warning ? { warning } : {}) }; try { const pending = context.onEvent?.(event); if (pending) Promise.resolve(pending).catch(() => undefined); } catch { /* observer failure is isolated */ } try { const pending = context.emit?.(stage, status, warning); if (pending) Promise.resolve(pending).catch(() => undefined); } catch { /* observer failure is isolated */ } };
    const step = async <T>(stage: RunStage, action: () => Promise<T>, fallback: () => T | Promise<T>): Promise<T> => {
      emit(stage, 'queued'); emit(stage, 'running');
      try { const value = await action(); if (isDegraded(value)) { const warning = stage + ' unavailable'; warnings.push(warning); offline = true; emit(stage, 'degraded', warning); } else emit(stage, 'completed'); return value; }
      catch { const warning = stage + ' unavailable'; warnings.push(warning); offline = true; emit(stage, 'degraded', warning); return await fallback(); }
    };
    const profileAgent = new ProfileAgent(this.options.model); const ideasAgent = new GiftIdeaAgent(this.options.model); const searchAgent = new ProductSearchAgent(this.options.search); const compareAgent = new PriceComparisonAgent(); const riskAgent = new RiskReviewAgent(); const rankingAgent = new RankingAgent(); const answerAgent = new AnswerAgent();
    const prof = await step('profile', () => profileAgent.run(profile), () => ({ profileSummary: 'Practical and heartfelt gift preferences', degraded: true }));
    const ideaResult = await step('ideas', () => ideasAgent.run({ profile, profileSummary: prof.profileSummary }), () => ({ ideas: fallbackIdeas, degraded: true }));
    const ideas = ideaResult.ideas;
    const searched = await step('search', () => searchAgent.run({ ideas, profile }), async () => new Map(await Promise.all(ideas.map(async (idea) => [idea.giftId, await new CatalogTool().execute(idea.giftId)] as const))));
    const compared = await step('compare', () => compareAgent.run({ ideas, offers: searched }), () => new Map());
    const reviewed = await step('risk', () => riskAgent.run({ ideas, offers: compared }), () => ideas.map((idea) => ({ ...idea, offers: [], riskScore: 70, riskLevel: 'high' as RiskLevel, riskNotes: ['No verifiable offer'], matchScore: 0 })));
    const ranked = await step('ranking', () => rankingAgent.run({ candidates: reviewed, minCents: profile.budgetMin * 100, maxCents: profile.budgetMax * 100 }), () => reviewed);
    const answer = await step('answer', () => answerAgent.run(ranked), () => ({ summary: 'Local gift options have been organized.', recommendations: ranked.slice(0, 3) }));
    const offers = answer.recommendations.flatMap((candidate) => candidate.offers);
    const dataMode: DataMode = offline ? 'offline' : offers.length > 0 && offers.every((offer) => offer.isDemo) ? 'demo' : offers.some((offer) => offer.isDemo) ? 'mixed' : 'live';
    return { runId, summary: answer.summary, recommendations: answer.recommendations, offline, dataMode, warnings: [...new Set(warnings)] };
  }
}

export class RecommendationOrchestratorAgent extends RecommendationOrchestrator {}

const labels: Record<RunStage, string> = { profile: '\u7406\u89e3\u793c\u7269\u7ebf\u7d22', ideas: '\u6784\u601d\u793c\u7269\u65b9\u5411', search: '\u641c\u7d22\u53ef\u9009\u5546\u54c1', compare: '\u6bd4\u8f83\u5230\u624b\u4ef7\u683c', risk: '\u68c0\u67e5\u8d2d\u4e70\u98ce\u9669', ranking: '\u7b5b\u9009\u6700\u4f73\u7ec4\u5408', answer: '\u6574\u7406\u63a8\u8350\u7b54\u6848' };

function rankCandidates(candidates: RankedCandidate[], budget: { minCents: number; maxCents: number }): RankedCandidate[] {
  return candidates.map((candidate) => { const payable = candidate.bestOffer?.payableCents ?? Number.MAX_SAFE_INTEGER; const budgetScore = payable >= budget.minCents && payable <= budget.maxCents ? 100 : payable < budget.minCents ? 70 : 20; const valueScore = payable === Number.MAX_SAFE_INTEGER ? 0 : Math.max(0, Math.min(100, Math.round(100 - payable / Math.max(1, budget.maxCents) * 100))); const riskScore = 100 - candidate.riskScore; const matchScore = Math.round(candidate.suitabilityScore * 0.55 + budgetScore * 0.25 + valueScore * 0.1 + riskScore * 0.1); return { ...candidate, matchScore }; }).sort((a, b) => b.matchScore - a.matchScore || (a.bestOffer?.payableCents ?? Number.MAX_SAFE_INTEGER) - (b.bestOffer?.payableCents ?? Number.MAX_SAFE_INTEGER));
}

function isDegraded(value: unknown): value is { degraded: true } { return Boolean(value && typeof value === 'object' && 'degraded' in value && (value as { degraded?: boolean }).degraded); }
function sanitizeProfile(profile: RecipientProfile) { const { importedText: _ignored, ...safe } = profile; return safe; }
export function createJsonModelTool(model?: JsonModel): JsonModelTool {
  return new JsonModelTool((systemPrompt, payload) => {
    if (!model) throw new Error('AI model is not configured');
    return model.generateJson(systemPrompt, payload);
  });
}


