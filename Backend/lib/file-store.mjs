import crypto from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const dataDir = process.env.DOIT_DATA_DIR || path.resolve(__dirname, "..", "data");
const storePath = process.env.DOIT_STORE_PATH || path.join(dataDir, "store.json");
const localTimeZone = Intl.DateTimeFormat().resolvedOptions().timeZone || "America/Phoenix";

const reminderFields = new Set([
  "title",
  "notes",
  "listID",
  "dueAt",
  "timezoneIdentifier",
  "repeatRule",
  "color",
  "isUrgent",
  "isPinned",
  "status",
  "source",
  "snoozeDefault",
  "snoozedUntil",
  "preReminders",
  "followUps",
  "subtasks",
  "externalCalendarEventID",
  "calendarSyncStatus"
]);

export const STORE_PATH = storePath;

export async function loadStore() {
  await fs.mkdir(dataDir, { recursive: true });
  try {
    const raw = await fs.readFile(storePath, "utf8");
    const store = JSON.parse(raw);
    return normalizeStore(store);
  } catch (error) {
    if (error.code !== "ENOENT") {
      throw error;
    }
    const seeded = seedStore();
    await saveStore(seeded);
    return seeded;
  }
}

export async function saveStore(store) {
  await fs.mkdir(dataDir, { recursive: true });
  const normalized = normalizeStore(store);
  normalized.updatedAt = now();
  await fs.writeFile(storePath, JSON.stringify(normalized, null, 2), "utf8");
  return normalized;
}

export async function resetStore() {
  const seeded = seedStore();
  await saveStore(seeded);
  return seeded;
}

export async function listTaskLists() {
  const store = await loadStore();
  return store.lists.slice().sort((left, right) => (left.sortPosition || 0) - (right.sortPosition || 0));
}

export async function createTaskList(input = {}, actor = "api") {
  const store = await loadStore();
  const list = normalizeTaskList(input, store.lists.length);
  if (!list.name) {
    throw new Error("List name is required.");
  }
  store.lists.push(list);
  recordAudit(store, "list.created", actor, list.id);
  await saveStore(store);
  return list;
}

export async function updateTaskList(id, patch = {}, actor = "api") {
  const store = await loadStore();
  const index = store.lists.findIndex((list) => list.id === id);
  if (index < 0) {
    throw new Error(`No list found for id ${id}.`);
  }
  store.lists[index] = normalizeTaskList({ ...store.lists[index], ...patch, id }, index);
  recordAudit(store, "list.updated", actor, id);
  await saveStore(store);
  return store.lists[index];
}

export async function deleteTaskList(id, actor = "api") {
  const store = await loadStore();
  const hasReminders = store.reminders.some((reminder) => reminder.listID === id && reminder.status !== "deleted");
  if (hasReminders) {
    throw new Error("Move or delete reminders in this list before deleting the list.");
  }
  const before = store.lists.length;
  store.lists = store.lists.filter((list) => list.id !== id);
  if (store.lists.length === before) {
    throw new Error(`No list found for id ${id}.`);
  }
  recordAudit(store, "list.deleted", actor, id);
  await saveStore(store);
  return { id, deleted: true };
}

export async function listReminders(options = {}) {
  const store = await loadStore();
  let reminders = store.reminders.slice();

  if (!toBoolean(options.includeDeleted) && options.status !== "deleted") {
    reminders = reminders.filter((reminder) => reminder.status !== "deleted");
  }

  if (options.status && options.status !== "all") {
    reminders = reminders.filter((reminder) => reminder.status === options.status);
  }

  if (options.listID) {
    reminders = reminders.filter((reminder) => reminder.listID === options.listID);
  }

  if (options.view === "today") {
    reminders = reminders.filter((reminder) => {
      if (!reminder.dueAt && !reminder.snoozedUntil) return true;
      const due = parseDate(reminder.snoozedUntil || reminder.dueAt);
      return due && (isToday(due) || due < new Date());
    });
  }

  if (options.view === "upcoming") {
    reminders = reminders.filter((reminder) => {
      if (!reminder.dueAt && !reminder.snoozedUntil) return true;
      const due = parseDate(reminder.snoozedUntil || reminder.dueAt);
      return due && due >= startOfToday();
    });
  }

  if (options.query) {
    const needle = String(options.query).trim().toLowerCase();
    reminders = reminders.filter((reminder) => reminderMatches(reminder, store.lists, needle));
  }

  return sortReminders(reminders);
}

