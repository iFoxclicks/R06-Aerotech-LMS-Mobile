import mongoose from "mongoose";

/**
 * One doc per (studentId, subjectId). Unlocks only after the student
 * passes that subject's final assessment. Approval here is what makes the
 * student eligible for promotion to the next semester/level (checked at
 * promotion time alongside all other subjects for that semester).
 */
const studentAssignmentSchema = new mongoose.Schema(
  {
    studentId: { type: mongoose.Schema.Types.ObjectId, ref: "Student", required: true },
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    yearNumber: { type: Number, required: true, min: 1 },
    semesterNumber: { type: Number, required: true, min: 1, max: 2 },
    subjectId: { type: mongoose.Schema.Types.ObjectId, required: true },

    unlocked: { type: Boolean, default: false }, // set true when final assessment is passed

    fileUrl: { type: String, trim: true }, // converted PDF, once submitted
    fileName: { type: String, trim: true },
    submittedAt: { type: Date, default: null },

    // --- Written-copy submission (scanned/photographed pages) ---
    subjectName: { type: String, trim: true }, // snapshot, so queues don't need a course-tree lookup
    pageCount: { type: Number, default: 0 },
    blankPageNumbers: { type: [Number], default: [] }, // 1-based; measured in the browser, re-verified server-side later
    pages: [
      {
        pageNumber: { type: Number, required: true },
        imageUrl: { type: String, required: true },
        inkRatio: { type: Number, default: 0 }, // share of pixels that carry handwriting/print
        isBlank: { type: Boolean, default: false },
        width: { type: Number, default: 0 },
        height: { type: Number, default: 0 },
        sizeBytes: { type: Number, default: 0 },
        _id: false,
      },
    ],
    // Teachers (User ids) who take this subject for the student's class; used to scope the review queue.
    teacherUserIds: [{ type: mongoose.Schema.Types.ObjectId, ref: "User" }],

    // Background analysis (OCR, duplicate check, preliminary score) — filled in by later steps.
    analysis: {
      status: { type: String, enum: ["None", "Pending", "Running", "Done", "Failed"], default: "None" },
      queuedAt: { type: Date, default: null },
      startedAt: { type: Date, default: null },
      completedAt: { type: Date, default: null },
      stage: { type: String, default: null }, // "ocr" | "similarity" | "content" | "finalising"
      progress: { type: Number, default: 0 }, // 0-100, drives the progress bar while running
      error: { type: String, default: null },
      attempts: { type: Number, default: 0 },
      provider: { type: String, default: null }, // "anthropic" | "groq"

      // 1) Text read from the handwritten pages
      ocr: {
        wordCount: { type: Number, default: 0 },
        pages: [
          {
            pageNumber: Number,
            kind: { type: String, enum: ["handwritten", "typed", "mixed", "blank", "unreadable"], default: "unreadable" },
            legibility: { type: Number, default: 0 }, // 0-1
            text: { type: String, default: "" },
            imageHash: { type: String, default: null }, // sha256 of the uploaded image (exact-duplicate check)
            _id: false,
          },
        ],
      },

      // 2) Is it genuine handwritten work?
      authenticity: {
        score: { type: Number, default: null }, // 0-100
        verdict: { type: String, default: null },
        flags: { type: [String], default: [] },
      },

      // 3) Is it copied from another student?
      similarity: {
        originality: { type: Number, default: null }, // 0-100 (100 = fully original)
        maxSimilarity: { type: Number, default: null }, // 0-100
        comparedWith: { type: Number, default: 0 },
        matches: [
          {
            assignmentId: { type: mongoose.Schema.Types.ObjectId, ref: "StudentAssignment" },
            studentName: String,
            roll: String,
            similarity: Number, // 0-100
            kind: { type: String, enum: ["text", "image"], default: "text" },
            _id: false,
          },
        ],
      },

      // 4) Is the content right, judged against the subject's own materials + question banks?
      content: {
        score: { type: Number, default: null }, // 0-100
        relevance: { type: Number, default: null },
        accuracy: { type: Number, default: null },
        coverage: { type: Number, default: null },
        method: { type: String, default: null }, // "ai" | "local"
        reasoning: { type: String, default: null },
        strengths: { type: [String], default: [] },
        gaps: { type: [String], default: [] },
        offTopic: { type: Boolean, default: false },
        injectionAttempt: { type: Boolean, default: false }, // page text tried to instruct the AI grader
        referenceSources: { type: Number, default: 0 },
        matchedUnits: [{ order: Number, name: String, strength: Number, _id: false }],
      },

      // Combined preliminary mark — the teacher always has the final say.
      overall: {
        score: { type: Number, default: null },
        band: { type: String, default: null }, // "Strong" | "Fair" | "Weak" | "Flagged"
        notes: { type: [String], default: [] },
      },
    },

    status: {
      type: String,
      enum: ["Not Submitted", "Submitted", "Under Evaluation", "Evaluated", "Published", "Approved", "Rejected", "Correction Requested"],
      default: "Not Submitted",
    },

    remarks: { type: String, trim: true }, // teacher's latest remark
    reviewedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    reviewedAt: { type: Date, default: null },
    resultSeenAt: { type: Date, default: null },

    // Every review action, kept for history (resubmissions after
    // "Correction Requested" produce a new entry here rather than
    // overwriting the trail).
    history: [
      {
        action: { type: String, enum: ["Submitted", "Evaluated", "Published", "Approved", "Rejected", "Correction Requested"], required: true },
        by: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
        remarks: { type: String, trim: true },
        at: { type: Date, default: Date.now },
        _id: false,
      },
    ],
  },
  { timestamps: true }
);

studentAssignmentSchema.index({ studentId: 1, subjectId: 1 }, { unique: true });

const StudentAssignment = mongoose.model("StudentAssignment", studentAssignmentSchema);

export default StudentAssignment;