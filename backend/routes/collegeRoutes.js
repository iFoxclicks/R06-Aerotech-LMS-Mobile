import express from "express";
import {
  createCollege,
  getColleges,
  getCollegeById,
  getClassStudentCounts,
  deleteCollege,
  updateCollegeStatus,
  addBranch,
  updateBranchStatus,
  deleteBranch,
  addDepartment,
  updateDepartment,
  updateDepartmentStatus,
  deleteDepartment,
  addBatch,
  deleteBatch,
  addSection,
  deleteSection,
  addClass,
  updateClassStatus,
  deleteClass,
  addShift,       // ← replaces updateBranchSchedule
  updateShift,     // ← new
  deleteShift, updateBatchFeeStructure, syncBatchFees
} from "../controllers/collegeController.js";
import { createStudent } from "../controllers/studentController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").post(createCollege).get(getColleges);
router.get("/:collegeId/class-student-counts", getClassStudentCounts);
router.route("/:collegeId").get(getCollegeById).delete(deleteCollege);
router.route("/:collegeId/status").patch(updateCollegeStatus);
router.route("/:collegeId/branches").post(addBranch);
router.route("/:collegeId/branches/:branchId/status").patch(updateBranchStatus);
router.route("/:collegeId/branches/:branchId").delete(deleteBranch);
router.route("/:collegeId/branches/:branchId/shifts").post(addShift);
router.route("/:collegeId/branches/:branchId/departments").post(addDepartment);
router.route("/:collegeId/branches/:branchId/shifts/:shiftId").patch(updateShift).delete(deleteShift);
router.route("/:collegeId/branches/:branchId/departments/:departmentId").patch(updateDepartment).delete(deleteDepartment);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/status").patch(updateDepartmentStatus);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches").post(addBatch);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId").delete(deleteBatch);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/fee-structure").put(updateBatchFeeStructure);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/fee-structure/sync").post(syncBatchFees);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections").post(addSection);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId").delete(deleteSection);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId/classes").post(addClass);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId/classes/:classId/status").patch(updateClassStatus);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId/classes/:classId").delete(deleteClass);
router.route("/:collegeId/branches/:branchId/departments/:departmentId/batches/:batchId/sections/:sectionId/classes/:classId/students").post(createStudent);

export default router;