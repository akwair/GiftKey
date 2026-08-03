import assert from 'node:assert/strict';
import test from 'node:test';

import { loadConfig } from '../src/config.js';

test('loads explicit OpenAI-compatible configuration', () => {
  const config = loadConfig({
    OPENAI_API_KEY: 'key',
    OPENAI_MODEL: 'model-a',
    OPENAI_BASE_URL: 'https://provider.example/v1/',
    AI_REQUEST_TIMEOUT_MS: '12000',
    AI_MAX_RETRIES: '2',
  });

  assert.deepEqual(config.ai, {
    configured: true,
    apiKey: 'key',
    model: 'model-a',
    baseUrl: 'https://provider.example/v1',
    timeoutMs: 12000,
    maxRetries: 2,
  });
});

test('starts in offline mode when key or model is missing', () => {
  const config = loadConfig({ OPENAI_API_KEY: 'key' });

  assert.equal(config.ai.configured, false);
  assert.equal(config.ai.model, null);
  assert.equal(config.ai.apiKey, null);
  assert.equal(config.ai.baseUrl, 'https://api.openai.com/v1');
});

test('rejects invalid numeric and URL configuration', () => {
  assert.throws(() => loadConfig({ OPENAI_BASE_URL: 'not-a-url' }), /OPENAI_BASE_URL/);
  assert.throws(() => loadConfig({ AI_MAX_RETRIES: '-1' }), /AI_MAX_RETRIES/);
});

test('loads an explicit browser origin allowlist', () => {
  const config = loadConfig({
    CORS_ORIGINS: 'https://giftkey.example,http://127.0.0.1:8081',
  });

  assert.deepEqual(config.corsOrigins, [
    'https://giftkey.example',
    'http://127.0.0.1:8081',
  ]);
});
test('loads Agent persistence, context, and Tavily configuration', () => {
  const config = loadConfig({
    GIFTKEY_DB_PATH: './data/test.db',
    AGENT_CONTEXT_MAX_CHARS: '32000',
    AGENT_RUN_TIMEOUT_MS: '60000',
    TAVILY_API_KEY: 'tavily-key',
    TAVILY_BASE_URL: 'https://search.example/',
  });

  assert.deepEqual(config.agent, {
    databasePath: './data/test.db',
    contextMaxChars: 32000,
    runTimeoutMs: 60000,
  });
  assert.deepEqual(config.search, {
    configured: true,
    apiKey: 'tavily-key',
    baseUrl: 'https://search.example',
  });
});
