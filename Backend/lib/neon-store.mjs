import crypto from "node:crypto";
import { neon } from "@neondatabase/serverless";

const connectionString = process.env.DATABASE_URL || process.env.POSTGRES_URL || process.env.NEON_DATABASE_URL;
const sql = neon(connectionString);
const localTimeZone = Intl.DateTimeFormat().resolvedOptions().timeZone || "America/Phoenix";
const ownerID = process.env.DOIT_OWNER_ID || "default";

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
  "calendarSyncStatus",
  "createdAt",
  "updatedAt",
  "completedAt",
  "deletedAt"
]);

let schemaReady;

export async function loadStore() {
  await ensureSchema();
  return {
    version: 1,
    createdAt: null,
    updatedAt: new Date().toISOString(),
    settings: await getSettings(),
    lists: await listTaskLists({ includeDeleted: true }),
    reminders: await listReminders({ status: "all", includeDeleted: true }),
    audit: await getAuditLog(100)
  };
}

export async function saveStore(store = {}) {
  await ensureSchema();
  await resetStore();
  for (const list of store.lists || []) {
    await createTaskList(list, "import");
  }
  for (const reminder of store.reminders || []) {
    await createReminder(reminder, "import");
  }
  if (store.settings) {
    await saveSettings(store.settings);
  }
  return loadStore();
}

export async function resetStore() {
  await ensureSchema();
  await sql`delete from do_it_audit where owner_id = ${ownerID}`;
  await sql`delete from do_it_reminders where owner_id = ${ownerID}`;
  await sql`delete from do_it_lists where owner_id = ${ownerID}`;
  await saveSettings(defaultSettings());

  for (const list of seedLists()) {
    await createTaskList(list, "seed");
  }

  for (const reminder of seedReminders()) {
    await createReminder(reminder, "seed");
  }

  return loadStore();
}

export async function listTaskLists(options = {}) {
  await ensureSchema();
  const rows = options.includeDeleted
    ? await sql`select * from do_it_lists where owner_id = ${ownerID} order by sort_position asc, created_at asc`
    : await sql`select * from do_it_lists where owner_id = ${ownerID} and deleted_at is null order by sort_position asc, created_at asc`;
  return rows.map(rowToList);
}

export async function createTaskList(input = {}, actor = "api") {
  await ensureSchema();
  const list = normalizeTaskList(input, Number(input.sortPosition) || 0);
  if (!list.name) {
    throw new Error("List name is required.");
  }

  await sql`
    insert into do_it_lists (
      owner_id, id, name, subtitle, symbol_name, color, is_visible, sort_position, created_at, updated_at, deleted_at
    ) values (
      ${ownerID}, ${list.id}, ${list.name}, ${list.subtitle}, ${list.symbolName}, ${list.color},
      ${list.isVisible}, ${list.sortPosition}, ${now()}, ${now()}, ${list.deletedAt || null}
    )
    on conflict (owner_id, id) do update set
      name = excluded.name,
      subtitle = excluded.subtitle,
      symbol_name = excluded.symbol_name,
      color = excluded.color,
      is_visible = excluded.is_visible,
      sort_position = excluded.sort_position,
      updated_at = excluded.updated_at,
      deleted_at = excluded.deleted_at
  `;
  await recordAudit("list.created", actor, list.id, { name: list.name });
  return getTaskList(list.id);
}

export async function updateTaskList(id, patch = {}, actor = "api") {
  await ensureSchema();
  const existing = await getTaskList(id);
  const next = normalizeTaskList({ ...existing, ...patch, id }, existing.sortPosition);
  await sql`
    update do_it_lists set
      name = ${next.name},
      subtitle = ${next.subtitle},
      symbol_name = ${next.symbolName},
      color = ${next.color},
      is_visible = ${next.isVisible},
      sort_position = ${next.sortPosition},
      updated_at = ${now()},
      deleted_at = ${next.deletedAt || null}
    where owner_id = ${ownerID} and id = ${id}
  `;
  await recordAudit("list.updated", actor, id, { fields: Object.keys(patch) });
  return getTaskList(id);
}

