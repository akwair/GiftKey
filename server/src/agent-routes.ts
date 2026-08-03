import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import { z } from 'zod';

import type { AgentRunManager, AgentRunEvent } from './agent-runs.js';
import type { AgentStore } from './agent-store.js';

const deviceSchema = z.uuid();
const recipientCreateSchema = z.object({
  displayName: z.string().trim().min(1).max(80),
  profile: z.record(z.string(), z.unknown()).default({}),
});
const recipientPatchSchema = recipientCreateSchema.partial().refine((value) => Object.keys(value).length > 0);
const sessionCreateSchema = z.object({
  recipientId: z.uuid(), title: z.string().trim().max(120).default('Gift advisor'),
});
const messageSchema = z.object({
  content: z.string().trim().min(1).max(20_000),
  ephemeralImportedText: z.string().max(20_000).optional(),
});
const memorySchema = z.object({
  kind: z.enum(['preference', 'avoidance', 'size', 'occasion', 'relationship', 'other']),
  content: z.string().trim().min(2).max(240),
  importance: z.number().int().min(1).max(5),
  confidence: z.number().min(0).max(1),
});

//注册agent路由
export function registerAgentRoutes(app: FastifyInstance, options: {
  store: AgentStore;
  runs?: AgentRunManager;
}): void {
  const { store, runs } = options;

  app.get('/v1/recipients', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    return { recipients: store.listRecipients(deviceId) };
  });

  app.post('/v1/recipients', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const input = recipientCreateSchema.parse(request.body);
    return reply.code(201).send(store.createRecipient(deviceId, input));
  });

  app.patch('/v1/recipients/:recipientId', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { recipientId } = request.params as { recipientId: string };
    const updated = store.updateRecipient(deviceId, recipientId, recipientPatchSchema.parse(request.body));
    return updated ?? reply.code(404).send(errorBody(request, 'RECIPIENT_NOT_FOUND', 'recipient not found'));
  });

  app.delete('/v1/recipients/:recipientId', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { recipientId } = request.params as { recipientId: string };
    if (!store.deleteRecipient(deviceId, recipientId)) {
      return reply.code(404).send(errorBody(request, 'RECIPIENT_NOT_FOUND', 'recipient not found'));
    }
    return reply.code(204).send();
  });

  app.get('/v1/agent-sessions', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    return { sessions: store.listSessions(deviceId) };
  });

  app.post('/v1/agent-sessions', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const input = sessionCreateSchema.parse(request.body);
    try {
      return reply.code(201).send(store.createSession(deviceId, input.recipientId, input.title));
    } catch {
      return reply.code(404).send(errorBody(request, 'RECIPIENT_NOT_FOUND', 'recipient not found'));
    }
  });

  app.get('/v1/agent-sessions/:sessionId', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { sessionId } = request.params as { sessionId: string };
    const session = store.getSession(deviceId, sessionId);
    if (!session) return reply.code(404).send(errorBody(request, 'SESSION_NOT_FOUND', 'agent session not found'));
    return { ...session, messages: store.listMessages(deviceId, sessionId) };
  });

  app.delete('/v1/agent-sessions/:sessionId', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { sessionId } = request.params as { sessionId: string };
    if (!store.deleteSession(deviceId, sessionId)) {
      return reply.code(404).send(errorBody(request, 'SESSION_NOT_FOUND', 'agent session not found'));
    }
    return reply.code(204).send();
  });

  app.post('/v1/agent-sessions/:sessionId/messages', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    if (!runs) return reply.code(503).send(errorBody(request, 'AGENT_UNAVAILABLE', 'agent model is not configured'));
    const { sessionId } = request.params as { sessionId: string };
    const session = store.getSession(deviceId, sessionId);
    if (!session) return reply.code(404).send(errorBody(request, 'SESSION_NOT_FOUND', 'agent session not found'));
    const input = messageSchema.parse(request.body);
    const created = runs.create({
      deviceId, sessionId, recipientId: session.recipientId,
      content: input.content, ephemeralImportedText: input.ephemeralImportedText,
    });
    return reply.code(202).send({
      ...created,
      statusUrl: `/v1/agent-runs/${created.runId}`,
      eventsUrl: `/v1/agent-runs/${created.runId}/events`,
    });
  });

  app.get('/v1/agent-runs/:runId', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { runId } = request.params as { runId: string };
    const run = runs?.get(deviceId, runId);
    return run ?? reply.code(404).send(errorBody(request, 'RUN_NOT_FOUND', 'agent run not found'));
  });

  app.get('/v1/agent-runs/:runId/events', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { runId } = request.params as { runId: string };
    const cursor = (request.query as { after?: string }).after ?? request.headers['last-event-id'];
    const after = Number.isFinite(Number(cursor)) ? Math.max(0, Number(cursor)) : 0;
    if (!runs?.get(deviceId, runId)) return reply.code(404).send(errorBody(request, 'RUN_NOT_FOUND', 'agent run not found'));
    reply.hijack();
    reply.raw.statusCode = 200;
    reply.raw.setHeader('content-type', 'text/event-stream; charset=utf-8');
    reply.raw.setHeader('cache-control', 'no-cache, no-transform');
    reply.raw.setHeader('connection', 'keep-alive');
    const write = (event: AgentRunEvent) => {
      if (!reply.raw.writableEnded) {
        reply.raw.write(`id: ${event.sequence}\nevent: agent\ndata: ${JSON.stringify(event)}\n\n`);
      }
    };
    const replay = runs.subscribe(deviceId, runId, after, write) ?? [];
    for (const event of replay) write(event);
    const heartbeat = setInterval(() => {
      if (!reply.raw.writableEnded) reply.raw.write(': heartbeat\n\n');
    }, 15_000);
    const close = (terminal: { status: string }) => {
      if (reply.raw.writableEnded) return;
      reply.raw.write(`event: ${terminal.status === 'failed' ? 'run_failed' : 'run_completed'}\ndata: ${JSON.stringify({ runId, status: terminal.status })}\n\n`);
      clearInterval(heartbeat);
      runs.unsubscribe(runId, write);
      reply.raw.end();
    };
    void runs.waitForTerminal(deviceId, runId).then(close).catch(() => close({ status: 'failed' }));
    request.raw.on('close', () => {
      clearInterval(heartbeat);
      runs.unsubscribe(runId, write);
    });
  });

  app.get('/v1/recipients/:recipientId/memories', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { recipientId } = request.params as { recipientId: string };
    if (!store.getRecipient(deviceId, recipientId)) {
      return reply.code(404).send(errorBody(request, 'RECIPIENT_NOT_FOUND', 'recipient not found'));
    }
    return { memories: store.listMemories(deviceId, recipientId) };
  });

  app.post('/v1/recipients/:recipientId/memories', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { recipientId } = request.params as { recipientId: string };
    try {
      return reply.code(201).send(store.remember(deviceId, recipientId, memorySchema.parse(request.body)));
    } catch {
      return reply.code(404).send(errorBody(request, 'RECIPIENT_NOT_FOUND', 'recipient not found'));
    }
  });

  app.delete('/v1/recipients/:recipientId/memories/:memoryId', async (request, reply) => {
    const deviceId = requireDeviceId(request, reply);
    if (!deviceId) return;
    const { recipientId, memoryId } = request.params as { recipientId: string; memoryId: string };
    if (!store.deleteMemory(deviceId, recipientId, memoryId)) {
      return reply.code(404).send(errorBody(request, 'MEMORY_NOT_FOUND', 'memory not found'));
    }
    return reply.code(204).send();
  });
}

function requireDeviceId(request: FastifyRequest, reply: FastifyReply): string | undefined {
  const value = request.headers['x-device-id'];
  const parsed = deviceSchema.safeParse(Array.isArray(value) ? value[0] : value);
  if (parsed.success) return parsed.data;
  void reply.code(400).send(errorBody(request, 'DEVICE_ID_REQUIRED', 'a valid X-Device-Id UUID is required'));
  return undefined;
}

function errorBody(request: FastifyRequest, code: string, message: string) {
  return { code, message, requestId: request.id };
}
