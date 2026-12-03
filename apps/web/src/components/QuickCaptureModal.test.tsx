import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { axe, toHaveNoViolations } from "jest-axe";
import type { AxeResults } from "axe-core";
import { QuickCaptureModal } from "./QuickCaptureModal";
import { initialFullState, useAppStore } from "../state/store";
import type { Assessment, GetStatePayload } from "../state/types";

declare module "vitest" {
  interface Assertion<T> {
    toHaveNoViolations(): T;
  }
}

expect.extend(toHaveNoViolations);

async function audit(container: HTMLElement): Promise<AxeResults> {
  const results = await axe(container, {
    rules: {
      region: { enabled: false },
    },
  });
  return results as unknown as AxeResults;
}

describe("QuickCaptureModal (Stage 2 PR 3 — WhatsApp/Telegram/Discord ingest)", () => {
  beforeEach(() => {
    useAppStore.setState({
      data: JSON.parse(JSON.stringify(initialFullState)) as GetStatePayload,
      theme: "solar",
    });
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("parses forwarded text offline, shows honest preview, passes axe, and saves to radar", async () => {
    const resolved: Assessment = {
      id: "share-abc123",
      courseId: "ECE210",
      courseName: "Digital Systems",
      title: "Quiz 2",
      assessmentType: "Class Quiz",
      dateIso: "2026-11-10",
      startTime: "14:00",
      endTime: "15:30",
      room: "Eng 305",
      topics: ["Flip-Flops"],
      warnings: [],
      aiInferenceNote: "Estimated (local heuristic): next Tuesday tutorial",
      source: "Forwarded Message",
      isUpcoming: true,
      urgencyLevel: "upcoming",
      priorityScore: 50,
    };

    const parseSharedAnnouncement = vi.fn().mockResolvedValue(resolved);
    const upsertAssessment = vi.fn().mockResolvedValue(undefined);
    const addToast = vi.fn();
    const onClose = vi.fn();

    useAppStore.setState({
      parseSharedAnnouncement,
      upsertAssessment,
      addToast,
    });

    const { container } = render(<QuickCaptureModal modalId="quick-capture" onClose={onClose} />);

    expect(await audit(container)).toHaveNoViolations();

    const textarea = screen.getByLabelText(/Announcement text/i);
    fireEvent.change(textarea, {
      target: { value: "ECE 210 Quiz 2 moved to next Tuesday tutorial" },
    });
    fireEvent.click(screen.getByRole("button", { name: /Resolve Against Timetable/i }));

    await waitFor(() => {
      expect(parseSharedAnnouncement).toHaveBeenCalledWith(
        "ECE 210 Quiz 2 moved to next Tuesday tutorial",
      );
    });

    expect(await screen.findByDisplayValue("Quiz 2")).toBeInTheDocument();
    expect(screen.getByDisplayValue("ECE210")).toBeInTheDocument();
    expect(screen.getByDisplayValue("Eng 305")).toBeInTheDocument();
    expect(await audit(container)).toHaveNoViolations();

    fireEvent.click(screen.getByRole("button", { name: /Add to Radar/i }));

    await waitFor(() => {
      expect(upsertAssessment).toHaveBeenCalledTimes(1);
    });
    expect(addToast).toHaveBeenCalledWith({
      type: "success",
      message: 'Added "Quiz 2" to your radar',
    });
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("handles parse errors, media tab file upload, clipboard paste, and empty title validation", async () => {
    const resolved: Assessment = {
      id: "share-media-1",
      courseId: "ECE210",
      courseName: "Digital Systems",
      title: "Midterm Review",
      assessmentType: "Midterm Exam",
      dateIso: "2026-11-18",
      startTime: "10:00",
      endTime: "11:30",
      room: "Hall A",
      topics: ["State Machines"],
      warnings: [],
      aiInferenceNote: "Extracted from Shared Screenshot",
      source: "Shared Screenshot",
      isUpcoming: true,
      urgencyLevel: "upcoming",
      priorityScore: 70,
    };

    const parseSharedAnnouncement = vi.fn().mockRejectedValueOnce(new Error("Could not parse"));
    const extractAnnouncementMedia = vi.fn().mockResolvedValue(resolved);
    const upsertAssessment = vi.fn().mockRejectedValueOnce(new Error("Save failed"));
    const addToast = vi.fn();
    const onClose = vi.fn();

    const baseData = JSON.parse(JSON.stringify(initialFullState)) as GetStatePayload;
    baseData.schedule = {
      semester: "Fall 2026",
      courses: [{ id: "ECE210", name: "Digital Systems", color: "#1a73e8", aliases: [] }],
      slots: [],
    };

    useAppStore.setState({
      data: baseData,
      parseSharedAnnouncement,
      extractAnnouncementMedia,
      upsertAssessment,
      addToast,
    });

    render(<QuickCaptureModal modalId="quick-capture" onClose={onClose} />);

    // Trigger parse error in text mode
    fireEvent.change(screen.getByLabelText(/Announcement text/i), {
      target: { value: "Some garbled announcement" },
    });
    fireEvent.click(screen.getByRole("button", { name: /Resolve Against Timetable/i }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Could not parse");

    // Switch to media tab and back
    fireEvent.click(screen.getByRole("tab", { name: /Screenshot \/ PDF/i }));
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();

    // Paste an image via Ctrl+V
    const pngFile = new File([new Uint8Array([137, 80, 78, 71])], "notice.png", {
      type: "image/png",
    });
    const pasteEvent = new Event("paste", { bubbles: true, cancelable: true }) as ClipboardEvent;
    Object.defineProperty(pasteEvent, "clipboardData", {
      value: {
        items: [
          {
            type: "image/png",
            getAsFile: () => pngFile,
          },
        ],
      },
    });
    window.dispatchEvent(pasteEvent);

    await waitFor(() => {
      expect(extractAnnouncementMedia).toHaveBeenCalledTimes(1);
    });
    expect(await screen.findByDisplayValue("Midterm Review")).toBeInTheDocument();

    // Clearing title triggers validation error
    fireEvent.change(screen.getByLabelText(/^Title$/i), { target: { value: "   " } });
    fireEvent.click(screen.getByRole("button", { name: /Add to Radar/i }));
    expect(await screen.findByRole("alert")).toHaveTextContent(/Give this assessment a title/i);

    // Restoring title and failing save surfaces error
    fireEvent.change(screen.getByLabelText(/^Title$/i), { target: { value: "Midterm Review" } });
    fireEvent.click(screen.getByRole("button", { name: /Add to Radar/i }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Save failed");

    // Cancel closes modal
    fireEvent.click(screen.getByRole("button", { name: /Cancel/i }));
    expect(onClose).toHaveBeenCalledTimes(1);
  });
});
