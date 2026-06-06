import { listReminders, listTaskLists } from "./store.mjs";

export async function interpretCommand(text, context = {}) {
  const cleaned = String(text || "").trim();
  if (!cleaned) {
    throw new Error("Voice command text is required.");
  }

  const modelResult = await tryModelInterpreter(cleaned, context);
  if (modelResult) {
    return {
      interpreter: "model",
      confidence: modelResult.confidence ?? 0.85,
      ...modelResult
    };
  }

  return {
    interpreter: "rules",
    ...await interpretWithRules(cleaned, context)
  };
}

async function tryModelInterpreter(text, context) {
  const endpoint = process.env.DOIT_AI_TRANSLATION_ENDPOINT;
  if (!endpoint) return null;

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), Number(process.env.DOIT_AI_TRANSLATION_TIMEOUT_MS) || 8000);

  try {
    const response = await fetch(endpoint, {
      method: "POST",
      signal: controller.signal,
      headers: {
        "Content-Type": "application/json",
        ...(process.env.DOIT_AI_TRANSLATION_TOKEN ? { Authorization: `Bearer ${process.env.DOIT_AI_TRANSLATION_TOKEN}` } : {})
      },
      body: JSON.stringify({
        task: "Translate natural language into one Do It Done reminder command.",
        text,
        contract: {
          action: "create_reminder | update_reminder | complete_reminder | snooze_reminder | delete_reminder | query_reminders",
          reminder: "Required for create/update actions.",
          id: "Preferred existing reminder id for mutating actions.",
          title: "Fallback target title for mutating actions.",
          snooze: "Optional snooze duration object."
        },
        context
      })
    });

    if (!response.ok) {
      throw new Error(`Model interpreter returned ${response.status}.`);
    }
    return await response.json();
  } finally {
    clearTimeout(timeout);
  }
}

async function interpretWithRules(text, context = {}) {
  const lower = text.toLowerCase();
  const reminders = context.reminders || await listReminders({ status: "active" });
  const lists = context.lists || await listTaskLists();

  if (startsWithAny(lower, ["complete ", "finish ", "mark done ", "done with "])) {
    const target = extractTarget(text, ["complete", "finish", "mark done", "done with"]);
    return targetAction("complete_reminder", target, reminders);
  }

  if (startsWithAny(lower, ["delete ", "remove "])) {
    const target = extractTarget(text, ["delete", "remove"]);
    return targetAction("delete_reminder", target, reminders);
  }

  if (startsWithAny(lower, ["snooze ", "delay "])) {
    const target = extractTarget(text, ["snooze", "delay"]);
    return {
      ...targetAction("snooze_reminder", target, reminders),
      snooze: parseDuration(lower) || { value: 1, unit: "hours" }
    };
  }

  if (lower.includes("what") || lower.includes("show") || lower.includes("list")) {
    return {
      action: "query_reminders",
      confidence: 0.65,
      query: {
        status: "active",
        view: lower.includes("today") ? "today" : undefined,
        query: cleanQuery(text)
      },
      explanation: "Read active reminders matching the request."
    };
  }

  const reminder = buildReminderDraft(text, lists);
  return {
    action: "create_reminder",
    confidence: 0.72,
    reminder,
    explanation: "Create a reminder from the spoken command."
  };
}

function buildReminderDraft(text, lists) {
  const lower = text.toLowerCase();
  const title = extractTitle(text);
  const repeatRule = parseRepeatRule(lower);
  const dueAt = alignDueDate(parseDueDate(text), repeatRule);
  const subtasks = extractSubtasks(text).map((title, index) => ({
    title,
    detail: "",
    isCompleted: false,
    sortPosition: index
  }));
  const list = lists.find((item) => lower.includes(item.name.toLowerCase())) || lists.find((item) => item.id === "personal") || lists[0];

  return {
    title,
    notes: "",
    listID: list?.id,
    dueAt,
    timezoneIdentifier: Intl.DateTimeFormat().resolvedOptions().timeZone || "America/Phoenix",
    repeatRule,
    color: lower.includes("routine") ? "pastelPink" : "pastelBlue",
    isUrgent: lower.includes("urgent") || lower.includes("alarm"),
    isPinned: lower.includes("pin "),
    source: "voice",
    snoozeDefault: { isEnabled: true, value: 1, unit: "days" },
    preReminders: parsePreReminders(lower),
    followUps: parseFollowUps(lower),
    subtasks
  };
}

