import express from "express";
import {
  getMyTeachers,
  getMyDirectors,
  applyLeave,
  getMine,
  getForApproval,
  decideLeave,
} from "../controllers/leaveRequestController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.post("/", applyLeave);
router.get("/my-teachers", getMyTeachers);
router.get("/my-directors", getMyDirectors);
router.get("/mine", getMine);
router.get("/for-approval", getForApproval);
router.patch("/:id/decide", decideLeave);

export default router;
