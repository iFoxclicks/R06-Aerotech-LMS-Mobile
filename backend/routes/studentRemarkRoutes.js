import express from "express";
import {
  getMyRemarkStudents,
  getTeacherRemarks,
  getStudentRemarks,
  createStudentRemark,
  deleteStudentRemark,
} from "../controllers/studentRemarkController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.post("/", createStudentRemark);
router.get("/my-students/:teacherId", getMyRemarkStudents);
router.get("/teacher/:teacherId", getTeacherRemarks);
router.get("/student/:studentId", getStudentRemarks);
router.delete("/:remarkId", deleteStudentRemark);

export default router;