function alignDueDate(dueAt, repeatRule = {}) {
  if (!dueAt) return null;
  const selectedWeekdays = Array.isArray(repeatRule.weekdays)
    ? repeatRule.weekdays.map(Number).filter((day) => day >= 1 && day <= 7)
    : [];
  const now = new Date();
  const base = new Date(dueAt);

  if (Number.isNaN(base.getTime())) return dueAt;

  if (repeatRule.kind === "weekly" && selectedWeekdays.length) {
    const selected = new Set(selectedWeekdays);
    for (let offset = 0; offset <= 14; offset += 1) {
      const candidate = addDays(base, offset);
      if (candidate <= now) continue;
      if (selected.has(candidate.getDay() + 1)) {
        return candidate.toISOString();
      }
    }
  }

  if (base <= now) {
    if (repeatRule.kind === "daily") return addDays(base, 1).toISOString();
    if (repeatRule.kind === "weekly") return addDays(base, 7).toISOString();
  }

  return base.toISOString();
}

function targetAction(action, target, reminders) {
  const matched = findBestMatch(target, reminders);
  return {
    action,
    confidence: matched ? 0.82 : 0.48,
    id: matched?.id,
    title: target,
    explanation: matched ? `Matched "${matched.title}".` : "No exact reminder match found; client should ask for confirmation."
  };
}

function findBestMatch(target, reminders) {
  const needle = String(target || "").trim().toLowerCase();
  if (!needle) return null;
  return reminders.find((reminder) => reminder.title.toLowerCase() === needle)
    || reminders.find((reminder) => reminder.title.toLowerCase().includes(needle))
    || reminders.find((reminder) => needle.includes(reminder.title.toLowerCase()));
}

function extractTarget(text, verbs) {
  let target = text;
  for (const verb of verbs) {
    const pattern = new RegExp(`^\\s*${escapeRegExp(verb)}\\s+`, "i");
    target = target.replace(pattern, "");
  }
  return target.replace(/\s+(today|tomorrow|for.+|in\s+\d+.+)$/i, "").trim();
}

function extractTitle(text) {
  let title = text
    .replace(/^\s*(create|add|remind me to|remind me|make|schedule)\s+/i, "")
    .replace(/^\s*(a|an|the)?\s*reminder\s+(to\s+)?/i, "")
    .replace(/\b(routine\s+)?(sun(?:day)?|mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?)\s+(through|thru|to|-)\s+(sun(?:day)?|mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?)(\s+(mornings?|afternoons?|evenings?|nights?))?\b/ig, "")
    .replace(/^\s*routine\s+/i, "")
    .replace(/^\s*to\s+/i, "")
    .replace(/\burgent\b/ig, "")
    .replace(/\balarm\b/ig, "")
    .replace(/^(a|an)\s+/i, "")
    .trim();

  const toMatch = title.match(/\s+to\s+(.+)$/i);
  if (toMatch) {
    title = toMatch[1].trim();
  }

  title = title
    .replace(/\s+with\s+.+$/i, "")
    .replace(/\s+(for|at|by|tomorrow|today|tonight|every day|daily).+$/i, "")
    .trim();

  if (!title) title = "New Reminder";
  if (/morning routine/i.test(title)) return "Morning Routine";
  return cleanReminderTitle(title);
}

function extractSubtasks(text) {
  const match = text.match(/\bwith\s+(.+)$/i);
  if (!match) return [];
  return match[1]
    .replace(/\bfollow ups?.+$/i, "")
    .split(/\s*,\s*|\s+and\s+/i)
    .map(cleanChecklistTitle)
    .filter(Boolean)
    .map((item) => item.replace(/^./, (character) => character.toUpperCase()));
}