export async function getReminder(id) {
  const store = await loadStore();
  const reminder = store.reminders.find((item) => item.id === id);
  if (!reminder) {
    throw new Error(`No reminder found for id ${id}.`);
  }
  return reminder;
}

export async function createReminder(input = {}, actor = "api") {
  const store = await loadStore();
  const reminder = normalizeReminder(input, store, actor);
  store.reminders.push(reminder);
  recordAudit(store, "reminder.created", actor, reminder.id, { title: reminder.title });
  await saveStore(store);
  return reminder;
}

export async function updateReminder(id, patch = {}, actor = "api") {
  const store = await loadStore();
  const index = store.reminders.findIndex((reminder) => reminder.id === id);
  if (index < 0) {
    throw new Error(`No reminder found for id ${id}.`);
  }

  const normalizedPatch = normalizeReminderPatch(patch, store);
  const next = { ...store.reminders[index], ...normalizedPatch, id, updatedAt: now() };
  if (!String(next.title || "").trim()) {
    throw new Error("Reminder title cannot be empty.");
  }

  store.reminders[index] = next;
  recordAudit(store, "reminder.updated", actor, id, { fields: Object.keys(normalizedPatch) });
  await saveStore(store);
  return next;
}

export async function completeReminder(id, actor = "api") {
  const store = await loadStore();
  const reminder = findMutableReminder(store, id);

  if (isRepeating(reminder.repeatRule) && reminder.dueAt) {
    reminder.dueAt = nextRepeatDate(reminder.dueAt, reminder.repeatRule);
    reminder.snoozedUntil = null;
    reminder.status = "active";
    reminder.completedAt = null;
    reminder.subtasks = reminder.subtasks.map((subtask) => ({
      ...subtask,
      isCompleted: false,
      completedAt: null
    }));
  } else {
    reminder.status = "completed";
    reminder.completedAt = now();
    reminder.subtasks = reminder.subtasks.map((subtask) => ({
      ...subtask,
      isCompleted: true,
      completedAt: subtask.completedAt || now()
    }));
  }

  reminder.updatedAt = now();
  recordAudit(store, "reminder.completed", actor, id);
  await saveStore(store);
  return reminder;
}

export async function snoozeReminder(id, input = {}, actor = "api") {
  const store = await loadStore();
  const reminder = findMutableReminder(store, id);
  const until = input.until ? parseDate(input.until) : null;
  const seconds = until ? null : durationToSeconds(input, reminder.snoozeDefault);
  const snoozedUntil = until || new Date(Date.now() + Math.max(seconds, 60) * 1000);

  reminder.status = "snoozed";
  reminder.snoozedUntil = snoozedUntil.toISOString();
  reminder.updatedAt = now();
  recordAudit(store, "reminder.snoozed", actor, id, { snoozedUntil: reminder.snoozedUntil });
  await saveStore(store);
  return reminder;
}

export async function deleteReminder(id, options = {}, actor = "api") {
  const store = await loadStore();
  const index = store.reminders.findIndex((reminder) => reminder.id === id);
  if (index < 0) {
    throw new Error(`No reminder found for id ${id}.`);
  }

  if (toBoolean(options.hard)) {
    const [removed] = store.reminders.splice(index, 1);
    recordAudit(store, "reminder.hard_deleted", actor, id);
    await saveStore(store);
    return { id, deleted: true, hard: true, reminder: removed };
  }

  store.reminders[index].status = "deleted";
  store.reminders[index].deletedAt = now();
  store.reminders[index].updatedAt = now();
  recordAudit(store, "reminder.deleted", actor, id);
  await saveStore(store);
  return store.reminders[index];
}

