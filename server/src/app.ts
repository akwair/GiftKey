import cors from '@fastify/cors';
import Fastify, { type FastifyRequest } from 'fastify';
import { ZodError } from 'zod';
import { registerAgentRoutes } from './agent-routes.js';
import { AgentRunManager, type AgentRunner } from './agent-runs.js';
import { AgentRuntime, type AgentModel } from './agent-runtime.js';
import { AgentStore } from './agent-store.js';
import { TavilySearchTool, ToolRegistry, createMemoryProposalTool, createMemorySearchTool, registerDeterministicTools } from './agent-tools.js';

import { loadConfig, type AppConfig } from './config.js';
import { OpenAICompatibleClient, type JsonModel } from './openai-client.js';
import { storyPrompt } from './prompts.js';
import {
  DemoProductSearchAdapter,
  RecommendationOrchestrator,
  TavilyProductSearchAdapter,
  createJsonModelTool,
  type RecommendationOrchestrator as RecommendationOrchestratorType,
  type RunEvent,
} from './recommendation-agents.js';
import { RunManager } from './recommendation-runs.js';
import { recipientProfileSchema } from './schemas.js';
import { StoryService, type StoryGenerator } from './story-service.js';

interface AppOptions {
  config?: AppConfig;
  jsonModel?: JsonModel;
  storyGenerator?: StoryGenerator;
  rateLimitMax?: number;
  runManager?: RunManager;
  orchestratorFactory?: (runId: string) => RecommendationOrchestratorType | Promise<RecommendationOrchestratorType>;
  agentStore?: AgentStore;
  agentRunner?: AgentRunner;
  agentRunManager?: AgentRunManager;
  logger?: boolean;
}

