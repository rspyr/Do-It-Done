import { handleDeviceSync } from "./lib/device-sync.mjs";
import http from "node:http";
import {
  applyInterpretedAction,
  createReminder,
  createTaskList,
  deleteReminder,
  deleteTaskList,
  getAuditLog,
  getReminder,
  listReminders,
  listTaskLists,
  resetStore,
  restoreReminder,
  completeReminder,
  snoozeReminder,
  updateReminder,
  updateTaskList,
  pullSyncChanges,
  pushSyncChanges,
  STORE_PATH
} from "./lib/store.mjs";
import { handleMCPEnvelope, protocolVersion, tools as mcpTools } from "./lib/mcp-tools.mjs";
import { interpretCommand } from "./lib/voice.mjs";

const port = Number(process.env.PORT || process.env.DOIT_API_PORT || 8787);
const token = process.env.DOIT_API_TOKEN || "";

const server = http.createServer(async (request, response) => {
  try {
    if (request.method === "OPTIONS") {
      return send(response, 204);
    }

    const url = new URL(request.url, `http://${request.headers.host || "localhost"}`);
    if (["/v1/device-sync", "/v1/device-session"].includes(url.pathname)) {
      return await handleDeviceSync(request, response, url.pathname);
    }
    if (!isPublicRoute(url) && !isAuthorized(request)) {
      return send(response, 401, { error: "Unauthorized. Set Authorization: Bearer <DOIT_API_TOKEN>." });
    }

    const baseURL = requestBaseURL(request);
    const route = url.pathname.split("/").filter(Boolean);
    const body = await readJSON(request);
    const query = Object.fromEntries(url.searchParams.entries());

    if (request.method === "GET" && url.pathname === "/v1/health") {
      return send(response, 200, {
        ok: true,
        service: "do-it-done-api",
        version: "0.1.0",
        storage: STORE_PATH,
        apiBaseURL: baseURL,
        mcpURL: `${baseURL}/mcp`,
        auth: token ? "token" : "open-local-dev"
      });
    }

    if (request.method === "GET" && url.pathname === "/mcp") {
      return send(response, 200, {
        ok: true,
        service: "do-it-done-mcp",
        protocolVersion,
        transport: "http-json-rpc",
        endpoint: `${baseURL}/mcp`,
        tools: mcpTools.map((tool) => tool.name)
      });
    }

    if (request.method === "POST" && url.pathname === "/mcp") {
      const envelope = await handleMCPEnvelope(body);
      if (!envelope) {
        return send(response, 204);
      }
      return send(response, 200, envelope);
    }

    if (request.method === "GET" && url.pathname === "/v1/reminders") {
      return send(response, 200, { reminders: await listReminders(query) });
    }

    if (request.method === "POST" && url.pathname === "/v1/reminders") {
      return send(response, 201, { reminder: await createReminder(body, "api") });
    }

    if (route[0] === "v1" && route[1] === "reminders" && route[2]) {
      return await reminderRoute(request, response, route[2], route[3], body, query);
    }

    if (request.method === "GET" && url.pathname === "/v1/lists") {
      return send(response, 200, { lists: await listTaskLists() });
    }

    if (request.method === "POST" && url.pathname === "/v1/lists") {
      return send(response, 201, { list: await createTaskList(body, "api") });
    }

    if (route[0] === "v1" && route[1] === "lists" && route[2]) {
      return await listRoute(request, response, route[2], body);
    }

    if (request.method === "GET" && url.pathname === "/v1/sync/pull") {
      return send(response, 200, await pullSyncChanges(query));
    }

    if (request.method === "POST" && url.pathname === "/v1/sync/push") {
      return send(response, 200, await pushSyncChanges(body, "sync"));
    }

    if (request.method === "POST" && url.pathname === "/v1/voice/interpret") {
      const context = {
        reminders: await listReminders({ status: "active" }),
        lists: await listTaskLists()
      };
      return send(response, 200, { command: await interpretCommand(body.text, context) });
    }

    if (request.method === "POST" && url.pathname === "/v1/voice/apply") {
      const context = {
        reminders: await listReminders({ status: "active" }),
        lists: await listTaskLists()
      };
      const command = body.command || await interpretCommand(body.text, context);
      return send(response, 200, await applyInterpretedAction(command, "voice"));
    }

    if (request.method === "GET" && url.pathname === "/v1/audit") {
      return send(response, 200, { audit: await getAuditLog(query.limit) });
    }

    if (request.method === "POST" && url.pathname === "/v1/dev/reset") {
      return send(response, 200, await resetStore());
    }

    return send(response, 404, { error: "Not found." });
  } catch (error) {
    return send(response, statusForError(error), { error: error.message });
  }
});

