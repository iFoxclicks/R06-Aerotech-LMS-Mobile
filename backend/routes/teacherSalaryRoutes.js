import express from "express";
import {
  createSalaryDetails,
  getSalaryHistory,
  getEffectiveSalary,
  updateSalaryDetails,
  addLoan,
  updateLoanStatus,
} from "../controllers/teacherSalaryController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").post(createSalaryDetails);
router.route("/:teacherId").get(getSalaryHistory);
router.route("/:teacherId/effective").get(getEffectiveSalary);
router.route("/details/:salaryId").patch(updateSalaryDetails);
router.route("/details/:salaryId/loans").post(addLoan);
router.route("/details/:salaryId/loans/:loanId/status").patch(updateLoanStatus);

export default router;