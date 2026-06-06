const useNeon = Boolean(process.env.DATABASE_URL || process.env.POSTGRES_URL || process.env.NEON_DATABASE_URL);

let activeStorePromise;

export const STORE_PATH = useNeon ? "neon-postgres" : "local-json";

export async function loadStore() {
  return (await activeStore()).loadStore();
}

export async function saveStore(store) {
  return (await activeStore()).saveStore(store);
}

export async function resetStore() {
  return (await activeStore()).resetStore();
}

export async function listTaskLists() {
  return (await activeStore()).listTaskLists();
}

export async function createTaskList(input = {}, actor = "api") {
  return (await activeStore()).createTaskList(input, actor);
}

export async function updateTaskList(id, patch = {}, actor = "api") {
  return (await activeStore()).updateTaskList(id, patch, actor);
}

export async function deleteTaskList(id, actor = "api") {
  return (await activeStore()).deleteTaskList(id, actor);
}

export async function listReminders(options = {}) {
  return (await activeStore()).listReminders(options);
}

export async function getReminder(id) {
  return (await activeStore()).getReminder(id);
}

export async function createReminder(input = {}, actor = "api") {
  return (await activeStore()).createReminder(input, actor);
}

export async function updateReminder(id, patch = {}, actor = "api") {
  return (await activeStore()).updateReminder(id, patch, actor);
}

export async function completeReminder(id, actor = "api") {
  return (await activeStore()).completeReminder(id, actor);
}

export async function snoozeReminder(id, input = {}, actor = "api") {
  return (await activeStore()).snoozeReminder(id, input, actor);
}

export async function deleteReminder(id, options = {}, actor = "api") {
  return (await activeStore()).deleteReminder(id, options, actor);
}

export async function restoreReminder(id, actor = "api") {
  return (await activeStore()).restoreReminder(id, actor);
}

export async function getAuditLog(limit = 50) {
  return (await activeStore()).getAuditLog(limit);
}

export async function findReminderByText(text) {
  return (await activeStore()).findReminderByText(text);
}

export async function applyInterpretedAction(command, actor = "voice") {
  return (await activeStore()).applyInterpretedAction(command, actor);
}

export async function pullSyncChanges(options = {}) {
  const store = await activeStore();
  if (store.pullSyncChanges) {
    return store.pullSyncChanges(options);
  }

  const snapshot = await store.loadStore();
  return {
    serverTime: new Date().toISOString(),
    since: options.since || null,
    lists: snapshot.lists || [],
    reminders: snapshot.reminders || [],
    settings: snapshot.settings || {},
    cursor: new Date().toISOString()
  };
}

export async function pushSyncChanges(payload = {}, actor = "sync") {
  const store = await activeStore();
  if (store.pushSyncChanges) {
    return store.pushSyncChanges(payload, actor);
  }

  const applied = { lists: [], reminders: [] };
  for (const list of payload.lists || payload.changes?.lists || []) {
    try {
      await store.updateTaskList(list.id, list, actor);
    } catch {
      const created = await store.createTaskList(list, actor);
      applied.lists.push(created.id);
      continue;
    }
    applied.lists.push(list.id);
  }

  for (const reminder of payload.reminders || payload.changes?.reminders || []) {
    try {
      await store.updateReminder(reminder.id, reminder, actor);
    } catch {
      const created = await store.createReminder(reminder, actor);
      applied.reminders.push(created.id);
      continue;
    }
    applied.reminders.push(reminder.id);
  }

  const settings = payload.settings || payload.changes?.settings;
  if (settings) {
    const snapshot = await store.loadStore();
    snapshot.settings = { ...(snapshot.settings || {}), ...settings };
    await store.saveStore(snapshot);
    applied.settings = true;
  }

  return {
    serverTime: new Date().toISOString(),
    applied,
    conflicts: []
  };
}

async function activeStore() {
  if (!activeStorePromise) {
    activeStorePromise = useNeon ? import("./neon-store.mjs") : import("./file-store.mjs");
  }
  return activeStorePromise;
}
