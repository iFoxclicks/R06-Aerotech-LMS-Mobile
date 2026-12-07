import express from "express";
import { getHRDocuments, streamHRDocument } from "../controllers/hrDocumentReadController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.get("/documents", getHRDocuments);
router.get("/documents/:documentId/stream", streamHRDocument);

export default router;