export async function restoreReminder(id, actor = "api") {
  const store = await loadStore();
  const reminder = findMutableReminder(store, id);
  reminder.status = "active";
  reminder.deletedAt = null;
  reminder.updatedAt = now();
  recordAudit(store, "reminder.restored", actor, id);
  await saveStore(store);
  return reminder;
}

export async function getAuditLog(limit = 50) {
  const store = await loadStore();
  return store.audit.slice(-Math.max(1, Number(limit) || 50)).reverse();
}

export async function findReminderByText(text) {
  const query = String(text || "").trim().toLowerCase();
  if (!query) return null;
  const reminders = await listReminders({ status: "active", query });
  return reminders[0] || null;
}

export async function applyInterpretedAction(command, actor = "voice") {
  switch (command.action) {
  case "create_reminder":
    return {
      action: command.action,
      reminder: await createReminder(command.reminder || {}, actor)
    };
  case "complete_reminder": {
    const target = await resolveReminderTarget(command);
    return {
      action: command.action,
      reminder: await completeReminder(target.id, actor)
    };
  }
  case "snooze_reminder": {
    const target = await resolveReminderTarget(command);
    return {
      action: command.action,
      reminder: await snoozeReminder(target.id, command.snooze || {}, actor)
    };
  }
  case "delete_reminder": {
    const target = await resolveReminderTarget(command);
    return {
      action: command.action,
      reminder: await deleteReminder(target.id, {}, actor)
    };
  }
  case "query_reminders":
    return {
      action: command.action,
      reminders: await listReminders(command.query || {})
    };
  default:
    throw new Error(`Unsupported voice action: ${command.action || "unknown"}.`);
  }
}

async function resolveReminderTarget(command) {
  if (command.id) {
    return getReminder(command.id);
  }
  const target = await findReminderByText(command.title || command.query?.query);
  if (!target) {
    throw new Error("Could not find a matching reminder.");
  }
  return target;
}

function normalizeStore(store) {
  const normalized = {
    version: 1,
    createdAt: store.createdAt || now(),
    updatedAt: store.updatedAt || now(),
    settings: {
      notificationsEnabled: true,
      calendarIntegrationEnabled: false,
      emailIntegrationEnabled: false,
      apiAccessEnabled: true,
      mcpAccessEnabled: true,
      voiceAutoCreateEnabled: false,
      ...(store.settings || {})
    },
    lists: Array.isArray(store.lists) ? store.lists.map(normalizeTaskList) : [],
    reminders: Array.isArray(store.reminders) ? store.reminders.map((item) => normalizeReminder(item, store, item.source || "api", true)) : [],
    audit: Array.isArray(store.audit) ? store.audit : []
  };

  if (!normalized.lists.length) {
    normalized.lists = seedLists();
  }

  return normalized;
}

