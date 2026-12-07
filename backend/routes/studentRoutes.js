import express from "express";
import {
  createStudent,
  getStudents,
  getStudentById,
  updateStudentStatus,
  promoteStudent,
  deleteStudent,
  updateStudentDetails,
  uploadStudentProfilePhoto,
  updateStudentPersonal,
  updateStudentAcademic,
  updateStudentInternships,
  createStudentInternship,
  updateStudentInternship,
  deleteStudentInternship,
  updateStudentAchievements,
  updateStudentFees,
  updateStudentEmergencyContact,
  updateStudentDocuments,
  uploadStudentFile,
  getStudentByUserId,
  getStudentCurrentSubjects,
  getStudentSubjectDetail,
  getStudentUnitMaterials,
  getStudentVideos, getBulkWatchProgress, getStudentTimetable, getStudentMarksProgress, verifyStudentDocument,
  requestStudentDocumentReupload, submitStudentFeePayment, verifyStudentFeeReceipts, resubmitStudentFeeReceipt, requestFeeReceiptReupload, getBatchComplianceSummary
} from "../controllers/studentController.js";
import { getStudentResume, updateStudentResume, updateStudentResumeTemplate } from "../controllers/resumeController.js";
import { uploadStudentProfile, uploadStudentDocument } from "../middleware/uploadMiddleware.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.get("/batch-compliance", getBatchComplianceSummary);
router.route("/by-user/:userId").get(getStudentByUserId);
router.route("/").get(getStudents);
router.route("/:studentId").get(getStudentById).delete(deleteStudent);
router.route("/:studentId/status").patch(updateStudentStatus);
router.route("/:studentId/promote").post(promoteStudent);
router.route("/:studentId/details").patch(updateStudentDetails);
router.route("/:studentId/profile-photo").post(uploadStudentProfile.single("photo"), uploadStudentProfilePhoto);
router.route("/:studentId/current-subjects").get(getStudentCurrentSubjects);
router.route("/:studentId/videos").get(getStudentVideos);
router.get("/:studentId/watch-progress", getBulkWatchProgress);

router.route("/:studentId/personal").patch(updateStudentPersonal);
router.route("/:studentId/academic").patch(updateStudentAcademic);
router.route("/:studentId/internships").put(updateStudentInternships).post(createStudentInternship);
router.route("/:studentId/internships/:internshipId").patch(updateStudentInternship).delete(deleteStudentInternship);
router.route("/:studentId/achievements").put(updateStudentAchievements);
router.route("/:studentId/fees").put(updateStudentFees);
router.patch("/:studentId/fees/receipts/verify", verifyStudentFeeReceipts);
router.patch("/:studentId/fees/receipts/:receiptId/resubmit", resubmitStudentFeeReceipt);
router.patch("/:studentId/fees/receipts/:receiptId/request-reupload", requestFeeReceiptReupload);
router.patch("/:studentId/fees/:semesterId/items/:itemId/submit-payment", submitStudentFeePayment);
router.route("/:studentId/emergency-contact").patch(updateStudentEmergencyContact);
router.route("/:studentId/documents").put(updateStudentDocuments);
router.patch("/:studentId/documents/:documentId/verify", verifyStudentDocument);
router.patch("/:studentId/documents/:documentId/request-reupload", requestStudentDocumentReupload);
router.route("/:studentId/upload-file").post(uploadStudentDocument.single("file"), uploadStudentFile);
router.get("/:studentId/timetable", getStudentTimetable);
router.get("/:studentId/marks-progress", getStudentMarksProgress);

router.get("/:studentId/resume", getStudentResume);
router.patch("/:studentId/resume", updateStudentResume);
router.patch("/:studentId/resume/template", updateStudentResumeTemplate);

router.route("/:studentId/subjects/:subjectId").get(getStudentSubjectDetail);
router.route("/:studentId/subjects/:subjectId/units/:unitId").get(getStudentUnitMaterials);

export default router;