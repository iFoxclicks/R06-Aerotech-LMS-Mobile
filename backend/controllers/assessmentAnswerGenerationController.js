// controllers/assessmentAnswerGenerationController.js
//
// "Generate Q&A from materials" flow — async, job-based (no synchronous
// long-held HTTP request, since OCR over many PDF pages can take tens
// of seconds). Three endpoints:
//
//   POST /api/assessments/:assessmentId/generate-answers/jobs
//     Body: { questionIds?, userId }
//     Creates an AnswerGenerationJob (Pending), enqueues it via
//     enqueueAnswerGenerationJob (setImmediate, in-process — see
//     utils/answerGenerationJobRunner.js), returns { jobId } immediately.
//
//   GET /api/assessments/:assessmentId/generate-answers/jobs/:jobId
//     Frontend polls this. Returns { status, progress, results?,
//     warnings?, errorMessage? }. No DB writes.
//
//   POST /api/assessments/:assessmentId/generate-answers/confirm
//     Body: { answers: [...], userId }
//     Same as before — teacher has reviewed (and can have edited) the
//     job's results client-side; this is the only endpoint that writes
//     generatedAnswer onto assessment.questions[].

import Assessment from "../models/assessmentModel.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import AnswerGenerationJob from "../models/answerGenerationJobModel.js";
import { enqueueAnswerGenerationJob } from "../utils/answerGenerationJobRunner.js";

function requireUser(req, res) {
  const userId = req.authUser?.userId || req.body.userId || req.query.userId;
  if (!userId) {
    res.status(400).json({ message: "userId is required" });
    return null;
  }
  return userId;
}

async function loadActingUser(userId, res) {
  const user = await User.findById(userId);
  if (!user) {
    res.status(404).json({ message: "Acting user not found" });
    return null;
  }
  return user;
}

async function notifyMasters({ actingUser, message }) {
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  const notifiedRoles = masters.map((m) => m._id.toString());
  await SecurityAlert.create({
    role: actingUser.role,
    userId: actingUser._id,
    name: actingUser.name,
    message,
    notifiedRoles,
  });
}

const ANSWERABLE_TYPES = ["Written", "OpenBook"];

// POST /api/assessments/:assessmentId/generate-answers/jobs
// Body: { questionIds?: string[], userId }
export const startAnswerGenerationJob = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;

    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const { questionIds } = req.body;

    let candidateQuestions = assessment.questions.filter((q) => ANSWERABLE_TYPES.includes(q.type));
    if (Array.isArray(questionIds) && questionIds.length > 0) {
      const idSet = new Set(questionIds.map(String));
      candidateQuestions = candidateQuestions.filter((q) => idSet.has(String(q._id)));
    }
    if (candidateQuestions.length === 0) {
      return res.status(400).json({
        message: "No Written/OpenBook questions to generate answers for (MCQ/MultiSelect/TrueFalse/FillInTheBlank don't need a model answer).",
      });
    }

    // Prevent piling up duplicate concurrent jobs for the same
    // assessment — if one's already Pending/Running, hand back its id
    // instead of starting a second one.
    const existingActive = await AnswerGenerationJob.findOne({
      assessmentId: assessment._id,
      status: { $in: ["Pending", "Running"] },
    }).sort({ createdAt: -1 });
    if (existingActive) {
      return res.status(200).json({ jobId: existingActive._id, status: existingActive.status, reused: true });
    }

    const job = await AnswerGenerationJob.create({
      assessmentId: assessment._id,
      userId,
      questionIds: Array.isArray(questionIds) ? questionIds : [],
      status: "Pending",
    });

    enqueueAnswerGenerationJob(job._id);

    return res.status(202).json({ jobId: job._id, status: job.status });
  } catch (error) {
    console.error("START ANSWER GENERATION JOB ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/assessments/:assessmentId/generate-answers/jobs/:jobId
// Poll target. Returns current status; results/warnings only populated
// once status is "Completed".
export const getAnswerGenerationJob = async (req, res) => {
  try {
    const job = await AnswerGenerationJob.findById(req.params.jobId);
    if (!job) return res.status(404).json({ message: "Job not found" });
    if (String(job.assessmentId) !== req.params.assessmentId) {
      return res.status(400).json({ message: "Job does not belong to this assessment" });
    }

    return res.status(200).json({
      jobId: job._id,
      status: job.status,
      progress: job.progress,
      results: job.status === "Completed" ? job.results?.results ?? [] : undefined,
      warnings: job.status === "Completed" ? job.warnings : undefined,
      errorMessage: job.status === "Failed" ? job.errorMessage : undefined,
      startedAt: job.startedAt,
      finishedAt: job.finishedAt,
    });
  } catch (error) {
    console.error("GET ANSWER GENERATION JOB ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/assessments/:assessmentId/generate-answers/confirm
// Body: { answers: [{ questionId, generatedAnswer, lineCount, withinBounds,
//                      confidence, sourceRefs, corroboratedBy }], userId }
// Unchanged from the synchronous design — this is the only endpoint that
// actually mutates assessment.questions.
export const confirmGeneratedAnswers = async (req, res) => {
  try {
    const userId = requireUser(req, res);
    if (!userId) return;
    const actingUser = await loadActingUser(userId, res);
    if (!actingUser) return;

    const assessment = await Assessment.findById(req.params.assessmentId);
    if (!assessment) return res.status(404).json({ message: "Assessment not found" });

    const { answers } = req.body;
    if (!Array.isArray(answers) || answers.length === 0) {
      return res.status(400).json({ message: "answers must be a non-empty array" });
    }

    let appliedCount = 0;
    for (const input of answers) {
        const question = assessment.questions.id(input.questionId);
        if (!question) continue;
        if (!ANSWERABLE_TYPES.includes(question.type)) continue;
      
        const trimmed = input.generatedAnswer?.trim() ?? "";
      
        if (!trimmed) {
          // explicit clear
          question.generatedAnswer = null;
          question.generatedAnswerMeta = {
            lineCount: null,
            withinBounds: null,
            confidence: null,
            sourceRefs: [],
            corroboratedBy: [],
            generatedAt: new Date(),
          };
          appliedCount += 1;
          continue;
        }
      
        question.generatedAnswer = trimmed;
      question.generatedAnswerMeta = {
        lineCount: input.lineCount ?? null,
        withinBounds: input.withinBounds ?? null,
        confidence: input.confidence ?? null,
        sourceRefs: Array.isArray(input.sourceRefs) ? input.sourceRefs : [],
        corroboratedBy: Array.isArray(input.corroboratedBy) ? input.corroboratedBy : [],
        generatedAt: new Date(),
      };
      appliedCount += 1;
    }

    if (appliedCount === 0) {
      return res.status(400).json({ message: "None of the submitted answers matched an existing Written/OpenBook question." });
    }

    await assessment.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} generated and confirmed model answers for ${appliedCount} question(s) in assessment "${assessment.title}" from unit materials.`,
    });

    return res.status(200).json(assessment);
  } catch (error) {
    console.error("CONFIRM GENERATED ANSWERS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};