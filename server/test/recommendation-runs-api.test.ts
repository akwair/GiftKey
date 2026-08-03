import assert from 'node:assert/strict';
import test from 'node:test';

import { buildApp } from '../src/app.js';

const profile = {
  relationship: 'friend', ageRange: '25-35', occasions: ['birthday'], interests: ['books'],
  budgetMin: 100, budgetMax: 500, freeText: '', importedText: 'PRIVATE IMPORT',
};

test('recommendation run endpoints expose completed work and close replay SSE', async () => {
  const app = buildApp({
    orchestratorFactory: () => ({
      async run(_profile: unknown, context: any) {
        await context.onEvent({ sequence: 1, runId: context.runId, stage: 'profile', status: 'completed', label: 'Profile' });
        return { runId: context.runId, summary: 'done', recommendations: [], offline: false, dataMode: 'demo', warnings: [] };
      },
    } as any),
  });
  const created = await app.inject({ method: 'POST', url: '/v1/recommendation-runs', payload: profile });
  assert.equal(created.statusCode, 202);
  const body = created.json() as { runId: string; statusUrl: string; eventsUrl: string };
  assert.match(body.eventsUrl, new RegExp(`/v1/recommendation-runs/${body.runId}/events`));

  const status = await app.inject({ method: 'GET', url: body.statusUrl });
  assert.equal(status.statusCode, 200);
  assert.equal(status.json().status, 'completed');
  assert.doesNotMatch(status.body, /PRIVATE IMPORT/);

  const events = await app.inject({ method: 'GET', url: `${body.eventsUrl}?after=0` });
  assert.equal(events.statusCode, 200);
  assert.match(events.headers['content-type'] ?? '', /text\/event-stream/);
  assert.match(events.body, /id: 1\nevent: agent/);
  assert.match(events.body, /event: run_completed/);
  await app.close();
});

test('recommendation run endpoints validate input and return JSON 404', async () => {
  const app = buildApp();
  const invalid = await app.inject({ method: 'POST', url: '/v1/recommendation-runs', payload: { ...profile, budgetMin: 600, budgetMax: 100 } });
  assert.equal(invalid.statusCode, 400);
  const missing = await app.inject({ method: 'GET', url: '/v1/recommendation-runs/missing' });
  assert.equal(missing.statusCode, 404);
  assert.equal(typeof missing.json().message, 'string');
  await app.close();
});


test('SSE stays subscribed through a later terminal result and honors after replay', async () => {
  let release: (() => void) | undefined;
  const gate = new Promise<void>((resolve) => { release = resolve; });
  const app = buildApp({
    orchestratorFactory: () => ({
      async run(_profile: unknown, context: any) {
        await context.onEvent({ sequence: 1, runId: context.runId, stage: 'profile', status: 'running', label: 'Profile' });
        await gate;
        await context.onEvent({ sequence: 2, runId: context.runId, stage: 'ideas', status: 'completed', label: 'Ideas' });
        return { runId: context.runId, summary: 'done', recommendations: [], offline: false, dataMode: 'demo', warnings: [] };
      },
    } as any),
  });
  const created = await app.inject({ method: 'POST', url: '/v1/recommendation-runs', payload: profile });
  const body = created.json() as { eventsUrl: string };
  const stream = app.inject({ method: 'GET', url: body.eventsUrl });
  await new Promise<void>((resolve) => setImmediate(resolve));
  release?.();
  const events = await stream;
  assert.equal(events.statusCode, 200);
  assert.match(events.body, /id: 1\nevent: agent/);
  assert.match(events.body, /id: 2\nevent: agent/);
  assert.match(events.body, /event: run_completed/);

  const replay = await app.inject({ method: 'GET', url: body.eventsUrl + '?after=1' });
  assert.doesNotMatch(replay.body, /id: 1\nevent: agent/);
  assert.match(replay.body, /id: 2\nevent: agent/);
  await app.close();
});

test('GET run status does not consume the POST rate-limit quota', async () => {
  const app = buildApp({ rateLimitMax: 1, orchestratorFactory: () => ({ async run(_profile: unknown, context: any) { return { runId: context.runId, summary: 'done', recommendations: [], offline: false, dataMode: 'demo', warnings: [] }; } } as any) });
  const first = await app.inject({ method: 'POST', url: '/v1/recommendation-runs', payload: profile });
  const status = await app.inject({ method: 'GET', url: (first.json() as { statusUrl: string }).statusUrl });
  assert.equal(status.statusCode, 200);
  const second = await app.inject({ method: 'POST', url: '/v1/recommendation-runs', payload: profile });
  assert.equal(second.statusCode, 429);
  await app.close();
});
