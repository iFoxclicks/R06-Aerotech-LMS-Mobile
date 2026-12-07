import express from "express";
import {
  getEthicsStatus,
  getEthicsDocumentMeta,
  streamEthicsDocument,
  sendEthicsOtp,
  verifyEthicsOtp,
  acceptEthics,
} from "../controllers/teacherEthicsController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.get("/status", getEthicsStatus);
router.get("/document", getEthicsDocumentMeta);
router.get("/document/stream", streamEthicsDocument);
router.post("/send-otp", sendEthicsOtp);
router.post("/verify-otp", verifyEthicsOtp);
router.post("/accept", acceptEthics);

export default router;