function seedStore() {
  const lists = seedLists();
  const healthID = "health";
  const createdAt = now();
  const morningDue = new Date(Date.now() + 3 * 60 * 1000).toISOString();
  const waterDue = dateAtHour(addDays(new Date(), 1), 9, 15).toISOString();

  return {
    version: 1,
    createdAt,
    updatedAt: createdAt,
    settings: {
      notificationsEnabled: true,
      calendarIntegrationEnabled: false,
      emailIntegrationEnabled: false,
      apiAccessEnabled: true,
      mcpAccessEnabled: true,
      voiceAutoCreateEnabled: false
    },
    lists,
    reminders: [
      {
        id: crypto.randomUUID(),
        title: "Morning Routine",
        notes: "Do it all!",
        listID: healthID,
        dueAt: morningDue,
        timezoneIdentifier: localTimeZone,
        repeatRule: { kind: "none", interval: 1, weekdays: [], endDate: null },
        color: "pastelPink",
        isUrgent: true,
        isPinned: false,
        status: "active",
        source: "manual",
        snoozeDefault: { isEnabled: true, value: 1, unit: "hours" },
        snoozedUntil: null,
        preReminders: [],
        followUps: [
          { id: crypto.randomUUID(), kind: "followUp", offsetSeconds: 900, delivery: "notification", isEnabled: true },
          { id: crypto.randomUUID(), kind: "followUp", offsetSeconds: 4500, delivery: "notification", isEnabled: true }
        ],
        subtasks: ["Brush teeth", "Waterpik", "Tongue scrape", "Mouthwash", "Wash face", "Toner", "Moisturizer"].map((title, index) => ({
          id: crypto.randomUUID(),
          title,
          detail: "",
          isCompleted: false,
          sortPosition: index,
          completedAt: null
        })),
        externalCalendarEventID: null,
        calendarSyncStatus: "Not synced",
        createdAt,
        updatedAt: createdAt,
        completedAt: null,
        deletedAt: null
      },
      {
        id: crypto.randomUUID(),
        title: "Drink Water",
        notes: "",
        listID: healthID,
        dueAt: waterDue,
        timezoneIdentifier: localTimeZone,
        repeatRule: { kind: "daily", interval: 1, weekdays: [], endDate: null },
        color: "pastelBlue",
        isUrgent: false,
        isPinned: false,
        status: "active",
        source: "manual",
        snoozeDefault: { isEnabled: true, value: 1, unit: "days" },
        snoozedUntil: null,
        preReminders: [],
        followUps: [],
        subtasks: [],
        externalCalendarEventID: null,
        calendarSyncStatus: "Not synced",
        createdAt,
        updatedAt: createdAt,
        completedAt: null,
        deletedAt: null
      }
    ],
    audit: []
  };
}

function seedLists() {
  return [
    { id: "personal", name: "Personal", subtitle: "Personal plans", symbolName: "person.fill", color: "pastelYellow", isVisible: true, sortPosition: 0 },
    { id: "work", name: "Work", subtitle: "Work items", symbolName: "briefcase.fill", color: "pastelBlue", isVisible: true, sortPosition: 1 },
    { id: "health", name: "Health", subtitle: "Health routines", symbolName: "heart.fill", color: "pastelGreen", isVisible: true, sortPosition: 2 }
  ];
}

function normalizeTaskList(input = {}, index = 0) {
  return {
    id: stringOr(input.id, slug(input.name) || crypto.randomUUID()),
    name: stringOr(input.name, "").trim(),
    subtitle: stringOr(input.subtitle, ""),
    symbolName: stringOr(input.symbolName, "checklist"),
    color: stringOr(input.color, "pastelBlue"),
    isVisible: input.isVisible !== false,
    sortPosition: Number.isFinite(input.sortPosition) ? input.sortPosition : index
  };
}

function normalizeReminder(input = {}, store, actor = "api", allowExistingID = false) {
  const title = stringOr(input.title, "").trim();
  if (!title) {
    throw new Error("Reminder title is required.");
  }
  const createdAt = input.createdAt || now();
  const defaultListID = store?.lists?.[0]?.id || null;

  return {
    id: allowExistingID && input.id ? input.id : crypto.randomUUID(),
    title,
    notes: stringOr(input.notes, ""),
    listID: stringOr(input.listID || input.listId, defaultListID),
    dueAt: normalizeDate(input.dueAt),
    timezoneIdentifier: stringOr(input.timezoneIdentifier, localTimeZone),
    repeatRule: normalizeRepeatRule(input.repeatRule),
    color: stringOr(input.color, "pastelBlue"),
    isUrgent: toBoolean(input.isUrgent),
    isPinned: toBoolean(input.isPinned),
    status: stringOr(input.status, "active"),
    source: stringOr(input.source, actor),
    snoozeDefault: normalizeSnoozeDefault(input.snoozeDefault),
    snoozedUntil: normalizeDate(input.snoozedUntil),
    preReminders: normalizeAlertStages(input.preReminders, "preReminder"),
    followUps: normalizeAlertStages(input.followUps, "followUp"),
    subtasks: normalizeSubtasks(input.subtasks),
    externalCalendarEventID: input.externalCalendarEventID || null,
    calendarSyncStatus: stringOr(input.calendarSyncStatus, "Not synced"),
    createdAt,
    updatedAt: input.updatedAt || createdAt,
    completedAt: normalizeDate(input.completedAt),
    deletedAt: normalizeDate(input.deletedAt)
  };
}