export async function deleteTaskList(id, actor = "api") {
  await ensureSchema();
  const activeReminders = await sql`
    select count(*)::int as count
    from do_it_reminders
    where owner_id = ${ownerID} and list_id = ${id} and status != 'deleted'
  `;
  if ((activeReminders[0]?.count || 0) > 0) {
    throw new Error("Move or delete reminders in this list before deleting the list.");
  }
  await sql`update do_it_lists set deleted_at = ${now()}, updated_at = ${now()} where owner_id = ${ownerID} and id = ${id}`;
  await recordAudit("list.deleted", actor, id);
  return { id, deleted: true };
}

export async function listReminders(options = {}) {
  await ensureSchema();
  const rows = await sql`select * from do_it_reminders where owner_id = ${ownerID} order by is_pinned desc, due_at asc nulls last, created_at desc`;
  let reminders = rows.map(rowToReminder);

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
      const due = parseDate(reminder.snoozedUntil || reminder.dueAt);
      return !due || isToday(due) || due < new Date();
    });
  }
  if (options.view === "upcoming") {
    reminders = reminders.filter((reminder) => {
      const due = parseDate(reminder.snoozedUntil || reminder.dueAt);
      return !due || due >= startOfToday();
    });
  }
  if (options.query) {
    const needle = String(options.query).trim().toLowerCase();
    reminders = reminders.filter((reminder) => reminderMatches(reminder, needle));
  }

  return sortReminders(reminders);
}

export async function getReminder(id) {
  await ensureSchema();
  const rows = await sql`select * from do_it_reminders where owner_id = ${ownerID} and id = ${id} limit 1`;
  if (!rows.length) {
    throw new Error(`No reminder found for id ${id}.`);
  }
  return rowToReminder(rows[0]);
}

export async function createReminder(input = {}, actor = "api") {
  await ensureSchema();
  const reminder = normalizeReminder(input, await listTaskLists(), actor, Boolean(input.id));
  await upsertReminder(reminder);
  await recordAudit("reminder.created", actor, reminder.id, { title: reminder.title });
  return getReminder(reminder.id);
}

export async function updateReminder(id, patch = {}, actor = "api") {
  await ensureSchema();
  const existing = await getReminder(id);
  const normalizedPatch = normalizeReminderPatch(patch);
  const next = normalizeReminder({ ...existing, ...normalizedPatch, id, updatedAt: now() }, await listTaskLists(), actor, true);
  await upsertReminder(next);
  await recordAudit("reminder.updated", actor, id, { fields: Object.keys(normalizedPatch) });
  return getReminder(id);
}

export async function completeReminder(id, actor = "api") {
  const reminder = await getReminder(id);
  if (isRepeating(reminder.repeatRule) && reminder.dueAt) {
    reminder.dueAt = nextRepeatDate(reminder.dueAt, reminder.repeatRule);
    reminder.snoozedUntil = null;
    reminder.status = "active";
    reminder.completedAt = null;
    reminder.subtasks = reminder.subtasks.map((subtask) => ({ ...subtask, isCompleted: false, completedAt: null }));
  } else {
    reminder.status = "completed";
    reminder.completedAt = now();
    reminder.subtasks = reminder.subtasks.map((subtask) => ({ ...subtask, isCompleted: true, completedAt: subtask.completedAt || now() }));
  }
  reminder.updatedAt = now();
  await upsertReminder(reminder);
  await recordAudit("reminder.completed", actor, id);
  return getReminder(id);
}

export async function snoozeReminder(id, input = {}, actor = "api") {
  const reminder = await getReminder(id);
  const until = input.until ? parseDate(input.until) : null;
  const seconds = until ? null : durationToSeconds(input, reminder.snoozeDefault);
  reminder.status = "snoozed";
  reminder.snoozedUntil = (until || new Date(Date.now() + Math.max(seconds, 60) * 1000)).toISOString();
  reminder.updatedAt = now();
  await upsertReminder(reminder);
  await recordAudit("reminder.snoozed", actor, id, { snoozedUntil: reminder.snoozedUntil });
  return getReminder(id);
}

