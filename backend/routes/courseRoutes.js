import express from "express";
import {
  createCourse,
  getCourses,
  getCourseById,
  deleteCourse,
  addYear,
  deleteYear,
  addSubject,
  updateSubject,
  deleteSubject,
  addUnit,
  deleteUnit,
  addMaterial,
  deleteMaterial,
  addQuestionBankItems,
  deleteQuestionBankItem,
  streamMaterial, streamQuestionBankItem, logMaterialIdleTimeout, saveWatchProgress, getWatchProgress,
  previewExtraction
} from "../controllers/courseController.js";
import { uploadCourseMaterial } from "../middleware/uploadMiddleware.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").post(createCourse).get(getCourses);
router.route("/:courseId").get(getCourseById).delete(deleteCourse);

router.route("/:courseId/years").post(addYear);
router.route("/:courseId/years/:yearId").delete(deleteYear);

router.route("/:courseId/semesters/:semId/subjects").post(addSubject);
router
  .route("/:courseId/semesters/:semId/subjects/:subjectId")
  .patch(updateSubject)
  .delete(deleteSubject);

router.route("/:courseId/subjects/:subjectId/units").post(addUnit);
router.route("/:courseId/subjects/:subjectId/units/:unitId").delete(deleteUnit);

router.route("/:courseId/units/:unitId/materials").post(uploadCourseMaterial.single("file"), addMaterial);
router.route("/:courseId/units/:unitId/materials/:materialId").delete(deleteMaterial);
router.route("/:courseId/units/:unitId/materials/:materialId/stream").get(streamMaterial);
router.route("/:courseId/units/:unitId/materials/:materialId/idle-timeout").post(logMaterialIdleTimeout);
router.route("/:courseId/units/:unitId/question-bank/:itemId/stream").get(streamQuestionBankItem);

router.route("/:courseId/units/:unitId/question-bank").post(uploadCourseMaterial.array("files", 20), addQuestionBankItems);
router.route("/:courseId/units/:unitId/question-bank/:itemId").delete(deleteQuestionBankItem);
router.route("/:courseId/units/:unitId/question-bank/:itemId/extract-preview").post(previewExtraction);
router.post("/:courseId/units/:unitId/materials/:materialId/watch-progress", saveWatchProgress);
router.get("/:courseId/units/:unitId/materials/:materialId/watch-progress", getWatchProgress);
export default router;