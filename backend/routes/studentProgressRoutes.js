import express from "express";
import {
  getSubjectProgress,
  getStudentProgressAll,
  getStudentCertificates,
  getProgressForMonitoring,
  getWeakTopics,
  checkAssessmentAvailability,
  startUnitAttempt,
  submitUnitAttempt,
  gradeUnitAttempt,
  checkFinalAssessmentAvailability,
  startFinalAttempt,
  submitFinalAttempt,
  gradeFinalAttempt,
  getPendingApprovals,
  logAssessmentIdleExit, logAssessmentViolation, getUnitAttemptDetail,
  getUnitCertificate, getUnitCertificateThumbnail, getStudentAssessmentOverview, getMyAlerts,reviewAttempt,
  getMyUnseenReviews, markAttemptResultSeen
} from "../controllers/studentProgressController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

// Static/near-static paths first, so they aren't swallowed by /:studentId
router.route("/monitoring").get(getProgressForMonitoring);
router.route("/pending-approvals").get(getPendingApprovals);
router.get("/my-alerts", getMyAlerts);
router.get("/my-unseen-reviews", getMyUnseenReviews);

router.route("/:studentId").get(getStudentProgressAll);
router.get("/:studentId/certificates", getStudentCertificates);
router.route("/:studentId/assessment-overview").get(getStudentAssessmentOverview);
router.route("/:studentId/subjects/:subjectId").get(getSubjectProgress);
router.route("/:studentId/subjects/:subjectId/weak-topics").get(getWeakTopics);
router.patch("/:studentId/subjects/:subjectId/attempts/:attemptId/review", reviewAttempt);
router.patch("/:studentId/subjects/:subjectId/attempts/:attemptId/seen", markAttemptResultSeen);
// Unit assessment lifecycle
router.route("/:studentId/subjects/:subjectId/units/:unitId/assessment-check").get(checkAssessmentAvailability);
router.route("/:studentId/subjects/:subjectId/units/:unitId/attempts/start").post(startUnitAttempt);
router.get("/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId", getUnitAttemptDetail);
router.route("/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/submit").post(submitUnitAttempt);
router.route("/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/grade").patch(gradeUnitAttempt);
router.post("/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/violation", logAssessmentViolation);
router.post("/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/idle-exit", logAssessmentIdleExit);
router.get(
  "/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/certificate",
  getUnitCertificate
);
router.get(
  "/:studentId/subjects/:subjectId/units/:unitId/attempts/:attemptId/certificate/thumbnail",
  getUnitCertificateThumbnail
);

// Final assessment lifecycle
router.route("/:studentId/subjects/:subjectId/final-assessment/assessment-check").get(checkFinalAssessmentAvailability);
router.route("/:studentId/subjects/:subjectId/final-assessment/attempts/start").post(startFinalAttempt);
router.route("/:studentId/subjects/:subjectId/final-assessment/attempts/:attemptId/submit").post(submitFinalAttempt);
router.route("/:studentId/subjects/:subjectId/final-assessment/attempts/:attemptId/grade").patch(gradeFinalAttempt);

export default router;