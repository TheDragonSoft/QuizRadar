/**
 * Browser-tier Gemini Vision adapter (the PWA companion).
 *
 * The desktop shell runs the timetable vision import through the Rust core
 * (`core/src/ai/tasks.rs::extract_timetable` → Tauri `extract_schedule`), but
 * the browser tier has no Tauri IPC and the WASM bindings expose no provider.
 * The locked stack puts the browser's network work in **fetch adapters in TS**,
 * so the vision call lives here — with the same prompt, the same model ladder
 * and the same honesty rules as the core:
 *
 *   - every unknown stays unknown (null / dropped, never invented),
 *   - rows the model got wrong are DROPPED and counted, never repaired,
 *   - the API key travels in the `x-goog-api-key` header only and is held in
 *     memory for the session (never in localStorage, never in a log).
 *
 * Keep this file in sync with `core/src/ai/tasks.rs` (prompt + validation)
 * and `core/src/ai/provider.rs` (model ladder).
 */

import type {
  Course,
  DesktopExtractedSyllabi,
  DesktopExtractedTimetable,
  ExtractedSyllabusAssessment,
  ScheduleData,
  ScheduleSlot,
  SyllabusDocumentInput,
} from "../state/types";
import { coursePalette } from "../lib/coursePalette";
import { courseMatchesCode } from "../lib/coursePack";

const GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta";

const envTrialRelayUrl =
  typeof import.meta !== "undefined"
    ? (import.meta as unknown as { env?: Record<string, string | undefined> }).env
        ?.VITE_TRIAL_AI_RELAY_URL
    : undefined;

export const DEFAULT_TRIAL_RELAY_URL =
  (envTrialRelayUrl ?? "").trim() || "https://trial-ai.quizradar.workers.dev/v1beta";

export interface TrialQuotaSnapshot {
  limit: number;
  remaining: number;
  resetIso: string | null;
}

export type BrowserAiAuth =
  { mode: "byok"; apiKey: string } | { mode: "trial"; relayUrl?: string; installId: string };

/**
 * The Flash tier model ids, in preference order — the same ladder the core
 * provider walks (`core/src/ai/provider.rs`). A retired id (404) or a
 * congested one (503) falls through to the next; every other failure is the
 * caller's own key/quota and is surfaced honestly.
 */
export const FLASH_MODEL_IDS: ReadonlyArray<string> = [
  "gemini-3.8-flash",
  "gemini-3.5-flash",
  "gemini-3.7-flash",
  "gemini-3.6-flash",
  "gemini-flash-latest",
  "gemini-2.5-flash",
];

/**
 * The timetable extraction prompt — the same rules as `TIMETABLE_INSTRUCTION`
 * in `core/src/ai/tasks.rs`. Strict honesty rules: print only what the image
 * shows, never a default semester, never a placeholder room. The example
 * codes are neutral placeholders, so no v4 demo-universe course id ships in
 * the web bundle.
 */
export const TIMETABLE_INSTRUCTION = `You are an intelligent university timetable extraction assistant inside QuizRadar.
Analyze the provided university weekly timetable / class schedule image or document.
Extract all enrolled courses and recurring weekly class timeslots.

HONESTY RULES (strict — never invent anything):
- "semester": ONLY the semester title actually printed on the timetable (e.g. "Fall 2026"); null when it is not shown. Never write a default like "Current Semester".
- "courses": every distinct enrolled course actually visible:
  - "id": the course code exactly as printed (e.g. "ECE210")
  - "name": the full course title exactly as printed
  - "color": one hex color from this list: "#1a73e8", "#0f9d58", "#ea8600", "#d93025", "#8e24aa", "#00acc1", "#e67c73", "#3949ab"
- "slots": every weekly recurring class session actually visible:
  - "id": "slot-1", "slot-2", …
  - "course_id": the matching course code
  - "day": full day name (Sunday, Monday, Tuesday, Wednesday, Thursday, Friday, Saturday)
  - "start_time" / "end_time": 24-hour "HH:MM" exactly as printed — omit the whole slot when the times are not printed
  - "room": the room/hall exactly as printed, or null when not shown (never "TBA" or a placeholder unless the image itself shows it)
  - "type": "Lecture", "Lab", or "Tutorial" — null when not stated
  - "group": the section/group exactly as printed, or null
- Skip anything unreadable instead of guessing.

Return ONLY a valid JSON object matching this exact structure:
{
  "semester": "Fall 2026",
  "courses": [
    { "id": "ECE210", "name": "Digital Systems", "color": "#1a73e8" }
  ],
  "slots": [
    { "id": "slot-1", "course_id": "ECE210", "day": "Sunday", "start_time": "09:00", "end_time": "10:30", "display_time": "9:00 AM - 10:30 AM", "room": null, "type": "Lecture", "group": null }
  ]
}`;

/**
 * Syllabus extraction prompt — byte-identical to `SYLLABUS_INSTRUCTION`
 * in `core/src/ai/tasks.rs` (pinned by `browserAiCoreParity.test.ts`).
 */
