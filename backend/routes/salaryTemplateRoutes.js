import express from "express";
import {
  createSalaryTemplate,
  getTemplatesForCollege,
  getEffectiveTemplate,
  getTemplateById,
  updateSalaryTemplate,
  updateTemplateStatus,
  deleteSalaryTemplate,
} from "../controllers/salaryTemplateController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.route("/").post(createSalaryTemplate).get(getTemplatesForCollege);
router.route("/effective").get(getEffectiveTemplate);
router.route("/:templateId").get(getTemplateById).patch(updateSalaryTemplate).delete(deleteSalaryTemplate);
router.route("/:templateId/status").patch(updateTemplateStatus);

export default router;