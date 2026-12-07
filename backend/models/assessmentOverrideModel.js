// models/assessmentOverrideModel.js
import mongoose from "mongoose";

/**
 * Scoped configuration overrides for a base Assessment. Lets a master or
 * director set a different question type, marks, or pass threshold for
 * one college's batch, or for every college running a given batch+department,
 * without duplicating the question bank itself.
 *
 * Scope precedence (most specific wins) when resolving for a student:
 *   1. collegeId + batchId + departmentId  (single college's specific batch)
 *   2. batchId + departmentId              (every college running this batch/department)
 *   3. departmentId only                   (every college, every batch, in this department)
 *   4. no override                         (falls back to base Assessment config)
 */

// One mark tier: N questions worth M marks each — mirrors Assessment's
// marksBreakdown so an override can also vary marks per question.
const marksTierSchema = new mongoose.Schema(
  {
    marks: { type: Number, required: true, min: 0 },
    count: { type: Number, required: true, min: 1 },
  },
  { _id: false }
);

const assessmentOverrideSchema = new mongoose.Schema(
  {
    assessmentId: { type: mongoose.Schema.Types.ObjectId, ref: "Assessment", required: true },

    // Scope — at least one of these must be set; combine narrower fields
    // for a tighter match, or leave collegeId/batchId null to broadcast wider.
    collegeId: { type: mongoose.Schema.Types.ObjectId, ref: "College", default: null },
    departmentId: { type: mongoose.Schema.Types.ObjectId, default: null }, // matches College.branches.departments._id
    batchId: { type: mongoose.Schema.Types.ObjectId, default: null },     // matches ...departments.batches._id
    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", default: null },
    batchLabel: { type: String, trim: true, default: null },

    // Overridable config — undefined/null fields fall back to the base Assessment's value
    questionType: { type: String, enum: ["MCQ", "MultiSelect", "TrueFalse", "FillInTheBlank", "Written", "OpenBook"], default: null },

    // Deprecated: use marksBreakdown instead when set.
    marksPerQuestion: { type: Number, min: 0, default: null },
    questionCount: { type: Number, min: 1, default: null },

    // Preferred: variable marks per question. Empty array means "no
    // override" — falls back to the base Assessment's marksBreakdown.
    marksBreakdown: { type: [marksTierSchema], default: [] },

    passPercentage: { type: Number, min: 0, max: 100, default: null },
    // Optional explicit pass mark; if set, this wins over passPercentage.
    passMarks: { type: Number, min: 0, default: null },

    timeLimitMinutes: { type: Number, min: 1, default: null },
    maxAttempts: { type: Number, min: 1, default: null },

    label: { type: String, trim: true }, // human note, e.g. "NICHE Batch 2025 — Fill-ups instead of MCQ"

    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true },
  },
  { timestamps: true }
);

assessmentOverrideSchema.index({ assessmentId: 1, collegeId: 1, departmentId: 1, batchId: 1 });

// Total marks across this override's own tiers, falling back to its
// deprecated flat fields if no breakdown was set.
assessmentOverrideSchema.methods.getTotalMarks = function () {
  if (this.marksBreakdown?.length) {
    return this.marksBreakdown.reduce((sum, t) => sum + t.marks * t.count, 0);
  }
  if (this.marksPerQuestion != null && this.questionCount != null) {
    return this.marksPerQuestion * this.questionCount;
  }
  return null;
};

// Explicit passMarks wins; otherwise derived from this override's
// passPercentage (or the base assessment's, if passed in) of total.
assessmentOverrideSchema.methods.getPassMarks = function (basePassPercentage) {
  if (this.passMarks != null) return this.passMarks;
  const total = this.getTotalMarks();
  const pct = this.passPercentage ?? basePassPercentage;
  if (total == null || pct == null) return null;
  return Math.round((total * pct) / 100);
};

const AssessmentOverride = mongoose.model("AssessmentOverride", assessmentOverrideSchema);
export default AssessmentOverride;