export async function deleteReminder(id, options = {}, actor = "api") {
  await ensureSchema();
  if (toBoolean(options.hard)) {
    const reminder = await getReminder(id);
    await sql`delete from do_it_reminders where owner_id = ${ownerID} and id = ${id}`;
    await recordAudit("reminder.hard_deleted", actor, id);
    return { id, deleted: true, hard: true, reminder };
  }
  await sql`update do_it_reminders set status = 'deleted', deleted_at = ${now()}, updated_at = ${now()} where owner_id = ${ownerID} and id = ${id}`;
  await recordAudit("reminder.deleted", actor, id);
  return getReminder(id);
}

export async function restoreReminder(id, actor = "api") {
  await sql`update do_it_reminders set status = 'active', deleted_at = null, updated_at = ${now()} where owner_id = ${ownerID} and id = ${id}`;
  await recordAudit("reminder.restored", actor, id);
  return getReminder(id);
}

export async function getAuditLog(limit = 50) {
  await ensureSchema();
  const rows = await sql`
    select event_type, actor, entity_id, payload, created_at
    from do_it_audit
    where owner_id = ${ownerID}
    order by created_at desc
    limit ${Math.max(1, Number(limit) || 50)}
  `;
  return rows.map((row) => ({
    type: row.event_type,
    actor: row.actor,
    entityID: row.entity_id,
    payload: row.payload || {},
    createdAt: iso(row.created_at)
  }));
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
    return { action: command.action, reminder: await createReminder(command.reminder || {}, actor) };
  case "complete_reminder": {
    const target = await resolveReminderTarget(command);
    return { action: command.action, reminder: await completeReminder(target.id, actor) };
  }
  case "snooze_reminder": {
    const target = await resolveReminderTarget(command);
    return { action: command.action, reminder: await snoozeReminder(target.id, command.snooze || {}, actor) };
  }
  case "delete_reminder": {
    const target = await resolveReminderTarget(command);
    return { action: command.action, reminder: await deleteReminder(target.id, {}, actor) };
  }
  case "query_reminders":
    return { action: command.action, reminders: await listReminders(command.query || {}) };
  default:
    throw new Error(`Unsupported voice action: ${command.action || "unknown"}.`);
  }
}

export async function pullSyncChanges(options = {}) {
  await ensureSchema();
  const since = parseDate(options.since);
  const listRows = since
    ? await sql`select * from do_it_lists where owner_id = ${ownerID} and updated_at > ${since.toISOString()} order by updated_at asc`
    : await sql`select * from do_it_lists where owner_id = ${ownerID} order by updated_at asc`;
  const reminderRows = since
    ? await sql`select * from do_it_reminders where owner_id = ${ownerID} and updated_at > ${since.toISOString()} order by updated_at asc`
    : await sql`select * from do_it_reminders where owner_id = ${ownerID} order by updated_at asc`;
  const serverTime = now();
  return {
    serverTime,
    since: options.since || null,
    lists: listRows.map(rowToList),
    reminders: reminderRows.map(rowToReminder),
    settings: await getSettings(),
    cursor: serverTime
  };
}

export async function pushSyncChanges(payload = {}, actor = "sync") {
  await ensureSchema();
  const lists = payload.lists || payload.changes?.lists || [];
  const reminders = payload.reminders || payload.changes?.reminders || [];
  const applied = { lists: [], reminders: [] };
  const conflicts = [];

  for (const incoming of lists) {
    const existingRows = await sql`select updated_at from do_it_lists where owner_id = ${ownerID} and id = ${incoming.id} limit 1`;
    if (existingRows.length && isRemoteNewer(existingRows[0].updated_at, incoming.updatedAt)) {
      conflicts.push({ type: "list", id: incoming.id, reason: "remote_newer" });
      continue;
    }
    await createTaskList(incoming, actor);
    applied.lists.push(incoming.id);
  }

  for (const incoming of reminders) {
    const existingRows = await sql`select updated_at from do_it_reminders where owner_id = ${ownerID} and id = ${incoming.id} limit 1`;
    if (existingRows.length && isRemoteNewer(existingRows[0].updated_at, incoming.updatedAt)) {
      conflicts.push({ type: "reminder", id: incoming.id, reason: "remote_newer" });
      continue;
    }
    await createReminder(incoming, actor);
    applied.reminders.push(incoming.id);
  }

  if (payload.settings || payload.changes?.settings) {
    await saveSettings(payload.settings || payload.changes.settings);
  }

  return {
    serverTime: now(),
    applied,
    conflicts
  };
}

