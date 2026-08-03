import { z } from 'zod';

const defaultBaseUrl = 'https://api.openai.com/v1';

export interface AppConfig {
  port: number;
  host: string;
  corsOrigins: string[];
  ai: {
    configured: boolean;
    apiKey: string | null;
    model: string | null;
    baseUrl: string;
    timeoutMs: number;
    maxRetries: number;
  };
  agent: {
    databasePath: string;
    contextMaxChars: number;
    runTimeoutMs: number;
  };
  search: {
    configured: boolean;
    apiKey: string | null;
    baseUrl: string;
  };
}

export function loadConfig(env: Record<string, string | undefined> = process.env): AppConfig {
  const baseUrl = parseUrl(env.OPENAI_BASE_URL ?? defaultBaseUrl, 'OPENAI_BASE_URL');
  const apiKey = env.OPENAI_API_KEY?.trim() || null;
  const model = env.OPENAI_MODEL?.trim() || null;
  const configured = Boolean(apiKey && model);
  const tavilyApiKey = env.TAVILY_API_KEY?.trim() || null;
  const tavilyBaseUrl = parseUrl(env.TAVILY_BASE_URL ?? 'https://api.tavily.com', 'TAVILY_BASE_URL');

  return {
    port: parseInteger(env.PORT, 8787, 'PORT', 1, 65535),
    host: env.HOST?.trim() || '0.0.0.0',
    corsOrigins: parseOrigins(env.CORS_ORIGINS),
    ai: {
      configured,
      apiKey: configured ? apiKey : null,
      model: configured ? model : null,
      baseUrl,
      timeoutMs: parseInteger(env.AI_REQUEST_TIMEOUT_MS, 15_000, 'AI_REQUEST_TIMEOUT_MS', 1, 120_000),
      maxRetries: parseInteger(env.AI_MAX_RETRIES, 1, 'AI_MAX_RETRIES', 0, 5),
    },
    agent: {
      databasePath: env.GIFTKEY_DB_PATH?.trim() || './data/giftkey.db',
      contextMaxChars: parseInteger(env.AGENT_CONTEXT_MAX_CHARS, 24_000, 'AGENT_CONTEXT_MAX_CHARS', 4_000, 200_000),
      runTimeoutMs: parseInteger(env.AGENT_RUN_TIMEOUT_MS, 90_000, 'AGENT_RUN_TIMEOUT_MS', 5_000, 180_000),
    },
    search: {
      configured: Boolean(tavilyApiKey),
      apiKey: tavilyApiKey,
      baseUrl: tavilyBaseUrl,
    },
  };
}

function parseOrigins(value: string | undefined): string[] {
  const defaults = ['http://127.0.0.1:8080', 'http://127.0.0.1:8081', 'http://localhost:8080', 'http://localhost:8081'];
  if (!value?.trim()) return defaults;
  return value.split(',').map((entry) => parseUrl(entry.trim(), 'CORS_ORIGINS'));
}

function parseUrl(value: string, name: string): string {
  const parsed = z.url().safeParse(value);
  if (!parsed.success) throw new Error(`${name} must be a valid URL`);
  return value.replace(/\/+$/, '');
}

function parseInteger(
  value: string | undefined,
  fallback: number,
  name: string,
  min: number,
  max: number,
): number {
  if (value == null || value.trim() === '') return fallback;
  const parsed = Number(value);
  if (!Number.isInteger(parsed) || parsed < min || parsed > max) {
    throw new Error(`${name} must be an integer between ${min} and ${max}`);
  }
  return parsed;
}
