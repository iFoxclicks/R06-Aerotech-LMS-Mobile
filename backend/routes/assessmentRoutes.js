import express from "express";
import {
  createAssessment,
  getAssessments,
  getAssessmentById,
  updateAssessment,
  deleteAssessment,
  addQuestion,
  updateQuestion,
  deleteQuestion, bulkReplaceQuestions
} from "../controllers/assessmentController.js";
import { createOverride, getOverrides, deleteOverride, updateOverride } from "../controllers/assessmentOverrideController.js";
import {
  startAnswerGenerationJob,
  getAnswerGenerationJob,
  confirmGeneratedAnswers,
} from "../controllers/assessmentAnswerGenerationController.js";
import {
  getFinalReadiness,
  setupFinalAssessment,
  getUniversityPapers,
  regenerateUniversityPapers,
} from "../controllers/finalAssessmentController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

// Final-assessment management (must be declared before "/:assessmentId")
router.get("/final/readiness", getFinalReadiness);
router.post("/final/setup", setupFinalAssessment);
router.get("/final/:assessmentId/university-papers", getUniversityPapers);
router.post("/final/:assessmentId/university-papers/regenerate", regenerateUniversityPapers);

router.route("/").get(getAssessments).post(createAssessment);
router.route("/:assessmentId").get(getAssessmentById).patch(updateAssessment).delete(deleteAssessment);

router.route("/:assessmentId/questions").post(addQuestion);
router.route("/:assessmentId/questions/:questionId").patch(updateQuestion).delete(deleteQuestion);
router.route("/:assessmentId/questions/bulk-replace").post(bulkReplaceQuestions);

router.route("/:assessmentId/overrides").get(getOverrides).post(createOverride);
router.route("/:assessmentId/overrides/:overrideId").patch(updateOverride).delete(deleteOverride);

router.post("/:assessmentId/generate-answers/jobs", startAnswerGenerationJob);
router.get("/:assessmentId/generate-answers/jobs/:jobId", getAnswerGenerationJob);
router.post("/:assessmentId/generate-answers/confirm", confirmGeneratedAnswers);

export default router;