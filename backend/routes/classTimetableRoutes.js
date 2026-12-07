import express from "express";
import {
  saveClassTimetable,
  getClassTimetableByClass,
  getClassTimetableById,
  deleteClassTimetableSemester,
  setClassTeacher, getClassTeacherHistory
} from "../controllers/classTimetableController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").post(saveClassTimetable);
router.patch("/class-teacher", setClassTeacher);
router.route("/class/:classId").get(getClassTimetableByClass);
router.get("/class/:classId/class-teachers", getClassTeacherHistory);
router.route("/:timetableId").get(getClassTimetableById);
router.route("/:timetableId/semesters/:semesterEntryId").delete(deleteClassTimetableSemester);

export default router;