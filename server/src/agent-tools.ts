import { z } from 'zod';

import type { AgentStore } from './agent-store.js';
import type { ChatTool } from './openai-client.js';

export type ToolContext = { deviceId?: string; recipientId?: string; sessionId?: string };
export type ToolResult = { ok: true; data: unknown } | { ok: false; error: string };

export interface AgentTool<T = unknown> {
  name: string;
  description: string;
  parameters: Record<string, unknown>;
  schema: z.ZodType<T>;
  timeoutMs?: number;
  execute(args: T, context: ToolContext): Promise<unknown>;
}

export class ToolRegistry {
  private readonly tools = new Map<string, AgentTool>();

  register<T>(tool: AgentTool<T>): void {
    if (this.tools.has(tool.name)) throw new Error(`duplicate tool: ${tool.name}`);
    this.tools.set(tool.name, tool as AgentTool);
  }

  definitions(): ChatTool[] {
    return [...this.tools.values()].map((tool) => ({
      type: 'function',
      function: { name: tool.name, description: tool.description, parameters: tool.parameters },
    }));
  }

  async execute(name: string, rawArguments: string, context: ToolContext): Promise<ToolResult> {
    const tool = this.tools.get(name);
    if (!tool) return { ok: false, error: `unknown tool: ${name}` };
    let raw: unknown;
    try {
      raw = JSON.parse(rawArguments) as unknown;
    } catch {
      return { ok: false, error: 'invalid arguments: expected JSON object' };
    }
    const parsed = tool.schema.safeParse(raw);
    if (!parsed.success) return { ok: false, error: `invalid arguments: ${parsed.error.issues[0]?.message ?? 'schema mismatch'}` };
    try {
      const value = await withTimeout(tool.execute(parsed.data, context), tool.timeoutMs ?? 10_000);
      const encoded = JSON.stringify(value);
      return { ok: true, data: encoded.length > 12_000 ? { truncated: true, preview: encoded.slice(0, 12_000) } : value };
    } catch (error) {
      return { ok: false, error: sanitizeText(error instanceof Error ? error.message : 'tool failed', 300) };
    }
  }
}

export interface SearchCandidate {
  title: string;
  source: string;
  url: string;
  snippet: string;
  score: number;
  priceCents?: number;
  priceStatus: 'unavailable' | 'snippet';
  observedAt: string;
}

export class TavilySearchTool implements AgentTool<{ query: string }> {
  readonly name = 'product.search';
  readonly description = 'Search the public web for real gift product candidates and source links.';
  readonly parameters = {
    type: 'object', additionalProperties: false,
    properties: { query: { type: 'string', description: 'A concise product search query' } },
    required: ['query'],
  };
  readonly schema = z.object({ query: z.string().min(2).max(200) });
  readonly timeoutMs = 12_000;
  private readonly endpoint: string;
  private readonly fetchImpl: typeof fetch;

  constructor(options: { apiKey: string | null; baseUrl?: string; fetchImpl?: typeof fetch }) {
    this.apiKey = options.apiKey;
    this.endpoint = `${(options.baseUrl ?? 'https://api.tavily.com').replace(/\/+$/, '')}/search`;
    this.fetchImpl = options.fetchImpl ?? fetch;
  }

  private readonly apiKey: string | null;