function parseDueDate(text) {
  const lower = text.toLowerCase();
  const now = new Date();
  const date = new Date(now);

  if (lower.includes("tomorrow")) {
    date.setDate(date.getDate() + 1);
  } else if (lower.includes("next week")) {
    date.setDate(date.getDate() + 7);
  }

  if (lower.includes("tonight")) {
    date.setHours(20, 0, 0, 0);
  }

  const timeMatch = lower.match(/\b(?:at|by|for)\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b/);
  if (timeMatch) {
    let hour = Number(timeMatch[1]);
    const minute = Number(timeMatch[2] || 0);
    const meridiem = timeMatch[3];
    if (meridiem === "pm" && hour < 12) hour += 12;
    if (meridiem === "am" && hour === 12) hour = 0;
    date.setHours(hour, minute, 0, 0);
    if (!lower.includes("today") && !lower.includes("tomorrow") && date < now) {
      date.setDate(date.getDate() + 1);
    }
    return date.toISOString();
  }

  const duration = parseDuration(lower);
  if (duration) {
    return new Date(Date.now() + durationSeconds(duration) * 1000).toISOString();
  }

  return null;
}

function parseRepeatRule(lower) {
  const mentionsDaily = lower.includes("daily") || lower.includes("every day") || lower.includes("everyday");
  const included = includedWeekdays(lower);
  const excluded = excludedWeekdays(lower);
  let selectedWeekdays = mentionsDaily ? new Set([1, 2, 3, 4, 5, 6, 7]) : included;

  if (mentionsDaily && included.size) {
    selectedWeekdays = included;
  }

  for (const day of excluded) {
    selectedWeekdays.delete(day);
  }

  if (selectedWeekdays.size) {
    const weekdays = Array.from(selectedWeekdays).sort((left, right) => left - right);
    if (mentionsDaily && weekdays.length === 7) {
      return { kind: "daily", interval: 1, weekdays: [], endDate: null };
    }
    return { kind: "weekly", interval: 1, weekdays, endDate: null };
  }

  if (lower.includes("daily") || lower.includes("every day")) {
    return { kind: "daily", interval: 1, weekdays: [], endDate: null };
  }
  if (lower.includes("weekly") || lower.includes("every week")) {
    return { kind: "weekly", interval: 1, weekdays: [], endDate: null };
  }
  if (lower.includes("monthly") || lower.includes("every month")) {
    return { kind: "monthly", interval: 1, weekdays: [], endDate: null };
  }
  return { kind: "none", interval: 1, weekdays: [], endDate: null };
}

function includedWeekdays(lower) {
  let positiveText = lower;
  for (const marker of [" but not ", " excluding ", " except ", " not "]) {
    const index = positiveText.indexOf(marker);
    if (index >= 0) positiveText = positiveText.slice(0, index);
  }
  return weekdaysInText(positiveText);
}

function excludedWeekdays(lower) {
  const excluded = new Set();
  for (const marker of [" but not ", " excluding ", " except ", " not "]) {
    const index = lower.indexOf(marker);
    if (index < 0) continue;
    for (const day of weekdaysInText(lower.slice(index + marker.length))) {
      excluded.add(day);
    }
  }
  return excluded;
}

function weekdaysInText(text) {
  const result = new Set();
  const dayPattern = "(sun(?:day)?|mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?)";
  const rangePattern = new RegExp(`\\b${dayPattern}\\s*(?:through|thru|to|-)\\s*${dayPattern}\\b`, "gi");
  let match;

  while ((match = rangePattern.exec(text))) {
    const start = weekdayValue(match[1]);
    const end = weekdayValue(match[2]);
    for (const day of expandWeekdayRange(start, end)) {
      result.add(day);
    }
  }

  for (const weekday of weekdayPatterns) {
    if (new RegExp(`\\b${weekday.pattern}\\b`, "i").test(text)) {
      result.add(weekday.value);
    }
  }

  return result;
}