async function ensureSchema() {
  if (!schemaReady) {
    schemaReady = createSchema();
  }
  return schemaReady;
}

async function createSchema() {
  await sql`
    create table if not exists do_it_settings (
      owner_id text primary key,
      settings jsonb not null default '{}'::jsonb,
      updated_at timestamptz not null default now()
    )
  `;
  await sql`
    create table if not exists do_it_lists (
      owner_id text not null,
      id text not null,
      name text not null,
      subtitle text not null default '',
      symbol_name text not null default 'checklist',
      color text not null default 'pastelBlue',
      is_visible boolean not null default true,
      sort_position integer not null default 0,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now(),
      deleted_at timestamptz,
      primary key (owner_id, id)
    )
  `;
  await sql`
    create table if not exists do_it_reminders (
      owner_id text not null,
      id text not null,
      title text not null,
      notes text not null default '',
      list_id text,
      due_at timestamptz,
      timezone_identifier text not null default 'UTC',
      repeat_rule jsonb not null default '{}'::jsonb,
      color text not null default 'pastelBlue',
      is_urgent boolean not null default false,
      is_pinned boolean not null default false,
      status text not null default 'active',
      source text not null default 'api',
      snooze_default jsonb not null default '{}'::jsonb,
      snoozed_until timestamptz,
      pre_reminders jsonb not null default '[]'::jsonb,
      follow_ups jsonb not null default '[]'::jsonb,
      subtasks jsonb not null default '[]'::jsonb,
      external_calendar_event_id text,
      calendar_sync_status text not null default 'Not synced',
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now(),
      completed_at timestamptz,
      deleted_at timestamptz,
      primary key (owner_id, id)
    )
  `;
  await sql`
    create table if not exists do_it_audit (
      id text primary key,
      owner_id text not null,
      event_type text not null,
      actor text not null,
      entity_id text,
      payload jsonb not null default '{}'::jsonb,
      created_at timestamptz not null default now()
    )
  `;
  await sql`
    insert into do_it_settings (owner_id, settings, updated_at)
    values (${ownerID}, ${JSON.stringify(defaultSettings())}::jsonb, ${now()})
    on conflict (owner_id) do nothing
  `;

  for (const list of seedLists()) {
    await sql`
      insert into do_it_lists (
        owner_id, id, name, subtitle, symbol_name, color, is_visible, sort_position, created_at, updated_at, deleted_at
      ) values (
        ${ownerID}, ${list.id}, ${list.name}, ${list.subtitle}, ${list.symbolName}, ${list.color},
        ${list.isVisible}, ${list.sortPosition}, ${now()}, ${now()}, null
      )
      on conflict (owner_id, id) do nothing
    `;
  }
}

async function getTaskList(id) {
  const rows = await sql`select * from do_it_lists where owner_id = ${ownerID} and id = ${id} limit 1`;
  if (!rows.length) {
    throw new Error(`No list found for id ${id}.`);
  }
  return rowToList(rows[0]);
}

async function getSettings() {
  const rows = await sql`select settings from do_it_settings where owner_id = ${ownerID} limit 1`;
  return { ...defaultSettings(), ...(rows[0]?.settings || {}) };
}

async function saveSettings(settings = {}) {
  await sql`
    insert into do_it_settings (owner_id, settings, updated_at)
    values (${ownerID}, ${JSON.stringify({ ...defaultSettings(), ...settings })}::jsonb, ${now()})
    on conflict (owner_id) do update set settings = excluded.settings, updated_at = excluded.updated_at
  `;
}