function normalizeReminderPatch(patch = {}) {
  const normalized = {};
  const withAliases = { ...patch };
  if (patch.listId && !patch.listID) withAliases.listID = patch.listId;

  for (const [key, value] of Object.entries(withAliases)) {
    if (!reminderFields.has(key)) continue;
    if (key === "title") normalized[key] = String(value || "").trim();
    else if (key === "dueAt" || key === "snoozedUntil") normalized[key] = normalizeDate(value);
    else if (key === "repeatRule") normalized[key] = normalizeRepeatRule(value);
    else if (key === "snoozeDefault") normalized[key] = normalizeSnoozeDefault(value);
    else if (key === "preReminders") normalized[key] = normalizeAlertStages(value, "preReminder");
    else if (key === "followUps") normalized[key] = normalizeAlertStages(value, "followUp");
    else if (key === "subtasks") normalized[key] = normalizeSubtasks(value);
    else normalized[key] = value;
  }

  return normalized;
}

function normalizeRepeatRule(input = {}) {
  if (!input || typeof input !== "object") {
    return { kind: "none", interval: 1, weekdays: [], endDate: null };
  }
  return {
    kind: stringOr(input.kind, "none"),
    interval: Math.max(1, Number(input.interval) || 1),
    weekdays: Array.isArray(input.weekdays) ? input.weekdays.map(Number).filter((day) => day >= 1 && day <= 7) : [],
    endDate: normalizeDate(input.endDate)
  };
}

function normalizeSnoozeDefault(input = {}) {
  return {
    isEnabled: input.isEnabled !== false,
    value: Math.max(1, Number(input.value) || 1),
    unit: ["hours", "days", "weeks"].includes(input.unit) ? input.unit : "days"
  };
}

function normalizeAlertStages(input = [], fallbackKind) {
  if (!Array.isArray(input)) return [];
  return input.map((stage) => ({
    id: stage.id || crypto.randomUUID(),
    kind: stringOr(stage.kind, fallbackKind),
    offsetSeconds: Math.max(0, Number(stage.offsetSeconds) || 0),
    delivery: stage.delivery === "alarm" ? "alarm" : "notification",
    isEnabled: stage.isEnabled !== false
  }));
}

function normalizeSubtasks(input = []) {
  if (!Array.isArray(input)) return [];
  return input
    .filter((item) => String(item.title || "").trim())
    .map((item, index) => ({
      id: item.id || crypto.randomUUID(),
      title: String(item.title).trim(),
      detail: stringOr(item.detail, ""),
      isCompleted: toBoolean(item.isCompleted),
      sortPosition: Number.isFinite(item.sortPosition) ? item.sortPosition : index,
      completedAt: normalizeDate(item.completedAt)
    }));
}

function findMutableReminder(store, id) {
  const reminder = store.reminders.find((item) => item.id === id);
  if (!reminder) {
    throw new Error(`No reminder found for id ${id}.`);
  }
  return reminder;
}

function recordAudit(store, action, actor, targetID, details = {}) {
  store.audit.push({
    id: crypto.randomUUID(),
    action,
    actor,
    targetID,
    details,
    createdAt: now()
  });
  store.audit = store.audit.slice(-200);
}

