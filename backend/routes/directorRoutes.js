import express from "express";
import {
  createDirector,
  getDirectors,
  getDirectorById,
  updateDirector,
  deleteDirector,
  getMyDirectorSummary, 
  getMyColleges
} from "../controllers/directorController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").post(createDirector).get(getDirectors);
router.get("/me/summary", getMyDirectorSummary);
router.get("/me/colleges", getMyColleges);
router.route("/:directorId").get(getDirectorById).patch(updateDirector).delete(deleteDirector);

export default router;