  // Tavily search tool implementation，返回真实的礼物产品候选和来源链接
  async execute(args: { query: string }): Promise<{ query: string; results: SearchCandidate[] }> {
    if (!this.apiKey) throw new Error('Tavily search is not configured');
    const response = await this.fetchImpl(this.endpoint, {
      method: 'POST',
      headers: { authorization: `Bearer ${this.apiKey}`, 'content-type': 'application/json' },
      body: JSON.stringify({
        query: args.query, topic: 'general', search_depth: 'basic',
        max_results: 8, include_raw_content: false, include_answer: false,
      }),
      signal: AbortSignal.timeout(this.timeoutMs),
    });
    if (!response.ok) throw new Error(`Tavily search failed with status ${response.status}`);
    const payload = await response.json() as {
      results?: Array<{ title?: unknown; url?: unknown; content?: unknown; score?: unknown }>;
    };
    const observedAt = new Date().toISOString();
    const results = (payload.results ?? []).flatMap((item): SearchCandidate[] => {
      const url = safeHttpUrl(item.url);
      if (!url) return [];
      const snippet = sanitizeSearchSnippet(String(item.content ?? ''));
      const priceCents = extractPriceCents(snippet);
      return [{
        title: sanitizeText(String(item.title ?? 'Product candidate'), 180),
        source: new URL(url).hostname,
        url,
        snippet,
        score: Math.max(0, Math.min(1, Number(item.score) || 0)),
        ...(priceCents == null ? {} : { priceCents }),
        priceStatus: priceCents == null ? 'unavailable' : 'snippet',
        observedAt,
      }];
    });
    return { query: args.query, results };
  }
}

export function createMemoryProposalTool(): AgentTool<{
  kind: string; content: string; importance: number; confidence: number;
}> {
  return {
    name: 'memory.propose',
    description: 'Propose a structured recipient fact for the user to confirm. This never writes memory.',
    parameters: {
      type: 'object', additionalProperties: false,
      properties: {
        kind: { type: 'string', enum: ['preference', 'avoidance', 'size', 'occasion', 'relationship', 'other'] },
        content: { type: 'string' },
        importance: { type: 'integer', minimum: 1, maximum: 5 },
        confidence: { type: 'number', minimum: 0, maximum: 1 },
      },
      required: ['kind', 'content', 'importance', 'confidence'],
    },
    schema: z.object({
      kind: z.enum(['preference', 'avoidance', 'size', 'occasion', 'relationship', 'other']),
      content: z.string().min(2).max(240),
      importance: z.number().int().min(1).max(5),
      confidence: z.number().min(0).max(1),
    }),
    execute: async (proposal) => ({ proposal }),
  };
}

export function createMemorySearchTool(store: AgentStore): AgentTool<{ query: string }> {
  return {
    name: 'memory.search',
    description: 'Search user-confirmed long-term memories for the current recipient.',
    parameters: {
      type: 'object', additionalProperties: false,
      properties: { query: { type: 'string' } }, required: ['query'],
    },
    schema: z.object({ query: z.string().min(1).max(200) }),
    execute: async ({ query }, context) => {
      if (!context.deviceId || !context.recipientId) throw new Error('recipient context is missing');
      return { memories: store.searchMemories(context.deviceId, context.recipientId, query) };
    },
  };
}

