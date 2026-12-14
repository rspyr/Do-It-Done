# Do It Done Backend

This folder is the local and hosted automation surface for Do It Done. The iPhone app remains local-first for robust offline use; this backend is the sync, automation, REST, MCP, and voice-translation layer.

Production target:

- Vercel team/scope: `rspyrs-projects`
- Vercel project: `do-it-done-api`
- API domain: `https://api.doitdone.app`
- Vercel fallback domain: `https://do-it-done-api.vercel.app`
- Database: Neon Postgres through the Vercel Marketplace, resource `do-it-done-db`

When `DATABASE_URL`, `POSTGRES_URL`, or `NEON_DATABASE_URL` is present, the backend uses Neon. Without a database URL, it uses the local JSON store for simulator/dev work.

## Run The REST API

```bash
cd Backend
DOIT_API_TOKEN="your-api-key" npm run api
```

The API runs at `http://127.0.0.1:8787` by default and stores data in `Backend/data/store.json`.

Set `DOIT_API_TOKEN` to protect automation and MCP routes. Health is public. Device routes use independent credentials.

## Native device sync

The iPhone and Mac share encrypted task snapshots at `/v1/device-sync`. They never upload account settings, API credentials or calendar event IDs. Each successful write requires the current revision. An outdated client receives HTTP 409, merges with the newest snapshot and retries. Unchanged reads return only a revision. There is no scheduled poll, background worker or permanent database connection.

- `POST /v1/device-session` accepts a fresh Apple identity token for the iPhone app and the original random nonce. The server verifies Apple’s signature, issuer, audience, timing and nonce before deriving a stable account-specific key. The device stores this key in Keychain. The server can derive account keys, so this is not a zero-knowledge system.
- `DOIT_SYNC_ACCOUNT_SECRET` is a private 32-byte random server key encoded as lowercase hexadecimal. Keep it stable. Replacing it without migration would split workspaces. Never include it in builds, logs or client configuration.
- A separately provisioned personal installation can use `DOIT_SYNC_BEARER`, a derived verifier for just that installation. Its workspace is independent of every Apple account credential. It cannot read other users’ tasks.
- Requests without a valid device credential fail before Neon is contacted. The single-row update uses a conditional SQL write in `do_it_device_sync`. The server keys rows from the authenticated credential. No client can select a workspace by providing an email, owner ID or Apple user ID.
- Run `node --test tests/*.test.mjs` inside Backend for isolated API tests. Local snapshots use an explicitly disposable directory in the test suite. The hosted API requires persistent storage.

## Deploy On Vercel With Neon

```bash
cd Backend
vercel link --scope rspyrs-projects --project do-it-done-api
vercel install neon --scope rspyrs-projects --name do-it-done-db --environment production
vercel env add DOIT_API_TOKEN production
vercel env add DOIT_OWNER_ID production
vercel --prod --scope rspyrs-projects
```

`api.doitdone.app` is attached to this Vercel project and points to the latest production deployment. The iOS Release/TestFlight build already resolves the production backend to `https://api.doitdone.app`.

The generated production API token is stored locally in `Backend/.env.production.local`, which is ignored by Git. Keep the Vercel `DOIT_API_TOKEN` value aligned with the API key shown in the app's Automation settings when connecting external clients.

## REST Routes

- `GET /v1/health`
- `GET /v1/reminders?status=active&view=today&query=routine`
- `POST /v1/reminders`
- `GET /v1/reminders/:id`
- `PATCH /v1/reminders/:id`
- `DELETE /v1/reminders/:id`
- `POST /v1/reminders/:id/complete`
- `POST /v1/reminders/:id/snooze`
- `POST /v1/reminders/:id/restore`
- `GET /v1/lists`
- `POST /v1/lists`
- `PATCH /v1/lists/:id`
- `DELETE /v1/lists/:id`
- `POST /v1/voice/interpret`
- `POST /v1/voice/apply`
- `GET /v1/sync/pull`
- `POST /v1/sync/push`
- `GET /v1/audit`
- `GET /mcp`
- `POST /mcp`

Example:

```bash
curl -s -H "Authorization: Bearer your-api-key" http://127.0.0.1:8787/v1/reminders
```

## Run The MCP Server

```bash
cd Backend
npm run mcp
```

Configure an MCP client to launch `node /Users/aaronmakhoffman/Documents/Codex Projects/Do It/Backend/mcp-server.mjs`.

HTTP-based MCP clients can use `http://127.0.0.1:8787/mcp` locally or `https://api.doitdone.app/mcp` in production with the same bearer token used for the REST API.

Available tools:

- `search_reminders`
- `get_reminder`
- `create_reminder`
- `update_reminder`
- `complete_reminder`
- `snooze_reminder`
- `delete_reminder`
- `list_task_lists`
- `create_task_list`
- `interpret_voice_command`
- `apply_voice_command`

## Voice Translation

`POST /v1/voice/interpret` translates natural language into a structured reminder command. It uses deterministic local parsing by default so it works without keys.

For a production AI translator, set:

```bash
export DOIT_AI_TRANSLATION_ENDPOINT="https://your-model-service.example.com/translate"
export DOIT_AI_TRANSLATION_TOKEN="optional-secret"
```

The endpoint receives `{ text, context, contract }` and should return one command object such as:

```json
{
  "action": "create_reminder",
  "confidence": 0.92,
  "reminder": {
    "title": "Morning Routine",
    "dueAt": "2026-06-04T15:52:00.000Z",
    "isUrgent": true,
    "subtasks": [{ "title": "Brush teeth" }]
  }
}
```

## Apple And Google Production Notes

This backend intentionally does not fake Apple or Google privileges. Production still needs:

- An Apple email relay configuration if transactional emails are enabled.
- On-device AlarmKit authorization and alarm delivery testing for urgent reminder behavior.
- Notification authorization and Critical Alerts entitlement only if the product qualifies.
- Google OAuth credentials for Calendar and Gmail sync.
- Hosted storage, per-user auth, encrypted secrets, rate limits, and background sync jobs.
