import express from "express";
import {
  createSubmission, getMySubmissions, resubmitSubmission, deleteSubmission,
  listSubmissions, getSubmissionCounts, approveSubmission, rejectSubmission, requestCorrection,
  streamSubmissionFile,
} from "../controllers/questionBankSubmissionController.js";
import { uploadQuestionBankSubmission } from "../middleware/uploadMiddleware.js";
import { requireAuth, requireRole } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

// teacher
router.post("/", requireRole("teacher"), uploadQuestionBankSubmission.single("file"), createSubmission);
router.get("/mine", requireRole("teacher"), getMySubmissions);
router.patch("/:id", requireRole("teacher"), uploadQuestionBankSubmission.single("file"), resubmitSubmission);
router.delete("/:id", requireRole("teacher"), deleteSubmission);

// master
router.get("/", requireRole("master"), listSubmissions);
router.get("/counts", requireRole("master"), getSubmissionCounts);
router.post("/:id/approve", requireRole("master"), approveSubmission);
router.post("/:id/reject", requireRole("master"), rejectSubmission);
router.post("/:id/request-correction", requireRole("master"), requestCorrection);

// teacher (own) or master — preview / download
router.get("/:id/file", streamSubmissionFile);

export default router;
