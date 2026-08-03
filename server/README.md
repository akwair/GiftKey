# GiftKey Server

Fastify backend for recommendation runs, progress streaming, offline fallback, and story polishing.

## Configuration

Copy `.env.example` to `.env` and set at least `OPENAI_API_KEY` and `OPENAI_MODEL` for online AI. `OPENAI_BASE_URL` defaults to the official OpenAI API and may point to any service implementing OpenAI-compatible Chat Completions.

When the key or model is absent, the server remains available: recommendation runs use the deterministic offline path and story polishing returns `503 AI_UNAVAILABLE`.

## Commands

```powershell
npm install
npm run dev
npm test
npm run build
```

## API

- `GET /health`: service and AI configuration state.
- `POST /v1/recommendation-runs`: create one asynchronous recommendation run.
- `GET /v1/recommendation-runs/:runId`: read progress and the terminal result.
- `GET /v1/recommendation-runs/:runId/events`: SSE progress, with `after` or `Last-Event-ID` replay.
- `POST /v1/story-polish`: create a separate polished story draft.

Errors use `code`, `message`, and `requestId`. Imported chat text is used only by the private profile stage and is not included in events, search requests, results, or logs.

## Agent runtime

The OpenAI-compatible client supports assistant `tool_calls` and sends tools in automatic mode without a forced `tool_choice`. The runtime validates every call, allows at most 8 plan steps and 12 tool calls, replans once after a tool failure, and enforces the configured run deadline.

Set `TAVILY_API_KEY` to enable real web product candidates. Tavily snippets are treated as untrusted input. Snippet prices are labeled as unverified and missing prices are never invented. Without Tavily, the runtime can still return curated offline gift directions.

SQLite stores device-scoped recipients, sessions, confirmed structured memories, summaries, and sanitized run snapshots. Imported chat text is ephemeral and is never stored. A memory proposal is written only after the user confirms it through the memory API.

Agent endpoints require a stable UUID in `X-Device-Id`:

- `GET/POST /v1/recipients`
- `PATCH/DELETE /v1/recipients/:recipientId`
- `GET/POST /v1/agent-sessions`
- `GET/DELETE /v1/agent-sessions/:sessionId`
- `POST /v1/agent-sessions/:sessionId/messages`
- `GET /v1/agent-runs/:runId`
- `GET /v1/agent-runs/:runId/events`
- `GET/POST /v1/recipients/:recipientId/memories`
- `DELETE /v1/recipients/:recipientId/memories/:memoryId`
