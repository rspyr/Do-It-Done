import {
  applyInterpretedAction,
  completeReminder,
  createReminder,
  createTaskList,
  deleteReminder,
  getReminder,
  listReminders,
  listTaskLists,
  snoozeReminder,
  updateReminder
} from "./store.mjs";
import { interpretCommand } from "./voice.mjs";

export const protocolVersion = "2025-06-18";

export const tools = [
  {
    name: "search_reminders",
    description: "Search active, completed, snoozed, or deleted Do It Done reminders.",
    inputSchema: {
      type: "object",
      properties: {
        query: { type: "string" },
        status: { type: "string", enum: ["all", "active", "snoozed", "completed", "deleted"] },
        view: { type: "string", enum: ["today", "upcoming"] },
        listID: { type: "string" },
        includeDeleted: { type: "boolean" }
      }
    }
  },
  {
    name: "get_reminder",
    description: "Fetch one reminder by id.",
    inputSchema: {
      type: "object",
      required: ["id"],
      properties: { id: { type: "string" } }
    }
  },
  {
    name: "create_reminder",
    description: "Create a Do It Done reminder with all supported task settings.",
    inputSchema: reminderInputSchema()
  },
  {
    name: "update_reminder",
    description: "Update any supported reminder field.",
    inputSchema: {
      type: "object",
      required: ["id", "patch"],
      properties: {
        id: { type: "string" },
        patch: reminderInputSchema(false)
      }
    }
  },
  {
    name: "complete_reminder",
    description: "Complete a reminder. Repeating reminders advance to their next occurrence.",
    inputSchema: {
      type: "object",
      required: ["id"],
      properties: { id: { type: "string" } }
    }
  },
  {
    name: "snooze_reminder",
    description: "Snooze a reminder by seconds, value/unit, or a specific ISO date.",
    inputSchema: {
      type: "object",
      required: ["id"],
      properties: {
        id: { type: "string" },
        seconds: { type: "number" },
        value: { type: "number" },
        unit: { type: "string", enum: ["hours", "days", "weeks"] },
        until: { type: "string", format: "date-time" }
      }
    }
  },
  {
    name: "delete_reminder",
    description: "Soft-delete a reminder.",
    inputSchema: {
      type: "object",
      required: ["id"],
      properties: { id: { type: "string" } }
    }
  },
  {
    name: "list_task_lists",
    description: "List reminder lists and their display metadata.",
    inputSchema: { type: "object", properties: {} }
  },
  {
    name: "create_task_list",
    description: "Create a new reminder list.",
    inputSchema: {
      type: "object",
      required: ["name"],
      properties: {
        name: { type: "string" },
        subtitle: { type: "string" },
        symbolName: { type: "string" },
        color: { type: "string" }
      }
    }
  },
  {
    name: "interpret_voice_command",
    description: "Translate natural language into a structured Do It Done command without applying it.",
    inputSchema: {
      type: "object",
      required: ["text"],
      properties: {
        text: { type: "string" }
      }
    }
  },
  {
    name: "apply_voice_command",
    description: "Translate and apply a natural-language reminder command.",
    inputSchema: {
      type: "object",
      required: ["text"],
      properties: {
        text: { type: "string" }
      }
    }
  }
];

export async function handleMCPMessage(message) {
  switch (message.method) {
  case "initialize":
    return {
      protocolVersion,
      capabilities: {
        tools: { listChanged: false }
      },
      serverInfo: {
        name: "do-it-mcp",
        version: "0.1.0"
      }
    };
  case "ping":
    return {};
  case "tools/list":
    return { tools };
  case "tools/call":
    return toolResult(await callTool(message.params?.name, message.params?.arguments || {}));
  default:
    throw new Error(`Unsupported method: ${message.method}.`);
  }
}

