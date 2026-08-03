import { randomUUID } from 'node:crypto';

import type { AgentAnswer, AgentEvent } from './agent-runtime.js';
import type { AgentStore } from './agent-store.js';

export interface AgentRunner {
  run(input: {
    deviceId: string; sessionId: string; recipientId: string; content: string;
    ephemeralImportedText?: string;
    onEvent?: (event: AgentEvent) => void | Promise<void>;
  }): Promise<AgentAnswer>;
}

export interface AgentRunEvent extends AgentEvent { sequence: number; runId: string }
export interface AgentRunView {
  runId: string;
  status: 'queued' | 'running' | 'completed' | 'failed' | 'interrupted';
  events: AgentRunEvent[];
  result?: AgentAnswer;
  error?: string;
  createdAt: string;
  completedAt?: string;
}

interface AgentRunRecord extends AgentRunView {
  deviceId: string;
  listeners: Set<(event: AgentRunEvent) => void>;
  waiters: Array<(view: AgentRunView) => void>;
}

export class AgentRunManager {
  private readonly records = new Map<string, AgentRunRecord>();

  constructor(
    private readonly runner: AgentRunner,
    private readonly retentionMs = 7 * 24 * 60 * 60_000,
    private readonly store?: AgentStore,
    private readonly trace?: (event: AgentRunEvent) => void,
  ) {}

  create(input: {
    deviceId: string; sessionId: string; recipientId: string; content: string; ephemeralImportedText?: string;
  }): { runId: string; status: 'queued' } {
    this.prune();
    const runId = randomUUID();
    const record: AgentRunRecord = {
      runId, deviceId: input.deviceId, status: 'queued', events: [], createdAt: new Date().toISOString(),
      listeners: new Set(), waiters: [],
    };
    this.records.set(runId, record);
    this.store?.saveAgentRun(record.deviceId, view(record));
    void this.execute(record, input);
    return { runId, status: 'queued' };
  }

  get(deviceId: string, runId: string): AgentRunView | undefined {
    this.prune();
    const record = this.records.get(runId);
    return record?.deviceId === deviceId ? view(record) : this.store?.getAgentRun(deviceId, runId);
  }

  subscribe(deviceId: string, runId: string, after: number, listener: (event: AgentRunEvent) => void): AgentRunEvent[] | undefined {
    const record = this.records.get(runId);
    if (!record || record.deviceId !== deviceId) {
      const persisted = this.store?.getAgentRun(deviceId, runId);
      return persisted?.events.filter((event) => event.sequence > after);
    }
    if (record.status === 'queued' || record.status === 'running') record.listeners.add(listener);
    return record.events.filter((event) => event.sequence > after).map((event) => ({ ...event }));
  }

  unsubscribe(runId: string, listener: (event: AgentRunEvent) => void): void {
    this.records.get(runId)?.listeners.delete(listener);
  }

  waitForTerminal(deviceId: string, runId: string): Promise<AgentRunView> {
    const record = this.records.get(runId);
    if (!record || record.deviceId !== deviceId) {
      const persisted = this.store?.getAgentRun(deviceId, runId);
      return persisted ? Promise.resolve(persisted) : Promise.reject(new Error('run not found'));
    }
    if (record.status === 'completed' || record.status === 'failed' || record.status === 'interrupted') {
      return Promise.resolve(view(record));
    }
    return new Promise((resolve) => record.waiters.push(resolve));
  }

  private async execute(record: AgentRunRecord, input: {
    deviceId: string; sessionId: string; recipientId: string; content: string; ephemeralImportedText?: string;
  }): Promise<void> {
    record.status = 'running';
    this.store?.saveAgentRun(record.deviceId, view(record));
    try {
      record.result = await this.runner.run({
        ...input,
        onEvent: (event) => {
          const next: AgentRunEvent = { ...event, runId: record.runId, sequence: record.events.length + 1 };
          record.events.push(next);
          try { this.trace?.({ ...next }); } catch { /* trace logging is isolated */ }
          this.store?.saveAgentRun(record.deviceId, view(record));
          for (const listener of record.listeners) {
            try { listener({ ...next }); } catch { /* subscribers are isolated */ }
          }
        },
      });
      record.status = 'completed';
    } catch (error) {
      record.status = 'failed';
      record.error = error instanceof Error ? error.message : 'agent run failed';
    } finally {
      record.completedAt = new Date().toISOString();
      const snapshot = view(record);
      this.store?.saveAgentRun(record.deviceId, snapshot);
      for (const waiter of record.waiters.splice(0)) waiter(snapshot);
      record.listeners.clear();
    }
  }

  private prune(): void {
    const now = Date.now();
    for (const [id, record] of this.records) {
      if (record.completedAt && now - Date.parse(record.completedAt) > this.retentionMs) this.records.delete(id);
    }
  }
}

function view(record: AgentRunRecord): AgentRunView {
  return {
    runId: record.runId, status: record.status, events: record.events.map((event) => ({ ...event })),
    result: record.result ? structuredClone(record.result) : undefined, error: record.error,
    createdAt: record.createdAt, completedAt: record.completedAt,
  };
}