//全局路由构建器
export function buildApp(options: AppOptions = {}) {
  const config = options.config ?? loadConfig();
  const app = Fastify({ logger: options.logger ?? false, bodyLimit: 256 * 1024 });
  void app.register(cors, {
    origin(origin, callback) {
      callback(null, origin == null || config.corsOrigins.includes(origin));
    },
  });
  const recommendationSearch = config.search.configured
    ? new TavilyProductSearchAdapter(new TavilySearchTool({
        apiKey: config.search.apiKey,
        baseUrl: config.search.baseUrl,
      }))
    : new DemoProductSearchAdapter();
  const rateLimitMax = options.rateLimitMax ?? 30;
  const requestWindows = new Map<string, { count: number; resetAt: number }>();
  const jsonModel = options.jsonModel ?? createConfiguredModel(config);
  const modelTool = createJsonModelTool(jsonModel);
  const storyService = new StoryService(options.storyGenerator ?? (async (story) => {
    if (!jsonModel) throw new Error('AI model is not configured');
    return jsonModel.generateJson(storyPrompt, story);
  }));
  const runManager = options.runManager ?? new RunManager({
    orchestratorFactory: options.orchestratorFactory ?? ((runId) => new RecommendationOrchestrator({
      model: modelTool,
      search: recommendationSearch,
      runId,
    })),
  });
  const ownsAgentStore = !options.agentStore;
  const agentStore = options.agentStore ?? new AgentStore(options.config
    ? config.agent.databasePath
    : ':memory:');
  let agentRunner = options.agentRunner;
  if (!agentRunner && isAgentModel(jsonModel)) {
    const registry = new ToolRegistry();
    registry.register(new TavilySearchTool({
      apiKey: config.search.apiKey,
      baseUrl: config.search.baseUrl,
    }));
    registry.register(createMemorySearchTool(agentStore));
    registry.register(createMemoryProposalTool());
    registerDeterministicTools(registry);
    agentRunner = new AgentRuntime({
      model: jsonModel, registry, store: agentStore,
      maxContextChars: config.agent.contextMaxChars, runTimeoutMs: config.agent.runTimeoutMs,
    });
  }
  const agentRuns = options.agentRunManager ?? (agentRunner
    ? new AgentRunManager(agentRunner, undefined, agentStore, (event) => {
        app.log.info({
          component: 'agent',
          eventType: event.type,
          runId: event.runId,
          sequence: event.sequence,
          trace: event.data,
        }, 'agent execution trace');
      })
    : undefined);
  registerAgentRoutes(app, { store: agentStore, runs: agentRuns });
  if (ownsAgentStore) app.addHook('onClose', async () => { agentStore.close(); });


  app.addHook('onRequest', async (request, reply) => {
    if (request.method !== 'POST' || !isRateLimitedPath(request.url)) return;
    const now = Date.now();
    for (const [key, window] of requestWindows) {
      if (window.resetAt <= now) requestWindows.delete(key);
    }
    const current = requestWindows.get(request.ip) ?? { count: 0, resetAt: now + 60_000 };
    if (current.count >= rateLimitMax) {
      reply.header('retry-after', Math.ceil((current.resetAt - now) / 1000));
      return reply.code(429).send(errorBody(request, 'RATE_LIMITED', '请求过于频繁，请稍后再试'));
    }
    current.count += 1;
    if (!requestWindows.has(request.ip) && requestWindows.size >= 10_000) {
      const oldest = requestWindows.keys().next().value as string | undefined;
      if (oldest) requestWindows.delete(oldest);
    }
    requestWindows.set(request.ip, current);
  });

  app.get('/health', async () => ({
    status: 'ok',
    ai: {
      configured: config.ai.configured,
      provider: 'openai-compatible',
      model: config.ai.model,
    },
  }));

  app.post('/v1/story-polish', async (request, reply) => {
    const startedAt = Date.now();
    const input = request.body as { title?: unknown; body?: unknown; tone?: unknown };
    request.log.info({
      component: 'story_polish',
      model: config.ai.model,
      titleCharacters: typeof input.title === 'string' ? input.title.length : 0,
      bodyCharacters: typeof input.body === 'string' ? input.body.length : 0,
      tone: typeof input.tone === 'string' ? input.tone.slice(0, 40) : undefined,
    }, 'story polish started');

    try {
      const result = await storyService.polish(request.body as never);
      request.log.info({
        component: 'story_polish',
        durationMs: Date.now() - startedAt,
        titleCharacters: result.title.length,
        bodyCharacters: result.body.length,
      }, 'story polish completed');
      return result;
    } catch (error) {
      if (error instanceof ZodError) throw error;
      request.log.error({
        component: 'story_polish',
        durationMs: Date.now() - startedAt,
        err: error,
      }, 'story polish failed');
      return reply.code(503).send(errorBody(request, 'AI_UNAVAILABLE', 'AI 润色暂时不可用，请保留原稿后重试'));
    }
  });

  app.post('/v1/recommendation-runs', async (request, reply) => {
    const profile = recipientProfileSchema.parse(request.body);
    const created = runManager.create(profile);
    return reply.code(202).send({
      ...created,
      eventsUrl: `/v1/recommendation-runs/${created.runId}/events`,
      statusUrl: `/v1/recommendation-runs/${created.runId}`,
    });
  });

  app.get('/v1/recommendation-runs/:runId', async (request, reply) => {
    const { runId } = request.params as { runId: string };
    const run = runManager.get(runId);
    if (!run) return reply.code(404).send(errorBody(request, 'RUN_NOT_FOUND', 'recommendation run not found'));
    return run;
  });

  app.get('/v1/recommendation-runs/:runId/events', async (request, reply) => {
    const { runId } = request.params as { runId: string };
    if (!runManager.get(runId)) return reply.code(404).send(errorBody(request, 'RUN_NOT_FOUND', 'recommendation run not found'));
    const query = request.query as { after?: string };
    const cursor = query.after ?? request.headers['last-event-id'];
    const after = Number.isFinite(Number(cursor)) ? Math.max(0, Number(cursor)) : 0;
    reply.hijack();
    reply.raw.statusCode = 200;
    reply.raw.setHeader('content-type', 'text/event-stream; charset=utf-8');
    reply.raw.setHeader('cache-control', 'no-cache, no-transform');
    reply.raw.setHeader('connection', 'keep-alive');
    const write = (eventName: string, data: unknown, sequence?: number) => {
      if (reply.raw.writableEnded) return;
      const id = sequence == null ? '' : `id: ${sequence}\n`;
      reply.raw.write(`${id}event: ${eventName}\ndata: ${JSON.stringify(data)}\n\n`);
    };
    const listener = (event: RunEvent) => write('agent', event, event.sequence);
    const replay = runManager.subscribe(runId, after, listener);
    if (!replay) { if (!reply.raw.writableEnded) reply.raw.end(); return; }
    for (const event of replay) write('agent', event, event.sequence);
    const heartbeat = setInterval(() => {
      if (!reply.raw.writableEnded) reply.raw.write(': heartbeat\n\n');
    }, 15_000);
    const close = (terminal: { status: string }) => {
      if (reply.raw.writableEnded) return;
      write(terminal.status === 'failed' ? 'run_failed' : 'run_completed', { runId, status: terminal.status });
      clearInterval(heartbeat);
      runManager.unsubscribe(runId, listener);
      reply.raw.end();
    };
    void runManager.waitForTerminal(runId).then(close).catch(() => close({ status: 'failed' }));
    request.raw.on('close', () => {
      clearInterval(heartbeat);
      runManager.unsubscribe(runId, listener);
    });
  });

  app.setNotFoundHandler((request, reply) => {
    return reply.code(404).send(errorBody(request, 'NOT_FOUND', 'resource not found'));
  });

  app.setErrorHandler((error, request, reply) => {
    if (error instanceof ZodError) {
      return reply.code(400).send(errorBody(request, 'VALIDATION_ERROR', error.issues.map((issue) => issue.message).join('；')));
    }
    return reply.code(500).send(errorBody(request, 'INTERNAL_ERROR', '服务暂时不可用，请稍后重试'));
  });

  return app;
}

function createConfiguredModel(config: AppConfig): JsonModel | undefined {
  if (!config.ai.configured || !config.ai.apiKey || !config.ai.model) return undefined;
  return new OpenAICompatibleClient({
    apiKey: config.ai.apiKey,
    model: config.ai.model,
    baseUrl: config.ai.baseUrl,
    timeoutMs: config.ai.timeoutMs,
    maxRetries: config.ai.maxRetries,
  });
}
function isAgentModel(model: JsonModel | undefined): model is AgentModel {
  return Boolean(model && typeof (model as JsonModel & { chat?: unknown }).chat === 'function');
}


function isRateLimitedPath(url: string): boolean {
  return url.startsWith('/v1/recommendation-runs')
    || url.startsWith('/v1/agent-sessions')
    || url.startsWith('/v1/story-polish');
}

function errorBody(request: FastifyRequest, code: string, message: string) {
  return { code, message, requestId: request.id };
}
