import express from "express";
import {
  createTeacher,
  getTeachers,
  getTeacherById,
  updateTeacherStatus,
  updateTeacherHOD,
  updateTeacherDetails,
  deleteTeacher,
  upsertTimetableSlot,
  deleteTimetableSlot,
  bulkSetTimetable,
  updateEmergencyContact,
  updateTeacherPersonal,
  updateTeacherEmployment,
  updateTeacherBankDetails,
  updateTeacherVerification,
  addTeacherDocument,
  updateTeacherDocument,
  deleteTeacherDocument,
  getCollegeSubjects, updateTeacherSelf, getTeacherByUserId, uploadTeacherProfilePhoto, uploadTeacherDocumentFile,
  requestTeacherDocumentReupload, getTeacherComplianceSummary, getMyAssessments, getAssessmentClassAttempts, getAssessmentStudentHistory,
  getMyPlacements,
  addTeacherSubject, // <-- Added
  getMySubjects
} from "../controllers/teacherController.js";
import { requireAuth } from "../middleware/authMiddleware.js";
import { requireEthicsAcceptance } from "../middleware/requireEthicsAcceptance.js";
import { uploadTeacherProfile, uploadTeacherDocument } from "../middleware/uploadMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").post(createTeacher).get(getTeachers);
router.get("/subjects", getCollegeSubjects);
router.get("/compliance-summary", getTeacherComplianceSummary);
router.get("/by-user/:userId", getTeacherByUserId);
router.get("/my-assessments", getMyAssessments);
router.get("/my-placements", getMyPlacements);
router.get("/my-subjects", getMySubjects);

router.get("/my-assessments/:assessmentId/classes/:classId/attempts", getAssessmentClassAttempts);
router.get("/my-assessments/:assessmentId/classes/:classId/students/:studentId", getAssessmentStudentHistory);
router.route("/:teacherId").get(getTeacherById).patch(updateTeacherDetails).delete(deleteTeacher);
router.patch("/:teacherId/self", updateTeacherSelf);
router.route("/:teacherId/status").patch(updateTeacherStatus);
router.route("/:teacherId/hod").patch(updateTeacherHOD);
router.route("/:teacherId/emergency-contact").patch(requireEthicsAcceptance, updateEmergencyContact);
router.route("/:teacherId/personal").patch(requireEthicsAcceptance, updateTeacherPersonal);
router.route("/:teacherId/employment").patch(requireEthicsAcceptance, updateTeacherEmployment);
router.route("/:teacherId/bank-details").patch(requireEthicsAcceptance, updateTeacherBankDetails);
router.route("/:teacherId/verification").patch(requireEthicsAcceptance, updateTeacherVerification);
router.post(
  "/:teacherId/profile-photo",
  uploadTeacherProfile.single("photo"),
  uploadTeacherProfilePhoto
);
router.route("/:teacherId/documents").post(requireEthicsAcceptance, addTeacherDocument);
router.post(
  "/:teacherId/documents/upload",
  uploadTeacherDocument.single("file"),
  uploadTeacherDocumentFile
);
router.route("/:teacherId/documents/:docId").patch(updateTeacherDocument).delete(deleteTeacherDocument);
router.patch("/:teacherId/documents/:docId/request-reupload", requestTeacherDocumentReupload);
router.route("/:teacherId/timetable/:semesterId/slot").patch(requireEthicsAcceptance, upsertTimetableSlot);
router.route("/:teacherId/timetable/:semesterId/slot/:slotId").delete(requireEthicsAcceptance, deleteTimetableSlot);
router.route("/:teacherId/timetable/:semesterId/bulk").put(requireEthicsAcceptance, bulkSetTimetable);

// NEW: Add a subject directly from the mobile app
router.post("/:teacherId/subjects", addTeacherSubject);

export default router;