import { randomUUID } from 'node:crypto';
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import type { AgentRunView } from './agent-runs.js';

export interface RecipientRecord {
  id: string;
  deviceId: string;
  displayName: string;
  profile: Record<string, unknown>;
  createdAt: string;
  updatedAt: string;
}

export interface SessionRecord {
  id: string;
  deviceId: string;
  recipientId: string;
  title: string;
  summary: string;
  createdAt: string;
  updatedAt: string;
}

export interface MessageRecord {
  id: string;
  sessionId: string;
  role: 'user' | 'assistant';
  content: string;
  createdAt: string;
}

export interface MemoryRecord {
  id: string;
  recipientId: string;
  kind: string;
  content: string;
  importance: number;
  confidence: number;
  createdAt: string;
  updatedAt: string;
}
//数据库服务类
export class AgentStore {
  private readonly db: DatabaseSync;

  constructor(path = ':memory:') {
    if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true });
    this.db = new DatabaseSync(path);
    this.migrate();
  }

  close(): void {
    this.db.close();
  }

  createRecipient(deviceId: string, input: { displayName: string; profile: Record<string, unknown> }): RecipientRecord {
    const now = new Date().toISOString();
    const record: RecipientRecord = {
      id: randomUUID(), deviceId, displayName: input.displayName.trim(), profile: input.profile,
      createdAt: now, updatedAt: now,
    };
    this.db.prepare(`INSERT INTO recipients
      (id, device_id, display_name, profile_json, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?)`).run(
      record.id, record.deviceId, record.displayName, JSON.stringify(record.profile), now, now,
    );
    return record;
  }

  listRecipients(deviceId: string): RecipientRecord[] {
    return this.db.prepare('SELECT * FROM recipients WHERE device_id = ? ORDER BY updated_at DESC')
      .all(deviceId).map(toRecipient);
  }

  getRecipient(deviceId: string, recipientId: string): RecipientRecord | undefined {
    const row = this.db.prepare('SELECT * FROM recipients WHERE device_id = ? AND id = ?').get(deviceId, recipientId);
    return row ? toRecipient(row) : undefined;
  }

  updateRecipient(deviceId: string, recipientId: string, input: { displayName?: string; profile?: Record<string, unknown> }): RecipientRecord | undefined {
    const current = this.getRecipient(deviceId, recipientId);
    if (!current) return undefined;
    const next = {
      displayName: input.displayName?.trim() || current.displayName,
      profile: input.profile ?? current.profile,
      updatedAt: new Date().toISOString(),
    };
    this.db.prepare('UPDATE recipients SET display_name = ?, profile_json = ?, updated_at = ? WHERE id = ? AND device_id = ?')
      .run(next.displayName, JSON.stringify(next.profile), next.updatedAt, recipientId, deviceId);
    return this.getRecipient(deviceId, recipientId);
  }

  deleteRecipient(deviceId: string, recipientId: string): boolean {
    return Number(this.db.prepare('DELETE FROM recipients WHERE id = ? AND device_id = ?').run(recipientId, deviceId).changes) > 0;
  }

  createSession(deviceId: string, recipientId: string, title: string): SessionRecord {
    if (!this.getRecipient(deviceId, recipientId)) throw new Error('recipient not found');
    const now = new Date().toISOString();
    const record: SessionRecord = {
      id: randomUUID(), deviceId, recipientId, title: title.trim() || 'Gift advisor',
      summary: '', createdAt: now, updatedAt: now,
    };
    this.db.prepare(`INSERT INTO sessions
      (id, device_id, recipient_id, title, summary, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?)`).run(
      record.id, deviceId, recipientId, record.title, '', now, now,
    );
    return record;
  }

  listSessions(deviceId: string): SessionRecord[] {
    return this.db.prepare('SELECT * FROM sessions WHERE device_id = ? ORDER BY updated_at DESC')
      .all(deviceId).map(toSession);
  }

  getSession(deviceId: string, sessionId: string): SessionRecord | undefined {
    const row = this.db.prepare('SELECT * FROM sessions WHERE device_id = ? AND id = ?').get(deviceId, sessionId);
    return row ? toSession(row) : undefined;
  }

  updateSessionSummary(deviceId: string, sessionId: string, summary: string): void {
    this.db.prepare('UPDATE sessions SET summary = ?, updated_at = ? WHERE id = ? AND device_id = ?')
      .run(summary.slice(0, 8000), new Date().toISOString(), sessionId, deviceId);
  }

  deleteSession(deviceId: string, sessionId: string): boolean {
    return Number(this.db.prepare('DELETE FROM sessions WHERE id = ? AND device_id = ?').run(sessionId, deviceId).changes) > 0;
  }

  appendMessage(deviceId: string, sessionId: string, input: { role: 'user' | 'assistant'; content: string }): MessageRecord {
    if (!this.getSession(deviceId, sessionId)) throw new Error('session not found');
    const record: MessageRecord = {
      id: randomUUID(), sessionId, role: input.role, content: input.content.slice(0, 20000),
      createdAt: new Date().toISOString(),
    };
    this.db.prepare('INSERT INTO messages (id, session_id, role, content, created_at) VALUES (?, ?, ?, ?, ?)')
      .run(record.id, sessionId, record.role, record.content, record.createdAt);
    this.db.prepare('UPDATE sessions SET updated_at = ? WHERE id = ?').run(record.createdAt, sessionId);
    return record;
  }

  listMessages(deviceId: string, sessionId: string, limit = 100): MessageRecord[] {
    if (!this.getSession(deviceId, sessionId)) return [];
    const rows = this.db.prepare(`SELECT * FROM (
      SELECT * FROM messages WHERE session_id = ? ORDER BY created_at DESC LIMIT ?
    ) ORDER BY created_at ASC`).all(sessionId, Math.max(1, Math.min(limit, 500)));
    return rows.map(toMessage);
  }

  remember(deviceId: string, recipientId: string, input: {
    kind: string; content: string; importance: number; confidence: number;
  }): MemoryRecord {
    if (!this.getRecipient(deviceId, recipientId)) throw new Error('recipient not found');
    const now = new Date().toISOString();
    const record: MemoryRecord = {
      id: randomUUID(), recipientId, kind: input.kind, content: input.content.trim(),
      importance: Math.max(1, Math.min(5, input.importance)),
      confidence: Math.max(0, Math.min(1, input.confidence)), createdAt: now, updatedAt: now,
    };
    this.db.prepare(`INSERT INTO memories
      (id, recipient_id, kind, content, importance, confidence, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)`).run(
      record.id, recipientId, record.kind, record.content, record.importance, record.confidence, now, now,
    );
    return record;
  }

  listMemories(deviceId: string, recipientId: string): MemoryRecord[] {
    if (!this.getRecipient(deviceId, recipientId)) return [];
    return this.db.prepare('SELECT * FROM memories WHERE recipient_id = ? ORDER BY importance DESC, updated_at DESC')
      .all(recipientId).map(toMemory);
  }

  searchMemories(deviceId: string, recipientId: string, query: string, limit = 8): MemoryRecord[] {
    if (!this.getRecipient(deviceId, recipientId)) return [];
    const pattern = `%${query.trim().replaceAll('%', '\\%').replaceAll('_', '\\_')}%`;
    return this.db.prepare(`SELECT * FROM memories
      WHERE recipient_id = ? AND (content LIKE ? ESCAPE '\\' OR kind LIKE ? ESCAPE '\\')
      ORDER BY importance DESC, updated_at DESC LIMIT ?`)
      .all(recipientId, pattern, pattern, Math.max(1, Math.min(limit, 20))).map(toMemory);
  }

  deleteMemory(deviceId: string, recipientId: string, memoryId: string): boolean {
    if (!this.getRecipient(deviceId, recipientId)) return false;
    return Number(this.db.prepare('DELETE FROM memories WHERE id = ? AND recipient_id = ?').run(memoryId, recipientId).changes) > 0;
  }
  saveAgentRun(deviceId: string, run: AgentRunView): void {
    const updatedAt = run.completedAt ?? new Date().toISOString();
    this.db.prepare(`INSERT INTO agent_runs (id, device_id, status, snapshot_json, updated_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        status = excluded.status, snapshot_json = excluded.snapshot_json, updated_at = excluded.updated_at`)
      .run(run.runId, deviceId, run.status, JSON.stringify(run), updatedAt);
  }

  getAgentRun(deviceId: string, runId: string): AgentRunView | undefined {
    const row = this.db.prepare(
      'SELECT snapshot_json FROM agent_runs WHERE id = ? AND device_id = ?',
    ).get(runId, deviceId) as { snapshot_json?: unknown } | undefined;
    return row?.snapshot_json
        ? JSON.parse(String(row.snapshot_json)) as AgentRunView
        : undefined;
  }

  private migrate(): void {
    this.db.exec(`
      PRAGMA foreign_keys = ON;
      CREATE TABLE IF NOT EXISTS recipients (
        id TEXT PRIMARY KEY, device_id TEXT NOT NULL, display_name TEXT NOT NULL,
        profile_json TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS recipients_device_idx ON recipients(device_id, updated_at);
      CREATE TABLE IF NOT EXISTS sessions (
        id TEXT PRIMARY KEY, device_id TEXT NOT NULL, recipient_id TEXT NOT NULL,
        title TEXT NOT NULL, summary TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        FOREIGN KEY(recipient_id) REFERENCES recipients(id) ON DELETE CASCADE
      );
      CREATE INDEX IF NOT EXISTS sessions_device_idx ON sessions(device_id, updated_at);
      CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY, session_id TEXT NOT NULL, role TEXT NOT NULL,
        content TEXT NOT NULL, created_at TEXT NOT NULL,
        FOREIGN KEY(session_id) REFERENCES sessions(id) ON DELETE CASCADE
      );
      CREATE INDEX IF NOT EXISTS messages_session_idx ON messages(session_id, created_at);
      CREATE TABLE IF NOT EXISTS memories (
        id TEXT PRIMARY KEY, recipient_id TEXT NOT NULL, kind TEXT NOT NULL,
        content TEXT NOT NULL, importance INTEGER NOT NULL, confidence REAL NOT NULL,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        FOREIGN KEY(recipient_id) REFERENCES recipients(id) ON DELETE CASCADE
      );
      CREATE INDEX IF NOT EXISTS memories_recipient_idx ON memories(recipient_id, importance, updated_at);
      CREATE VIRTUAL TABLE IF NOT EXISTS memory_fts USING fts5(content, content='memories', content_rowid='rowid', tokenize='trigram');
      CREATE TRIGGER IF NOT EXISTS memories_ai AFTER INSERT ON memories BEGIN
        INSERT INTO memory_fts(rowid, content) VALUES (new.rowid, new.content);
      END;
      CREATE TRIGGER IF NOT EXISTS memories_ad AFTER DELETE ON memories BEGIN
        INSERT INTO memory_fts(memory_fts, rowid, content) VALUES ('delete', old.rowid, old.content);
      END;
      CREATE TABLE IF NOT EXISTS agent_runs (
        id TEXT PRIMARY KEY, device_id TEXT NOT NULL, status TEXT NOT NULL,
        snapshot_json TEXT NOT NULL, updated_at TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS agent_runs_device_idx ON agent_runs(device_id, updated_at);
      PRAGMA user_version = 1;
    `);
  }
}

