import { randomUUID } from 'node:crypto';

import { recipientProfileSchema, type RecipientProfile } from './schemas.js';
import type {
  RecommendationOrchestrator,
  RecommendationRunSnapshot,
  RunEvent,
  RunStatus,
} from './recommendation-agents.js';
import { RUN_STAGES } from './recommendation-agents.js';

export interface RunView {
  runId: string;
  status: RunStatus;
  progress: number;
  currentStage?: { stage: RunEvent['stage']; label: string; status: RunStatus };
  events: RunEvent[];
  result?: RecommendationRunSnapshot;
  warnings: string[];
}

interface RunRecord extends RunView {
  profile: RecipientProfile;
  listeners: Set<(event: RunEvent) => void | PromiseLike<void>>;
  waiters: Array<(view: RunView) => void>;
  terminalAt?: number;
}

export interface RunManagerOptions {
  orchestrator?: RecommendationOrchestrator;
  orchestratorFactory?: (runId: string) => RecommendationOrchestrator | Promise<RecommendationOrchestrator>;
  maxConcurrent?: number;
  retentionMs?: number;
  maxRetained?: number;
}

const PROGRESS_STAGES = RUN_STAGES.length;

export class RunManager {
  private readonly runs = new Map<string, RunRecord>();
  private readonly queue: RunRecord[] = [];
  private active = 0;
  private readonly maxConcurrent: number;
  private readonly retentionMs: number;
  private readonly maxRetained: number;
  private readonly orchestrator?: RecommendationOrchestrator;
  private readonly orchestratorFactory?: RunManagerOptions['orchestratorFactory'];

  constructor(options: RunManagerOptions = {}) {
    this.orchestrator = options.orchestrator;
    this.orchestratorFactory = options.orchestratorFactory;
    this.maxConcurrent = Math.max(1, options.maxConcurrent ?? 4);
    this.retentionMs = options.retentionMs ?? 30 * 60_000;
    this.maxRetained = options.maxRetained ?? 100;
  }

  create(input: unknown): { runId: string; status: 'queued' } {
    const parsed = recipientProfileSchema.parse(input);
    const runId = randomUUID();
    const record: RunRecord = {
      runId,
      status: 'queued',
      progress: 0,
      events: [],
      warnings: [],
      profile: { ...parsed },
      listeners: new Set(),
      waiters: [],
    };
    this.runs.set(runId, record);
    this.queue.push(record);
    this.pump();
    return { runId, status: 'queued' };
  }

  get(runId: string): RunView | undefined {
    this.prune();
    const record = this.runs.get(runId);
    return record ? this.view(record) : undefined;
  }

  waitForTerminal(runId: string): Promise<RunView> {
    const record = this.runs.get(runId);
    if (!record) return Promise.reject(new Error('run not found'));
    if (isTerminal(record.status)) return Promise.resolve(this.view(record));
    return new Promise((resolve) => record.waiters.push(resolve));
  }

  subscribe(runId: string, after: number, listener: (event: RunEvent) => void | PromiseLike<void>): RunEvent[] | undefined {
    const record = this.runs.get(runId);
    if (!record) return undefined;
    const replay = record.events.filter((event) => event.sequence > after).map(cloneEvent);
    if (!isTerminal(record.status)) record.listeners.add(listener);
    return replay;
  }

  unsubscribe(runId: string, listener: (event: RunEvent) => void | PromiseLike<void>): void {
    this.runs.get(runId)?.listeners.delete(listener);
  }

  private pump(): void {
    while (this.active < this.maxConcurrent && this.queue.length > 0) {
      const record = this.queue.shift()!;
      this.active += 1;
      void this.execute(record).finally(() => {
        this.active -= 1;
        this.pump();
      });
    }
  }

  private async execute(record: RunRecord): Promise<void> {
    record.status = 'running';
    const privateProfile = { ...record.profile };
    record.profile.importedText = '';
    try {
      const orchestrator = this.orchestratorFactory
        ? await this.orchestratorFactory(record.runId)
        : this.orchestrator;
      if (!orchestrator) throw new Error('recommendation orchestrator unavailable');
      const result = await orchestrator.run(privateProfile, {
        runId: record.runId,
        onEvent: (event) => this.acceptEvent(record, event),
      });
      record.result = cloneSnapshot(result);
      record.warnings = [...new Set([...(record.warnings ?? []), ...(result.warnings ?? [])])];
      record.status = result.offline || record.warnings.length > 0 ? 'degraded' : 'completed';
      record.progress = 1;
    } catch (error) {
      record.status = 'failed';
      record.warnings = [...record.warnings, error instanceof Error ? error.message : 'recommendation run failed'];
    } finally {
      record.terminalAt = Date.now();
      const view = this.view(record);
      for (const resolve of record.waiters.splice(0)) resolve(view);
      record.listeners.clear();
      this.prune();
    }
  }

  private acceptEvent(record: RunRecord, incoming: RunEvent): void {
    const event: RunEvent = { ...cloneEvent(incoming), sequence: record.events.length + 1, runId: record.runId };
    const completed = new Set([...record.events, event].filter((item) => item.status === 'completed' || item.status === 'degraded').map((item) => item.stage));
    record.progress = Math.min(1, completed.size / PROGRESS_STAGES);
    event.progress = record.progress;
    record.events.push(event);
    if (event.warning) record.warnings.push(event.warning);
    record.currentStage = { stage: event.stage, label: event.label, status: event.status };
    for (const listener of [...record.listeners]) {
      try {
        const pending = listener(cloneEvent(event));
        if (pending && typeof (pending as unknown as PromiseLike<void>).then === 'function') Promise.resolve(pending).catch(() => undefined);
      } catch { /* subscriber failures are isolated */ }
    }
  }

  private view(record: RunRecord): RunView {
    return {
      runId: record.runId,
      status: record.status,
      progress: record.progress,
      currentStage: record.currentStage ? { ...record.currentStage } : undefined,
      events: record.events.map(cloneEvent),
      result: record.result ? cloneSnapshot(record.result) : undefined,
      warnings: [...record.warnings],
    };
  }

  private prune(): void {
    const now = Date.now();
    for (const [id, record] of this.runs) {
      if (record.terminalAt && now - record.terminalAt >= this.retentionMs) this.runs.delete(id);
    }
    const terminal = [...this.runs.values()].filter((record) => record.terminalAt).sort((a, b) => (a.terminalAt ?? 0) - (b.terminalAt ?? 0));
    while (terminal.length > this.maxRetained) {
      const oldest = terminal.shift();
      if (oldest) this.runs.delete(oldest.runId);
    }
  }
}

function isTerminal(status: RunStatus): boolean { return status === 'completed' || status === 'degraded' || status === 'failed'; }
function cloneEvent(event: RunEvent): RunEvent { return { ...event }; }
function cloneSnapshot(snapshot: RecommendationRunSnapshot): RecommendationRunSnapshot { return JSON.parse(JSON.stringify(snapshot)) as RecommendationRunSnapshot; }
