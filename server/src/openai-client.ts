type FetchLike = typeof fetch;
type Sleep = (milliseconds: number) => Promise<void>;

export type ChatMessage =
  | { role: 'system' | 'user'; content: string }
  | { role: 'assistant'; content: string | null; tool_calls?: Array<{ id: string; type: 'function'; function: { name: string; arguments: string } }> }
  | { role: 'tool'; content: string; tool_call_id: string };

export interface ChatTool {
  type: 'function';
  function: { name: string; description: string; parameters: Record<string, unknown> };
}

export interface ChatRequest { messages: ChatMessage[]; tools?: ChatTool[]; responseFormat?: { type: 'json_object' } }
export interface ChatResult {
  message: ChatMessage;
  content: string | null;
  toolCalls: Array<{ id: string; name: string; arguments: string }>;
  finishReason: string;
}

export interface JsonModel {
  generateJson(systemPrompt: string, payload: unknown): Promise<unknown>;
}

export interface OpenAICompatibleClientOptions {
  apiKey: string;
  baseUrl: string;
  model: string;
  timeoutMs?: number;
  maxRetries?: number;
  fetchImpl?: FetchLike;
  sleep?: Sleep;
  random?: () => number;
}

export class OpenAIClientError extends Error {
  constructor(message: string, readonly status?: number) {
    super(message);
    this.name = 'OpenAIClientError';
  }
}

export class OpenAICompatibleClient implements JsonModel {
  private readonly endpoint: string;
  private readonly timeoutMs: number;
  private readonly maxRetries: number;
  private readonly fetchImpl: FetchLike;
  private readonly sleep: Sleep;
  private readonly random: () => number;

  constructor(private readonly options: OpenAICompatibleClientOptions) {
    this.endpoint = `${options.baseUrl.replace(/\/+$/, '')}/chat/completions`;
    this.timeoutMs = options.timeoutMs ?? 15_000;
    this.maxRetries = options.maxRetries ?? 1;
    this.fetchImpl = options.fetchImpl ?? fetch;
    this.sleep = options.sleep ?? ((milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds)));
    this.random = options.random ?? Math.random;
  }


  async chat(request: ChatRequest): Promise<ChatResult> {
    const body: Record<string, unknown> = {
      model: this.options.model,
      messages: request.messages,
    };
    if (request.tools?.length) body.tools = request.tools;
    if (request.responseFormat) body.response_format = request.responseFormat;

    for (let attempt = 0; attempt <= this.maxRetries; attempt += 1) {
      try {
        const response = await this.fetchImpl(this.endpoint, {
          method: 'POST',
          headers: { authorization: `Bearer ${this.options.apiKey}`, 'content-type': 'application/json' },
          body: JSON.stringify(body),
          signal: AbortSignal.timeout(this.timeoutMs),
        });
        if (!response.ok) {
          const error = new OpenAIClientError(`OpenAI-compatible request failed with status ${response.status}`, response.status);
          if (attempt < this.maxRetries && isTransientStatus(response.status)) {
            await this.sleep(retryDelay(response, attempt, this.random));
            continue;
          }
          throw error;
        }
        const data = await response.json() as {
          choices?: Array<{
            finish_reason?: string;
            message?: {
              role?: string;
              content?: string | null;
              tool_calls?: Array<{ id?: string; type?: string; function?: { name?: string; arguments?: string } }>;
            };
          }>;
        };
        const choice = data.choices?.[0];
        const raw = choice?.message;
        if (!raw || (raw.content == null && !raw.tool_calls?.length)) {
          throw new OpenAIClientError('OpenAI-compatible provider returned an empty response');
        }
        const toolCalls = (raw.tool_calls ?? []).map((call) => {
          if (!call.id || call.type !== 'function' || !call.function?.name || typeof call.function.arguments !== 'string') {
            throw new OpenAIClientError('OpenAI-compatible provider returned a malformed tool call');
          }
          return { id: call.id, name: call.function.name, arguments: call.function.arguments };
        });
        const message: ChatMessage = {
          role: 'assistant',
          content: raw.content ?? null,
          ...(toolCalls.length ? {
            tool_calls: toolCalls.map((call) => ({
              id: call.id, type: 'function' as const, function: { name: call.name, arguments: call.arguments },
            })),
          } : {}),
        };
        return { message, content: raw.content ?? null, toolCalls, finishReason: choice.finish_reason ?? 'stop' };
      } catch (error) {
        if (error instanceof OpenAIClientError || error instanceof SyntaxError) throw error;
        if (attempt >= this.maxRetries) {
          throw new OpenAIClientError(error instanceof Error && error.name === 'TimeoutError'
            ? 'OpenAI-compatible request timed out'
            : 'OpenAI-compatible request failed');
        }
        await this.sleep(250 * (2 ** attempt) + Math.floor(this.random() * 250));
      }
    }
    throw new OpenAIClientError('OpenAI-compatible request failed');
  }
  async generateJson(systemPrompt: string, payload: unknown): Promise<unknown> {
    for (let attempt = 0; attempt <= this.maxRetries; attempt += 1) {
      try {
        const response = await this.fetchImpl(this.endpoint, {
          method: 'POST',
          headers: {
            authorization: `Bearer ${this.options.apiKey}`,
            'content-type': 'application/json',
          },
          body: JSON.stringify({
            model: this.options.model,
            response_format: { type: 'json_object' },
            messages: [
              { role: 'system', content: systemPrompt },
              { role: 'user', content: JSON.stringify(payload) },
            ],
          }),
          signal: AbortSignal.timeout(this.timeoutMs),
        });

        if (!response.ok) {
          const error = new OpenAIClientError(`OpenAI-compatible request failed with status ${response.status}`, response.status);
          if (attempt < this.maxRetries && isTransientStatus(response.status)) {
            await this.sleep(retryDelay(response, attempt, this.random));
            continue;
          }
          throw error;
        }

        const data = await response.json() as {
          choices?: Array<{ message?: { content?: string; refusal?: string } }>;
        };
        const message = data.choices?.[0]?.message;
        if (!message?.content) throw new OpenAIClientError('OpenAI-compatible provider returned an empty response');
        return JSON.parse(message.content) as unknown;
      } catch (error) {
        if (error instanceof OpenAIClientError || error instanceof SyntaxError) throw error;
        if (attempt >= this.maxRetries) {
          throw new OpenAIClientError(error instanceof Error && error.name === 'TimeoutError'
            ? 'OpenAI-compatible request timed out'
            : 'OpenAI-compatible request failed');
        }
        await this.sleep(250 * (2 ** attempt) + Math.floor(this.random() * 250));
      }
    }
    throw new OpenAIClientError('OpenAI-compatible request failed');
  }
}

function isTransientStatus(status: number): boolean {
  return status === 429 || status >= 500;
}

function retryDelay(response: Response, attempt: number, random: () => number): number {
  const retryAfterHeader = response.headers.get('retry-after');
  const retryAfter = retryAfterHeader == null ? Number.NaN : Number(retryAfterHeader);
  if (Number.isFinite(retryAfter) && retryAfter >= 0) return Math.min(2_000, retryAfter * 1_000);
  return 250 * (2 ** attempt) + Math.floor(random() * 250);
}