export const SYLLABUS_INSTRUCTION = `You are an intelligent university syllabus extraction assistant inside QuizRadar.
Analyze the provided course syllabus document or image.
Extract the course details, any recurring weekly class timeslots printed on the syllabus, and every graded assessment, quiz, lab, project, assignment, midterm, or final exam.

HONESTY RULES (strict — never invent anything):
- "semester": ONLY the semester title actually printed on the syllabus (e.g. "Fall 2026"); null when it is not shown. Never write a default like "Current Semester".
- "courses": every distinct course described by the syllabus:
  - "id": the primary course code exactly as printed (e.g. "ECE210")
  - "name": the full course title exactly as printed (e.g. "Digital Systems")
  - "credits": numeric credit hours if printed, otherwise null
  - "aliases": any cross-listed or alternate course codes printed (e.g. ["ECE 210"]), or []
  - "color": one hex color from this list: "#1a73e8", "#0f9d58", "#ea8600", "#d93025", "#8e24aa", "#00acc1", "#e67c73", "#3949ab"
- "slots": every weekly recurring lecture/lab/tutorial session with printed weekday and start/end times; omit any session missing exact times.
- "assessments": every graded exam, quiz, lab assessment, or assignment in the syllabus schedule or grading rubric:
  - "course_id": the matching course code from "courses"
  - "title": clean assessment title (no decorative emojis or Markdown markers)
  - "assessment_type": MUST be one of: "Class Quiz", "Online Quiz", "Midterm Exam", "Final Exam", "Lab Assessment", "Assignment"
  - "date_iso": exact "YYYY-MM-DD" ONLY if a calendar date is explicitly printed; otherwise null (KEEP weighted rubric items even when date_iso is null)
  - "start_time" / "end_time": 24-hour "HH:MM" if explicitly printed, otherwise null
  - "room": room/hall if printed, otherwise null
  - "instructor": instructor name if printed, otherwise null
  - "weightage_percent": numeric percentage weight (e.g. 25 for 25%) if printed, otherwise null
  - "topics": concrete syllabus topics/chapters covered by this assessment, or []
  - "warnings": rules/notes explicitly stated for this assessment, or []
  - "ai_inference_note": concise note explaining provenance (e.g. "Explicit in syllabus schedule" or "Syllabus rubric item — date not yet announced")
- Skip anything unreadable instead of guessing. NEVER fabricate dates, times, rooms, weights, or topics.

Return ONLY a valid JSON object matching this exact structure:
{
  "semester": "Fall 2026",
  "courses": [
    { "id": "ECE210", "name": "Digital Systems", "credits": 3.0, "aliases": [], "color": "#1a73e8" }
  ],
  "slots": [
    { "id": "slot-1", "course_id": "ECE210", "day": "Monday", "start_time": "10:00", "end_time": "11:30", "display_time": "10:00 AM - 11:30 AM", "room": null, "type": "Lecture", "group": null, "week_parity": null }
  ],
  "assessments": [
    {
      "course_id": "ECE210",
      "title": "Midterm Exam",
      "assessment_type": "Midterm Exam",
      "date_iso": "2026-10-28",
      "start_time": null,
      "end_time": null,
      "room": null,
      "instructor": "Dr. Ada",
      "weightage_percent": 30,
      "topics": ["Boolean Algebra", "Sequential Logic"],
      "warnings": [],
      "ai_inference_note": "Explicit in syllabus schedule"
    }
  ]
}`;

// ---------------------------------------------------------------------------
// Session-scoped AI call counter
//
// The desktop tier persists a daily quota ledger; the browser tier keeps no
// database for it, so it counts COMPLETED calls in memory for this session
// only. The UI says so explicitly ("this session") — a number that silently
// resets on reload must never be presented as a daily quota.
// ---------------------------------------------------------------------------

let sessionCalls = 0;
const sessionPerModel: Record<string, number> = {};
let lastTrialQuota: TrialQuotaSnapshot | null = null;

export function getBrowserAiSessionCalls(): number {
  return sessionCalls;
}

export function getBrowserAiSessionPerModel(): Record<string, number> {
  return { ...sessionPerModel };
}

export function getBrowserTrialQuota(): TrialQuotaSnapshot | null {
  return lastTrialQuota ? { ...lastTrialQuota } : null;
}

/** Test seam: resets the in-memory counter and starter relay quota cache. */
export function resetBrowserAiSessionCounters(): void {
  sessionCalls = 0;
  lastTrialQuota = null;
  for (const key of Object.keys(sessionPerModel)) delete sessionPerModel[key];
}

export function resetBrowserTrialQuota(): void {
  lastTrialQuota = null;
}

// ---------------------------------------------------------------------------
// Pure helpers (exported for unit tests)
// ---------------------------------------------------------------------------

function asRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === "object" && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;
}

/** Empty/whitespace strings become null — the wire shape mirrors the core's. */
export function optionalString(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  return trimmed === "" ? null : trimmed;
}

/** `HH:MM` (24-hour, seconds tolerated) — anything else is unknown. */
export function parseHm(value: unknown): string | null {
  const text = optionalString(value);
  if (!text) return null;
  const parts = text.split(":");
  if (parts.length < 2) return null;
  const hour = Number(parts[0]);
  const minute = Number(parts[1]);
  if (!Number.isInteger(hour) || !Number.isInteger(minute)) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return `${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}`;
}

/** Full weekday name (or 3-letter abbreviation) → 0–6, Sunday-first. */
export function weekdayIndex(day: string): number | null {
  const lowered = day.trim().toLowerCase();
  const table: Record<string, number> = {
    sun: 0,
    sunday: 0,
    mon: 1,
    monday: 1,
    tue: 2,
    tuesday: 2,
    wed: 3,
    wednesday: 3,
    thu: 4,
    thursday: 4,
    fri: 5,
    friday: 5,
    sat: 6,
    saturday: 6,
  };
  const index = table[lowered];
  return index === undefined ? null : index;
}

