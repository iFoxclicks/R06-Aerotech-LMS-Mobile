import express from "express";
import {
  getPolicy,
  setEarlyLeavingPolicy,
  setLateComingPolicy,
  setOvertimePolicy,
} from "../controllers/teacherPenaltyAndOvertimeController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/:teacherId").get(getPolicy);
router.route("/:teacherId/early-leaving").patch(setEarlyLeavingPolicy);
router.route("/:teacherId/late-coming").patch(setLateComingPolicy);
router.route("/:teacherId/overtime").patch(setOvertimePolicy);

export default router;