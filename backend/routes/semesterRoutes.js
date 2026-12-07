import express from "express";
import { createSemester, getSemesters, updateSemesterStatus } from "../controllers/semesterController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").post(createSemester).get(getSemesters);
router.route("/:semesterId/status").patch(updateSemesterStatus);

export default router;