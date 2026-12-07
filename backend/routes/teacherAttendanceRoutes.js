import express from "express";
import {
  getMonthlyAttendance,
  getDayAttendance,
  updatePeriodStatus,
  markDayStatus,
  addSpecialPeriod,
  getAttendanceSummary,
  bulkMarkMonthPresent,  getTodayPunchState, punchInDay, punchOutDay, punchInPeriod, getPeriodStudents,
  getClassOptions, setPeriodClass, addAdhocPeriod,
} from "../controllers/teacherAttendanceController.js";
import { requireAuth } from "../middleware/authMiddleware.js";
import { uploadTeacherPunchPhoto } from "../middleware/uploadMiddleware.js";

const router = express.Router();
router.use(requireAuth);

// Punch endpoints accept either plain JSON (web: location only) or multipart
// (mobile: "photo" selfie + "location" sent as a JSON string). Multer only runs
// for multipart requests, so the web client keeps working unchanged.
const optionalPunchPhoto = (req, res, next) => {
  if (!req.is("multipart/form-data")) return next();
  uploadTeacherPunchPhoto.single("photo")(req, res, (err) => {
    if (err) return res.status(400).json({ message: err.message || "Could not read the photo." });
    if (typeof req.body.location === "string") {
      try {
        req.body.location = JSON.parse(req.body.location);
      } catch {
        return res.status(400).json({ message: "Location is invalid." });
      }
    }
    next();
  });
};

router.route("/summary").get(getAttendanceSummary);
router.route("/:teacherId").get(getMonthlyAttendance);
router.route("/:teacherId/day").get(getDayAttendance).patch(markDayStatus);
router.route("/:teacherId/period").post(addSpecialPeriod);
router.route("/:teacherId/bulk-mark-present").patch(bulkMarkMonthPresent);
router.get("/:teacherId/today", getTodayPunchState);
router.post("/:teacherId/punch-in/day", optionalPunchPhoto, punchInDay);
router.post("/:teacherId/punch-out/day", optionalPunchPhoto, punchOutDay);
router.route("/:teacherId/period/:periodId").patch(updatePeriodStatus);
router.post("/:teacherId/period/:periodId/punch-in", optionalPunchPhoto, punchInPeriod);
router.get("/:teacherId/period/:periodId/students", getPeriodStudents);

// Class picker (timetable varies daily)
router.get("/:teacherId/class-options", getClassOptions);
router.post("/:teacherId/period/adhoc", addAdhocPeriod);
router.patch("/:teacherId/period/:periodId/class", setPeriodClass);

export default router;