/** `#rrggbb` only — anything else is not a color. */
export function validHexColor(value: unknown): string | null {
  const text = optionalString(value)?.toLowerCase() ?? null;
  if (!text) return null;
  if (!/^#[0-9a-f]{6}$/.test(text)) return null;
  return text;
}

/**
 * Deterministic preset accent for a course id — the single web FNV-1a copy
 * lives in `lib/coursePalette.ts` (kept byte-equivalent with
 * `core/src/sources/mod.rs::preset_course_colors` by browserAiCoreParity.test.ts).
 */
export function presetCourseColors(id: string): { color: string; bg: string; border: string } {
  return coursePalette(id);
}

/** Strips a `data:<mime>;base64,` prefix (the desktop shell does the same). */
export function stripDataUrlPrefix(image: string): string {
  const index = image.indexOf(";base64,");
  return index >= 0 ? image.slice(index + ";base64,".length) : image;
}

/** The mime type the shell should send for a given data URL. */
export function mimeForImage(image: string): string {
  const lowered = image.trim().toLowerCase();
  if (lowered.startsWith("data:application/pdf")) return "application/pdf";
  if (lowered.startsWith("data:image/jpeg")) return "image/jpeg";
  if (lowered.startsWith("data:image/webp")) return "image/webp";
  if (lowered.startsWith("data:image/png")) return "image/png";
  return "image/png";
}

/** Resolves the MIME type for a syllabus PDF or image upload. */
export function mimeForDocument(
  dataUrl: string,
  fileName?: string,
  explicitMime?: string | null,
): string {
  const explicit = (explicitMime ?? "").trim().toLowerCase();
  if (
    explicit === "application/pdf" ||
    explicit === "image/png" ||
    explicit === "image/jpeg" ||
    explicit === "image/webp"
  ) {
    return explicit;
  }
  const lowered = dataUrl.trim().toLowerCase();
  if (lowered.startsWith("data:application/pdf")) return "application/pdf";
  if (lowered.startsWith("data:image/jpeg") || lowered.startsWith("data:image/jpg"))
    return "image/jpeg";
  if (lowered.startsWith("data:image/webp")) return "image/webp";
  if (lowered.startsWith("data:image/png")) return "image/png";
  if ((fileName ?? "").trim().toLowerCase().endsWith(".pdf")) return "application/pdf";
  return "image/png";
}

/** Lenient fence-strip: models occasionally wrap JSON in ```json fences. */
export function stripCodeFences(text: string): string {
  const trimmed = text.trim();
  const withoutFence = trimmed.startsWith("```json")
    ? trimmed.slice(7)
    : trimmed.startsWith("```JSON")
      ? trimmed.slice(7)
      : trimmed.startsWith("```")
        ? trimmed.slice(3)
        : trimmed;
  const body = withoutFence.replace(/^[\r\n]+/, "");
  const end = body.lastIndexOf("```");
  return (end >= 0 ? body.slice(0, end) : body).trim();
}

/** Parses the model's JSON, unwrapping the one-element array some models use. */
export function parseModelJson(text: string): unknown {
  const cleaned = stripCodeFences(text);
  let parsed: unknown;
  try {
    parsed = JSON.parse(cleaned);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    throw new Error(`Gemini's reply was not valid JSON: ${message}`);
  }
  if (Array.isArray(parsed)) return parsed.length > 0 ? parsed[0] : null;
  return parsed;
}

/** Joins the candidate's text parts (the model may split a reply). */
export function candidateText(body: unknown): string | null {
  const root = asRecord(body);
  const candidates = Array.isArray(root?.candidates) ? root.candidates : [];
  const first = asRecord(candidates[0]);
  const content = asRecord(first?.content);
  const parts = Array.isArray(content?.parts) ? content.parts : [];
  let text = "";
  for (const part of parts) {
    const piece = asRecord(part)?.text;
    if (typeof piece === "string") text += piece;
  }
  return text.trim() ? text : null;
}

/** The model's finish reason, for the honest "no answer" error. */
export function finishReason(body: unknown): string {
  const root = asRecord(body);
  const candidates = Array.isArray(root?.candidates) ? root.candidates : [];
  const reason = asRecord(candidates[0])?.finishReason;
  return typeof reason === "string" ? reason : "unknown";
}

/** Never let the key leak into an error string. */
export function redactKey(text: string, key: string): string {
  if (!key) return text;
  return text.split(key).join("***");
}

/** Maps a non-2xx status onto an honest, actionable error. */
export function mapGeminiStatus(status: number, detail: string): Error {
  const lowered = detail.toLowerCase();
  if ((status === 400 || status === 403) && lowered.includes("api key not valid")) {
    return new Error(
      "Gemini rejected the API key — re-copy it in Settings → Account. The key is only ever sent in the x-goog-api-key header.",
    );
  }
  if (status === 429) {
    return new Error(
      "Gemini's free-tier quota for today is exhausted (HTTP 429). Try again after the quota resets.",
    );
  }
  if (status === 404) {
    return new Error(`Gemini API error (HTTP 404): the model endpoint was not found. ${detail}`);
  }
  if (status >= 500) {
    return new Error(`Gemini API error (HTTP ${status}): ${detail}`);
  }
  return new Error(`Gemini API error (HTTP ${status}): ${detail}`);
}

/**
 * Validates the model's timetable JSON into a schedule + honest drop counts.
 * Mirrors `core/src/ai/tasks.rs::extract_timetable`: a row the model got
 * wrong is dropped and counted, never repaired into existence.
 */
export function parseTimetableExtraction(raw: unknown): DesktopExtractedTimetable {
  const root = asRecord(raw) ?? {};

  const semester = optionalString(root.semester);

  const courses: Course[] = [];
  let droppedCourses = 0;
  const rawCourses = Array.isArray(root.courses) ? root.courses : [];
  for (const item of rawCourses) {
    const record = asRecord(item);
    const id = optionalString(record?.id);
    const name = optionalString(record?.name);
    if (!id || !name) {
      droppedCourses += 1;
      continue;
    }
    // The same course printed twice — one entry.
    if (courses.some((kept) => kept.id.toLowerCase() === id.toLowerCase())) continue;
    const hex = validHexColor(record?.color);
    const preset = presetCourseColors(id);
    courses.push({
      id,
      name,
      color: hex ?? preset.color,
      bg: `${hex ?? preset.color}18`,
      border: `${hex ?? preset.color}55`,
    });
  }

  const slots: ScheduleSlot[] = [];
  let droppedSlots = 0;
  const rawSlots = Array.isArray(root.slots) ? root.slots : [];
  for (const item of rawSlots) {
    const record = asRecord(item);
    const courseId = optionalString(record?.course_id ?? record?.courseId);
    const course = courseId
      ? courses.find((kept) => kept.id.toLowerCase() === courseId.toLowerCase())
      : undefined;
    if (!course) {
      droppedSlots += 1;
      continue;
    }
    const day = optionalString(record?.day);
    const dayIndex = day ? weekdayIndex(day) : null;
    if (!day || dayIndex === null) {
      droppedSlots += 1;
      continue;
    }
    const start = parseHm(record?.start_time ?? record?.startTime);
    const end = parseHm(record?.end_time ?? record?.endTime);
    if (!start || !end) {
      droppedSlots += 1;
      continue;
    }
    if (end <= start) {
      droppedSlots += 1;
      continue;
    }
    slots.push({
      id: optionalString(record?.id) ?? `slot-${slots.length + 1}`,
      day,
      dayIndex,
      courseId: course.id,
      courseName: optionalString(record?.course_name ?? record?.courseName) ?? course.name,
      type: optionalString(record?.type ?? record?.slot_type ?? record?.slotType) ?? "Lecture",
      group: optionalString(record?.group) ?? null,
      room: optionalString(record?.room) ?? null,
      startTime: start,
      endTime: end,
      displayTime: optionalString(record?.display_time ?? record?.displayTime) ?? `${start}–${end}`,
      hasQuiz: false,
      quizTitle: null,
    });
  }

  const schedule: ScheduleData = { semester, courses, slots };
  return { schedule, droppedCourses, droppedSlots };
}

// ---------------------------------------------------------------------------
// The network call (shared BYOK + opt-in Zero-Key Trial AI Relay)
// ---------------------------------------------------------------------------

type ResolvedBrowserAuth =
  | { mode: "byok"; baseUrl: string; apiKey: string; secretToRedact: string }
  | { mode: "trial"; baseUrl: string; installId: string; secretToRedact: string };

function normalizeRelayBaseUrl(raw?: string): string {
  const candidate = (raw ?? "").trim().replace(/\/+$/, "") || DEFAULT_TRIAL_RELAY_URL;
  const trimmed = candidate.replace(/\/+$/, "");
  const lower = trimmed.toLowerCase();
  const isLoopback = lower.startsWith("http://127.0.0.1") || lower.startsWith("http://localhost");
  if (!lower.startsWith("https://") && !isLoopback) {
    throw new Error("Trial AI relay URL must use HTTPS.");
  }
  return lower.endsWith("/v1beta") ? trimmed : `${trimmed}/v1beta`;
}

function resolveBrowserAuth(keyOrAuth: string | null | BrowserAiAuth): ResolvedBrowserAuth {
  if (keyOrAuth && typeof keyOrAuth === "object") {
    if (keyOrAuth.mode === "trial") {
      const installId = keyOrAuth.installId.trim();
      if (installId.length < 16) {
        throw new Error("Starter AI device ID is missing or invalid.");
      }
      return {
        mode: "trial",
        baseUrl: normalizeRelayBaseUrl(keyOrAuth.relayUrl),
        installId,
        secretToRedact: "",
      };
    }
    const apiKey = keyOrAuth.apiKey.trim();
    if (!apiKey) {
      throw new Error(
        "No Gemini API key in memory — validate your key in Settings → Account (Google Gemini AI) first. The browser tier keeps the key in memory for this session only, so it is gone after a reload.",
      );
    }
    return { mode: "byok", baseUrl: GEMINI_API_BASE, apiKey, secretToRedact: apiKey };
  }

  const apiKey = (keyOrAuth ?? "").trim();
  if (!apiKey) {
    throw new Error(
      "No Gemini API key in memory — validate your key in Settings → Account (Google Gemini AI) first. The browser tier keeps the key in memory for this session only, so it is gone after a reload.",
    );
  }
  return { mode: "byok", baseUrl: GEMINI_API_BASE, apiKey, secretToRedact: apiKey };
}

function captureTrialQuotaHeaders(headers: Headers): void {
  const rawLimit = headers.get("x-quizradar-trial-limit");
  const rawRemaining = headers.get("x-quizradar-trial-remaining");
  if (rawLimit === null || rawRemaining === null) return;
  const limit = Number.parseInt(rawLimit, 10);
  const remaining = Number.parseInt(rawRemaining, 10);
  if (!Number.isFinite(limit) || !Number.isFinite(remaining)) return;
  const resetIso = headers.get("x-quizradar-trial-reset")?.trim() || null;
  lastTrialQuota = { limit, remaining, resetIso };
}

function mapTrialExhaustedError(detail: string): Error {
  let limit = lastTrialQuota?.limit ?? 10;
  let resetIso = lastTrialQuota?.resetIso ?? null;
  try {
    const parsed = JSON.parse(detail) as {
      error?: { trial?: { limit?: number; resetIso?: string | null } };
    };
    const trial = parsed.error?.trial;
    if (trial && typeof trial.limit === "number") {
      limit = trial.limit;
      resetIso = trial.resetIso ?? resetIso;
      lastTrialQuota = { limit, remaining: 0, resetIso };
    } else if (lastTrialQuota) {
      lastTrialQuota = { ...lastTrialQuota, remaining: 0 };
    }
  } catch {
    if (lastTrialQuota) {
      lastTrialQuota = { ...lastTrialQuota, remaining: 0 };
    }
  }
  const resetSuffix = resetIso ? `; resets at ${resetIso}` : "";
  return new Error(
    `Free starter AI limit reached (${limit}/${limit} calls used today${resetSuffix}). Add your own free Gemini API key in Settings → Account for unlimited free-tier usage.`,
  );
}

async function postGeminiJsonLadder(
  auth: ResolvedBrowserAuth,
  payload: unknown,
  emptyCandidateSuffix: string,
): Promise<{ json: unknown; modelId: string }> {
  const headers: Record<string, string> =
    auth.mode === "byok"
      ? { "Content-Type": "application/json", "x-goog-api-key": auth.apiKey }
      : {
          "Content-Type": "application/json",
          "x-quizradar-install-id": auth.installId,
          "x-quizradar-client": "web",
        };

  let lastError: Error | null = null;
  let lastStatus: number | null = null;
  for (const modelId of FLASH_MODEL_IDS) {
    let response: Response;
    try {
      response = await fetch(`${auth.baseUrl}/models/${modelId}:generateContent`, {
        method: "POST",
        headers,
        body: JSON.stringify(payload),
      });
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      throw new Error(`Network error reaching Gemini: ${redactKey(message, auth.secretToRedact)}`);
    }

    if (auth.mode === "trial") {
      captureTrialQuotaHeaders(response.headers);
    }

    if (!response.ok) {
      let detail = "";
      try {
        detail = await response.text();
      } catch {
        detail = "";
      }
      detail = redactKey(detail, auth.secretToRedact);
      if (auth.mode === "trial" && response.status === 429) {
        throw mapTrialExhaustedError(detail);
      }
      const error = mapGeminiStatus(response.status, detail);
      // 404 = the model id is retired for this project, 503 = the model
      // is congested: both are model-level, so the next id is tried. Keep an
      // earlier 503 rather than letting a trailing retired-model 404 hide it.
      if (response.status === 404 || response.status === 503) {
        if (!(lastStatus === 503 && response.status === 404)) {
          lastError = error;
          lastStatus = response.status;
        }
        continue;
      }
      throw error;
    }

    let body: unknown;
    try {
      body = await response.json();
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      throw new Error(
        `Unreadable Gemini response body: ${redactKey(message, auth.secretToRedact)}`,
      );
    }

    const text = candidateText(body);
    if (!text) {
      throw new Error(
        `Gemini returned no candidate text (finishReason: ${finishReason(body)}).${emptyCandidateSuffix}`,
      );
    }

    sessionCalls += 1;
    sessionPerModel[modelId] = (sessionPerModel[modelId] ?? 0) + 1;
    return { json: parseModelJson(text), modelId };
  }

  throw lastError ?? new Error("No Gemini model answered the request — nothing was changed.");
}

/**
 * Runs one timetable vision import using BYOK key (in memory) or opt-in
 * Zero-Key Trial AI Relay.
 */
export async function extractTimetableBrowser(
  image: string,
  keyOrAuth: string | null | BrowserAiAuth,
): Promise<DesktopExtractedTimetable> {
  const auth = resolveBrowserAuth(keyOrAuth);
  const trimmed = image.trim();
  if (!trimmed) {
    throw new Error("The timetable image is empty — pick a file first.");
  }

  const mime = mimeForImage(trimmed);
  const payload = {
    contents: [
      {
        parts: [
          { text: TIMETABLE_INSTRUCTION },
          { inline_data: { mime_type: mime, data: stripDataUrlPrefix(trimmed) } },
        ],
      },
    ],
    generationConfig: { temperature: 0.1, responseMimeType: "application/json" },
  };

  const { json } = await postGeminiJsonLadder(
    auth,
    payload,
    " The timetable was not read — nothing was changed.",
  );
  return parseTimetableExtraction(json);
}

// ---------------------------------------------------------------------------
// Multi-Syllabus PDF / Photo extraction (browser tier)
// ---------------------------------------------------------------------------

const MAX_SYLLABI_BATCH = 6;
const MAX_SYLLABUS_BASE64_LEN = 21_000_000;

function parseIsoDate(value: unknown): string | null {
  const text = optionalString(value);
  if (!text || !/^\d{4}-\d{2}-\d{2}$/.test(text)) return null;
  const parsed = new Date(`${text}T00:00:00Z`);
  if (Number.isNaN(parsed.getTime())) return null;
  return parsed.toISOString().slice(0, 10) === text ? text : null;
}

function normalizeSyllabusType(label: unknown, titleFallback: string): string {
  const text = optionalString(label) ?? "";
  const exactMap: Record<string, string> = {
    "class quiz": "Class Quiz",
    "online quiz": "Online Quiz",
    "midterm exam": "Midterm Exam",
    "final exam": "Final Exam",
    "lab assessment": "Lab Assessment",
    assignment: "Assignment",
  };
  const exact = exactMap[text.toLowerCase()];
  if (exact) return exact;
  const lowered = (text || titleFallback).toLowerCase();
  if (
    lowered.includes("project") ||
    lowered.includes("homework") ||
    lowered === "hw" ||
    lowered.startsWith("hw ") ||
    lowered.includes("essay") ||
    lowered.includes("paper") ||
    lowered.includes("report") ||
    lowered.includes("presentation") ||
    lowered.includes("deliverable") ||
    lowered.includes("assignment")
  ) {
    return "Assignment";
  }
  if (lowered.includes("midterm") || lowered.includes("mid-term") || lowered.includes("mid term")) {
    return "Midterm Exam";
  }
  if (lowered.includes("final")) return "Final Exam";
  if (lowered.includes("online")) return "Online Quiz";
  if (lowered.includes("lab")) return "Lab Assessment";
  return "Class Quiz";
}

function normalizeWeekParity(value: unknown): "week_a" | "week_b" | null {
  const text = optionalString(value)?.toLowerCase();
  if (text === "week_a" || text === "week a" || text === "a") return "week_a";
  if (text === "week_b" || text === "week b" || text === "b") return "week_b";
  return null;
}

function normalizeAliases(primaryId: string, rawAliases: unknown): string[] {
  if (!Array.isArray(rawAliases)) return [];
  const out: string[] = [];
  for (const item of rawAliases) {
    const trimmed = optionalString(item);
    if (!trimmed || trimmed.toLowerCase() === primaryId.toLowerCase()) continue;
    if (!out.some((a) => a.toLowerCase() === trimmed.toLowerCase())) {
      out.push(trimmed);
    }
  }
  return out;
}

/**
 * Validates raw Gemini JSON from one syllabus PDF or image into a
 * `DesktopExtractedSyllabi` matching `core/src/ai/tasks.rs::parse_syllabus_extraction`.
 */
export function parseSyllabusExtraction(raw: unknown, modelId: string): DesktopExtractedSyllabi {
  const root = asRecord(raw) ?? {};
  const semester = optionalString(root.semester);

  const courses: Course[] = [];
  let droppedCourses = 0;
  const rawCourses = Array.isArray(root.courses) ? root.courses : [];
  for (const item of rawCourses) {
    const record = asRecord(item);
    const id = optionalString(record?.id);
    const name = optionalString(record?.name);
    if (!id || !name) {
      droppedCourses += 1;
      continue;
    }
    const existing = courses.find((kept) => kept.id.toLowerCase() === id.toLowerCase());
    const creditsRaw = record?.credits;
    const credits =
      typeof creditsRaw === "number" &&
      Number.isFinite(creditsRaw) &&
      creditsRaw > 0 &&
      creditsRaw <= 30
        ? creditsRaw
        : null;
    if (existing) {
      if (existing.credits == null && credits !== null) existing.credits = credits;
      for (const alias of normalizeAliases(existing.id, record?.aliases)) {
        if (!(existing.aliases ?? []).some((a) => a.toLowerCase() === alias.toLowerCase())) {
          existing.aliases = [...(existing.aliases ?? []), alias];
        }
      }
      continue;
    }
    const hex = validHexColor(record?.color);
    const preset = presetCourseColors(id);
    courses.push({
      id,
      name,
      color: hex ?? preset.color,
      bg: `${hex ?? preset.color}18`,
      border: `${hex ?? preset.color}55`,
      credits,
      maxAbsences: null,
      aliases: normalizeAliases(id, record?.aliases),
    });
  }

  const slots: ScheduleSlot[] = [];
  let droppedSlots = 0;
  const rawSlots = Array.isArray(root.slots) ? root.slots : [];
  for (const item of rawSlots) {
    const record = asRecord(item);
    const courseId = optionalString(record?.course_id ?? record?.courseId);
    const course = courseId ? courses.find((kept) => courseMatchesCode(kept, courseId)) : undefined;
    if (!course) {
      droppedSlots += 1;
      continue;
    }
    const day = optionalString(record?.day);
    const dayIndex = day ? weekdayIndex(day) : null;
    if (!day || dayIndex === null) {
      droppedSlots += 1;
      continue;
    }
    const start = parseHm(record?.start_time ?? record?.startTime);
    const end = parseHm(record?.end_time ?? record?.endTime);
    if (!start || !end || end <= start) {
      droppedSlots += 1;
      continue;
    }
    const weekParity = normalizeWeekParity(record?.week_parity ?? record?.weekParity);
    slots.push({
      id: optionalString(record?.id) ?? `slot-${slots.length + 1}`,
      day,
      dayIndex,
      courseId: course.id,
      courseName: optionalString(record?.course_name ?? record?.courseName) ?? course.name,
      type: optionalString(record?.type ?? record?.slot_type ?? record?.slotType) ?? "Lecture",
      group: optionalString(record?.group) ?? null,
      room: optionalString(record?.room) ?? null,
      startTime: start,
      endTime: end,
      displayTime: optionalString(record?.display_time ?? record?.displayTime) ?? `${start}–${end}`,
      hasQuiz: false,
      quizTitle: null,
      weekParity,
      week_parity: weekParity,
    });
  }

  const assessments: ExtractedSyllabusAssessment[] = [];
  let droppedAssessments = 0;
  const rawAssessments = Array.isArray(root.assessments) ? root.assessments : [];
  for (const item of rawAssessments) {
    const record = asRecord(item);
    const title = optionalString(record?.title);
    if (!title) {
      droppedAssessments += 1;
      continue;
    }
    const rawCid = optionalString(record?.course_id ?? record?.courseId);
    const course = rawCid
      ? courses.find((kept) => courseMatchesCode(kept, rawCid))
      : courses.length === 1
        ? courses[0]
        : undefined;
    if (!course) {
      droppedAssessments += 1;
      continue;
    }
    const dateIso = parseIsoDate(record?.date_iso ?? record?.dateIso);
    const startTime = parseHm(record?.start_time ?? record?.startTime);
    let endTime = parseHm(record?.end_time ?? record?.endTime);
    if (startTime && endTime && endTime <= startTime) {
      endTime = null;
    }
    const weightRaw = record?.weightage_percent ?? record?.weightagePercent;
    const weight =
      typeof weightRaw === "number" &&
      Number.isFinite(weightRaw) &&
      weightRaw > 0 &&
      weightRaw <= 100
        ? weightRaw
        : null;
    const topics = Array.isArray(record?.topics)
      ? record.topics.map((t) => optionalString(t)).filter((t): t is string => t !== null)
      : [];
    const warnings = Array.isArray(record?.warnings)
      ? record.warnings.map((w) => optionalString(w)).filter((w): w is string => w !== null)
      : [];
    const note = optionalString(record?.ai_inference_note ?? record?.aiInferenceNote);

    assessments.push({
      courseId: course.id,
      course_id: course.id,
      title,
      assessmentType: normalizeSyllabusType(
        record?.assessment_type ?? record?.assessmentType,
        title,
      ),
      assessment_type: normalizeSyllabusType(
        record?.assessment_type ?? record?.assessmentType,
        title,
      ),
      dateIso,
      date_iso: dateIso,
      startTime,
      start_time: startTime,
      endTime,
      end_time: endTime,
      room: optionalString(record?.room),
      instructor: optionalString(record?.instructor),
      weightagePercent: weight,
      weightage_percent: weight,
      topics,
      warnings,
      aiInferenceNote: note,
      ai_inference_note: note,
    });
  }

  return {
    schedule: { semester, courses, slots },
    assessments,
    droppedCourses,
    dropped_courses: droppedCourses,
    droppedSlots,
    dropped_slots: droppedSlots,
    droppedAssessments,
    dropped_assessments: droppedAssessments,
    model: modelId,
    fileErrors: [],
    file_errors: [],
  };
}

/**
 * Deduplicates and merges 1..=N extracted syllabus payloads (browser parity
 * with `core/src/ai/tasks.rs::merge_extracted_syllabi`).
 */
export function mergeExtractedSyllabi(items: DesktopExtractedSyllabi[]): DesktopExtractedSyllabi {
  let semester: string | null = null;
  const courses: Course[] = [];
  const slots: ScheduleSlot[] = [];
  const assessments: ExtractedSyllabusAssessment[] = [];
  let droppedCourses = 0;
  let droppedSlots = 0;
  let droppedAssessments = 0;
  const models: string[] = [];
  const fileErrors: string[] = [];

  for (const item of items) {
    droppedCourses += item.droppedCourses ?? item.dropped_courses ?? 0;
    droppedSlots += item.droppedSlots ?? item.dropped_slots ?? 0;
    droppedAssessments += item.droppedAssessments ?? item.dropped_assessments ?? 0;
    const m = (item.model ?? "").trim();
    if (m && !models.some((kept) => kept.toLowerCase() === m.toLowerCase())) {
      models.push(m);
    }
    for (const err of item.fileErrors ?? item.file_errors ?? []) {
      fileErrors.push(err);
    }
    if (!semester && item.schedule.semester?.trim()) {
      semester = item.schedule.semester.trim();
    }

    for (const incomingCourse of item.schedule.courses) {
      const existing = courses.find((c) => c.id.toLowerCase() === incomingCourse.id.toLowerCase());
      if (existing) {
        if (existing.credits == null && incomingCourse.credits != null) {
          existing.credits = incomingCourse.credits;
        }
        for (const alias of incomingCourse.aliases ?? []) {
          const a = alias.trim();
          if (
            a &&
            a.toLowerCase() !== existing.id.toLowerCase() &&
            !(existing.aliases ?? []).some((e) => e.toLowerCase() === a.toLowerCase())
          ) {
            existing.aliases = [...(existing.aliases ?? []), a];
          }
        }
      } else {
        courses.push({ ...incomingCourse, aliases: [...(incomingCourse.aliases ?? [])] });
      }
    }

    for (const rawSlot of item.schedule.slots) {
      const course = courses.find((c) => courseMatchesCode(c, rawSlot.courseId));
      const canonicalCourseId = course?.id ?? rawSlot.courseId;
      const duplicate = slots.some(
        (s) =>
          s.courseId.toLowerCase() === canonicalCourseId.toLowerCase() &&
          s.dayIndex === rawSlot.dayIndex &&
          s.startTime === rawSlot.startTime &&
          s.endTime === rawSlot.endTime,
      );
      if (!duplicate) {
        slots.push({
          ...rawSlot,
          id: `slot-${slots.length + 1}`,
          courseId: canonicalCourseId,
          courseName: rawSlot.courseName?.trim() || course?.name || canonicalCourseId,
        });
      }
    }

    for (const incomingA of item.assessments) {
      const rawCid = incomingA.courseId ?? incomingA.course_id ?? "";
      const course = courses.find((c) => courseMatchesCode(c, rawCid));
      const canonicalCid = course?.id ?? rawCid;
      const dateIso = incomingA.dateIso ?? incomingA.date_iso ?? null;
      const existing = assessments.find(
        (a) =>
          (a.courseId ?? a.course_id ?? "").toLowerCase() === canonicalCid.toLowerCase() &&
          a.title.trim().toLowerCase() === incomingA.title.trim().toLowerCase() &&
          (a.dateIso ?? a.date_iso ?? null) === dateIso,
      );
      if (existing) {
        existing.startTime =
          existing.startTime ?? existing.start_time ?? incomingA.startTime ?? incomingA.start_time;
        existing.start_time = existing.startTime;
        existing.endTime =
          existing.endTime ?? existing.end_time ?? incomingA.endTime ?? incomingA.end_time;
        existing.end_time = existing.endTime;
        existing.room = existing.room ?? incomingA.room ?? null;
        existing.instructor = existing.instructor ?? incomingA.instructor ?? null;
        existing.weightagePercent =
          existing.weightagePercent ??
          existing.weightage_percent ??
          incomingA.weightagePercent ??
          incomingA.weightage_percent ??
          null;
        existing.weightage_percent = existing.weightagePercent;
        existing.aiInferenceNote =
          existing.aiInferenceNote ??
          existing.ai_inference_note ??
          incomingA.aiInferenceNote ??
          incomingA.ai_inference_note ??
          null;
        existing.ai_inference_note = existing.aiInferenceNote;
        for (const t of incomingA.topics ?? []) {
          if (!existing.topics.some((k) => k.toLowerCase() === t.toLowerCase())) {
            existing.topics.push(t);
          }
        }
        for (const w of incomingA.warnings ?? []) {
          if (!existing.warnings.some((k) => k.toLowerCase() === w.toLowerCase())) {
            existing.warnings.push(w);
          }
        }
      } else {
        assessments.push({
          ...incomingA,
          courseId: canonicalCid,
          course_id: canonicalCid,
          topics: [...(incomingA.topics ?? [])],
          warnings: [...(incomingA.warnings ?? [])],
        });
      }
    }
  }

  return {
    schedule: { semester, courses, slots },
    assessments,
    droppedCourses,
    dropped_courses: droppedCourses,
    droppedSlots,
    dropped_slots: droppedSlots,
    droppedAssessments,
    dropped_assessments: droppedAssessments,
    model: models.join(", "),
    fileErrors,
    file_errors: fileErrors,
  };
}

/**
 * Extracts courses, slots, and syllabus assessments from 1–6 PDF/photo
 * syllabi in the browser PWA tier (supports BYOK key or opt-in Trial AI Relay).
 */
export async function extractSyllabiBrowser(
  documents: SyllabusDocumentInput[],
  keyOrAuth: string | null | BrowserAiAuth,
): Promise<DesktopExtractedSyllabi> {
  const auth = resolveBrowserAuth(keyOrAuth);
  if (!documents || documents.length === 0) {
    throw new Error("Pick at least one syllabus PDF or image first.");
  }
  if (documents.length > MAX_SYLLABI_BATCH) {
    throw new Error(`Import up to ${MAX_SYLLABI_BATCH} syllabi at once (got ${documents.length}).`);
  }

  const succeeded: DesktopExtractedSyllabi[] = [];
  const fileErrors: string[] = [];

  for (let idx = 0; idx < documents.length; idx += 1) {
    const doc = documents[idx];
    const label = doc.name?.trim() || `Syllabus ${idx + 1}`;
    const trimmedData = (doc.dataUrl ?? "").trim();
    if (!trimmedData) {
      fileErrors.push(`${label}: file was empty.`);
      continue;
    }
    if (trimmedData.length > MAX_SYLLABUS_BASE64_LEN) {
      fileErrors.push(`${label}: exceeds 15 MB per-file limit.`);
      continue;
    }

    const mime = mimeForDocument(trimmedData, doc.name, doc.mime);
    const payload = {
      contents: [
        {
          parts: [
            { text: SYLLABUS_INSTRUCTION },
            { inline_data: { mime_type: mime, data: stripDataUrlPrefix(trimmedData) } },
          ],
        },
      ],
      generationConfig: { temperature: 0.1, responseMimeType: "application/json" },
    };

    try {
      const { json, modelId } = await postGeminiJsonLadder(auth, payload, "");
      succeeded.push(parseSyllabusExtraction(json, modelId));
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      fileErrors.push(`${label}: ${message}`);
    }
  }

  if (succeeded.length === 0) {
    throw new Error(
      fileErrors.length > 0
        ? fileErrors.join(" | ")
        : "Could not read any course syllabus from the selected files.",
    );
  }

  const merged = mergeExtractedSyllabi(succeeded);
  return {
    ...merged,
    fileErrors,
    file_errors: fileErrors,
  };
}

/**
 * Shared screenshot / PDF announcement extraction prompt — byte-identical to
 * `ANNOUNCEMENT_VISION_INSTRUCTION` in `core/src/ai/tasks.rs` (pinned in
 * `browserAiCoreParity.test.ts`).
 */
export const ANNOUNCEMENT_VISION_INSTRUCTION = `You are an academic announcement extractor for QuizRadar.
Read the attached screenshot or PDF notice (such as a WhatsApp, Telegram, Discord, Teams, or university portal announcement) and extract the single exam, quiz, lab, or assignment announcement shown.

RULES (strict honesty — never fabricate):
1. Use the provided "reference_date" and the student's "courses" and "slots" context ONLY to resolve relative phrases explicitly stated in the announcement (for example "next Tuesday's tutorial" or "this Thursday's lecture").
2. If no date is stated or resolvable, set "date_iso" to null. Never invent a date, room, time, instructor, weight, or topic.
3. Match "course_id" to one of the student's known course IDs when the message clearly refers to that course (including aliases); otherwise copy the course code shown or set null.
4. Set "assessment_type" to one of: "Class Quiz", "Lab Assessment", "Midterm Exam", "Final Exam", "Assignment".
5. Include a short plain-text "raw_text" transcription of the announcement message so deterministic local checks can verify dates and rooms.
6. Set "ai_inference_note" to a brief honest note explaining how the date/room was determined (e.g. "Explicit date in screenshot" or "Resolved 'next Tuesday tutorial' from timetable" or "Date not stated in screenshot").

Return ONLY a single raw JSON object:
{
  "course_id": "ECE210" | null,
  "title": "Quiz 2",
  "assessment_type": "Class Quiz",
  "date_iso": "YYYY-MM-DD" | null,
  "start_time": "HH:MM" | null,
  "end_time": "HH:MM" | null,
  "room": "Eng 305" | null,
  "instructor": "Dr. Patel" | null,
  "weightage_percent": 10 | null,
  "topics": ["Topic 1"],
  "warnings": [],
  "ai_inference_note": "Explicit date in screenshot",
  "raw_text": "ECE210 Quiz 2 is on Nov 10 during the tutorial."
}`;

export interface ExtractedAnnouncementJson {
  courseId?: string | null;
  title: string;
  assessmentType: string;
  dateIso?: string | null;
  startTime?: string | null;
  endTime?: string | null;
  room?: string | null;
  instructor?: string | null;
  weightagePercent?: number | null;
  topics: string[];
  warnings: string[];
  aiInferenceNote: string;
  rawText?: string | null;
  sourceLabel: string;
}

/**
 * Extracts a single announcement from a shared screenshot or PDF notice in the
 * browser PWA tier (supports BYOK key or opt-in Trial AI Relay).
 */
export async function extractAnnouncementFromDocumentBrowser(
  doc: SyllabusDocumentInput,
  schedule: ScheduleData,
  refDateIso: string,
  auth: BrowserAiAuth | string | null,
): Promise<ExtractedAnnouncementJson> {
  const trimmedData = (doc.dataUrl ?? "").trim();
  if (!trimmedData) {
    throw new Error("Select or paste a screenshot or PDF first.");
  }
  if (trimmedData.length > MAX_SYLLABUS_BASE64_LEN) {
    throw new Error("File exceeds the 15 MB per-file limit.");
  }

  const mime = mimeForDocument(trimmedData, doc.name, doc.mime);
  const contextJson = JSON.stringify({
    reference_date: refDateIso,
    semester: schedule.semester ?? null,
    courses: (schedule.courses ?? []).map((c) => ({
      id: c.id,
      name: c.name,
      aliases: c.aliases ?? [],
    })),
    slots: (schedule.slots ?? []).map((s) => ({
      course_id: s.courseId,
      day: s.day,
      slot_type: s.type,
      start_time: s.startTime,
      end_time: s.endTime,
      room: s.room ?? null,
    })),
  });

  const payload = {
    contents: [
      {
        parts: [
          { text: ANNOUNCEMENT_VISION_INSTRUCTION },
          { text: contextJson },
          { inline_data: { mime_type: mime, data: stripDataUrlPrefix(trimmedData) } },
        ],
      },
    ],
    generationConfig: { temperature: 0.1, responseMimeType: "application/json" },
  };

  const resolvedAuth = resolveBrowserAuth(auth);
  const { json } = await postGeminiJsonLadder(resolvedAuth, payload, "");
  const obj = (Array.isArray(json) ? json[0] : json) as Record<string, unknown> | null;
  if (!obj || typeof obj !== "object") {
    throw new Error("Could not read an announcement from that file.");
  }

  const cleanStr = (v: unknown): string | null =>
    typeof v === "string" && v.trim().length > 0 ? v.trim() : null;
  const cleanList = (v: unknown): string[] =>
    Array.isArray(v) ? v.map((x) => (typeof x === "string" ? x.trim() : "")).filter(Boolean) : [];

  const title = cleanStr(obj.title);
  if (!title) {
    throw new Error("The extracted announcement did not include a title.");
  }

  const rawWeight = typeof obj.weightage_percent === "number" ? obj.weightage_percent : null;
  const weightagePercent =
    rawWeight !== null && Number.isFinite(rawWeight) && rawWeight > 0 && rawWeight <= 100
      ? rawWeight
      : null;

  const sourceLabel = mime.toLowerCase() === "application/pdf" ? "Shared PDF" : "Shared Screenshot";
  const dateIso = cleanStr(obj.date_iso);

  return {
    courseId: cleanStr(obj.course_id),
    title,
    assessmentType: cleanStr(obj.assessment_type) ?? "Class Quiz",
    dateIso,
    startTime: cleanStr(obj.start_time),
    endTime: cleanStr(obj.end_time),
    room: cleanStr(obj.room),
    instructor: cleanStr(obj.instructor),
    weightagePercent,
    topics: cleanList(obj.topics),
    warnings: cleanList(obj.warnings),
    aiInferenceNote:
      cleanStr(obj.ai_inference_note) ??
      (dateIso
        ? `Extracted from ${sourceLabel}`
        : `Extracted from ${sourceLabel} — date not stated`),
    rawText: cleanStr(obj.raw_text),
    sourceLabel,
  };
}
