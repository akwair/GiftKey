import { existsSync } from 'node:fs';

import { AgentRuntime } from '../src/agent-runtime.js';
import { AgentStore } from '../src/agent-store.js';
import { ToolRegistry, createMemoryProposalTool, registerDeterministicTools } from '../src/agent-tools.js';
import { OpenAICompatibleClient } from '../src/openai-client.js';

if (existsSync('.env')) process.loadEnvFile('.env');
const apiKey = process.env.OPENAI_API_KEY?.trim();
const model = process.env.OPENAI_MODEL?.trim();
if (!apiKey || !model) throw new Error('OPENAI_API_KEY and OPENAI_MODEL are required');

const client = new OpenAICompatibleClient({
  apiKey,
  model,
  baseUrl: process.env.OPENAI_BASE_URL?.trim() || 'https://api.openai.com/v1',
  timeoutMs: Number(process.env.AI_REQUEST_TIMEOUT_MS || 30000),
  maxRetries: Number(process.env.AI_MAX_RETRIES || 1),
});
const store = new AgentStore(':memory:');
const recipient = store.createRecipient('smoke-device', {
  displayName: 'Smoke recipient',
  profile: { relationship: 'friend', interests: ['coffee'], budgetMax: 500 },
});
const session = store.createSession('smoke-device', recipient.id, 'Agent smoke');
const registry = new ToolRegistry();
registerDeterministicTools(registry);
registry.register(createMemoryProposalTool());
const events: string[] = [];
const runtime = new AgentRuntime({
  model: client, registry, store, maxToolCalls: 3, runTimeoutMs: 60000,
});
try {
  const answer = await runtime.run({
    deviceId: 'smoke-device',
    recipientId: recipient.id,
    sessionId: session.id,
    content: 'Use catalog.lookup first, then suggest one coffee-related gift direction. Return concise JSON.',
    onEvent: (event) => { events.push(event.type); },
  });
  if (!events.includes('tool_started')) throw new Error('provider did not issue a tool call');
  console.log(JSON.stringify({
    ok: true,
    model,
    toolCallsObserved: events.filter((event) => event === 'tool_started').length,
    answerCharacters: answer.message.length,
  }));
} finally {
  store.close();
}