function text(row: unknown, key: string): string { return String((row as Record<string, unknown>)[key]); }
function number(row: unknown, key: string): number { return Number((row as Record<string, unknown>)[key]); }
function toRecipient(row: unknown): RecipientRecord {
  return { id: text(row, 'id'), deviceId: text(row, 'device_id'), displayName: text(row, 'display_name'),
    profile: JSON.parse(text(row, 'profile_json')) as Record<string, unknown>,
    createdAt: text(row, 'created_at'), updatedAt: text(row, 'updated_at') };
}
function toSession(row: unknown): SessionRecord {
  return { id: text(row, 'id'), deviceId: text(row, 'device_id'), recipientId: text(row, 'recipient_id'),
    title: text(row, 'title'), summary: text(row, 'summary'),
    createdAt: text(row, 'created_at'), updatedAt: text(row, 'updated_at') };
}
function toMessage(row: unknown): MessageRecord {
  return { id: text(row, 'id'), sessionId: text(row, 'session_id'), role: text(row, 'role') as MessageRecord['role'],
    content: text(row, 'content'), createdAt: text(row, 'created_at') };
}
function toMemory(row: unknown): MemoryRecord {
  return { id: text(row, 'id'), recipientId: text(row, 'recipient_id'), kind: text(row, 'kind'),
    content: text(row, 'content'), importance: number(row, 'importance'), confidence: number(row, 'confidence'),
    createdAt: text(row, 'created_at'), updatedAt: text(row, 'updated_at') };
}
