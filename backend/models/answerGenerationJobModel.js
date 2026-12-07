// models/answerGenerationJobModel.js
import mongoose from "mongoose";

/**
 * One doc per "Generate Q&A from materials" run. Created in Pending
 * state synchronously on the enqueue request (fast), then processed
 * in-process via setImmediate (see utils/answerGenerationJobRunner.js).
 * The frontend polls GET /api/assessments/:assessmentId/generate-answers/jobs/:jobId
 * until status is Completed or Failed.
 *
 * In-process (no Redis/queue lib) is a deliberate choice for this
 * traffic pattern — infrequent, teacher-initiated, one-at-a-time per
 * assessment. If this ever needs multi-worker/horizontal scaling,
 * swap the runner for BullMQ without changing this schema's shape.
 */
const answerGenerationJobSchema = new mongoose.Schema(
  {
    assessmentId: { type: mongoose.Schema.Types.ObjectId, ref: "Assessment", required: true },
    userId: { type: mongoose.Schema.Types.ObjectId, ref: "User", required: true }, // who triggered it

    // Which questions this run targets — empty/omitted at request time
    // means "every Written/OpenBook question missing a generatedAnswer",
    // resolved to an explicit list once the job starts (frozen here so
    // progress/results stay consistent even if questions change mid-run).
    questionIds: { type: [mongoose.Schema.Types.ObjectId], default: [] },

    status: {
      type: String,
      enum: ["Pending", "Running", "Completed", "Failed"],
      default: "Pending",
    },

    progress: {
      total: { type: Number, default: 0 },
      completed: { type: Number, default: 0 },
    },

    // Populated once Completed — same shape as the old synchronous
    // preview response: { results: [...], warnings: [...] }
    results: { type: mongoose.Schema.Types.Mixed, default: null },
    warnings: { type: [String], default: [] },

    errorMessage: { type: String, default: null },

    startedAt: { type: Date, default: null },
    finishedAt: { type: Date, default: null },
  },
  { timestamps: true }
);

answerGenerationJobSchema.index({ assessmentId: 1, createdAt: -1 });

const AnswerGenerationJob = mongoose.model("AnswerGenerationJob", answerGenerationJobSchema);
export default AnswerGenerationJob;