async function upsertReminder(reminder) {
  await sql`
    insert into do_it_reminders (
      owner_id, id, title, notes, list_id, due_at, timezone_identifier, repeat_rule, color,
      is_urgent, is_pinned, status, source, snooze_default, snoozed_until, pre_reminders,
      follow_ups, subtasks, external_calendar_event_id, calendar_sync_status, created_at,
      updated_at, completed_at, deleted_at
    ) values (
      ${ownerID}, ${reminder.id}, ${reminder.title}, ${reminder.notes}, ${reminder.listID},
      ${reminder.dueAt}, ${reminder.timezoneIdentifier}, ${JSON.stringify(reminder.repeatRule)}::jsonb,
      ${reminder.color}, ${reminder.isUrgent}, ${reminder.isPinned}, ${reminder.status},
      ${reminder.source}, ${JSON.stringify(reminder.snoozeDefault)}::jsonb, ${reminder.snoozedUntil},
      ${JSON.stringify(reminder.preReminders)}::jsonb, ${JSON.stringify(reminder.followUps)}::jsonb,
      ${JSON.stringify(reminder.subtasks)}::jsonb, ${reminder.externalCalendarEventID},
      ${reminder.calendarSyncStatus}, ${reminder.createdAt}, ${reminder.updatedAt},
      ${reminder.completedAt}, ${reminder.deletedAt}
    )
    on conflict (owner_id, id) do update set
      title = excluded.title,
      notes = excluded.notes,
      list_id = excluded.list_id,
      due_at = excluded.due_at,
      timezone_identifier = excluded.timezone_identifier,
      repeat_rule = excluded.repeat_rule,
      color = excluded.color,
      is_urgent = excluded.is_urgent,
      is_pinned = excluded.is_pinned,
      status = excluded.status,
      source = excluded.source,
      snooze_default = excluded.snooze_default,
      snoozed_until = excluded.snoozed_until,
      pre_reminders = excluded.pre_reminders,
      follow_ups = excluded.follow_ups,
      subtasks = excluded.subtasks,
      external_calendar_event_id = excluded.external_calendar_event_id,
      calendar_sync_status = excluded.calendar_sync_status,
      updated_at = excluded.updated_at,
      completed_at = excluded.completed_at,
      deleted_at = excluded.deleted_at
  `;
}

async function recordAudit(eventType, actor, entityID, payload = {}) {
  await sql`
    insert into do_it_audit (id, owner_id, event_type, actor, entity_id, payload, created_at)
    values (${crypto.randomUUID()}, ${ownerID}, ${eventType}, ${actor}, ${entityID || null}, ${JSON.stringify(payload)}::jsonb, ${now()})
  `;
}

async function resolveReminderTarget(command) {
  if (command.id) return getReminder(command.id);
  const target = await findReminderByText(command.title || command.query?.query);
  if (!target) throw new Error("Could not find a matching reminder.");
  return target;
}

function normalizeTaskList(input = {}, index = 0) {
  return {
    id: stringOr(input.id, slug(input.name) || crypto.randomUUID()),
    name: stringOr(input.name, "").trim(),
    subtitle: stringOr(input.subtitle, ""),
    symbolName: stringOr(input.symbolName || input.symbol_name, "checklist"),
    color: stringOr(input.color, "pastelBlue"),
    isVisible: input.isVisible ?? input.is_visible ?? true,
    sortPosition: Number.isFinite(Number(input.sortPosition ?? input.sort_position)) ? Number(input.sortPosition ?? input.sort_position) : index,
    createdAt: normalizeDate(input.createdAt || input.created_at) || now(),
    updatedAt: normalizeDate(input.updatedAt || input.updated_at) || now(),
    deletedAt: normalizeDate(input.deletedAt || input.deleted_at)
  };
}

