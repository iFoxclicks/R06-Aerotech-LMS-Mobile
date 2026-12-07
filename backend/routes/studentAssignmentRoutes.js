import express from "express";
import {
  getAssignment,
  getAssignmentsForReview,
  submitAssignment,
  reviewAssignment,
  getPromotionEligibility,
  getAssignmentsOverview,
  getReviewQueueCount,
  uploadAssignment,
  retryAssignmentAnalysis, getMyUnseenAssignmentReviews, markAssignmentResultSeen
} from "../controllers/studentAssignmentController.js";
import { requireAuth } from "../middleware/authMiddleware.js";
import { uploadAssignmentFiles } from "../middleware/uploadMiddleware.js";

const router = express.Router();
router.use(requireAuth);

// Teacher review queue — before /:studentId routes for the same reason as above.
router.route("/review-queue").get(getAssignmentsForReview);
router.route("/review-queue/count").get(getReviewQueueCount);
router.route("/my-unseen-reviews").get(getMyUnseenAssignmentReviews);

router.route("/:studentId/overview").get(getAssignmentsOverview);
router.route("/:studentId/subjects/:subjectId/upload").post(uploadAssignmentFiles, uploadAssignment);

router.route("/:studentId/subjects/:subjectId").get(getAssignment);
router.route("/:studentId/subjects/:subjectId/submit").post(submitAssignment);
router.route("/:studentId/subjects/:subjectId/eligible").get(getPromotionEligibility);

router.route("/:assignmentId/review").patch(reviewAssignment);
router.route("/:assignmentId/seen").patch(markAssignmentResultSeen);
router.route("/:assignmentId/analysis/retry").post(retryAssignmentAnalysis);

export default router;