// models/assessmentModel.js
import mongoose from "mongoose";

/**
 * Structured question bank, separate from the existing file-based
 * unit.questionBank (PDF/Document uploads). This is what the unit-unlock
 * and final assessments actually run against.
 */

const QUESTION_TYPES = ["MCQ", "MultiSelect", "TrueFalse", "FillInTheBlank", "Written", "OpenBook"];

const optionSchema = new mongoose.Schema(
  {
    text: { type: String, required: true, trim: true },
    isCorrect: { type: Boolean, default: false },
  },
  { _id: true }
);

const questionSchema = new mongoose.Schema(
  {
    type: { type: String, enum: QUESTION_TYPES, default: "MCQ" },
    prompt: { type: String, required: true, trim: true },
    options: {
      type: [optionSchema],
      validate: {
        validator: function (v) {
          if (["FillInTheBlank", "Written", "OpenBook"].includes(this.type)) return true;
          return v.length >= 2;
        },
        message: "A question needs at least 2 options.",
      },
    },
    correctAnswerText: { type: String, trim: true },
    caseSensitive: { type: Boolean, default: false },
    marks: { type: Number, default: 1, min: 0 },
    topic: { type: String, trim: true }, // used for "weak topics" reporting
    // Final assessments only: which unit this pooled question came from, and
    // whether it has since been removed from its unit's bank (kept, not deleted,
    // so old attempts / papers still resolve their questions).
    unitId: { type: mongoose.Schema.Types.ObjectId, default: null },
    retired: { type: Boolean, default: false },
    explanation: { type: String, trim: true }, // shown on review, optional
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true }, // author
    // ---- Model-answer generation from unit materials (Written/OpenBook) ----
    // Populated by the free/local heading-match + OCR pipeline in
    // utils/generateAnswersFromMaterials.js. Left null/empty until a
    // teacher runs "Generate Q&A from materials" and confirms the
    // preview via bulkSetGeneratedAnswers — never auto-applied silently.
    generatedAnswer: { type: String, trim: true, default: null },
    generatedAnswerMeta: {
      lineCount: { type: Number, default: null },
      withinBounds: { type: Boolean, default: null }, // extracted answer fell within the marks-based min/max line window
      confidence: { type: Number, default: null },     // heading/section match score, 0..~1.x
      sourceRefs: {
        type: [
          {
            materialId: { type: mongoose.Schema.Types.ObjectId },
            materialName: { type: String },
            materialType: { type: String },
            page: { type: Number, default: null },
            sourceKind: { type: String, enum: ["text", "ocr", "mixed"], default: "text" },
            headingText: { type: String, default: null },
            _id: false,
          },
        ],
        default: [],
      },
      corroboratedBy: {
        type: [
          {
            materialId: { type: mongoose.Schema.Types.ObjectId },
            materialName: { type: String },
            similarity: { type: Number },
            _id: false,
          },
        ],
        default: [],
      },
      generatedAt: { type: Date, default: null },
    },
  },
  { timestamps: true }
);

// One mark tier: N questions worth M marks each. An assessment/override
// can have several tiers so different questions can carry different marks
// (e.g. 10 questions @ 2 marks, 5 @ 3 marks, 2 @ 10 marks).
const marksTierSchema = new mongoose.Schema(
  {
    marks: { type: Number, required: true, min: 0 },
    count: { type: Number, required: true, min: 1 },
  },
  { _id: false }
);

/**
 * One Assessment doc per unit (type: "Unit") plus one per subject
 * (type: "Final") that pools questions from all its units.
 *
 * courseId/yearNumber/semesterNumber/subjectId/unitId let us locate this
 * without needing a back-reference from the Course's embedded Unit
 * subdocument (which can't hold a ref to a top-level collection cleanly
 * for a 1:1 relationship, since Unit is itself embedded several levels
 * deep inside Course).
 */
