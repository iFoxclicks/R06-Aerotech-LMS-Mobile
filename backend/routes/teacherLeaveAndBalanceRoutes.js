import express from "express";
import {
  getTeacherLeaveRecord,
  setLeavePolicy,
  setPermissionPolicy,
  requestLeave,
  decideLeaveRequest,
  requestPermission,
  decidePermissionRequest,
  getPermissionUsage,
  getLeaveInbox,
} from "../controllers/teacherLeaveAndBalanceController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

// Must be registered before "/:teacherId" so "requests" is not read as an id.
router.route("/requests/all").get(getLeaveInbox);
router.route("/:teacherId").get(getTeacherLeaveRecord);
router.route("/:teacherId/policy").patch(setLeavePolicy);
router.route("/:teacherId/permission-policy").patch(setPermissionPolicy);
router.route("/:teacherId/permission-usage").get(getPermissionUsage);

router.route("/:teacherId/leave-requests").post(requestLeave);
router.route("/:teacherId/leave-requests/:requestId/decide").patch(decideLeaveRequest);

router.route("/:teacherId/permission-requests").post(requestPermission);
router.route("/:teacherId/permission-requests/:requestId/decide").patch(decidePermissionRequest);

export default router;