const weekdayPatterns = [
  { value: 1, pattern: "sun(?:day)?" },
  { value: 2, pattern: "mon(?:day)?" },
  { value: 3, pattern: "tue(?:sday)?" },
  { value: 4, pattern: "wed(?:nesday)?" },
  { value: 5, pattern: "thu(?:rsday)?" },
  { value: 6, pattern: "fri(?:day)?" },
  { value: 7, pattern: "sat(?:urday)?" }
];

function weekdayValue(value = "") {
  const key = String(value).slice(0, 3).toLowerCase();
  return { sun: 1, mon: 2, tue: 3, wed: 4, thu: 5, fri: 6, sat: 7 }[key];
}

function expandWeekdayRange(start, end) {
  if (!start || !end) return [];
  if (start <= end) {
    return Array.from({ length: end - start + 1 }, (_, index) => start + index);
  }
  return [
    ...Array.from({ length: 8 - start }, (_, index) => start + index),
    ...Array.from({ length: end }, (_, index) => index + 1)
  ];
}

function parsePreReminders(lower) {
  const match = lower.match(/(?:pre-remind|pre remind|remind me before)\s+(.+)/);
  if (!match) return [];
  return parseDurations(match[1]).map((duration) => ({
    kind: "preReminder",
    offsetSeconds: durationSeconds(duration),
    delivery: "notification",
    isEnabled: true
  }));
}

function parseFollowUps(lower) {
  const match = lower.match(/follow ups?\s+(?:in|after)?\s*(.+)/);
  if (!match) return [];
  return parseDurations(match[1]).map((duration) => ({
    kind: "followUp",
    offsetSeconds: durationSeconds(duration),
    delivery: "notification",
    isEnabled: true
  }));
}

function parseDuration(text) {
  return parseDurations(text)[0] || null;
}

function parseDurations(text) {
  const durations = [];
  const pattern = /(\d+)\s*(minute|minutes|min|mins|hour|hours|hr|hrs|day|days|week|weeks)/g;
  let match;
  while ((match = pattern.exec(text))) {
    const value = Number(match[1]);
    const rawUnit = match[2];
    let unit = "hours";
    if (rawUnit.startsWith("min")) unit = "minutes";
    if (rawUnit.startsWith("day")) unit = "days";
    if (rawUnit.startsWith("week")) unit = "weeks";
    durations.push({ value, unit });
  }
  return durations;
}

function durationSeconds(duration) {
  if (duration.unit === "minutes") return duration.value * 60;
  if (duration.unit === "days") return duration.value * 24 * 60 * 60;
  if (duration.unit === "weeks") return duration.value * 7 * 24 * 60 * 60;
  return duration.value * 60 * 60;
}

function addDays(date, days) {
  const next = new Date(date);
  next.setDate(next.getDate() + days);
  return next;
}

function startsWithAny(value, prefixes) {
  return prefixes.some((prefix) => value.startsWith(prefix));
}

function cleanChecklistTitle(value) {
  return String(value || "")
    .trim()
    .replace(/^(and|or)\s+/i, "")
    .replace(/[.?!]+$/g, "")
    .trim();
}

function cleanReminderTitle(value) {
  const title = String(value || "")
    .replace(/\btake\s+out\s+the\s+trash\b/ig, "take out trash")
    .replace(/\s+/g, " ")
    .replace(/[.?!,]+$/g, "")
    .trim()
    .toLowerCase();

  if (!title) return "New Reminder";
  return title.replace(/^./, (character) => character.toUpperCase());
}

function toDisplayTitle(value) {
  return String(value || "")
    .replace(/\s+/g, " ")
    .trim()
    .split(" ")
    .map((word) => word ? word[0].toUpperCase() + word.slice(1) : "")
    .join(" ");
}

function cleanQuery(text) {
  return text
    .replace(/\b(show|list|what|are|my|reminders|tasks|today|upcoming)\b/ig, "")
    .trim();
}

function escapeRegExp(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}