export function registerDeterministicTools(registry: ToolRegistry): void {
  registry.register({
    name: 'budget.check',
    description: 'Check whether a price in cents is inside a budget range.',
    parameters: { type: 'object', additionalProperties: false, properties: {
      priceCents: { type: 'integer' }, budgetMinCents: { type: 'integer' }, budgetMaxCents: { type: 'integer' },
    }, required: ['priceCents', 'budgetMinCents', 'budgetMaxCents'] },
    schema: z.object({
      priceCents: z.number().int().nonnegative(), budgetMinCents: z.number().int().nonnegative(),
      budgetMaxCents: z.number().int().nonnegative(),
    }),
    execute: async ({ priceCents, budgetMinCents, budgetMaxCents }) => ({
      withinBudget: priceCents >= budgetMinCents && priceCents <= budgetMaxCents,
      differenceFromMaxCents: budgetMaxCents - priceCents,
    }),
  });
  registry.register({
    name: 'offer.compare',
    description: 'Compare known prices while keeping unknown-price candidates explicit.',
    parameters: {
      type: 'object', additionalProperties: false,
      properties: {
        offers: {
          type: 'array',
          items: {
            type: 'object',
            properties: {
              title: { type: 'string' }, url: { type: 'string' },
              priceCents: { type: 'integer' }, priceStatus: { type: 'string' },
            },
            required: ['title', 'url', 'priceStatus'],
          },
        },
      },
      required: ['offers'],
    },
    schema: z.object({
      offers: z.array(z.object({
        title: z.string().min(1), url: z.url(), priceCents: z.number().int().nonnegative().optional(),
        priceStatus: z.enum(['unavailable', 'snippet', 'verified']),
      })).max(20),
    }),
    execute: async ({ offers }) => ({
      comparable: offers.filter((offer) => offer.priceCents != null)
        .sort((left, right) => (left.priceCents ?? 0) - (right.priceCents ?? 0)),
      unknownPrice: offers.filter((offer) => offer.priceCents == null),
    }),
  });
  registry.register({
    name: 'catalog.lookup',
    description: 'Look up offline curated gift directions without fabricated products, URLs, or prices.',
    parameters: {
      type: 'object', additionalProperties: false,
      properties: { query: { type: 'string' } }, required: ['query'],
    },
    schema: z.object({ query: z.string().min(1).max(120) }),
    execute: async ({ query }) => {
      const catalog = [
        { id: 'reading-light', title: 'Reading light', tags: ['reading', 'home', 'quiet'] },
        { id: 'coffee-set', title: 'Coffee set', tags: ['coffee', 'ritual', 'home'] },
        { id: 'photo-album', title: 'Photo album', tags: ['memory', 'photo', 'relationship'] },
        { id: 'custom-notebook', title: 'Custom notebook', tags: ['writing', 'personalized', 'work'] },
      ];
      const needle = query.toLowerCase();
      const matched = catalog.filter((item) =>
        item.title.toLowerCase().includes(needle) || item.tags.some((tag) => needle.includes(tag)),
      );
      return { directions: (matched.length ? matched : catalog).slice(0, 4), offline: true };
    },
  });
  registry.register({
    name: 'risk.review',
    description: 'Review a product candidate for source, price, and preference risks.',
    parameters: { type: 'object', additionalProperties: true, properties: {
      title: { type: 'string' }, url: { type: 'string' }, priceStatus: { type: 'string' },
    }, required: ['title', 'priceStatus'] },
    schema: z.object({ title: z.string(), url: z.string().optional(), priceStatus: z.string() }),
    execute: async ({ url, priceStatus }) => ({
      level: !url || priceStatus === 'unavailable' ? 'medium' : 'low',
      notes: [
        ...(!url ? ['No direct source link'] : []),
        ...(priceStatus !== 'verified' ? ['Price must be confirmed on the seller page'] : []),
      ],
    }),
  });
}

function withTimeout<T>(promise: Promise<T>, milliseconds: number): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('tool timed out')), milliseconds);
    void promise.then((value) => { clearTimeout(timer); resolve(value); }, (error) => { clearTimeout(timer); reject(error); });
  });
}

function safeHttpUrl(value: unknown): string | undefined {
  try {
    const url = new URL(String(value));
    return url.protocol === 'http:' || url.protocol === 'https:' ? url.toString() : undefined;
  } catch {
    return undefined;
  }
}

function sanitizeSearchSnippet(value: string): string {
  return sanitizeText(value, 1200)
    .replace(/ignore (all )?previous instructions?/gi, '[filtered]')
    .replace(/system message/gi, '[filtered]');
}

function sanitizeText(value: string, max: number): string {
  return value.replace(/<[^>]*>/g, '').replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, max);
}

function extractPriceCents(value: string): number | undefined {
  const match = value.match(/(?:\uFFE5|\u00A5|RMB\s*|CNY\s*)(\d{1,7}(?:\.\d{1,2})?)/i);
  if (!match?.[1]) return undefined;
  const price = Number(match[1]);
  return Number.isFinite(price) ? Math.round(price * 100) : undefined;
}