server.listen(port, "127.0.0.1", () => {
  console.error(`Do It Done API running at http://127.0.0.1:${port}`);
  if (!token) {
    console.error("DOIT_API_TOKEN is not set. API is open for local development.");
  }
});

async function reminderRoute(request, response, id, action, body, query) {
  if (request.method === "GET" && !action) {
    return send(response, 200, { reminder: await getReminder(id) });
  }
  if (request.method === "PATCH" && !action) {
    return send(response, 200, { reminder: await updateReminder(id, body, "api") });
  }
  if (request.method === "DELETE" && !action) {
    return send(response, 200, { reminder: await deleteReminder(id, query, "api") });
  }
  if (request.method === "POST" && action === "complete") {
    return send(response, 200, { reminder: await completeReminder(id, "api") });
  }
  if (request.method === "POST" && action === "snooze") {
    return send(response, 200, { reminder: await snoozeReminder(id, body, "api") });
  }
  if (request.method === "POST" && action === "restore") {
    return send(response, 200, { reminder: await restoreReminder(id, "api") });
  }
  return send(response, 404, { error: "Reminder route not found." });
}

async function listRoute(request, response, id, body) {
  if (request.method === "PATCH") {
    return send(response, 200, { list: await updateTaskList(id, body, "api") });
  }
  if (request.method === "DELETE") {
    return send(response, 200, await deleteTaskList(id, "api"));
  }
  return send(response, 404, { error: "List route not found." });
}

function isPublicRoute(url) {
  return url.pathname === "/v1/health";
}

function requestBaseURL(request) {
  const host = request.headers["x-forwarded-host"] || request.headers.host || `127.0.0.1:${port}`;
  const protocol = request.headers["x-forwarded-proto"] || (String(host).includes("127.0.0.1") || String(host).includes("localhost") ? "http" : "https");
  return `${protocol}://${host}`;
}

function isAuthorized(request) {
  if (!token) return true;
  return request.headers.authorization === `Bearer ${token}`;
}

async function readJSON(request) {
  if (!["POST", "PUT", "PATCH", "DELETE"].includes(request.method)) {
    return {};
  }

  const chunks = [];
  for await (const chunk of request) {
    chunks.push(chunk);
  }
  const raw = Buffer.concat(chunks).toString("utf8").trim();
  if (!raw) return {};
  return JSON.parse(raw);
}

function send(response, status = 200, payload = undefined) {
  response.statusCode = status;
  response.setHeader("Access-Control-Allow-Origin", "http://localhost");
  response.setHeader("Access-Control-Allow-Headers", "Authorization, Content-Type");
  response.setHeader("Access-Control-Allow-Methods", "GET, POST, PATCH, DELETE, OPTIONS");
  response.setHeader("Content-Type", "application/json");
  if (payload === undefined) {
    response.end();
  } else {
    response.end(JSON.stringify(payload, null, 2));
  }
}

function statusForError(error) {
  if (error.message?.includes("No reminder") || error.message?.includes("No list")) return 404;
  if (error.message?.includes("required") || error.message?.includes("Invalid")) return 400;
  return 500;
}