function normalizeReminder(input = {}, lists = [], actor = "api", allowExistingID = false) {
  const title = stringOr(input.title, "").trim();
  if (!title) throw new Error("Reminder title is required.");
  const createdAt = normalizeDate(input.createdAt || input.created_at) || now();
  const defaultListID = lists?.[0]?.id || null;
  return {
    id: allowExistingID && input.id ? input.id : crypto.randomUUID(),
    title,
    notes: stringOr(input.notes, ""),
    listID: stringOr(input.listID || input.listId || input.list_id, defaultListID),
    dueAt: normalizeDate(input.dueAt || input.due_at),
    timezoneIdentifier: stringOr(input.timezoneIdentifier || input.timezone_identifier, localTimeZone),
    repeatRule: normalizeRepeatRule(input.repeatRule || input.repeat_rule),
    color: stringOr(input.color, "pastelBlue"),
    isUrgent: toBoolean(input.isUrgent ?? input.is_urgent),
    isPinned: toBoolean(input.isPinned ?? input.is_pinned),
    status: stringOr(input.status, "active"),
    source: stringOr(input.source, actor),
    snoozeDefault: normalizeSnoozeDefault(input.snoozeDefault || input.snooze_default),
    snoozedUntil: normalizeDate(input.snoozedUntil || input.snoozed_until),
    preReminders: normalizeAlertStages(input.preReminders || input.pre_reminders, "preReminder"),
    followUps: normalizeAlertStages(input.followUps || input.follow_ups, "followUp"),
    subtasks: normalizeSubtasks(input.subtasks),
    externalCalendarEventID: input.externalCalendarEventID || input.external_calendar_event_id || null,
    calendarSyncStatus: stringOr(input.calendarSyncStatus || input.calendar_sync_status, "Not synced"),
    createdAt,
    updatedAt: normalizeDate(input.updatedAt || input.updated_at) || createdAt,
    completedAt: normalizeDate(input.completedAt || input.completed_at),
    deletedAt: normalizeDate(input.deletedAt || input.deleted_at)
  };
}

function normalizeReminderPatch(patch = {}) {
  const normalized = {};
  const withAliases = { ...patch };
  if (patch.listId && !patch.listID) withAliases.listID = patch.listId;
  for (const [key, value] of Object.entries(withAliases)) {
    if (!reminderFields.has(key)) continue;
    normalized[key] = value;
  }
  return normalized;
}

function rowToList(row) {
  return {
    id: row.id,
    name: row.name,
    subtitle: row.subtitle,
    symbolName: row.symbol_name,
    color: row.color,
    isVisible: row.is_visible,
    sortPosition: row.sort_position,
    createdAt: iso(row.created_at),
    updatedAt: iso(row.updated_at),
    deletedAt: iso(row.deleted_at)
  };
}

function rowToReminder(row) {
  return {
    id: row.id,
    title: row.title,
    notes: row.notes,
    listID: row.list_id,
    dueAt: iso(row.due_at),
    timezoneIdentifier: row.timezone_identifier,
    repeatRule: row.repeat_rule || { kind: "none", interval: 1, weekdays: [], endDate: null },
    color: row.color,
    isUrgent: row.is_urgent,
    isPinned: row.is_pinned,
    status: row.status,
    source: row.source,
    snoozeDefault: row.snooze_default || { isEnabled: true, value: 1, unit: "days" },
    snoozedUntil: iso(row.snoozed_until),
    preReminders: row.pre_reminders || [],
    followUps: row.follow_ups || [],
    subtasks: row.subtasks || [],
    externalCalendarEventID: row.external_calendar_event_id,
    calendarSyncStatus: row.calendar_sync_status,
    createdAt: iso(row.created_at),
    updatedAt: iso(row.updated_at),
    completedAt: iso(row.completed_at),
    deletedAt: iso(row.deleted_at)
  };
}

function seedLists() {
  return [
    { id: "personal", name: "Personal", subtitle: "Personal plans", symbolName: "person.fill", color: "pastelYellow", isVisible: true, sortPosition: 0 },
    { id: "work", name: "Work", subtitle: "Work items", symbolName: "briefcase.fill", color: "pastelBlue", isVisible: true, sortPosition: 1 },
    { id: "health", name: "Health", subtitle: "Health routines", symbolName: "heart.fill", color: "pastelGreen", isVisible: true, sortPosition: 2 }
  ];
}

function seedReminders() {
  const createdAt = now();
  return [
    {
      id: crypto.randomUUID(),
      title: "Morning Routine",
      notes: "Do it all!",
      listID: "health",
      dueAt: new Date(Date.now() + 3 * 60 * 1000).toISOString(),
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
    }
  ];
}

function defaultSettings() {
  return {
    notificationsEnabled: true,
    calendarIntegrationEnabled: false,
    emailIntegrationEnabled: false,
    apiAccessEnabled: true,
    mcpAccessEnabled: true,
    voiceAutoCreateEnabled: false
  };
}

