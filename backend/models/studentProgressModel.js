import mongoose from "mongoose";

/**
 * One doc per (studentId, subjectId). Tracks the student's sequential
 * progress through that subject's units, plus the final assessment and
 * assignment gate. Every assessment attempt is appended and kept forever
 * (never overwritten) so teachers/directors/master admin can audit
 * attempt counts, scores, and weak topics.
 */

const answerSchema = new mongoose.Schema(
  {
    questionId: { type: mongoose.Schema.Types.ObjectId, required: true },

    // MCQ / MultiSelect / TrueFalse
    selectedOptionIds: [{ type: mongoose.Schema.Types.ObjectId }],

    // FillInTheBlank / Written / OpenBook
    writtenAnswer: { type: String, trim: true, default: null },

    // Auto-scored (MCQ/MultiSelect/TrueFalse) → set immediately at submit.
    // Written/OpenBook → set by the auto-scorer as a provisional value,
    // then may be overwritten when a teacher approves/edits it.
    isCorrect: { type: Boolean, default: null },
    marksAwarded: { type: Number, default: null },

    // Only meaningful for Written/OpenBook. Auto-scorer fills these in
    // immediately; teacher review flips isApproved to true and may adjust
    // marksAwarded/isCorrect above in the process.
    autoScored: { type: Boolean, default: false },
    autoScoreConfidence: { type: Number, default: null }, // 0..1, from scoreWrittenAnswer — helps teacher prioritize review queue
    isApproved: { type: Boolean, default: null }, // null = n/a (auto-graded types), false = pending, true = approved
    reviewNote: { type: String, trim: true, default: null },
        // Set the first time a teacher overrides the system/AI mark, so the original is never lost.
        aiMarksAwarded: { type: Number, default: null },
        teacherOverridden: { type: Boolean, default: false },
        overriddenAt: { type: Date, default: null },

    topic: { type: String, trim: true }, // copied from question at attempt time, for weak-topic reporting
  },
  { _id: false }
);

const attemptSchema = new mongoose.Schema(
  {
    attemptNumber: { type: Number, required: true, min: 1 },
    assessmentId: { type: mongoose.Schema.Types.ObjectId, ref: "Assessment", required: true },
    // Which override (if any) was resolved and applied to build this attempt's
    // question set/marks/time limit — null if the base Assessment config was used.
    overrideId: { type: mongoose.Schema.Types.ObjectId, ref: "AssessmentOverride", default: null },

    // Frozen snapshot of exactly which questions were drawn and in what
    // (shuffled) order, so review/re-grading shows the same paper the
    // student actually saw, even if the question bank changes later.
    questionIds: [{ type: mongoose.Schema.Types.ObjectId, required: true }],

    // Frozen copy of the marksBreakdown/passPercentage/timeLimitMinutes actually
// applied to THIS attempt (after resolving base assessment vs override),
// so review/audit never depends on the override still existing/unchanged.
resolvedConfig: {
  marksBreakdown: [{ marks: Number, count: Number, _id: false }],
  passPercentage: { type: Number, default: null },
  passMarks: { type: Number, default: null },
  timeLimitMinutes: { type: Number, default: null },
  maxAttempts: { type: Number, default: null },
  questionType: { type: String, default: null },
},

    startedAt: { type: Date, required: true },
    // Server-enforced deadline = startedAt + timeLimitMinutes (if any),
    // stored so a late submission can be rejected without recomputing
    // from the assessment config (which could itself change mid-attempt).
    deadlineAt: { type: Date, default: null },
    submittedAt: { type: Date, default: null }, // null while in progress

    answers: { type: [answerSchema], default: [] },

    totalMarks: { type: Number, default: null },
    earnedMarks: { type: Number, default: null }, // provisional total (auto + auto-written); final once fully approved
    scorePercentage: { type: Number, default: null, min: 0, max: 100 }, // provisional until fully graded/approved
    passed: { type: Boolean, default: null }, // provisional until fully graded/approved

    // InProgress: student is attempting / not yet submitted.
    // AutoGraded: submitted, all questions were auto-scorable (no Written/OpenBook), fully final.
    // PendingApproval: submitted, contains Written/OpenBook answers with a
    //   provisional auto score, awaiting teacher approval.
    // Approved: teacher has approved/adjusted the Written/OpenBook answers; final.
    status: {
      type: String,
      enum: ["InProgress", "AutoGraded", "PendingApproval", "Approved"],
      default: "InProgress",
    },

    autoSubmitted: { type: Boolean, default: false }, // true if the timer expired and this was force-submitted
    exitReason: { type: String, enum: ["integrity", "idle", null], default: null },
    reviewedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
    reviewedAt: { type: Date, default: null },
        // Teacher's explicit pass/fail call. null = no manual decision (computed from marks).
        passOverride: { type: Boolean, default: null },
        reviewComment: { type: String, trim: true, default: null },
    // Set the first time the student opens their reviewed result (drives the one-time "Reviewed" indicator).
    resultSeenAt: { type: Date, default: null },
  },
  { timestamps: true } // createdAt effectively = permanent record timestamp
);

const unitProgressSchema = new mongoose.Schema(
  {
    unitId: { type: mongoose.Schema.Types.ObjectId, required: true },
    unitOrder: { type: Number, required: true, min: 1 },

    unlocked: { type: Boolean, default: false }, // true once prior unit passed (or unit 1) AND teacher has started it
    completed: { type: Boolean, default: false }, // true once passed at >= passPercentage (only after Approved, if applicable)
    completedAt: { type: Date, default: null },

    bestScorePercentage: { type: Number, default: 0, min: 0, max: 100 },
    attempts: { type: [attemptSchema], default: [] }, // permanent, never deleted
  },
  { _id: false }
);

const finalAssessmentProgressSchema = new mongoose.Schema(
  {
    unlocked: { type: Boolean, default: false }, // true once all units completed
    completed: { type: Boolean, default: false },
    completedAt: { type: Date, default: null },
    bestScorePercentage: { type: Number, default: 0, min: 0, max: 100 },
    attempts: { type: [attemptSchema], default: [] },
  },
  { _id: false }
);

const studentSubjectProgressSchema = new mongoose.Schema(
  {
    studentId: { type: mongoose.Schema.Types.ObjectId, ref: "Student", required: true },
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    yearNumber: { type: Number, required: true, min: 1 },
    semesterNumber: { type: Number, required: true, min: 1, max: 2 },
    subjectId: { type: mongoose.Schema.Types.ObjectId, required: true },

    units: { type: [unitProgressSchema], default: [] },
    finalAssessment: { type: finalAssessmentProgressSchema, default: () => ({}) },

    // Derived/cached for fast dashboard queries; recomputed on every save.
    completionPercentage: { type: Number, default: 0, min: 0, max: 100 },
  },
  { timestamps: true }
);

studentSubjectProgressSchema.index({ studentId: 1, subjectId: 1 }, { unique: true });

studentSubjectProgressSchema.pre("save", function () {
  const totalUnits = this.units.length;

  if (totalUnits === 0) {
    this.completionPercentage = 0;
    return;
  }

  const completedUnits = this.units.filter((u) => u.completed).length;

  const finalWeight = 1;
  const totalSteps = totalUnits + finalWeight;

  const completedSteps =
    completedUnits + (this.finalAssessment.completed ? 1 : 0);

  this.completionPercentage = Math.round(
    (completedSteps / totalSteps) * 100
  );
});

const StudentSubjectProgress = mongoose.model("StudentSubjectProgress", studentSubjectProgressSchema);

export default StudentSubjectProgress;