export async function handleMCPEnvelope(message) {
  if (Array.isArray(message)) {
    return Promise.all(message.map(handleMCPEnvelope));
  }

  if (!message || typeof message !== "object") {
    return { jsonrpc: "2.0", id: null, error: rpcError(-32600, "Invalid request.") };
  }

  if (!message.id && message.method) {
    return null;
  }

  try {
    return {
      jsonrpc: "2.0",
      id: message.id,
      result: await handleMCPMessage(message)
    };
  } catch (error) {
    if (message.method === "tools/call") {
      return {
        jsonrpc: "2.0",
        id: message.id,
        result: {
          isError: true,
          content: [{ type: "text", text: error.message }]
        }
      };
    }

    return {
      jsonrpc: "2.0",
      id: message.id,
      error: rpcError(-32603, error.message)
    };
  }
}

async function callTool(name, args) {
  switch (name) {
  case "search_reminders":
    return { reminders: await listReminders(args) };
  case "get_reminder":
    return { reminder: await getReminder(args.id) };
  case "create_reminder":
    return { reminder: await createReminder(args, "mcp") };
  case "update_reminder":
    return { reminder: await updateReminder(args.id, args.patch || {}, "mcp") };
  case "complete_reminder":
    return { reminder: await completeReminder(args.id, "mcp") };
  case "snooze_reminder":
    return { reminder: await snoozeReminder(args.id, args, "mcp") };
  case "delete_reminder":
    return { reminder: await deleteReminder(args.id, {}, "mcp") };
  case "list_task_lists":
    return { lists: await listTaskLists() };
  case "create_task_list":
    return { list: await createTaskList(args, "mcp") };
  case "interpret_voice_command": {
    const context = {
      reminders: await listReminders({ status: "active" }),
      lists: await listTaskLists()
    };
    return { command: await interpretCommand(args.text, context) };
  }
  case "apply_voice_command": {
    const context = {
      reminders: await listReminders({ status: "active" }),
      lists: await listTaskLists()
    };
    const command = await interpretCommand(args.text, context);
    return await applyInterpretedAction(command, "mcp-voice");
  }
  default:
    throw new Error(`Unknown tool: ${name}.`);
  }
}

function toolResult(result) {
  return {
    content: [
      {
        type: "text",
        text: JSON.stringify(result, null, 2)
      }
    ],
    structuredContent: result
  };
}

function rpcError(code, message) {
  return { code, message };
}

function reminderInputSchema(requireTitle = true) {
  return {
    type: "object",
    ...(requireTitle ? { required: ["title"] } : {}),
    properties: {
      title: { type: "string" },
      notes: { type: "string" },
      listID: { type: "string" },
      dueAt: { type: ["string", "null"], format: "date-time" },
      timezoneIdentifier: { type: "string" },
      repeatRule: {
        type: "object",
        properties: {
          kind: { type: "string", enum: ["none", "daily", "weekly", "monthly", "yearly", "custom"] },
          interval: { type: "number" },
          customUnit: { type: "string", enum: ["hours", "days", "weeks"] },
          weekdays: { type: "array", items: { type: "number" } },
          endDate: { type: ["string", "null"], format: "date-time" }
        }
      },
      color: { type: "string" },
      isUrgent: { type: "boolean" },
      isPinned: { type: "boolean" },
      status: { type: "string", enum: ["active", "snoozed", "completed", "deleted"] },
      source: { type: "string" },
      snoozeDefault: {
        type: "object",
        properties: {
          isEnabled: { type: "boolean" },
          value: { type: "number" },
          unit: { type: "string", enum: ["hours", "days", "weeks"] }
        }
      },
      preReminders: { type: "array", items: alertStageSchema("preReminder") },
      followUps: { type: "array", items: alertStageSchema("followUp") },
      subtasks: {
        type: "array",
        items: {
          type: "object",
          required: ["title"],
          properties: {
            title: { type: "string" },
            detail: { type: "string" },
            isCompleted: { type: "boolean" },
            sortPosition: { type: "number" }
          }
        }
      },
      externalCalendarEventID: { type: ["string", "null"] },
      calendarSyncStatus: { type: "string" }
    }
  };
}

function alertStageSchema(kind) {
  return {
    type: "object",
    properties: {
      kind: { type: "string", enum: [kind, "final"] },
      offsetSeconds: { type: "number" },
      delivery: { type: "string", enum: ["notification", "alarm"] },
      isEnabled: { type: "boolean" }
    }
  };
}
