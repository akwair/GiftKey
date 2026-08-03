import assert from 'node:assert/strict';
import test from 'node:test';

import { RunManager } from '../src/recommendation-runs.js';
import type { RecommendationRunSnapshot, RecommendationOrchestrator } from '../src/recommendation-agents.js';

const profile = {
  relationship: 'friend', ageRange: '25-35', occasions: ['birthday'], interests: ['books'],
  budgetMin: 100, budgetMax: 500, freeText: 'quiet gifts', importedText: 'PRIVATE IMPORT',
};

function fakeOrchestrator(run: (profile: any, context: any) => Promise<RecommendationRunSnapshot>): RecommendationOrchestrator {
  return { run } as unknown as RecommendationOrchestrator;
}

test('RunManager queues work and completes with sanitized snapshot and events', async () => {
  let receivedProfile: unknown;
  const manager = new RunManager({ orchestratorFactory: () => fakeOrchestrator(async (input, context) => {
    receivedProfile = input;
    await context.onEvent({ sequence: 1, runId: context.runId, stage: 'profile', status: 'running', label: 'Profile' });
    await context.onEvent({ sequence: 2, runId: context.runId, stage: 'profile', status: 'completed', label: 'Profile' });
    return { runId: context.runId, summary: 'done', recommendations: [], offline: false, dataMode: 'demo', warnings: [] };
  }) });

  const created = manager.create(profile);
  assert.equal(created.status, 'queued');
  const done = await manager.waitForTerminal(created.runId);
  assert.equal(done.status, 'completed');
  assert.match(JSON.stringify(receivedProfile), /PRIVATE IMPORT/);
  assert.doesNotMatch(JSON.stringify(done), /PRIVATE IMPORT/);
  assert.equal(done.events.length, 2);
});

test('derives progress from all seven stages and advances degraded stages', async () => {
  const seenProgress: number[] = [];
  let manager: RunManager;
  manager = new RunManager({ orchestratorFactory: () => fakeOrchestrator(async (_profile, context) => {
    await context.onEvent({ sequence: 1, runId: context.runId, stage: 'profile', status: 'degraded', label: 'Profile', warning: 'offline' });
    seenProgress.push(manager.get(context.runId)?.progress ?? -1);
    return { runId: context.runId, summary: 'done', recommendations: [], offline: true, dataMode: 'offline', warnings: ['offline'] };
  }) });

  const created = manager.create(profile);
  await manager.waitForTerminal(created.runId);

  assert.deepEqual(seenProgress, [1 / 7]);
});

test('RunManager captures orchestrator failure as failed without leaking callback errors', async () => {
  const manager = new RunManager({ orchestratorFactory: () => fakeOrchestrator(async (_profile, context) => {
    await context.onEvent({ sequence: 1, runId: context.runId, stage: 'profile', status: 'running', label: 'Profile' });
    throw new Error('boom');
  }) });
  const created = manager.create(profile);
  const done = await manager.waitForTerminal(created.runId);
  assert.equal(done.status, 'failed');
  assert.equal(done.result, undefined);
});
