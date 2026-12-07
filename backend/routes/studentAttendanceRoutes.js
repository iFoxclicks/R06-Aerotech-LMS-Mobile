import express from "express";
import {
  markPeriodAttendance,
  bulkMarkPeriodAttendance,
  getStudentAttendance,
  getStudentDayAttendance,
  getStudentMonthAttendance,
  getStudentAttendanceSummary,
  getBulkAttendanceSummary,
  overridePeriodAttendance,
  markStudentDayStatus, bulkMarkMonthPresentForStudent
} from "../controllers/studentAttendanceController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/bulk-mark").post(bulkMarkPeriodAttendance);
router.route("/summary-bulk").get(getBulkAttendanceSummary);

router.route("/:studentId").get(getStudentAttendance);
router.route("/:studentId/mark").post(markPeriodAttendance);
router.route("/:studentId/day").get(getStudentDayAttendance).patch(markStudentDayStatus);
router.route("/:studentId/bulk-mark-month-present").post(bulkMarkMonthPresentForStudent);
router.route("/:studentId/month").get(getStudentMonthAttendance);
router.route("/:studentId/summary").get(getStudentAttendanceSummary);
router.route("/:studentId/override").patch(overridePeriodAttendance);

export default router;