function sortReminders(reminders) {
  return reminders.sort((left, right) => {
    if (left.isPinned !== right.isPinned) return left.isPinned ? -1 : 1;
    const leftDue = parseDate(left.snoozedUntil || left.dueAt);
    const rightDue = parseDate(right.snoozedUntil || right.dueAt);
    if (leftDue && rightDue) return leftDue - rightDue;
    if (leftDue) return -1;
    if (rightDue) return 1;
    return parseDate(right.createdAt) > parseDate(left.createdAt) ? 1 : -1;
  });
}

function reminderMatches(reminder, lists, needle) {
  if (!needle) return true;
  const list = lists.find((item) => item.id === reminder.listID);
  const haystack = [
    reminder.title,
    reminder.notes,
    list?.name,
    ...(reminder.subtasks || []).map((subtask) => subtask.title)
  ].join(" ").toLowerCase();
  return haystack.includes(needle);
}

function nextRepeatDate(dueAt, repeatRule = {}) {
  const base = parseDate(dueAt) || new Date();
  const interval = Math.max(1, Number(repeatRule.interval) || 1);
  switch (repeatRule.kind) {
  case "weekly":
    if (Array.isArray(repeatRule.weekdays) && repeatRule.weekdays.length) {
      const weekdays = new Set(repeatRule.weekdays.map(Number).filter((day) => day >= 1 && day <= 7));
      for (let offset = 1; offset <= Math.max(14, interval * 7); offset += 1) {
        const candidate = addDays(base, offset);
        if (weekdays.has(candidate.getDay() + 1)) {
          return candidate.toISOString();
        }
      }
    }
    return addDays(base, interval * 7).toISOString();
  case "monthly": {
    const next = new Date(base);
    next.setMonth(next.getMonth() + interval);
    return next.toISOString();
  }
  case "yearly": {
    const next = new Date(base);
    next.setFullYear(next.getFullYear() + interval);
    return next.toISOString();
  }
  case "custom":
  case "daily":
    return addDays(base, interval).toISOString();
  default:
    return null;
  }
}

function isRepeating(repeatRule = {}) {
  return repeatRule && repeatRule.kind && repeatRule.kind !== "none";
}

function durationToSeconds(input = {}, fallback = {}) {
  if (Number(input.seconds) > 0) {
    return Number(input.seconds);
  }
  const value = Math.max(1, Number(input.value || fallback.value) || 1);
  const unit = input.unit || fallback.unit || "days";
  if (unit === "weeks") return value * 7 * 24 * 60 * 60;
  if (unit === "days") return value * 24 * 60 * 60;
  return value * 60 * 60;
}

function isToday(date) {
  const today = new Date();
  return date.getFullYear() === today.getFullYear()
    && date.getMonth() === today.getMonth()
    && date.getDate() === today.getDate();
}

function startOfToday() {
  const date = new Date();
  date.setHours(0, 0, 0, 0);
  return date;
}

function dateAtHour(date, hour, minute) {
  const next = new Date(date);
  next.setHours(hour, minute, 0, 0);
  return next;
}

function addDays(date, days) {
  const next = new Date(date);
  next.setDate(next.getDate() + days);
  return next;
}

function normalizeDate(value) {
  if (value === null || value === undefined || value === "") return null;
  const date = parseDate(value);
  if (!date) {
    throw new Error(`Invalid date: ${value}. Use an ISO-8601 date string.`);
  }
  return date.toISOString();
}

function parseDate(value) {
  if (!value) return null;
  const date = value instanceof Date ? value : new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

function slug(value) {
  return String(value || "")
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "");
}

function stringOr(value, fallback) {
  return value === undefined || value === null ? fallback : String(value);
}

function now() {
  return new Date().toISOString();
}

function toBoolean(value) {
  return value === true || value === "true" || value === 1 || value === "1";
}
