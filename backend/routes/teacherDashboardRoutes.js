import express from "express";
import { getTeacherDashboard, streamTeacherDashboard, getTeacherStudentPerformance } from "../controllers/teacherDashboardController.js";
import { requireAuth, requireRole } from "../middleware/authMiddleware.js";

const router = express.Router();

// EventSource cannot send an Authorization header, so requireAuth also
// accepts ?token= (already supported by authMiddleware).
router.use(requireAuth, requireRole("teacher"));

router.get("/summary", getTeacherDashboard);
router.get("/stream", streamTeacherDashboard);
router.get("/student-performance", getTeacherStudentPerformance);

export default router;