const assessmentSchema = new mongoose.Schema(
  {
    type: { type: String, enum: ["Unit", "Final"], required: true },

    courseId: { type: mongoose.Schema.Types.ObjectId, ref: "Course", required: true },
    yearNumber: { type: Number, required: true, min: 1 },
    semesterNumber: { type: Number, required: true, min: 1, max: 2 },
    subjectId: { type: mongoose.Schema.Types.ObjectId, required: true }, // Course.years[].semesters[].subjects[]._id

    // Required for type "Unit"; null for type "Final" (final spans all units).
    unitId: { type: mongoose.Schema.Types.ObjectId, default: null },

    title: { type: String, required: true, trim: true },

    // Deprecated: use marksBreakdown instead. Kept for backward compatibility
    // with existing documents/consumers; do not write new data through these.
    marksPerQuestion: { type: Number, default: null, min: 0 },
    questionCount: { type: Number, default: null, min: 1 },

    // Preferred: variable marks per question, grouped into tiers.
    // e.g. [{ marks: 2, count: 10 }, { marks: 5, count: 3 }]
    marksBreakdown: { type: [marksTierSchema], default: [] },

    passPercentage: { type: Number, default: 80, min: 0, max: 100 },
    // Optional explicit pass mark; if set, this wins over passPercentage
    // when grading. Left null to use percentage-of-total instead.
    passMarks: { type: Number, default: null, min: 0 },

    maxAttempts: { type: Number, default: null }, // null = unlimited
    timeLimitMinutes: { type: Number, default: null }, // null = untimed

    questions: { type: [questionSchema], default: [] },

    // For type "Final": how many questions to pull from each unit's
    // question set when generating an attempt (randomized draw).
    // e.g. [{ unitId, count }]
    questionSourcing: [
      {
        unitId: { type: mongoose.Schema.Types.ObjectId },
        count: { type: Number, min: 1 },
        _id: false,
      },
    ],

    status: { type: String, enum: ["Draft", "Published"], default: "Draft" },

    // Final only: the two university exam sets (Set A / Set B). The university
    // picks one. Each set references questions already in this doc's pool.
    universityPapers: {
      type: new mongoose.Schema(
        {
          version: { type: Number, default: 0 },
          generatedAt: { type: Date, default: null },
          generatedBy: { type: mongoose.Schema.Types.ObjectId, ref: "User", default: null },
          overlap: { type: Boolean, default: false }, // true if bank was too small to keep A and B disjoint
          sets: {
            type: [
              new mongoose.Schema(
                {
                  label: { type: String, enum: ["A", "B"], required: true },
                  questionIds: [{ type: mongoose.Schema.Types.ObjectId }],
                  totalMarks: { type: Number, default: 0 },
                },
                { _id: false }
              ),
            ],
            default: [],
          },
        },
        { _id: false }
      ),
      default: null,
    },

    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true }, // creator/teacher
  },
  { timestamps: true }
);

assessmentSchema.index({ courseId: 1, subjectId: 1, unitId: 1 });

// Total marks across all mark tiers, falling back to the deprecated flat
// marksPerQuestion × questionCount if no breakdown has been set yet.
assessmentSchema.methods.getTotalMarks = function () {
  if (this.marksBreakdown?.length) {
    return this.marksBreakdown.reduce((sum, t) => sum + t.marks * t.count, 0);
  }
  if (this.marksPerQuestion != null && this.questionCount != null) {
    return this.marksPerQuestion * this.questionCount;
  }
  return null;
};

// Explicit passMarks wins; otherwise derived from passPercentage of total.
assessmentSchema.methods.getPassMarks = function () {
  if (this.passMarks != null) return this.passMarks;
  const total = this.getTotalMarks();
  if (total == null || this.passPercentage == null) return null;
  return Math.round((total * this.passPercentage) / 100);
};

const Assessment = mongoose.model("Assessment", assessmentSchema);

export default Assessment;
export { QUESTION_TYPES };