import express from "express";
import {
  getManuals,
  addManuals,
  updateManual,
  deleteManual,
  streamManual,
} from "../controllers/manualController.js";
import { uploadManual } from "../middleware/uploadMiddleware.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router
  .route("/")
  .get(getManuals)
  .post(uploadManual.array("files", 100), addManuals);

router
  .route("/:manualId")
  .patch(uploadManual.single("file"), updateManual)
  .delete(deleteManual);

router.get("/:manualId/stream", streamManual);

export default router;