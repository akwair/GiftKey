import assert from 'node:assert/strict';
import test from 'node:test';

import { buildApp } from '../src/app.js';

test('health endpoint reports service readiness', async () => {
  const app = buildApp();
  const response = await app.inject({ method: 'GET', url: '/health' });

  assert.equal(response.statusCode, 200);
  assert.deepEqual(response.json(), {
    status: 'ok',
    ai: { configured: false, provider: 'openai-compatible', model: null },
  });
  await app.close();
});

test('recommendation run endpoint rejects invalid input with a stable error contract', async () => {
  const app = buildApp();
  const response = await app.inject({
    method: 'POST',
    url: '/v1/recommendation-runs',
    payload: {
      relationship: '朋友',
      ageRange: '18-25',
      occasions: ['生日'],
      interests: [],
      budgetMin: 1000,
      budgetMax: 100,
      freeText: '',
      importedText: '',
    },
  });

  assert.equal(response.statusCode, 400);
  assert.match(response.json().message, /预算上限不能低于下限/);
  assert.equal(response.json().code, 'VALIDATION_ERROR');
  assert.equal(typeof response.json().requestId, 'string');
  await app.close();
});

test('legacy synchronous recommendation endpoint is removed', async () => {
  const app = buildApp();
  const response = await app.inject({
    method: 'POST',
    url: '/v1/recommendations',
    payload: {
      relationship: '朋友',
      ageRange: '18-25',
      occasions: ['生日'],
      interests: ['摄影'],
      budgetMin: 100,
      budgetMax: 500,
      freeText: '',
      importedText: '',
    },
  });

  assert.equal(response.statusCode, 404);
  assert.equal(response.json().code, 'NOT_FOUND');
  await app.close();
});

test('rate limits repeated AI requests from the same client', async () => {
  const app = buildApp({
    rateLimitMax: 2,
  });
  const payload = {
    relationship: '朋友',
    ageRange: '18-25',
    occasions: ['生日'],
    interests: ['摄影'],
    budgetMin: 100,
    budgetMax: 500,
    freeText: '',
    importedText: '',
  };

  await app.inject({ method: 'POST', url: '/v1/recommendation-runs', payload });
  await app.inject({ method: 'POST', url: '/v1/recommendation-runs', payload });
  const response = await app.inject({ method: 'POST', url: '/v1/recommendation-runs', payload });

  assert.equal(response.statusCode, 429);
  assert.match(response.json().message, /请求过于频繁/);
  await app.close();
});
