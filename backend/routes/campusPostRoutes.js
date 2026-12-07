import express from "express";
import {
  listCampusPosts,
  getPostResponses,
  createCampusPost,
  updateCampusPost,
  deleteCampusPost,
  voteOnPost,
} from "../controllers/campusPostController.js";
import { requireAuth, requireRole } from "../middleware/authMiddleware.js";
import { campusPostUpload } from "../middleware/campusPostUpload.js";

const router = express.Router();
router.use(requireAuth);

router.get("/", listCampusPosts);
router.get("/:id/responses", requireRole("master", "director"), getPostResponses);
router.post("/", requireRole("master", "director"), campusPostUpload, createCampusPost);
router.patch("/:id", requireRole("master", "director"), campusPostUpload, updateCampusPost);
router.delete("/:id", requireRole("master", "director"), deleteCampusPost);
router.post("/:id/vote", requireRole("student"), voteOnPost);

export default router;