function normalizeRepeatRule(input = {}) {
  if (!input || typeof input !== "object") return { kind: "none", interval: 1, weekdays: [], endDate: null };
  return {
    kind: stringOr(input.kind, "none"),
    interval: Math.max(1, Number(input.interval) || 1),
    customUnit: ["hours", "days", "weeks"].includes(input.customUnit) ? input.customUnit : "days",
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
      sortPosition: Number.isFinite(Number(item.sortPosition)) ? Number(item.sortPosition) : index,
      completedAt: normalizeDate(item.completedAt)
    }));
}

function sortReminders(reminders) {
  return reminders.sort((left, right) => {
    if (left.isPinned !== right.isPinned) return left.isPinned ? -1 : 1;
    const leftDue = parseDate(left.snoozedUntil || left.dueAt);
    const rightDue = parseDate(right.snoozedUntil || right.dueAt);
    if (leftDue && rightDue) return leftDue - rightDue;
    if (leftDue) return -1;
    if (rightDue) return 1;
    return parseDate(right.createdAt) - parseDate(left.createdAt);
  });
}

function reminderMatches(reminder, needle) {
  return reminder.title.toLowerCase().includes(needle)
    || reminder.notes.toLowerCase().includes(needle)
    || reminder.subtasks.some((subtask) => subtask.title.toLowerCase().includes(needle));
}

function isRepeating(rule = {}) {
  return rule.kind && rule.kind !== "none";
}

function nextRepeatDate(value, rule = {}) {
  const date = parseDate(value) || new Date();
  const interval = Math.max(1, Number(rule.interval) || 1);
  switch (rule.kind) {
  case "daily":
    date.setDate(date.getDate() + interval);
    break;
  case "weekly":
    if (Array.isArray(rule.weekdays) && rule.weekdays.length) {
      const weekdays = new Set(rule.weekdays.map(Number).filter((day) => day >= 1 && day <= 7));
      for (let offset = 1; offset <= Math.max(14, interval * 7); offset += 1) {
        const candidate = addDays(date, offset);
        if (weekdays.has(candidate.getDay() + 1)) {
          return candidate.toISOString();
        }
      }
    }
    date.setDate(date.getDate() + interval * 7);
    break;
  case "monthly":
    date.setMonth(date.getMonth() + interval);
    break;
  case "yearly":
    date.setFullYear(date.getFullYear() + interval);
    break;
  case "custom":
    if (rule.customUnit === "hours") date.setHours(date.getHours() + interval);
    else if (rule.customUnit === "weeks") date.setDate(date.getDate() + interval * 7);
    else date.setDate(date.getDate() + interval);
    break;
  }
  return date.toISOString();
}

function addDays(date, days) {
  const next = new Date(date);
  next.setDate(next.getDate() + days);
  return next;
}

function durationToSeconds(input = {}, fallback = {}) {
  if (Number.isFinite(Number(input.seconds))) return Number(input.seconds);
  const value = Math.max(1, Number(input.value || fallback.value) || 1);
  const unit = input.unit || fallback.unit || "days";
  if (unit === "hours") return value * 60 * 60;
  if (unit === "weeks") return value * 7 * 24 * 60 * 60;
  return value * 24 * 60 * 60;
}

function isRemoteNewer(remoteUpdatedAt, localUpdatedAt) {
  const remote = parseDate(remoteUpdatedAt);
  const local = parseDate(localUpdatedAt);
  return remote && local && remote > local;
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

function normalizeDate(value) {
  if (!value) return null;
  const date = value instanceof Date ? value : new Date(value);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

function parseDate(value) {
  if (!value) return null;
  const date = value instanceof Date ? value : new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

function iso(value) {
  return normalizeDate(value);
}

function now() {
  return new Date().toISOString();
}

function toBoolean(value) {
  if (typeof value === "boolean") return value;
  if (typeof value === "string") return ["true", "1", "yes", "on"].includes(value.toLowerCase());
  return Boolean(value);
}

function stringOr(value, fallback = "") {
  const text = value === undefined || value === null ? fallback : String(value);
  return text;
}

function slug(value) {
  return String(value || "").trim().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
}
