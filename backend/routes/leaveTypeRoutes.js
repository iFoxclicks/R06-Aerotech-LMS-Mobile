import express from "express";
import {
  getLeaveTypes,
  createLeaveType,
  updateLeaveType,
  updateLeaveTypeStatus,
  deleteLeaveType,
} from "../controllers/leaveTypeController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").get(getLeaveTypes).post(createLeaveType);
router.route("/:leaveTypeId").patch(updateLeaveType).delete(deleteLeaveType);
router.route("/:leaveTypeId/status").patch(updateLeaveTypeStatus);

export default router;