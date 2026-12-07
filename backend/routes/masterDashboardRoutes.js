import express from "express";
import { getMasterDashboard } from "../controllers/masterDashboardController.js";
import { getMasterStudentStats } from "../controllers/masterStudentStatsController.js";
import { getMasterStaffStats } from "../controllers/masterStaffStatsController.js";
import { getMasterAttendanceReport, getMasterPersonAttendance } from "../controllers/masterAttendanceReportController.js";
import { getAssessmentReports, getAssessmentReportDetail } from "../controllers/masterAssessmentReportsController.js";
import {
  listDocumentBank, getDocumentBankPerson, addDocumentBankFile, updateDocumentBankFile, deleteDocumentBankFile, documentBankUpload,
} from "../controllers/documentBankController.js";
import { getPendingFees } from "../controllers/masterPendingFeesController.js";
import { getMasterPayrollOverview } from "../controllers/masterPayrollOverviewController.js";
import { requireAuth, requireRole } from "../middleware/authMiddleware.js";

const router = express.Router();

// Master-only: one aggregated payload that powers the Master Console dashboard.
router.get("/", requireAuth, requireRole("master"), getMasterDashboard);

// Master-only: per-student rows + roll-ups that power the Student Statistics page.
router.get("/student-stats", requireAuth, requireRole("master"), getMasterStudentStats);
router.get("/staff-stats", requireAuth, requireRole("master"), getMasterStaffStats);

// Master-only: live assessment reports (list + one assessment in depth).
router.get("/assessment-reports", requireAuth, requireRole("master"), getAssessmentReports);
router.get("/assessment-reports/:id", requireAuth, requireRole("master"), getAssessmentReportDetail);
// Master-only: students who still owe fees (largest balance first).
router.get("/pending-fees", requireAuth, requireRole("master"), getPendingFees);
// Master-only: one call for the Payroll Overview page (rows, unprocessed staff, 6-month trend). ?month=YYYY-MM
router.get("/payroll-overview", requireAuth, requireRole("master"), getMasterPayrollOverview);
// Master-only: filtered attendance report (hourly to annual) for teachers, students and directors.
router.get("/attendance-report", requireAuth, requireRole("master"), getMasterAttendanceReport);
// Master-only: one person's full-year attendance (days and periods) for the detail page.
router.get("/attendance-report/person/:kind/:id", requireAuth, requireRole("master"), getMasterPersonAttendance);

// Master-only: Document Bank (students, teachers, directors, masters). Files are validated by multer;
// upload errors (wrong type / too big) come back as a clean 400 instead of a crash.
const bankUpload = (req, res, next) =>
  documentBankUpload.single("file")(req, res, (err) => (err ? res.status(400).json({ message: err.message || "Upload failed" }) : next()));
router.get("/document-bank/:kind", requireAuth, requireRole("master"), listDocumentBank);
router.get("/document-bank/:kind/:id", requireAuth, requireRole("master"), getDocumentBankPerson);
router.post("/document-bank/:kind/:id/documents", requireAuth, requireRole("master"), bankUpload, addDocumentBankFile);
router.patch("/document-bank/:kind/:id/documents/:docId", requireAuth, requireRole("master"), bankUpload, updateDocumentBankFile);
router.delete("/document-bank/:kind/:id/documents/:docId", requireAuth, requireRole("master"), deleteDocumentBankFile);

export default router;