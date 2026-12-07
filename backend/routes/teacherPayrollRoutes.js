import express from "express";
import {
  processPayroll,
  getPayrollForMonth,
  getPayrollHistory,
  addLineItem,
  removeLineItem,
  updateAttendanceAdjustments,
  addPayment,
  finalizePayroll,
  recordPayment,
} from "../controllers/teacherPayrollController.js";
import { getMyPayrollOverview, getMyPayslip } from "../controllers/teacherMyPayrollController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

// Teacher self-service (own, confirmed payrolls only) — must stay ABOVE "/:teacherId"
router.get("/me/overview", getMyPayrollOverview);
router.get("/me/:year/:month", getMyPayslip);

router.route("/process").post(processPayroll);
router.route("/:teacherId").get(getPayrollForMonth);
router.route("/:teacherId/history").get(getPayrollHistory);

router.route("/:payrollId/line-items").post(addLineItem);
router.route("/:payrollId/line-items/:lineItemId").delete(removeLineItem);

router.route("/:payrollId/attendance-adjustments").patch(updateAttendanceAdjustments);

router.route("/:payrollId/payments").post(addPayment);

router.route("/:payrollId/finalize").patch(finalizePayroll);
router.route("/:payrollId/payment").patch(recordPayment);

export default router;