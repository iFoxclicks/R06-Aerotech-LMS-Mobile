import express from "express";
import {
  getPolicyStatus,
  getPolicyDocumentMeta,
  streamPolicyDocument,
  sendPolicyOtp,
  verifyPolicyOtp,
  acceptPolicy,
} from "../controllers/teacherPolicyController.js";
import { requireAuth } from "../middleware/authMiddleware.js";

const router = express.Router();
router.use(requireAuth);

router.get("/status", getPolicyStatus);
router.get("/:key/document", getPolicyDocumentMeta);
router.get("/:key/document/stream", streamPolicyDocument);
router.post("/:key/send-otp", sendPolicyOtp);
router.post("/:key/verify-otp", verifyPolicyOtp);
router.post("/:key/accept", acceptPolicy);

export default router;
